import Foundation

public actor AIMEngine {
    public let store: AIMStoring
    public let secrets: SecretStoring
    public let coordinator: QuotaCoordinator
    public let scanner: ProjectScanner
    public let home: String
    public let startupWarning: String?

    private var lastCollectorSnapshots: [AccountSnapshot] = []
    private var lastDiagnostics: [CollectorDiagnostic] = []
    private var lastScan = ProjectScanResult(projects: [], notes: [])
    private var platformCache: [String: CachedPlatformBilling] = [:]
    private var autopilotRuns: [AutopilotRunRecord] = []
    private var hasCompletedLiveRefresh = false
    private var notifiedKeys = Set<String>()
    private let agentExportPath: String

    public init(
        store: AIMStoring? = nil,
        secrets: SecretStoring? = nil,
        coordinator: QuotaCoordinator = QuotaCoordinator(),
        scanner: ProjectScanner = ProjectScanner(),
        home: String = FileManager.default.homeDirectoryForCurrentUser.path,
        agentExportPath: String? = nil
    ) {
        self.coordinator = coordinator
        self.scanner = scanner
        self.home = home
        self.secrets = secrets ?? BackgroundSecretStore(KeychainSecretStore())
        self.agentExportPath = agentExportPath ?? (AIMPaths.agentExportDirectory(home: home) + "/quotas.json")

        if let store {
            self.store = store
            self.startupWarning = nil
        } else {
            do {
                self.store = try SQLiteStore(path: AIMPaths.databasePath)
                self.startupWarning = nil
            } catch {
                self.store = MemoryStore()
                self.startupWarning = "Stockage SQLite indisponible (mode mémoire) : \(error.localizedDescription)"
            }
        }

        if let cached = try? self.store.latestSnapshots(since: Date().addingTimeInterval(-7 * 86_400)) {
            self.lastCollectorSnapshots = cached.filter { $0.source != AIMSource.manual && $0.source != AIMSource.demo }
        }
        if let pCache = try? self.store.loadPlatformCache() {
            self.platformCache = pCache
        }
        if let runs = try? self.store.loadAutopilotRuns() {
            self.autopilotRuns = runs
        }
    }

    public func preview(now: Date = Date()) -> DashboardState {
        rebuild(now: now)
    }

    @discardableResult
    public func refresh(now: Date = Date()) async -> DashboardState {
        let settings = loadSettingsSafe()
        let resolved = resolveSecrets(settings)

        async let collectedTask = coordinator.collect(settings: settings, secrets: resolved, home: home, now: now)
        async let scanTask: ProjectScanResult = (settings.projectRoots.isEmpty && !settings.includeStudioReviewTasks)
            ? ProjectScanResult(projects: [], notes: [])
            : scanner.scan(
                roots: settings.projectRoots,
                includeGitHub: settings.includeGitHubIssues,
                includeStudioReview: settings.includeStudioReviewTasks,
                home: home,
                now: now
            )

        let (collected, scanResult) = await (collectedTask, scanTask)

        if !collected.snapshots.isEmpty || !hasCompletedLiveRefresh {
            let freshIDs = Set(collected.snapshots.map(\.accountID))
            let retentionSeconds: TimeInterval = 6 * 3600
            let retained = lastCollectorSnapshots.filter { prev in
                guard !freshIDs.contains(prev.accountID) else { return false }
                guard now.timeIntervalSince(prev.capturedAt) <= retentionSeconds else { return false }
                if !prev.windows.isEmpty && prev.windows.allSatisfy({ ($0.resetsAt ?? .distantFuture) <= now }) {
                    return false
                }
                if prev.provider == .geminiOpenClaw && !settings.geminiOpenClaw.enabled { return false }
                if prev.provider == .mammouth && !settings.mammouth.enabled { return false }
                return true
            }
            lastCollectorSnapshots = collected.snapshots + retained
        }
        if !collected.platformBillings.isEmpty {
            mergePlatformBillings(collected.platformBillings)
            try? store.savePlatformCache(platformCache)
        }
        lastDiagnostics = collected.diagnostics
        lastScan = scanResult
        hasCompletedLiveRefresh = true

        let latestSettings = loadSettingsSafe()
        let platformOverlays = buildPlatformSnapshotOverlays(settings: latestSettings, now: now)
        let manuals = ManualSnapshots.build(settings: latestSettings, home: home, now: now, existing: lastCollectorSnapshots + platformOverlays)
        let merged = SnapshotMerge.merge(lastCollectorSnapshots + platformOverlays + manuals)
        let showDemo = latestSettings.demoMode || (merged.isEmpty && latestSettings.autoDemoFallback)

        if !showDemo && !merged.isEmpty {
            try? store.insertSnapshots(merged)
            try? store.prune(before: now.addingTimeInterval(-90 * 86_400))
        }
        let state = rebuild(now: now)
        AgentSnapshotExporter.write(state: state, to: agentExportPath, now: now)
        return state
    }

    /// Returns high/medium urgency opportunities that haven't triggered a macOS notification yet in this cycle.
    public func drainNewNotifiableOpportunities(from state: DashboardState) -> [PassiveOpportunity] {
        guard state.settings.enableOpportunityNotifications, !state.usingDemoData else { return [] }
        var fresh: [PassiveOpportunity] = []
        for opp in state.opportunities where opp.urgency >= .medium {
            if notifiedKeys.insert(opp.notificationKey).inserted {
                fresh.append(opp)
            }
        }
        return Array(fresh.prefix(2))
    }

    @discardableResult
    public func updateSettings(_ mutate: @Sendable (inout AppSettings) -> Void, now: Date = Date()) -> DashboardState {
        var settings = loadSettingsSafe()
        mutate(&settings)
        settings.refreshMinutes = min(180, max(2, settings.refreshMinutes))
        settings.rollingDays = min(30, max(2, settings.rollingDays))
        settings.underUsedMinElapsed = min(80, max(5, settings.underUsedMinElapsed))
        settings.underUsedMinSurplus = min(60, max(5, settings.underUsedMinSurplus))
        settings.expiryWarningDays = min(30, max(1, settings.expiryWarningDays))
        try? store.saveSettings(settings)
        let state = rebuild(now: now)
        AgentSnapshotExporter.write(state: state, to: agentExportPath, now: now)
        return state
    }

    @discardableResult
    public func upsertAPIKey(_ record: APIKeyRecord, now: Date = Date()) -> DashboardState {
        updateSettings({ settings in
            if let idx = settings.manualAPIKeys.firstIndex(where: { $0.id == record.id }) {
                settings.manualAPIKeys[idx] = record
            } else {
                settings.manualAPIKeys.append(record)
            }
        }, now: now)
    }

    @discardableResult
    public func deleteAPIKey(id: String, now: Date = Date()) -> DashboardState {
        updateSettings({ settings in
            settings.manualAPIKeys.removeAll { $0.id == id }
        }, now: now)
    }

    @discardableResult
    public func assignLocalEnvKey(candidateID: String, toOrgID: String?, now: Date = Date()) -> DashboardState {
        updateSettings({ settings in
            if let toOrgID, !toOrgID.isEmpty {
                settings.localKeyAssignments[candidateID] = toOrgID
            } else {
                settings.localKeyAssignments.removeValue(forKey: candidateID)
            }
        }, now: now)
    }

    @discardableResult
    public func assignLocalEnvKeys(candidateIDs: [String], toOrgID: String?, now: Date = Date()) -> DashboardState {
        updateSettings({ settings in
            for id in candidateIDs {
                if let toOrgID, !toOrgID.isEmpty {
                    settings.localKeyAssignments[id] = toOrgID
                } else {
                    settings.localKeyAssignments.removeValue(forKey: id)
                }
            }
        }, now: now)
    }

    @discardableResult
    public func adjustBudget(accountID: String, provider: ProviderKind, delta: Double, now: Date = Date()) -> DashboardState {
        var settings = loadSettingsSafe()
        switch provider {
        case .claudeProfile:
            if let idx = settings.anthropicProfiles.firstIndex(where: { $0.id == accountID }) {
                if var cached = platformCache[accountID], var promo = cached.promotionalCredit {
                    let nextRem = min(promo.grantedUSD, max(0, promo.remainingUSD + delta))
                    promo.remainingUSD = nextRem
                    promo.spentUSD = max(0, promo.grantedUSD - nextRem)
                    cached.promotionalCredit = promo
                    cached.capturedAt = now
                    platformCache[accountID] = cached
                    try? store.savePlatformCache(platformCache)
                    settings.anthropicProfiles[idx].apiBudget.mode = .balance
                    settings.anthropicProfiles[idx].apiBudget.manualBalance = nextRem
                } else {
                    settings.anthropicProfiles[idx].apiBudget.adjustRemaining(by: delta)
                }
            }
        case .geminiMonthlyCredits:
            settings.geminiMonthly.adjustRemaining(by: delta)
        case .xaiAPI:
            settings.xaiAPI.adjustRemaining(by: delta)
        case .openaiAPI:
            settings.openaiOrgs = settings.effectiveOpenAIOrgs
            if let idx = settings.openaiOrgs.firstIndex(where: { $0.id == accountID }) {
                settings.openaiOrgs[idx].apiBudget.adjustRemaining(by: delta)
                if settings.openaiOrgs[idx].id == ProviderKind.openaiAPI.accountID {
                    settings.openaiAPI = settings.openaiOrgs[idx].apiBudget
                }
            }
        case .geminiAPI:
            settings.geminiAPI.adjustRemaining(by: delta)
        case .geminiOpenClaw:
            let cur = settings.geminiOpenClaw.usedPercent ?? 0
            // delta > 0 means +10% remaining -> usedPercent decreases by delta
            settings.geminiOpenClaw.usedPercent = QuotaMath.clampPercent(cur - delta)
        case .mammouth:
            let cur = settings.mammouth.usedPercent ?? 0
            settings.mammouth.usedPercent = QuotaMath.clampPercent(cur - delta)
        default:
            break
        }
        try? store.saveSettings(settings)
        let state = rebuild(now: now)
        AgentSnapshotExporter.write(state: state, to: agentExportPath, now: now)
        return state
    }

    @discardableResult
    public func updatePoolCredits(
        orgID: String,
        grantedUSD: Double?,
        remainingUSD: Double?,
        purchasedUSD: Double?,
        dateGranted: Date?,
        expiresAt: Date?,
        now: Date = Date()
    ) -> DashboardState {
        var settings = loadSettingsSafe()
        if let idx = settings.anthropicProfiles.firstIndex(where: { $0.id == orgID }) {
            settings.anthropicProfiles[idx].apiBudget.monthlyLimit = grantedUSD
            settings.anthropicProfiles[idx].apiBudget.mode = .balance
            settings.anthropicProfiles[idx].apiBudget.manualBalance = remainingUSD
            settings.anthropicProfiles[idx].apiBudget.dateGranted = dateGranted
            settings.anthropicProfiles[idx].apiBudget.validUntil = expiresAt
            settings.anthropicProfiles[idx].apiBudget.purchasedBalanceUSD = purchasedUSD
        } else if orgID == ProviderKind.geminiAPI.accountID {
            settings.geminiAPI.monthlyLimit = grantedUSD
            settings.geminiAPI.mode = .balance
            settings.geminiAPI.manualBalance = remainingUSD
            settings.geminiAPI.dateGranted = dateGranted
            settings.geminiAPI.validUntil = expiresAt
            settings.geminiAPI.purchasedBalanceUSD = purchasedUSD
        } else if orgID == "gemini-paid" {
            settings.geminiPaidAPI.mode = .balance
            settings.geminiPaidAPI.manualBalance = purchasedUSD
            settings.geminiPaidAPI.purchasedBalanceUSD = purchasedUSD
            settings.geminiPaidAPI.validUntil = expiresAt
        } else if settings.effectiveOpenAIOrgs.contains(where: { $0.id == orgID }) || orgID == ProviderKind.openaiAPI.accountID {
            settings.openaiOrgs = settings.effectiveOpenAIOrgs
            if let idx = settings.openaiOrgs.firstIndex(where: { $0.id == orgID }) {
                if let grantedUSD, grantedUSD > 0 {
                    settings.openaiOrgs[idx].subscriptionBenefitEnabled = true
                    if settings.openaiOrgs[idx].recurringMonthlyUSD == nil {
                        settings.openaiOrgs[idx].recurringMonthlyUSD = grantedUSD
                    }
                    settings.openaiOrgs[idx].apiBudget.monthlyLimit = grantedUSD
                    settings.openaiOrgs[idx].apiBudget.mode = .balance
                    settings.openaiOrgs[idx].apiBudget.manualBalance = remainingUSD ?? grantedUSD
                    settings.openaiOrgs[idx].apiBudget.dateGranted = dateGranted
                    settings.openaiOrgs[idx].apiBudget.validUntil = expiresAt
                    settings.openaiOrgs[idx].apiBudget.purchasedBalanceUSD = purchasedUSD
                } else {
                    settings.openaiOrgs[idx].subscriptionBenefitEnabled = false
                    settings.openaiOrgs[idx].apiBudget.monthlyLimit = nil
                    settings.openaiOrgs[idx].apiBudget.mode = .balance
                    settings.openaiOrgs[idx].apiBudget.manualBalance = purchasedUSD
                    settings.openaiOrgs[idx].apiBudget.purchasedBalanceUSD = purchasedUSD
                    settings.openaiOrgs[idx].apiBudget.validUntil = expiresAt
                }
                if orgID == ProviderKind.openaiAPI.accountID {
                    settings.openaiAPI = settings.openaiOrgs[idx].apiBudget
                }
            }
        } else if orgID == ProviderKind.xaiAPI.accountID {
            settings.xaiAPI.monthlyLimit = grantedUSD
            settings.xaiAPI.mode = .balance
            settings.xaiAPI.manualBalance = purchasedUSD ?? remainingUSD
            settings.xaiAPI.dateGranted = dateGranted
            settings.xaiAPI.validUntil = expiresAt
            settings.xaiAPI.purchasedBalanceUSD = purchasedUSD
        }
        if var cached = platformCache[orgID] {
            if let grantedUSD, let remainingUSD {
                let isOpenAI = settings.openaiOrgs.contains(where: { $0.id == orgID })
                cached.promotionalCredit = PromotionalCreditInfo(
                    name: cached.promotionalCredit?.name ?? (isOpenAI ? "Crédits API (abonnement ChatGPT)" : "API credit (Ultra)"),
                    grantedUSD: grantedUSD,
                    remainingUSD: remainingUSD,
                    spentUSD: max(0, grantedUSD - remainingUSD),
                    dateGranted: dateGranted,
                    expiresAt: expiresAt,
                    appliesTo: cached.promotionalCredit?.appliesTo ?? (
                        isOpenAI
                            ? "API OpenAI (Responses, Agents, Images, Realtime · hors Codex via clé API)"
                            : "Agent SDK, API, Batch API, Playground"
                    ),
                    isEstimated: expiresAt == nil
                )
            } else if grantedUSD == nil {
                cached.promotionalCredit = nil
            }
            if let purchasedUSD {
                cached.purchasedCredit = PurchasedCreditInfo(
                    remainingUSD: purchasedUSD,
                    grantedUSD: cached.purchasedCredit?.grantedUSD,
                    expiresAt: cached.purchasedCredit?.expiresAt
                )
            }
            cached.capturedAt = now
            platformCache[orgID] = cached
            try? store.savePlatformCache(platformCache)
        }
        try? store.saveSettings(settings)
        let state = rebuild(now: now)
        AgentSnapshotExporter.write(state: state, to: agentExportPath, now: now)
        return state
    }

    @discardableResult
    public func upsertOpenAIOrg(_ org: OpenAIOrgConfig, now: Date = Date()) -> DashboardState {
        updateSettings({ settings in
            var list = settings.effectiveOpenAIOrgs
            if let idx = list.firstIndex(where: { $0.id == org.id }) {
                list[idx] = org
            } else {
                list.append(org)
            }
            settings.openaiOrgs = list
            if org.id == ProviderKind.openaiAPI.accountID {
                settings.openaiAPI = org.apiBudget
            }
        }, now: now)
    }

    @discardableResult
    public func deleteOpenAIOrg(id: String, now: Date = Date()) -> DashboardState {
        guard id != ProviderKind.openaiAPI.accountID else { return rebuild(now: now) }
        platformCache.removeValue(forKey: id)
        try? store.savePlatformCache(platformCache)
        return updateSettings({ settings in
            settings.openaiOrgs = settings.effectiveOpenAIOrgs.filter { $0.id != id }
            settings.manualAPIKeys.removeAll { $0.orgID == id }
            for (k, v) in settings.localKeyAssignments where v == id {
                settings.localKeyAssignments.removeValue(forKey: k)
            }
        }, now: now)
    }

    public func saveSecret(_ account: SecretAccount, value: String?) throws {
        try secrets.write(account, value: value)
    }

    public func secretOrigins() -> [SecretAccount: SecretOrigin] {
        let settings = loadSettingsSafe()
        let envPath = settings.sharedEnvFilePath(home: home)
        var out: [SecretAccount: SecretOrigin] = [:]
        for account in SecretAccount.all(profiles: settings.anthropicProfiles, openaiOrgs: settings.effectiveOpenAIOrgs) {
            out[account] = SecretResolver.origin(store: secrets, account: account, sharedEnvPath: envPath)
        }
        return out
    }

    private func resolveSecrets(_ settings: AppSettings) -> ResolvedSecrets {
        SecretResolver.resolve(
            store: secrets,
            profiles: settings.anthropicProfiles,
            openaiOrgs: settings.effectiveOpenAIOrgs,
            sharedEnvPath: settings.sharedEnvFilePath(home: home)
        )
    }

    public func testSecret(_ account: SecretAccount, now: Date = Date()) async -> String {
        let settings = loadSettingsSafe()
        let resolved = resolveSecrets(settings)
        return await coordinator.testSecret(account, settings: settings, secrets: resolved, now: now)
    }

    public func testProbe(_ command: String, now: Date = Date()) async -> String {
        await coordinator.testProbe(command, home: home, now: now)
    }

    @discardableResult
    public func addTask(
        title: String,
        details: String,
        category: SuggestionCategory,
        projectPath: String?,
        effort: Effort,
        isPassive: Bool = true,
        autoLaunch: Bool = false,
        priority: TaskPriority = .normal,
        affinity: AccountAffinity = .auto,
        now: Date = Date()
    ) -> DashboardState {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return rebuild(now: now) }
        let task = ManualTask(
            title: trimmed,
            details: details.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            projectPath: projectPath,
            effort: effort,
            isPassive: isPassive,
            autoLaunch: autoLaunch,
            priority: priority,
            affinity: affinity,
            createdAt: now
        )
        try? store.upsertTask(task)
        return rebuild(now: now)
    }

    @discardableResult
    public func updateTask(
        id: String,
        title: String,
        details: String,
        category: SuggestionCategory,
        projectPath: String?,
        effort: Effort,
        isPassive: Bool,
        autoLaunch: Bool,
        priority: TaskPriority,
        affinity: AccountAffinity,
        now: Date = Date()
    ) -> DashboardState {
        let raw = id.hasPrefix("manual:") ? String(id.dropFirst("manual:".count)) : id
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return rebuild(now: now) }
        if var task = (try? store.loadTasks())?.first(where: { $0.id == raw }) {
            task.title = trimmed
            task.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
            task.category = category
            task.projectPath = projectPath
            task.effort = effort
            task.autoLaunch = autoLaunch
            task.isPassive = isPassive || autoLaunch
            task.priority = priority
            task.affinity = affinity
            try? store.upsertTask(task)
        }
        return rebuild(now: now)
    }

    @discardableResult
    public func toggleTaskAutoLaunch(id: String, enabled: Bool, now: Date = Date()) -> DashboardState {
        let raw = id.hasPrefix("manual:") ? String(id.dropFirst("manual:".count)) : id
        if var task = (try? store.loadTasks())?.first(where: { $0.id == raw }) {
            task.autoLaunch = enabled
            if enabled { task.isPassive = true }
            try? store.upsertTask(task)
        }
        return rebuild(now: now)
    }

    public func pendingAutopilotCandidates(from state: DashboardState, now: Date = Date()) -> [AutopilotCandidate] {
        guard !state.usingDemoData, state.settings.autopilot.enabled else { return [] }
        let tasks = (try? store.loadTasks()) ?? []
        return AutopilotEngine.evaluate(
            reports: state.activeAccounts,
            tasks: tasks,
            existingRuns: autopilotRuns,
            config: state.settings.autopilot,
            now: now
        )
    }

    public func autopilotLaunchPlan(
        for candidate: AutopilotCandidate,
        runID: String = UUID().uuidString,
        revealOverride: Bool? = nil
    ) -> LaunchPlan? {
        let settings = loadSettingsSafe()
        return SessionLauncher.autopilotPlan(
            candidate: candidate,
            settings: settings,
            home: home,
            runID: runID,
            revealOverride: revealOverride
        )
    }

    public func testAutopilotPlan(
        taskID: String,
        preferredAccountID: String?,
        now: Date = Date()
    ) -> (candidate: AutopilotCandidate, plan: LaunchPlan)? {
        let raw = taskID.hasPrefix("manual:") ? String(taskID.dropFirst("manual:".count)) : taskID
        let state = rebuild(now: now)
        guard let task = ((try? store.loadTasks()) ?? []).first(where: { $0.id == raw }) else { return nil }
        let account: AccountReport? = {
            if let preferredAccountID,
               let match = state.activeAccounts.first(where: { $0.accountID == preferredAccountID && $0.launchCLI != nil && $0.launchCLI != "zsh" }) {
                return match
            }
            return state.activeAccounts.first { acc in
                guard let cli = acc.launchCLI, cli != "zsh", acc.hasSignal else { return false }
                return OpportunityEngine.matches(affinity: task.affinity, provider: acc.provider)
            } ?? state.activeAccounts.first(where: { $0.launchCLI != nil && $0.launchCLI != "zsh" })
        }()
        guard let account else { return nil }
        let win = account.headline ?? SurplusEngine().metrics(
            for: QuotaWindow(kind: .weekly, label: "Hebdo", usedPercent: 0),
            now: now
        )
        let rem = win.remainingPercent ?? 100
        let hoursLeft = win.resetsAt.map { max(0, $0.timeIntervalSince(now) / 3600.0) } ?? 0
        let candidate = AutopilotCandidate(
            cycleKey: "manual-test|\(account.accountID)|\(Int(now.timeIntervalSince1970))",
            account: account,
            window: win,
            task: task,
            hoursUntilReset: hoursLeft,
            remainingPercent: rem,
            reason: "Test manuel Auto-pilote · \(account.displayName)"
        )
        guard let plan = autopilotLaunchPlan(for: candidate, revealOverride: true) else { return nil }
        return (candidate, plan)
    }

    @discardableResult
    public func recordAutopilotRun(_ record: AutopilotRunRecord, now: Date = Date()) -> DashboardState {
        autopilotRuns.insert(record, at: 0)
        if autopilotRuns.count > 50 {
            autopilotRuns = Array(autopilotRuns.prefix(50))
        }
        try? store.saveAutopilotRuns(autopilotRuns)

        if record.succeeded {
            if var task = (try? store.loadTasks())?.first(where: { $0.id == record.taskID }) {
                task.lastAutoLaunchedAt = record.launchedAt
                try? store.upsertTask(task)
            }
        }
        return rebuild(now: now)
    }

    @discardableResult
    public func setTaskDone(id: String, now: Date = Date()) -> DashboardState {
        let raw = id.hasPrefix("manual:") ? String(id.dropFirst("manual:".count)) : id
        if var task = (try? store.loadTasks())?.first(where: { $0.id == raw }) {
            task.status = .done
            try? store.upsertTask(task)
        }
        return rebuild(now: now)
    }

    @discardableResult
    public func deleteTask(id: String, now: Date = Date()) -> DashboardState {
        let raw = id.hasPrefix("manual:") ? String(id.dropFirst("manual:".count)) : id
        try? store.deleteTask(id: raw)
        return rebuild(now: now)
    }

    public func launchPlan(
        suggestion: Suggestion?,
        accountID: String,
        freeformTitle: String?,
        freeformDetail: String?,
        projectPath: String?,
        promptOverride: String? = nil,
        now: Date = Date()
    ) -> LaunchPlan? {
        let state = rebuild(now: now)
        guard let account = state.allAccounts.first(where: { $0.accountID == accountID }) else { return nil }
        return SessionLauncher.plan(
            taskTitle: suggestion?.title ?? freeformTitle ?? "Session libre",
            detail: suggestion?.detail ?? freeformDetail ?? "",
            projectPath: suggestion?.projectPath ?? projectPath,
            account: account,
            terminal: state.settings.terminal,
            itermOpenInHotkeyWindow: state.settings.itermOpenInHotkeyWindow,
            category: suggestion?.category,
            isPassive: suggestion?.isPassive ?? false,
            promptOverride: promptOverride,
            passAPIKey: state.settings.passAPIKeyToSession
        )
    }

    // MARK: - State Assembly

    private func loadSettingsSafe() -> AppSettings {
        (try? store.loadSettings()) ?? .default
    }

    private func rebuild(now: Date) -> DashboardState {
        let settings = loadSettingsSafe()
        let platformOverlays = buildPlatformSnapshotOverlays(settings: settings, now: now)
        let manuals = ManualSnapshots.build(settings: settings, home: home, now: now, existing: lastCollectorSnapshots + platformOverlays)
        // Local readings are for display only. Never record an old sample as a fresh one in SQLite.
        let current = lastCollectorSnapshots.map { snapshot in
            guard snapshot.provider == .claudeProfile else { return snapshot }
            var copy = snapshot
            copy.windows.removeAll {
                ($0.kind == .weekly || $0.kind == .scopedWeekly) && ($0.resetsAt ?? .distantFuture) <= now
            }
            return copy
        }
        let cached = settings.anthropicProfiles.compactMap { profile -> AccountSnapshot? in
            guard !settings.demoMode, !current.contains(where: {
                $0.accountID == profile.id && $0.windows.contains(where: { $0.kind == .weekly })
            }) else { return nil }
            return ClaudeUsageCache.read(profile: profile, home: home, now: now)
        }
        let live = SnapshotMerge.merge(current + platformOverlays + manuals + cached)

        let forcedDemo = settings.demoMode
        let fallbackDemo = !forcedDemo && live.isEmpty && settings.autoDemoFallback
        let usingDemo = forcedDemo || fallbackDemo

        let snapshots: [AccountSnapshot]
        let samples: [UsageSample]
        let scan: ProjectScanResult
        let apiPools: [APICreditPoolReport]
        let localEnvKeys: [LocalEnvKeyCandidate]

        if usingDemo {
            snapshots = DemoData.snapshots(now: now)
            samples = DemoData.samples(now: now)
            scan = DemoData.scan(now: now)
            apiPools = DemoData.apiPools(now: now)
            localEnvKeys = DemoData.localEnvKeys(now: now)
        } else {
            snapshots = live
            samples = (try? store.samples(since: now.addingTimeInterval(-30 * 86_400))) ?? []
            scan = lastScan
            let scannedLocals = LocalEnvKeyScanner.scan(home: home, directory: settings.envDirectory, assignments: settings.localKeyAssignments)
            let builtPools = buildAPICreditPools(settings: settings, localCandidates: scannedLocals, now: now)
            apiPools = builtPools.pools
            localEnvKeys = builtPools.locals
        }

        let surplusEngine = SurplusEngine(
            minimumElapsedPercent: settings.underUsedMinElapsed,
            minimumSurplusPercent: settings.underUsedMinSurplus,
            rollingDays: settings.rollingDays
        )

        let activeReports = snapshots
            .map { makeReport(from: $0, samples: samples, settings: settings, surplusEngine: surplusEngine, now: now) }
            .sorted { a, b in sortReports(a, b, settings: settings) }

        let silentReports = usingDemo ? [] : buildSilentCatalog(active: activeReports, settings: settings)
        let ranking = surplusEngine.rank(reports: activeReports, includeSessionWindows: settings.showSessionWindows)
        let tasks = (try? store.loadTasks()) ?? []
        let suggestions = SuggestionEngine.make(
            scan: scan,
            manuals: tasks,
            reports: activeReports,
            ranking: ranking,
            dismissedIDs: Set(settings.dismissedSuggestionIDs),
            now: now
        )

        // Collect all upcoming validity notices sorted chronologically
        var allValidities: [ValidityNotice] = []
        var seenValIDs = Set<String>()
        for report in activeReports {
            for v in report.validities {
                if seenValIDs.insert(v.id).inserted {
                    allValidities.append(v)
                }
            }
        }
        // Also surface expiring promotional API credit pools (e.g. OpenAI subscription credits, Google Cloud credits)
        // that do not already emit a `.creditRenewal` notice through an `AccountReport`.
        for pool in apiPools where pool.billingKind == .promotional {
            guard let promo = pool.promotionalCredit, let exp = promo.expiresAt else { continue }
            let alreadyCovered = allValidities.contains {
                $0.kind == .creditRenewal && ($0.accountID == pool.orgID || (pool.profileID != nil && $0.accountID == pool.profileID))
            }
            guard !alreadyCovered else { continue }
            let noticeID = "\(pool.orgID)|api-credit"
            if seenValIDs.insert(noticeID).inserted {
                let accountTitle = (pool.organizationName != pool.displayName && !pool.organizationName.isEmpty)
                    ? "\(pool.displayName) · \(pool.organizationName)"
                    : pool.displayName
                allValidities.append(ValidityNotice(
                    id: noticeID,
                    accountID: pool.orgID,
                    accountName: accountTitle,
                    title: promo.name,
                    kind: .creditRenewal,
                    date: exp,
                    remainingSummary: "\(AIMFormat.amount(promo.remainingUSD, unit: "USD")) / \(AIMFormat.amount(promo.grantedUSD, unit: "USD")) restants",
                    isEstimated: promo.isEstimated
                ))
            }
        }
        allValidities.sort { $0.date < $1.date }

        let opportunities = OpportunityEngine.detect(
            reports: activeReports,
            validities: allValidities,
            suggestions: suggestions,
            expiryWarningDays: settings.expiryWarningDays,
            includeSessionWindows: settings.showSessionWindows,
            now: now
        )

        let activeSections = ProviderKind.sectionOrder.compactMap { title -> AccountSection? in
            let items = activeReports.filter { $0.sectionTitle == title }
            return items.isEmpty ? nil : AccountSection(title: title, accounts: items)
        }

        return DashboardState(
            generatedAt: now,
            usingDemoData: usingDemo,
            demoIsFallback: fallbackDemo,
            settings: settings,
            activeAccounts: activeReports,
            silentAccounts: silentReports,
            activeSections: activeSections,
            ranking: ranking,
            validities: allValidities,
            opportunities: opportunities,
            apiPools: apiPools,
            localEnvKeys: localEnvKeys,
            agentExportPath: agentExportPath,
            discoveredProjects: scan.projects,
            suggestions: suggestions,
            autopilotRuns: autopilotRuns,
            diagnostics: lastDiagnostics,
            startupWarning: startupWarning
        )
    }

    // MARK: - Platform Billing Cache & API Credit Pools

    private func mergePlatformBillings(_ incoming: [CachedPlatformBilling]) {
        for item in incoming {
            if var existing = platformCache[item.orgID] {
                if item.source == AIMSource.codexbarPlatform || item.source == AIMSource.codexbarGoogleDev || item.source == AIMSource.openaiPlatformWeb {
                    existing.organizationName = item.organizationName
                    if let email = item.accountEmail, item.source != AIMSource.openaiPlatformWeb || existing.accountEmail == nil {
                        existing.accountEmail = email
                    }
                    existing.capturedAt = item.capturedAt
                    existing.source = item.source
                    if let promo = item.promotionalCredit { existing.promotionalCredit = promo }
                    if let purch = item.purchasedCredit { existing.purchasedCredit = purch }
                    if let tot = item.totalBalanceUSD { existing.totalBalanceUSD = tot }
                    if let ms = item.monthlySpendUSD { existing.monthlySpendUSD = ms }
                } else if item.source == AIMSource.anthropicAPI {
                    if !item.adminKeys.isEmpty { existing.adminKeys = item.adminKeys }
                    if !item.workspaceCosts.isEmpty { existing.workspaceCosts = item.workspaceCosts }
                    if let ms = item.monthlySpendUSD { existing.monthlySpendUSD = ms }
                    if existing.promotionalCredit == nil {
                        existing.promotionalCredit = item.promotionalCredit
                        existing.capturedAt = item.capturedAt
                        existing.source = item.source
                    }
                } else if item.source == AIMSource.codexbarWeb {
                    if let duet = item.duetCredit { existing.duetCredit = duet }
                    if let email = item.accountEmail { existing.accountEmail = email }
                } else if item.source == AIMSource.openaiAPI {
                    if let note = item.accountEmail { existing.accountEmail = note }
                    if !item.adminKeys.isEmpty { existing.adminKeys = item.adminKeys }
                    if !item.workspaceCosts.isEmpty { existing.workspaceCosts = item.workspaceCosts }
                    if existing.source != AIMSource.openaiPlatformWeb {
                        existing.organizationName = item.organizationName
                        existing.capturedAt = item.capturedAt
                        existing.source = item.source
                        if let promo = item.promotionalCredit { existing.promotionalCredit = promo }
                        if let purch = item.purchasedCredit { existing.purchasedCredit = purch }
                        if let tot = item.totalBalanceUSD { existing.totalBalanceUSD = tot }
                        if let ms = item.monthlySpendUSD { existing.monthlySpendUSD = ms }
                    }
                } else if item.source == AIMSource.xDeveloperWeb {
                    existing.organizationName = item.organizationName
                    if let email = item.accountEmail { existing.accountEmail = email }
                    existing.capturedAt = item.capturedAt
                    existing.source = item.source
                    if var promo = item.promotionalCredit {
                        // Preserve highest observed free-credit grant when X only reports remaining balance.
                        if let prevGrant = existing.promotionalCredit?.grantedUSD, prevGrant > promo.grantedUSD {
                            promo.grantedUSD = prevGrant
                            promo.spentUSD = max(0, prevGrant - promo.remainingUSD)
                        }
                        existing.promotionalCredit = promo
                    } else {
                        existing.promotionalCredit = nil
                    }
                    existing.purchasedCredit = item.purchasedCredit
                    existing.totalBalanceUSD = item.totalBalanceUSD
                    if !item.adminKeys.isEmpty { existing.adminKeys = item.adminKeys }
                } else if item.source == AIMSource.xaiAPI || item.source == AIMSource.geminiAPI {
                    existing.organizationName = item.organizationName
                    if let note = item.accountEmail { existing.accountEmail = note }
                    existing.capturedAt = item.capturedAt
                    existing.source = item.source
                    if let promo = item.promotionalCredit { existing.promotionalCredit = promo }
                    if let purch = item.purchasedCredit { existing.purchasedCredit = purch }
                    if let tot = item.totalBalanceUSD { existing.totalBalanceUSD = tot }
                    if let ms = item.monthlySpendUSD { existing.monthlySpendUSD = ms }
                    if !item.adminKeys.isEmpty { existing.adminKeys = item.adminKeys }
                    if !item.workspaceCosts.isEmpty { existing.workspaceCosts = item.workspaceCosts }
                }
                platformCache[item.orgID] = existing
            } else {
                platformCache[item.orgID] = item
            }
        }
    }

    private func buildPlatformSnapshotOverlays(settings: AppSettings, now: Date) -> [AccountSnapshot] {
        var out: [AccountSnapshot] = []
        for profile in settings.anthropicProfiles {
            guard let cached = platformCache[profile.id] else { continue }
            let built = CodexBarParser.buildWindowsAndValidities(from: cached, profile: profile, now: now)
            guard !built.windows.isEmpty || !built.validities.isEmpty else { continue }
            out.append(AccountSnapshot(
                accountID: profile.id,
                provider: .claudeProfile,
                displayName: profile.displayName,
                capturedAt: cached.capturedAt,
                source: cached.source,
                windows: built.windows,
                validities: built.validities,
                accountEmail: cached.accountEmail ?? profile.emailHint,
                note: built.note,
                launchCLI: "claude",
                launchEnvOverrides: profile.claudeEnvironment(home: home)
            ))
        }

        // Replace the default manual Gemini 100 $/mo budget with the live Google Cloud Developer
        // credits readout when available so the two never double-count the same Ultra/Cloud grant.
        if let gdev = platformCache["google-cloud"], let promo = gdev.promotionalCredit {
            let start = promo.dateGranted ?? ResetCalendar.startOfMonth(containing: now)
            let expiry = promo.expiresAt ?? ResetCalendar.startOfNextMonth(after: now)
            let duration = max(24 * 3600, expiry.timeIntervalSince(start))
            let win = QuotaMath.normalize(QuotaWindow(
                kind: .monthly,
                label: promo.name,
                usedAmount: promo.spentUSD,
                limitAmount: promo.grantedUSD,
                unit: "USD",
                resetsAt: expiry,
                validUntil: expiry,
                windowSeconds: duration,
                balance: promo.remainingUSD,
                detail: "Dépensé \(AIMFormat.amount(promo.spentUSD, unit: "USD")) · Google Developer"
            ))
            out.append(AccountSnapshot(
                accountID: ProviderKind.geminiAPI.accountID,
                provider: .geminiAPI,
                displayName: "Google Cloud · API Gemini",
                capturedAt: gdev.capturedAt,
                source: gdev.source,
                windows: [win],
                accountEmail: settings.showIdentity ? gdev.accountEmail : nil,
                note: "Crédits Google Developer Program / AI Ultra lus en direct (utilisables via Google AI Studio & Vertex AI).",
                launchCLI: "gemini"
            ))
        }
        return out
    }

    private func buildAPICreditPools(
        settings: AppSettings,
        localCandidates: [LocalEnvKeyCandidate],
        now: Date
    ) -> (pools: [APICreditPoolReport], locals: [LocalEnvKeyCandidate]) {
        let resolvedSecrets = resolveSecrets(settings)
        var updatedLocals = localCandidates
        var pools: [APICreditPoolReport] = []

        // 1. Anthropic organizations, one per profile
        for profile in settings.anthropicProfiles {
            let cached = platformCache[profile.id]
            let orgName = cached?.organizationName ?? profile.resolvedOrganizationName
            let email = cached?.accountEmail ?? profile.emailHint
            let adminKey = resolvedSecrets.anthropicAdminKey(for: profile.id)
            let hasAdmin = adminKey?.hasPrefix("sk-ant-admin") == true

            let promo: PromotionalCreditInfo?
            if let livePromo = cached?.promotionalCredit {
                var p = livePromo
                if p.dateGranted == nil { p.dateGranted = profile.apiBudget.dateGranted }
                promo = p
            } else if let reading = profile.apiBudget.reportedCredit(defaultLimit: 200) {
                let exp = profile.apiBudget.validUntil ?? profile.apiBudget.resetsAt ?? ResetCalendar.startOfNextMonth(after: now)
                promo = PromotionalCreditInfo(
                    name: "API credit (Ultra)",
                    grantedUSD: reading.limit,
                    remainingUSD: reading.remaining,
                    spentUSD: reading.spent,
                    dateGranted: profile.apiBudget.dateGranted,
                    expiresAt: exp,
                    appliesTo: "Agent SDK, API, Batch API, Playground",
                    isEstimated: profile.apiBudget.validUntil == nil
                )
            } else {
                promo = nil
            }

            let purchased: PurchasedCreditInfo? = cached?.purchasedCredit
                ?? profile.apiBudget.purchasedBalanceUSD.map { PurchasedCreditInfo(remainingUSD: $0) }

            let totalBal = cached?.totalBalanceUSD ?? promo.map { $0.remainingUSD + (purchased?.remainingUSD ?? 0) }

            // Merge keys: Admin API keys + manual keys + assigned local `.env` keys
            var mergedKeys: [APIKeyRecord] = []
            var seenHints = Set<String>()

            for var adminK in cached?.adminKeys ?? [] {
                // Correlate local env candidate by hint fingerprint!
                if let fp = adminK.matchFingerprint,
                   let matchIdx = updatedLocals.firstIndex(where: { cand in
                       guard cand.providerFamily == "anthropic" else { return false }
                       let probe = APIKeyRecord(orgID: profile.id, name: "", keyHint: cand.keyHint)
                       guard let cfp = probe.matchFingerprint else { return false }
                       return cfp.prefix == fp.prefix && cfp.suffix == fp.suffix
                   }) {
                    adminK.localEnvFile = updatedLocals[matchIdx].filePath
                    adminK.localEnvVar = updatedLocals[matchIdx].envVar
                    updatedLocals[matchIdx].assignedOrgID = profile.id
                }
                mergedKeys.append(adminK)
                seenHints.insert(adminK.keyHint.lowercased())
            }

            for manualK in settings.manualAPIKeys where manualK.orgID == profile.id {
                var k = manualK
                if k.linkedAccount == nil { k.linkedAccount = orgName }
                if k.linkedEmail == nil { k.linkedEmail = email }
                if let fp = k.matchFingerprint,
                   let matchIdx = updatedLocals.firstIndex(where: { cand in
                       guard cand.providerFamily == "anthropic" else { return false }
                       let probe = APIKeyRecord(orgID: profile.id, name: "", keyHint: cand.keyHint)
                       guard let cfp = probe.matchFingerprint else { return false }
                       return cfp.prefix == fp.prefix && cfp.suffix == fp.suffix
                   }) {
                    if k.localEnvFile == nil { k.localEnvFile = updatedLocals[matchIdx].filePath }
                    if k.localEnvVar == nil { k.localEnvVar = updatedLocals[matchIdx].envVar }
                    updatedLocals[matchIdx].assignedOrgID = profile.id
                }
                if k.keyHint.isEmpty || seenHints.insert(k.keyHint.lowercased()).inserted {
                    mergedKeys.append(k)
                }
            }

            for cand in updatedLocals where cand.assignedOrgID == profile.id && cand.providerFamily == "anthropic" {
                if seenHints.insert(cand.keyHint.lowercased()).inserted {
                    mergedKeys.append(APIKeyRecord(
                        id: "local:\(cand.id)",
                        orgID: profile.id,
                        name: cand.suggestedKeyName,
                        keyHint: cand.keyHint,
                        linkedAccount: orgName,
                        linkedEmail: email,
                        scope: "Local env",
                        status: "active",
                        createdAt: cand.modifiedAt,
                        localEnvFile: cand.filePath,
                        localEnvVar: cand.envVar,
                        source: "local-env"
                    ))
                }
            }

            let isLive = cached != nil
            let srcLabel: String = {
                guard let cached else { return "Suivi manuel" }
                if !cached.adminKeys.isEmpty { return "Admin API + Console" }
                return AIMFormat.sourceDisplayName(cached.source)
            }()

            pools.append(APICreditPoolReport(
                orgID: profile.id,
                profileID: profile.id,
                providerFamily: "anthropic",
                displayName: profile.displayName,
                organizationName: orgName,
                accountEmail: settings.showIdentity ? email : nil,
                promotionalCredit: promo,
                purchasedCredit: purchased,
                totalBalanceUSD: totalBal,
                monthlySpendUSD: cached?.monthlySpendUSD ?? promo?.spentUSD,
                syncedAt: cached?.capturedAt,
                isLive: isLive,
                sourceLabel: srcLabel,
                hasAdminKey: hasAdmin,
                keys: mergedKeys,
                consoleURL: "https://platform.claude.com/spending/billing"
            ))
        }

        // 2 & 3. Google Cloud Developer Credits (live) or manual Gemini API 100 $/mo fallback.
        // When `googledeveloper` returns live Cloud/Ultra credits, attach the local Gemini API keys
        // directly to it instead of showing a second manual 100 $/mo pool for the same grant.
        let liveGoogleCloud = platformCache["google-cloud"]
        let googleTargetOrgID = liveGoogleCloud?.promotionalCredit != nil
            ? "google-cloud"
            : ProviderKind.geminiAPI.accountID

        var geminiPromoKeys: [APIKeyRecord] = settings.manualAPIKeys.filter {
            $0.orgID == googleTargetOrgID
                || (googleTargetOrgID == "google-cloud" && $0.orgID == ProviderKind.geminiAPI.accountID)
        }
        var seenGeminiKeys = Set(geminiPromoKeys.map { $0.keyHint.lowercased() })
        for cand in updatedLocals where cand.providerFamily == "gemini"
            && (cand.assignedOrgID == nil
                || cand.assignedOrgID == googleTargetOrgID
                || cand.assignedOrgID == ProviderKind.geminiAPI.accountID) {
            if seenGeminiKeys.insert(cand.keyHint.lowercased()).inserted {
                geminiPromoKeys.append(APIKeyRecord(
                    id: "local:\(cand.id)",
                    orgID: googleTargetOrgID,
                    name: cand.suggestedKeyName,
                    keyHint: cand.keyHint,
                    linkedAccount: googleTargetOrgID == "google-cloud" ? "Google Cloud / AI Studio" : "Google AI Studio",
                    scope: GeminiAPIParser.tierLabel(settings.geminiAPITier),
                    status: "active",
                    createdAt: cand.modifiedAt,
                    localEnvFile: cand.filePath,
                    localEnvVar: cand.envVar,
                    source: "local-env"
                ))
            }
        }

        if let gdev = liveGoogleCloud, gdev.promotionalCredit != nil {
            pools.append(APICreditPoolReport(
                orgID: "google-cloud",
                profileID: ProviderKind.geminiAPI.accountID,
                providerFamily: "gemini",
                displayName: "Google Cloud Credits",
                organizationName: gdev.organizationName,
                accountEmail: settings.showIdentity ? gdev.accountEmail : nil,
                promotionalCredit: gdev.promotionalCredit,
                purchasedCredit: gdev.purchasedCredit,
                totalBalanceUSD: gdev.totalBalanceUSD,
                monthlySpendUSD: gdev.monthlySpendUSD,
                syncedAt: gdev.capturedAt,
                isLive: true,
                sourceLabel: AIMFormat.sourceDisplayName(gdev.source),
                hasAdminKey: false,
                keys: geminiPromoKeys,
                consoleURL: "https://me.developers.google.com/benefits"
            ))
        } else {
            let cfg = settings.geminiAPI
            let cap = cfg.monthlyLimit ?? 100.0
            let promo = cfg.reportedCredit(defaultLimit: 100).map { reading in
                PromotionalCreditInfo(
                    name: "Crédits API Gemini",
                    grantedUSD: reading.limit,
                    remainingUSD: reading.remaining,
                    spentUSD: reading.spent,
                    dateGranted: cfg.dateGranted,
                    expiresAt: cfg.validUntil ?? cfg.resetsAt ?? ResetCalendar.startOfNextMonth(after: now),
                    appliesTo: "Google AI Studio · Gemini API",
                    isEstimated: cfg.validUntil == nil
                )
            }
            pools.append(APICreditPoolReport(
                orgID: ProviderKind.geminiAPI.accountID,
                providerFamily: "gemini",
                displayName: "API Gemini · \(Int(cap)) $/mois",
                organizationName: "Google AI Studio",
                accountEmail: nil,
                promotionalCredit: promo,
                purchasedCredit: cfg.purchasedBalanceUSD.map { PurchasedCreditInfo(remainingUSD: $0) },
                totalBalanceUSD: promo?.remainingUSD,
                monthlySpendUSD: promo?.spentUSD,
                syncedAt: now,
                isLive: resolvedSecrets.gemini != nil,
                sourceLabel: resolvedSecrets.gemini != nil ? "Clé vérifiée + suivi" : "Suivi manuel",
                hasAdminKey: false,
                keys: geminiPromoKeys,
                consoleURL: "https://aistudio.google.com/apikey"
            ))
        }

        // 4. OpenAI API Organizations — promotional (ChatGPT Pro / Business monthly benefit) or paid prepaid
        let openaiOrgs = settings.effectiveOpenAIOrgs
        for org in openaiOrgs {
            let cached = platformCache[org.id]
            let cfg = org.apiBudget
            let orgName = org.resolvedOrganizationName
            let linkedEmail = org.emailHint
                ?? org.linkedAccountID.flatMap { linkedID in
                    lastCollectorSnapshots.first(where: { $0.accountID == linkedID })?.accountEmail
                }
            let hasAdmin = (resolvedSecrets.openaiAdminKey(for: org.id)?.isEmpty == false)
            let hasDirectKey = (resolvedSecrets.openaiKey(for: org.id)?.isEmpty == false)

            // Merge keys: OpenAI Admin API project keys + manual keys + assigned local `.env` keys
            var openaiKeys: [APIKeyRecord] = []
            var seen = Set<String>()
            let openaiLocalIndices = updatedLocals.indices.filter { updatedLocals[$0].providerFamily == "openai" }

            for var adminK in cached?.adminKeys ?? [] {
                var matchedLocalIdx: Int?
                if let fp = adminK.matchFingerprint {
                    matchedLocalIdx = openaiLocalIndices.first { idx in
                        let probe = APIKeyRecord(orgID: org.id, name: "", keyHint: updatedLocals[idx].keyHint)
                        guard let cfp = probe.matchFingerprint else { return false }
                        return cfp.prefix == fp.prefix && cfp.suffix == fp.suffix
                    }
                }
                if matchedLocalIdx == nil {
                    let cleanAdmin = adminK.keyHint.trimmingCharacters(in: .whitespacesAndNewlines)
                    let suffix4 = String(cleanAdmin.suffix(4))
                    if cleanAdmin.hasPrefix("sk-") && suffix4.count == 4 && !suffix4.contains("*") {
                        let suffixMatches = openaiLocalIndices.filter { idx in
                            updatedLocals[idx].keyHint.hasSuffix(suffix4)
                        }
                        if suffixMatches.count == 1 {
                            matchedLocalIdx = suffixMatches[0]
                        }
                    }
                }
                if let idx = matchedLocalIdx {
                    adminK.localEnvFile = updatedLocals[idx].filePath
                    adminK.localEnvVar = updatedLocals[idx].envVar
                    updatedLocals[idx].assignedOrgID = org.id
                }
                openaiKeys.append(adminK)
                if !adminK.keyHint.isEmpty { seen.insert(adminK.keyHint.lowercased()) }
            }

            for manualK in settings.manualAPIKeys where manualK.orgID == org.id {
                var k = manualK
                if k.linkedAccount == nil { k.linkedAccount = orgName }
                if k.linkedEmail == nil { k.linkedEmail = linkedEmail }
                if k.keyHint.isEmpty || seen.insert(k.keyHint.lowercased()).inserted {
                    openaiKeys.append(k)
                }
            }

            let isPrimaryOpenAI = org.id == ProviderKind.openaiAPI.accountID
            for cand in updatedLocals where cand.providerFamily == "openai" && (cand.assignedOrgID == org.id || (isPrimaryOpenAI && cand.assignedOrgID == nil)) {
                if seen.insert(cand.keyHint.lowercased()).inserted {
                    openaiKeys.append(APIKeyRecord(
                        id: "local:\(cand.id)",
                        orgID: org.id,
                        name: cand.suggestedKeyName,
                        keyHint: cand.keyHint,
                        linkedAccount: orgName,
                        linkedEmail: linkedEmail,
                        scope: org.hasPromotionalCredits ? "Crédits abonnement" : "Pay-as-you-go",
                        status: "active",
                        createdAt: cand.modifiedAt,
                        localEnvFile: cand.filePath,
                        localEnvVar: cand.envVar,
                        source: "local-env"
                    ))
                }
            }

            let hasKey = hasDirectKey || hasAdmin || !openaiKeys.isEmpty
            let cachedStatusNote: String? = {
                guard let raw = cached?.accountEmail, !raw.isEmpty, !raw.contains("@") else { return nil }
                return raw
            }()

            if org.hasPromotionalCredits || cached?.promotionalCredit != nil {
                let promo: PromotionalCreditInfo
                let purchased: PurchasedCreditInfo?
                let totalBal: Double
                let monthlySpend: Double?
                let isLive: Bool
                let srcLabel: String

                if cached?.source == AIMSource.openaiPlatformWeb,
                   let livePromo = cached?.promotionalCredit,
                   (livePromo.expiresAt.map { $0 > now } ?? true) {
                    promo = livePromo
                    purchased = cached?.purchasedCredit ?? cfg.purchasedBalanceUSD.map {
                        PurchasedCreditInfo(remainingUSD: $0, expiresAt: cfg.purchasedExpiresAt)
                    }
                    totalBal = cached?.totalBalanceUSD ?? (livePromo.remainingUSD + (purchased?.remainingUSD ?? 0))
                    monthlySpend = cached?.monthlySpendUSD ?? livePromo.spentUSD
                    isLive = true
                    srcLabel = (hasAdmin && !(cached?.adminKeys.isEmpty ?? true))
                        ? "Admin API + Web"
                        : "OpenAI Platform Web"
                } else {
                    let cycle = ResetCalendar.monthlyBillingCycle(
                        anchor: cfg.validUntil ?? cfg.resetsAt,
                        dateGranted: cfg.dateGranted,
                        now: now
                    )
                    let granted = cycle.rolledOver
                        ? (org.recurringMonthlyUSD ?? cfg.monthlyLimit ?? 100.0)
                        : (cfg.monthlyLimit ?? org.recurringMonthlyUSD ?? 100.0)

                    let rem: Double
                    let spent: Double
                    let hasFreshLiveSpend = cached?.monthlySpendUSD != nil && (cached?.capturedAt ?? .distantPast) >= cycle.start
                    if hasFreshLiveSpend, let liveSpend = cached?.monthlySpendUSD {
                        spent = min(granted, max(0, liveSpend))
                        rem = max(0, granted - spent)
                    } else if cycle.rolledOver {
                        spent = 0
                        rem = granted
                    } else if cfg.mode == .balance {
                        rem = min(granted, max(0, cfg.manualBalance ?? granted))
                        spent = max(0, granted - rem)
                    } else {
                        spent = min(granted, max(0, cfg.manualSpend ?? 0))
                        rem = max(0, granted - spent)
                    }

                    promo = PromotionalCreditInfo(
                        name: "Crédits API (abonnement ChatGPT)",
                        grantedUSD: granted,
                        remainingUSD: rem,
                        spentUSD: spent,
                        dateGranted: cycle.rolledOver ? cycle.start : cfg.dateGranted,
                        expiresAt: cycle.end,
                        appliesTo: "API OpenAI (Responses, Agents, Images, Realtime · hors Codex via clé API)",
                        isEstimated: cycle.isEstimated
                    )
                    purchased = cfg.purchasedBalanceUSD.map {
                        PurchasedCreditInfo(remainingUSD: $0, expiresAt: cfg.purchasedExpiresAt)
                    } ?? cached?.purchasedCredit
                    totalBal = rem + (purchased?.remainingUSD ?? 0)
                    monthlySpend = hasFreshLiveSpend ? cached?.monthlySpendUSD : spent
                    isLive = cached != nil && (hasFreshLiveSpend || hasDirectKey)
                    srcLabel = hasFreshLiveSpend ? "Admin API OpenAI" : (cached != nil ? "Clé vérifiée + suivi" : "Suivi manuel")
                }

                pools.append(APICreditPoolReport(
                    orgID: org.id,
                    profileID: org.linkedAccountID,
                    billingKind: .promotional,
                    providerFamily: "openai",
                    displayName: org.displayName,
                    organizationName: orgName,
                    accountEmail: settings.showIdentity ? linkedEmail : nil,
                    promotionalCredit: promo,
                    purchasedCredit: purchased,
                    totalBalanceUSD: totalBal,
                    monthlySpendUSD: monthlySpend,
                    syncedAt: cached?.capturedAt ?? now,
                    isLive: isLive,
                    sourceLabel: srcLabel,
                    statusSummary: cachedStatusNote,
                    hasAdminKey: hasAdmin,
                    keys: openaiKeys,
                    consoleURL: "https://platform.openai.com/settings/organization/billing/credit-grants"
                ))
            } else {
                let paidBalance = cfg.purchasedBalanceUSD ?? cfg.manualBalance ?? cached?.purchasedCredit?.remainingUSD
                let purch = paidBalance.map { PurchasedCreditInfo(remainingUSD: $0, expiresAt: cfg.validUntil) }
                let statusText: String = {
                    if let cachedStatusNote { return cachedStatusNote }
                    let envName = org.apiKeySecretAccount.environmentNames.first ?? "OPENAI_API_KEY"
                    return hasKey ? "Clé détectée · en attente de vérification" : "Ajoute \(envName) dans Réglages ou dans ton dossier .env"
                }()
                pools.append(APICreditPoolReport(
                    orgID: org.id,
                    profileID: org.linkedAccountID,
                    billingKind: .paidPrepaid,
                    providerFamily: "openai",
                    displayName: org.displayName,
                    organizationName: orgName,
                    accountEmail: settings.showIdentity ? linkedEmail : nil,
                    promotionalCredit: nil,
                    purchasedCredit: purch,
                    totalBalanceUSD: paidBalance,
                    monthlySpendUSD: cached?.monthlySpendUSD ?? cfg.manualSpend,
                    syncedAt: cached?.capturedAt,
                    isLive: cached != nil,
                    sourceLabel: cached != nil ? "API OpenAI" : (hasKey ? "Clé locale" : "Non configurée"),
                    statusSummary: statusText,
                    hasAdminKey: hasAdmin,
                    keys: openaiKeys,
                    consoleURL: "https://platform.openai.com/settings/organization/billing/overview"
                ))
            }
        }

        // xAI API (paid prepaid)
        do {
            let cached = platformCache[ProviderKind.xaiAPI.accountID]
            let cfg = settings.xaiAPI
            let paidBalance = cached?.purchasedCredit?.remainingUSD ?? cfg.purchasedBalanceUSD ?? cfg.manualBalance
            let purch = paidBalance.map { PurchasedCreditInfo(remainingUSD: $0, expiresAt: cfg.validUntil) }
            var xaiKeys: [APIKeyRecord] = []
            var seen = Set<String>()
            let xaiLocalIndices = updatedLocals.indices.filter { updatedLocals[$0].providerFamily == "xai" }

            for var adminK in cached?.adminKeys ?? [] {
                if let fp = adminK.matchFingerprint,
                   let matchIdx = xaiLocalIndices.first(where: { idx in
                       let probe = APIKeyRecord(orgID: ProviderKind.xaiAPI.accountID, name: "", keyHint: updatedLocals[idx].keyHint)
                       guard let cfp = probe.matchFingerprint else { return false }
                       return cfp.prefix == fp.prefix && cfp.suffix == fp.suffix
                   }) {
                    adminK.localEnvFile = updatedLocals[matchIdx].filePath
                    adminK.localEnvVar = updatedLocals[matchIdx].envVar
                    updatedLocals[matchIdx].assignedOrgID = ProviderKind.xaiAPI.accountID
                } else if adminK.keyHint.contains("..."),
                          let suffix = adminK.keyHint.components(separatedBy: "...").last,
                          suffix.count >= 3 {
                    let matches = xaiLocalIndices.filter { updatedLocals[$0].keyHint.hasSuffix(suffix) }
                    if matches.count == 1 {
                        adminK.localEnvFile = updatedLocals[matches[0]].filePath
                        adminK.localEnvVar = updatedLocals[matches[0]].envVar
                        updatedLocals[matches[0]].assignedOrgID = ProviderKind.xaiAPI.accountID
                    }
                }
                xaiKeys.append(adminK)
                if !adminK.keyHint.isEmpty { seen.insert(adminK.keyHint.lowercased()) }
            }

            for manualK in settings.manualAPIKeys where manualK.orgID == ProviderKind.xaiAPI.accountID {
                if manualK.keyHint.isEmpty || seen.insert(manualK.keyHint.lowercased()).inserted {
                    xaiKeys.append(manualK)
                }
            }
            for cand in updatedLocals where cand.providerFamily == "xai" && (cand.assignedOrgID == nil || cand.assignedOrgID == ProviderKind.xaiAPI.accountID) {
                if seen.insert(cand.keyHint.lowercased()).inserted {
                    xaiKeys.append(APIKeyRecord(
                        id: "local:\(cand.id)",
                        orgID: ProviderKind.xaiAPI.accountID,
                        name: cand.suggestedKeyName,
                        keyHint: cand.keyHint,
                        linkedAccount: "xAI Console",
                        scope: "Pay-as-you-go",
                        status: "active",
                        createdAt: cand.modifiedAt,
                        localEnvFile: cand.filePath,
                        localEnvVar: cand.envVar,
                        source: "local-env"
                    ))
                }
            }
            let hasKey = resolvedSecrets.xai != nil || resolvedSecrets.xaiManagement != nil || !xaiKeys.isEmpty
            let statusText: String = {
                if let s = cached?.accountEmail, !s.isEmpty { return s }
                return hasKey ? "Clé détectée · en attente de vérification" : "Ajoute XAI_API_KEY (+ XAI_MANAGEMENT_KEY pour le solde auto)"
            }()
            pools.append(APICreditPoolReport(
                orgID: ProviderKind.xaiAPI.accountID,
                billingKind: .paidPrepaid,
                providerFamily: "xai",
                displayName: "API xAI",
                organizationName: "xAI Console",
                promotionalCredit: nil,
                purchasedCredit: purch,
                totalBalanceUSD: paidBalance,
                monthlySpendUSD: cached?.monthlySpendUSD ?? cfg.manualSpend,
                syncedAt: cached?.capturedAt,
                isLive: cached != nil,
                sourceLabel: cached != nil ? "API xAI" : (hasKey ? "Clé locale" : "Non configurée"),
                statusSummary: statusText,
                hasAdminKey: resolvedSecrets.xaiManagement != nil,
                keys: xaiKeys,
                consoleURL: "https://console.x.ai/"
            ))
        }

        // X Developer Console (`console.x.com` Pay-Per-Use free + purchased credits)
        let xDevEntries = platformCache.values
            .filter { $0.source == AIMSource.xDeveloperWeb }
            .sorted { $0.orgID < $1.orgID }
        for entry in xDevEntries {
            let accountSuffix = entry.orgID.hasPrefix("x-console-")
                ? String(entry.orgID.dropFirst("x-console-".count))
                : entry.orgID
            let handle = entry.accountEmail
            let shortTitle: String = {
                if let handle, handle.hasPrefix("@") { return "API X · \(handle)" }
                return "API X (\(accountSuffix.suffix(6)))"
            }()

            var mergedKeys: [APIKeyRecord] = entry.adminKeys
            var seenHints = Set(mergedKeys.map { $0.keyHint.lowercased() })
            for manualK in settings.manualAPIKeys where manualK.orgID == entry.orgID {
                if manualK.keyHint.isEmpty || seenHints.insert(manualK.keyHint.lowercased()).inserted {
                    mergedKeys.append(manualK)
                }
            }
            for cand in updatedLocals where cand.assignedOrgID == entry.orgID {
                if seenHints.insert(cand.keyHint.lowercased()).inserted {
                    mergedKeys.append(APIKeyRecord(
                        id: "local:\(cand.id)",
                        orgID: entry.orgID,
                        name: cand.suggestedKeyName,
                        keyHint: cand.keyHint,
                        linkedAccount: entry.organizationName,
                        linkedEmail: handle,
                        scope: "Pay Per Use",
                        status: "active",
                        createdAt: cand.modifiedAt,
                        localEnvFile: cand.filePath,
                        localEnvVar: cand.envVar,
                        source: "local-env"
                    ))
                }
            }

            let activePromo: PromotionalCreditInfo? = {
                guard let p = entry.promotionalCredit, p.remainingUSD > 0 else { return nil }
                if let exp = p.expiresAt, exp <= now { return nil }
                return p
            }()
            let paidUSD = entry.purchasedCredit?.remainingUSD ?? 0
            let totalUSD = (activePromo?.remainingUSD ?? 0) + paidUSD
            let kind: APICreditKind = activePromo != nil ? .promotional : .paidPrepaid
            let summaryText: String = {
                if activePromo != nil && paidUSD > 0 {
                    return "\(entry.organizationName) · Total \(AIMFormat.amount(totalUSD, unit: "USD")) (dont \(AIMFormat.amount(paidUSD, unit: "USD")) achetés)"
                }
                return entry.organizationName
            }()

            pools.append(APICreditPoolReport(
                orgID: entry.orgID,
                billingKind: kind,
                providerFamily: "xai",
                displayName: shortTitle,
                organizationName: entry.organizationName,
                accountEmail: (settings.showIdentity && handle?.hasPrefix("@") == true) ? handle : nil,
                promotionalCredit: activePromo,
                purchasedCredit: entry.purchasedCredit,
                totalBalanceUSD: totalUSD,
                syncedAt: entry.capturedAt,
                isLive: true,
                sourceLabel: AIMFormat.sourceDisplayName(entry.source),
                statusSummary: summaryText,
                hasAdminKey: false,
                keys: mergedKeys,
                consoleURL: "https://console.x.com/accounts/\(accountSuffix)"
            ))
        }

        // Google Gemini API (paid prepaid key view)
        do {
            let cached = platformCache["gemini-paid"]
            let cfg = settings.geminiPaidAPI
            let paidBalance = cfg.purchasedBalanceUSD ?? cfg.manualBalance ?? cached?.purchasedCredit?.remainingUSD
            let purch = paidBalance.map { PurchasedCreditInfo(remainingUSD: $0, expiresAt: cfg.validUntil) }
            var paidGeminiKeys: [APIKeyRecord] = settings.manualAPIKeys.filter { $0.orgID == "gemini-paid" }
            var seen = Set(paidGeminiKeys.map { $0.keyHint.lowercased() })
            for cand in updatedLocals where cand.providerFamily == "gemini" {
                if seen.insert(cand.keyHint.lowercased()).inserted {
                    paidGeminiKeys.append(APIKeyRecord(
                        id: "local-paid:\(cand.id)",
                        orgID: "gemini-paid",
                        name: cand.suggestedKeyName,
                        keyHint: cand.keyHint,
                        linkedAccount: "Google AI Studio",
                        scope: GeminiAPIParser.tierLabel(settings.geminiAPITier),
                        status: "active",
                        createdAt: cand.modifiedAt,
                        localEnvFile: cand.filePath,
                        localEnvVar: cand.envVar,
                        source: "local-env"
                    ))
                }
            }
            let hasKey = resolvedSecrets.gemini != nil || !paidGeminiKeys.isEmpty
            let statusText: String = {
                if let s = cached?.accountEmail, !s.isEmpty { return s }
                return hasKey ? "Clé détectée · \(GeminiAPIParser.tierLabel(settings.geminiAPITier))" : "Ajoute GEMINI_API_KEY dans Réglages ou dans ton dossier .env"
            }()
            pools.append(APICreditPoolReport(
                orgID: "gemini-paid",
                billingKind: .paidPrepaid,
                providerFamily: "gemini",
                displayName: "API Gemini (payée)",
                organizationName: "Google AI Studio · Pay-as-you-go",
                promotionalCredit: nil,
                purchasedCredit: purch,
                totalBalanceUSD: paidBalance,
                monthlySpendUSD: cached?.monthlySpendUSD ?? cfg.manualSpend,
                syncedAt: cached?.capturedAt,
                isLive: cached != nil || resolvedSecrets.gemini != nil,
                sourceLabel: cached != nil ? "API Gemini" : (hasKey ? "Clé locale" : "Non configurée"),
                statusSummary: statusText,
                hasAdminKey: false,
                keys: paidGeminiKeys,
                consoleURL: "https://aistudio.google.com/apikey"
            ))
        }

        return (pools, updatedLocals)
    }

    private func makeReport(
        from snapshot: AccountSnapshot,
        samples: [UsageSample],
        settings: AppSettings,
        surplusEngine: SurplusEngine,
        now: Date
    ) -> AccountReport {
        let provider = snapshot.provider
        let rawMetrics = snapshot.windows
            .sorted { $0.kind.sortRank < $1.kind.sortRank }
            .map { surplusEngine.metrics(for: $0, now: now) }
        let gatedMetrics = surplusEngine.applyParentGating(rawMetrics)
        let nonSessionMetrics = gatedMetrics.filter { $0.kind != .session }
        let metricsList: [WindowMetrics] = (settings.showSessionWindows || nonSessionMetrics.isEmpty)
            ? gatedMetrics
            : nonSessionMetrics

        let activeWindows = metricsList.filter(\.hasSignal)
        let evaluableWindows = settings.showSessionWindows
            ? activeWindows
            : activeWindows.filter { $0.kind != .session }
        let primaryQuotaWindows = evaluableWindows.filter {
            ($0.kind == .session && settings.showSessionWindows)
                || $0.kind == .daily
                || $0.kind == .weekly
                || $0.kind == .scopedWeekly
        }
        let usableWindows: [WindowMetrics] = {
            if provider == .claudeProfile {
                return primaryQuotaWindows.filter { !$0.isBlockedByParent }
            }
            return evaluableWindows.filter { !$0.isBlockedByParent }
        }()

        let hiddenSessionResets: [Date] = settings.showSessionWindows
            ? []
            : gatedMetrics.filter { $0.kind == .session }.compactMap(\.resetsAt)
        let filteredValidities = snapshot.validities.filter { notice in
            if settings.showSessionWindows { return true }
            if notice.kind == .quotaReset {
                let low = notice.title.lowercased()
                if low.contains("5 h") || low.contains("5h") { return false }
                if hiddenSessionResets.contains(where: { abs($0.timeIntervalSince(notice.date)) < 90 }) {
                    return false
                }
            }
            return true
        }

        let bestSurplus = usableWindows
            .filter { $0.surplusPercent != nil && !$0.isExpired && $0.kind != .rateLimit }
            .max { ($0.surplusPercent ?? 0) < ($1.surplusPercent ?? 0) }

        let headline: WindowMetrics?
        let worstHealth: QuotaHealth
        if provider == .claudeProfile {
            // Fable can run out independently. API and Duet balances say nothing about Claude Code.
            headline = activeWindows.first(where: \.isCurrentWeekly)
            worstHealth = headline?.health ?? .silent
        } else {
            headline = bestSurplus ?? primaryQuotaWindows.first ?? activeWindows.first
            let healthPool = primaryQuotaWindows.filter { !$0.isBlockedByParent }
            worstHealth = (healthPool.isEmpty ? activeWindows : healthPool).map(\.health).max() ?? .silent
        }
        let underUsed = usableWindows.contains(where: \.isUnderUsed)
        let surplus = bestSurplus?.surplusPercent ?? headline?.surplusPercent
        let staleThreshold = max(Double(settings.refreshMinutes * 2 * 60), 15 * 60)
        let isStale = now.timeIntervalSince(snapshot.capturedAt) > staleThreshold

        let primaryForHistory = provider == .claudeProfile ? headline : primaryQuotaWindows.first ?? headline
        let preferredHistoryKind = provider == .claudeProfile ? .weekly : primaryForHistory?.kind
        let accountSamples = samples.filter { sample in
            sample.accountID == snapshot.accountID && (preferredHistoryKind == nil || sample.windowKind == preferredHistoryKind)
        }
        let rolling = surplusEngine.rollingStats(
            samples: accountSamples,
            now: now,
            paceUsed: primaryForHistory?.usedPercent,
            paceElapsed: primaryForHistory?.elapsedPercent,
            remainingPercent: primaryForHistory?.remainingPercent,
            resetsAt: primaryForHistory?.resetsAt
        )

        var pool: String?
        if settings.grokSharesXWeeklyPool && provider == .grok {
            pool = "grok-x-weekly"
        }

        let envName: String? = settings.passAPIKeyToSession ? {
            switch provider {
            case .xaiAPI: return SecretAccount.xai.primaryEnvironmentName
            case .geminiAPI: return SecretAccount.gemini.primaryEnvironmentName
            default: return nil
            }
        }() : nil

        let displayName: String = (provider == .custom || provider == .claudeProfile || snapshot.accountID != provider.accountID)
            ? snapshot.displayName
            : provider.displayName

        return AccountReport(
            accountID: snapshot.accountID,
            profileID: provider == .claudeProfile ? snapshot.accountID : nil,
            provider: provider,
            displayName: displayName,
            subtitle: provider.subtitle,
            sectionTitle: provider.sectionTitle,
            hasSignal: !activeWindows.isEmpty,
            isStale: isStale,
            capturedAt: snapshot.capturedAt,
            source: snapshot.source,
            sourceLabel: AIMFormat.sourceDisplayName(snapshot.source),
            planLabel: snapshot.planLabel,
            accountEmail: settings.showIdentity ? snapshot.accountEmail : nil,
            note: snapshot.note,
            sharesPoolID: pool,
            windows: metricsList,
            validities: filteredValidities.sorted { $0.date < $1.date },
            headline: headline,
            worstHealth: worstHealth,
            rolling: rolling,
            history: accountSamples,
            isUnderUsed: underUsed,
            surplusPercent: surplus,
            launchCLI: snapshot.launchCLI ?? provider.defaultLaunchCLI,
            launchURL: snapshot.launchURL ?? provider.defaultLaunchURL,
            launchEnvironmentName: envName,
            launchEnvOverrides: snapshot.launchEnvOverrides
        )
    }

    private func buildSilentCatalog(active: [AccountReport], settings: AppSettings) -> [AccountReport] {
        let activeIDs = Set(active.map(\.accountID))
        var out: [AccountReport] = []

        for provider in ProviderKind.quietCatalogOrder where !activeIDs.contains(provider.accountID) {
            out.append(AccountReport(
                accountID: provider.accountID,
                provider: provider,
                displayName: provider.displayName,
                subtitle: provider.subtitle,
                sectionTitle: provider.sectionTitle,
                hasSignal: false,
                isStale: false,
                capturedAt: nil,
                source: "silent",
                sourceLabel: "Non configuré",
                planLabel: nil,
                accountEmail: nil,
                note: silentHint(for: provider),
                sharesPoolID: nil,
                windows: [],
                validities: [],
                headline: nil,
                worstHealth: .silent,
                rolling: nil,
                history: [],
                isUnderUsed: false,
                surplusPercent: nil,
                launchCLI: provider.defaultLaunchCLI,
                launchURL: provider.defaultLaunchURL
            ))
        }

        for offer in settings.customOffers where !activeIDs.contains("custom:\(offer.id)") {
            out.append(AccountReport(
                accountID: "custom:\(offer.id)",
                provider: .custom,
                displayName: offer.name,
                subtitle: "Offre personnalisée",
                sectionTitle: ProviderKind.custom.sectionTitle,
                hasSignal: false,
                isStale: false,
                capturedAt: nil,
                source: "silent",
                sourceLabel: "Sans signal",
                planLabel: nil,
                accountEmail: nil,
                note: offer.note,
                sharesPoolID: nil,
                windows: [],
                validities: [],
                headline: nil,
                worstHealth: .silent,
                rolling: nil,
                history: [],
                isUnderUsed: false,
                surplusPercent: nil,
                launchCLI: offer.launchCLI,
                launchURL: offer.webURL
            ))
        }
        return out
    }

    private func silentHint(for provider: ProviderKind) -> String {
        switch provider {
        case .elevenLabs: return "Ajoute ta clé ELEVENLABS_API_KEY (Réglages › Clés API ou dossier .env) pour suivre tes crédits voix & SFX en direct."
        case .mammouth: return "Active ton compte Mammouth AI dans Réglages › Budgets & Outils ou ajoute une clé MAMMOUTH_API_KEY."
        case .geminiCLI: return "Alimenté si Gemini CLI est authentifié OAuth."
        case .geminiMonthlyCredits: return "Saisis ton plafond mensuel AI Pro / Ultra dans Réglages."
        case .xaiAPI: return "Ajoute ta clé API xAI ou un budget mensuel dans Réglages."
        default: return "Non configuré."
        }
    }

    private func sortReports(_ a: AccountReport, _ b: AccountReport, settings: AppSettings) -> Bool {
        // Keep Anthropic profiles in the user's configured order
        if a.provider == .claudeProfile && b.provider == .claudeProfile {
            let ia = settings.anthropicProfiles.firstIndex(where: { $0.id == a.accountID }) ?? 99
            let ib = settings.anthropicProfiles.firstIndex(where: { $0.id == b.accountID }) ?? 99
            return ia < ib
        }
        // Keep Google & Gemini family in logical order: Antigravity -> Gemini Web -> OpenClaw -> API 100$
        if a.sectionTitle == "Google & Gemini" && b.sectionTitle == "Google & Gemini" {
            let order: [ProviderKind] = [.antigravityGemini, .antigravityClaude, .geminiWeb, .geminiOpenClaw, .geminiAPI, .geminiCLI, .geminiMonthlyCredits]
            let ia = order.firstIndex(of: a.provider) ?? 99
            let ib = order.firstIndex(of: b.provider) ?? 99
            return ia < ib
        }
        if a.sectionTitle == "Autres outils" && b.sectionTitle == "Autres outils" {
            let order: [ProviderKind] = [.elevenLabs, .mammouth, .cursor]
            let ia = order.firstIndex(of: a.provider) ?? 99
            let ib = order.firstIndex(of: b.provider) ?? 99
            return ia < ib
        }
        return a.displayName < b.displayName
    }
}
