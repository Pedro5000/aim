import Foundation

public struct CollectorReport: Sendable {
    public var snapshots: [AccountSnapshot]
    public var diagnostics: [CollectorDiagnostic]
    public var platformBillings: [CachedPlatformBilling]

    public init(
        snapshots: [AccountSnapshot],
        diagnostics: [CollectorDiagnostic],
        platformBillings: [CachedPlatformBilling] = []
    ) {
        self.snapshots = snapshots
        self.diagnostics = diagnostics
        self.platformBillings = platformBillings
    }
}

public final class QuotaCoordinator: Sendable {
    public let runner: CommandRunning
    public let http: HTTPFetching

    public init(
        runner: CommandRunning = ProcessCommandRunner(),
        http: HTTPFetching = URLSessionHTTP()
    ) {
        self.runner = runner
        self.http = http
    }

    public func collect(
        settings: AppSettings,
        secrets: ResolvedSecrets,
        home: String,
        now: Date
    ) async -> CollectorReport {
        struct Part: Sendable {
            var snapshots: [AccountSnapshot]
            var diagnostics: [CollectorDiagnostic]
            var billings: [CachedPlatformBilling]
        }

        var allSnapshots: [AccountSnapshot] = []
        var allDiagnostics: [CollectorDiagnostic] = []
        var allBillings: [CachedPlatformBilling] = []

        await withTaskGroup(of: Part.self) { group in
            // 1. All configured Anthropic profiles (prefers single --all-accounts web sweep when configured,
            //    then falls back to per-profile CLI/web for any unmatched profiles)
            group.addTask {
                let (snaps, billings, diags) = await self.collectAllAnthropicProfiles(settings.anthropicProfiles, home: home, now: now)
                return Part(snapshots: snaps, diagnostics: diags, billings: billings)
            }

            // 1b. Anthropic Console Billing (`codexbar --provider claudeplatform`) — probes per-profile cookies,
            //     Firefox/Safari sessions, and CodexBar auto in parallel so multiple browser-signed orgs sync together.
            group.addTask {
                let (billings, diags) = await self.collectClaudePlatform(
                    profiles: settings.anthropicProfiles,
                    secrets: secrets,
                    home: home,
                    now: now
                )
                return Part(snapshots: [], diagnostics: diags, billings: billings)
            }

            // 1c. Per-org Anthropic Admin API (`sk-ant-admin…`) — live API keys, workspaces & cost_report
            for profile in settings.anthropicProfiles {
                let adminKey = secrets.anthropicAdminKey(for: profile.id)
                group.addTask {
                    let (snaps, billing, diag) = await self.collectAnthropicAdminAPI(profile: profile, key: adminKey, now: now)
                    return Part(snapshots: snaps, diagnostics: diag.map { [$0] } ?? [], billings: billing.map { [$0] } ?? [])
                }
            }

            // 2. Antigravity (agy CLI)
            group.addTask {
                let (snaps, diag) = await self.collectAgy(home: home, now: now)
                return Part(snapshots: snaps, diagnostics: [diag], billings: [])
            }

            // 3. Gemini Web (CodexBar --provider gemini --source web)
            group.addTask {
                let (snaps, diag) = await self.collectGeminiWeb(home: home, now: now)
                return Part(snapshots: snaps, diagnostics: [diag], billings: [])
            }

            // 3b. Google Developer / Cloud credits (CodexBar --provider googledeveloper)
            group.addTask {
                let (billings, diag) = await self.collectGoogleDeveloper(home: home, now: now)
                return Part(snapshots: [], diagnostics: diag.map { [$0] } ?? [], billings: billings)
            }

            // 4. ChatGPT / Codex (CodexBar live OAuth/web + local JSONL fallback)
            group.addTask {
                let (snaps, diags) = await self.collectCodex(home: home, now: now)
                return Part(snapshots: snaps, diagnostics: diags, billings: [])
            }

            // 5. Grok / Grok Build (grok CLI + CodexBar metadata)
            group.addTask {
                let (snaps, diag) = await self.collectGrok(home: home, now: now)
                return Part(snapshots: snaps, diagnostics: [diag], billings: [])
            }

            // 6b. OpenAI API organizations (/v1/models validation & optional Admin API /v1/organization/costs + keys)
            for org in settings.effectiveOpenAIOrgs {
                group.addTask {
                    let (billing, diag) = await self.collectOpenAIOrg(org: org, secrets: secrets, now: now)
                    return Part(snapshots: [], diagnostics: diag.map { [$0] } ?? [], billings: billing.map { [$0] } ?? [])
                }
            }

            // 6c. OpenAI Platform Web (`dashboard/billing/credit_grants` via Firefox & Safari localStorage)
            group.addTask {
                let (billings, diags) = await self.collectOpenAIPlatformWeb(
                    orgs: settings.effectiveOpenAIOrgs,
                    home: home,
                    now: now
                )
                return Part(snapshots: [], diagnostics: diags, billings: billings)
            }

            // 7. xAI API & Management prepaid balance + X Developer Console (`console.x.com` local cache)
            group.addTask {
                let (snaps, billings, diags) = await self.collectXAI(settings: settings, secrets: secrets, home: home, now: now)
                return Part(snapshots: snaps, diagnostics: diags, billings: billings)
            }

            group.addTask {
                let (billings, diags) = self.collectXDeveloperWeb(home: home, now: now)
                return Part(snapshots: [], diagnostics: diags, billings: billings)
            }

            // 8. Gemini API key validation (/v1beta/models)
            group.addTask {
                let (snaps, billings, diags) = await self.collectGeminiAPI(settings: settings, secrets: secrets, home: home, now: now)
                return Part(snapshots: snaps, diagnostics: diags, billings: billings)
            }

            // 8b. ElevenLabs subscription credits (/v1/user/subscription)
            group.addTask {
                let (snaps, diags) = await self.collectElevenLabs(secrets: secrets, now: now)
                return Part(snapshots: snaps, diagnostics: diags, billings: [])
            }

            // 8c. Mammouth AI (optional API key / probe)
            group.addTask {
                let (snaps, diags) = await self.collectMammouth(settings: settings, secrets: secrets, home: home, now: now)
                return Part(snapshots: snaps, diagnostics: diags, billings: [])
            }

            // 9. Shell probes (OpenClaw, Gemini Monthly, custom offers)
            group.addTask {
                let (snaps, diags) = await self.collectProbes(settings: settings, home: home, now: now)
                return Part(snapshots: snaps, diagnostics: diags, billings: [])
            }

            for await part in group {
                allSnapshots.append(contentsOf: part.snapshots)
                allDiagnostics.append(contentsOf: part.diagnostics)
                allBillings.append(contentsOf: part.billings)
            }
        }

        let profileIDs = settings.anthropicProfiles.map(\.id)
        let openaiOrgIDs = settings.effectiveOpenAIOrgs.map(\.id)
        let order = profileIDs + ["claudeplatform"] + profileIDs.map { "anthropic-admin-\($0)" } + [
            "agy", "gemini-web", "googledeveloper", "gemini-api", "probe-openclaw",
            "codexbar-codex", "local-codex"
        ] + openaiOrgIDs + [
            "grok", "xai-api", "x-developer-web", "elevenlabs", "mammouth"
        ]
        allDiagnostics.sort { a, b in
            let ia = order.firstIndex(of: a.id) ?? 99
            let ib = order.firstIndex(of: b.id) ?? 99
            if ia == ib { return a.name < b.name }
            return ia < ib
        }
        return CollectorReport(snapshots: allSnapshots, diagnostics: allDiagnostics, platformBillings: allBillings)
    }

    // MARK: - Interactive Tests (Settings)

    public func testSecret(_ account: SecretAccount, settings: AppSettings, secrets: ResolvedSecrets, now: Date) async -> String {
        if account.isAnthropicAdmin {
            let profile = settings.anthropicProfiles.first(where: { $0.adminSecretAccount == account })
                ?? settings.anthropicProfiles.first
                ?? AnthropicProfileConfig.defaultProfiles[0]
            guard let key = secrets.value(for: account), !key.isEmpty else { return "Aucune clé Admin configurée pour \(profile.id)." }
            let (_, _, diag) = await collectAnthropicAdminAPI(profile: profile, key: key, now: now)
            return diag?.message ?? "Aucune réponse."
        }
        if account.isOpenAIKey || account.isOpenAIAdmin {
            let orgs = settings.effectiveOpenAIOrgs
            let org = orgs.first(where: { $0.apiKeySecretAccount == account || $0.adminSecretAccount == account })
                ?? orgs.first
                ?? OpenAIOrgConfig.defaultOrgs[0]
            let (_, diag) = await collectOpenAIOrg(org: org, secrets: secrets, now: now)
            return diag?.message ?? "Aucune clé OpenAI configurée pour \(org.displayName)."
        }
        switch account {
        case .xai, .xaiManagement:
            let (_, _, diags) = await collectXAI(settings: settings, secrets: secrets, home: FileManager.default.homeDirectoryForCurrentUser.path, now: now)
            return diags.first?.message ?? "Aucune clé xAI configurée."
        case .gemini:
            let (_, _, diags) = await collectGeminiAPI(settings: settings, secrets: secrets, home: FileManager.default.homeDirectoryForCurrentUser.path, now: now)
            return diags.first?.message ?? "Aucune clé Gemini configurée."
        case .elevenLabs:
            let (_, diags) = await collectElevenLabs(secrets: secrets, now: now)
            return diags.first?.message ?? "Aucune clé ElevenLabs configurée."
        case .mammouth:
            let (_, diags) = await collectMammouth(settings: settings, secrets: secrets, home: FileManager.default.homeDirectoryForCurrentUser.path, now: now)
            return diags.first?.message ?? "Aucune clé Mammouth configurée."
        default:
            return "Aucun test disponible pour « \(account.title) »."
        }
    }

    public func testProbe(_ command: String, home: String, now: Date) async -> String {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Commande vide." }
        let result = await runner.runShell(trimmed, timeout: 8, currentDirectory: home)
        if result.timedOut { return "Délai dépassé (8 s)." }
        if let err = result.launchError { return "Erreur d'exécution : \(err)" }
        guard let snap = CustomProbeParser.parse(data: Data(result.stdout.utf8), accountID: "test", provider: .custom, displayName: "Test", now: now),
              let first = snap.windows.first else {
            let excerpt = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)
            return excerpt.isEmpty
                ? "Sortie JSON illisible (code \(result.exitCode))."
                : "Sortie illisible (code \(result.exitCode)) : \(excerpt)"
        }
        let pct = first.usedPercent.map { AIMFormat.percent($0) + " utilisé" } ?? first.balance.map { AIMFormat.amount($0, unit: first.unit) } ?? "OK"
        return "Sonde valide · \(first.label) · \(pct)"
    }

    // MARK: - Anthropic Multi-Profile Collector

    private func collectAllAnthropicProfiles(
        _ profiles: [AnthropicProfileConfig],
        home: String,
        now: Date
    ) async -> ([AccountSnapshot], [CachedPlatformBilling], [CollectorDiagnostic]) {
        var allSnaps: [AccountSnapshot] = []
        var allBillings: [CachedPlatformBilling] = []
        var allDiags: [CollectorDiagnostic] = []
        let start = Date()
        var webSnapshots: [AccountSnapshot] = []

        if profiles.count > 1 {
            let args = ["usage", "--provider", "claude", "--source", "web", "--all-accounts", "--json-only", "--web-timeout", "10"]
            let result = await runner.run(executable: "codexbar", arguments: args, timeout: 22, currentDirectory: home)
            if result.launchError == nil, !result.timedOut {
                let parsed = CodexBarParser.parseClaudeAllAccounts(data: Data(result.stdout.utf8), profiles: profiles, home: home, now: now)
                allBillings.append(contentsOf: parsed.billings)
                webSnapshots = parsed.snapshots
            }
        }

        await withTaskGroup(of: ([AccountSnapshot], [CachedPlatformBilling], CollectorDiagnostic).self) { group in
            for profile in profiles {
                let web = webSnapshots.first { $0.accountID == profile.id }
                group.addTask {
                    await self.collectAnthropicProfile(profile, web: web, allProfiles: profiles, home: home, start: start, now: now)
                }
            }
            for await (snaps, billings, diagnostic) in group {
                allSnaps.append(contentsOf: snaps)
                allBillings.append(contentsOf: billings)
                allDiags.append(diagnostic)
            }
        }

        return (allSnaps, allBillings, allDiags)
    }

    private func collectAnthropicProfile(
        _ profile: AnthropicProfileConfig,
        web: AccountSnapshot?,
        allProfiles: [AnthropicProfileConfig],
        home: String,
        start: Date,
        now: Date
    ) async -> ([AccountSnapshot], [CachedPlatformBilling], CollectorDiagnostic) {
        var profileSnapshot = web
        var billings: [CachedPlatformBilling] = []
        var webExpired = false
        var status = DiagnosticStatus.empty
        var message = "Quota hebdomadaire indisponible."

        func hasWeekly(_ snapshot: AccountSnapshot?) -> Bool {
            snapshot?.windows.contains {
                $0.kind == .weekly && $0.remainingPercent != nil && ($0.resetsAt ?? .distantFuture) > now
            } == true
        }

        let sources = web == nil && profile.codexBarSource == "web" ? ["web", "cli"] : ["cli"]
        for source in sources {
            if hasWeekly(profileSnapshot) { break }
            var env = profile.claudeEnvironment(home: home)
            if source == "cli" {
                // Saved web accounts override --source cli. An unused config path selects CodexBar defaults.
                env["CODEXBAR_CONFIG"] = FileManager.default.temporaryDirectory
                    .appendingPathComponent("aim-\(UUID().uuidString).json").path
            }
            let args = ["usage", "--provider", "claude", "--source", source, "--json-only", "--web-timeout", "6"]
            let result = await runner.run(
                executable: "codexbar", arguments: args, timeout: source == "cli" ? 30 : 18,
                currentDirectory: home, environment: env
            )
            if result.launchError != nil {
                status = .unavailable
                message = "CodexBar non installé."
                break
            }
            if result.timedOut {
                status = .error
                message = "Délai dépassé sur CodexBar (\(source))."
                continue
            }

            let data = Data(result.stdout.utf8)
            guard let parsed = CodexBarParser.parseClaudeProfile(
                data: data, profile: profile, sourceTag: source == "web" ? AIMSource.codexbarWeb : AIMSource.codexbarCLI,
                home: home, now: now
            ) else {
                if source == "web" {
                    let response = JSON.parse(data)
                    let error = (response?.array?.first ?? response)?["error"]?["message"]?.string
                    webExpired = error?.localizedCaseInsensitiveContains("sign in to claude.ai") == true
                }
                continue
            }

            if source == "web" {
                billings = CodexBarParser.parseClaudeWebDuetBillings(data: data, profiles: allProfiles, now: now)
                profileSnapshot = parsed
            } else if var partial = profileSnapshot, hasWeekly(parsed) {
                partial.windows.removeAll { $0.kind == .weekly || $0.kind == .scopedWeekly }
                profileSnapshot = SnapshotMerge.merge([parsed, partial]).first
            } else if profileSnapshot == nil {
                profileSnapshot = parsed
            }
        }

        if let snapshot = profileSnapshot, hasWeekly(snapshot) {
            status = .ok
            let source = snapshot.source == AIMSource.codexbarCLI ? "Claude Code" : "Web"
            let quotas = snapshot.windows.filter { $0.kind == .weekly || $0.kind == .scopedWeekly }
            message = ([source] + quotas.prefix(2).compactMap { window in
                window.remainingPercent.map { "\(window.label) \(AIMFormat.percent($0)) restant" }
            }).joined(separator: " · ")
        }
        if webExpired {
            message += status == .ok
                ? " · Session web expirée. Reconnecte ce compte dans CodexBar pour actualiser Duet."
                : " Session web expirée. Reconnecte ce compte dans CodexBar."
        }
        let diagnostic = CollectorDiagnostic(
            id: profile.id, name: "Claude · \(profile.displayName)", status: status,
            snapshotCount: profileSnapshot == nil ? 0 : 1, durationMs: elapsedMs(since: start),
            message: message, checkedAt: now
        )

        if let web, hasWeekly(web) { return ([web], [], diagnostic) }

        // Optional shell probes attached to the profile's API budget or Duet trial
        if let apiProbe = profile.apiBudget.probeCommand?.trimmingCharacters(in: .whitespacesAndNewlines), !apiProbe.isEmpty {
            let res = await runner.runShell(apiProbe, timeout: 8, currentDirectory: home)
            if let snap = CustomProbeParser.parse(data: Data(res.stdout.utf8), accountID: profile.id, provider: .claudeProfile, displayName: profile.displayName, now: now, defaultKind: .monthly) {
                if var existing = profileSnapshot {
                    existing.windows.append(contentsOf: snap.windows)
                    profileSnapshot = existing
                } else {
                    profileSnapshot = snap
                }
            }
        }
        if let duetProbe = profile.duetTrial.probeCommand?.trimmingCharacters(in: .whitespacesAndNewlines), !duetProbe.isEmpty {
            let res = await runner.runShell(duetProbe, timeout: 8, currentDirectory: home)
            if let snap = CustomProbeParser.parse(data: Data(res.stdout.utf8), accountID: profile.id, provider: .claudeProfile, displayName: profile.displayName, now: now, defaultKind: .trial) {
                var duetWins = snap.windows
                for i in duetWins.indices {
                    duetWins[i].kind = .trial
                    duetWins[i].label = "Essai Claude Duet"
                }
                if var existing = profileSnapshot {
                    existing.windows.append(contentsOf: duetWins)
                    profileSnapshot = existing
                } else {
                    var copy = snap
                    copy.windows = duetWins
                    profileSnapshot = copy
                }
            }
        }

        return (profileSnapshot.map { [$0] } ?? [], billings, diagnostic)
    }

    /// Reads Claude Console organizations (`platform.claude.com`) via CodexBar across all available
    /// browser sessions (per-profile stored cookies, Firefox, Safari, and CodexBar's default browser scan)
    /// and matches each returned org by `accountOrganization` to the right Anthropic profile.
    func collectClaudePlatform(
        profiles: [AnthropicProfileConfig],
        secrets: ResolvedSecrets = ResolvedSecrets(),
        home: String,
        now: Date,
        browserCookiesOverride: [BrowserCookieCandidate]? = nil
    ) async -> ([CachedPlatformBilling], [CollectorDiagnostic]) {
        struct ProbeSpec: Sendable {
            var priority: Int
            var label: String
            var cookieHeader: String?
            var forcedProfile: AnthropicProfileConfig?
        }

        func browserFamily(for label: String) -> String? {
            let low = label.lowercased()
            if low.hasPrefix("firefox") { return "firefox" }
            if low.hasPrefix("safari") { return "safari" }
            if low.hasPrefix("chrome") { return "chrome" }
            return nil
        }

        var probes: [ProbeSpec] = []
        var seenKeys = Set<String>()

        // 1. Explicit per-profile Console cookies (Keychain / ANTHROPIC_CONSOLE_COOKIE[_SUFFIX])
        for profile in profiles {
            guard let raw = secrets.anthropicConsoleCookie(for: profile.id),
                  let norm = BrowserCookieReader.normalizeCookieHeader(raw),
                  seenKeys.insert(norm.sessionKey).inserted else {
                continue
            }
            probes.append(ProbeSpec(priority: 0, label: "Cookie \(profile.displayName)", cookieHeader: norm.header, forcedProfile: profile))
        }

        // 2. Local browser sessions (Firefox, Safari, Chrome), honoring any per-profile `consoleBrowser` pin
        let discovered = browserCookiesOverride ?? BrowserCookieReader.claudePlatformBrowserCookies(home: home)
        for item in discovered {
            guard seenKeys.insert(item.sessionKey).inserted else { continue }
            let pinned: AnthropicProfileConfig? = browserFamily(for: item.label).flatMap { family in
                profiles.first { ($0.consoleBrowser ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == family }
            }
            probes.append(ProbeSpec(
                priority: pinned != nil ? 1 : 2,
                label: item.label,
                cookieHeader: item.cookieHeader,
                forcedProfile: pinned
            ))
        }

        // 3. CodexBar's default browser scan (fallback for browsers not covered above)
        let unpinnedProfiles = profiles.filter { ($0.consoleBrowser ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if !unpinnedProfiles.isEmpty || probes.isEmpty {
            probes.append(ProbeSpec(priority: 3, label: "Navigateur auto", cookieHeader: nil, forcedProfile: nil))
        }

        struct ProbeOutcome: Sendable {
            var priority: Int
            var label: String
            var parsed: CodexBarParser.ClaudePlatformResult?
            var durationMs: Int
            var unavailable: Bool
            var timedOut: Bool
        }

        let startAll = Date()
        var outcomes: [ProbeOutcome] = []
        await withTaskGroup(of: ProbeOutcome.self) { group in
            for probe in probes {
                group.addTask {
                    let start = Date()
                    var env: [String: String] = [:]
                    var tempConfigURL: URL?
                    if let header = probe.cookieHeader, let cfgURL = Self.writeTempClaudePlatformConfig(cookieHeader: header) {
                        env["CODEXBAR_CONFIG"] = cfgURL.path
                        tempConfigURL = cfgURL
                    }
                    defer {
                        if let tempConfigURL {
                            try? FileManager.default.removeItem(at: tempConfigURL)
                        }
                    }

                    let res = await self.runner.run(
                        executable: "codexbar",
                        arguments: ["usage", "--provider", "claudeplatform", "--json-only", "--web-timeout", "6"],
                        timeout: 14,
                        currentDirectory: home,
                        environment: env
                    )
                    let ms = self.elapsedMs(since: start)
                    if res.launchError != nil {
                        return ProbeOutcome(priority: probe.priority, label: probe.label, parsed: nil, durationMs: ms, unavailable: true, timedOut: false)
                    }
                    if res.timedOut {
                        return ProbeOutcome(priority: probe.priority, label: probe.label, parsed: nil, durationMs: ms, unavailable: false, timedOut: true)
                    }
                    let matchCandidates = (probe.forcedProfile == nil && !unpinnedProfiles.isEmpty) ? unpinnedProfiles : profiles
                    let parsed = CodexBarParser.parseClaudePlatformBilling(
                        data: Data(res.stdout.utf8),
                        profiles: matchCandidates,
                        forcedProfile: probe.forcedProfile,
                        now: now
                    )
                    return ProbeOutcome(priority: probe.priority, label: probe.label, parsed: parsed, durationMs: ms, unavailable: false, timedOut: false)
                }
            }
            for await outcome in group {
                outcomes.append(outcome)
            }
        }

        outcomes.sort { a, b in
            if a.priority != b.priority { return a.priority < b.priority }
            return a.label < b.label
        }

        if outcomes.allSatisfy(\.unavailable) {
            return ([], [CollectorDiagnostic(
                id: "claudeplatform",
                name: "Console Anthropic (crédits API)",
                status: .unavailable,
                snapshotCount: 0,
                durationMs: elapsedMs(since: startAll),
                message: "CodexBar non installé.",
                checkedAt: now
            )])
        }

        var matchedByProfile: [String: (outcome: ProbeOutcome, result: CodexBarParser.ClaudePlatformResult)] = [:]
        for outcome in outcomes {
            guard let parsed = outcome.parsed else { continue }
            if matchedByProfile[parsed.matchedProfileID] == nil {
                matchedByProfile[parsed.matchedProfileID] = (outcome, parsed)
            }
        }

        if matchedByProfile.isEmpty {
            let anyTimeout = outcomes.contains(where: \.timedOut)
            return ([], [CollectorDiagnostic(
                id: "claudeplatform",
                name: "Console Anthropic (crédits API)",
                status: anyTimeout ? .error : .empty,
                snapshotCount: 0,
                durationMs: elapsedMs(since: startAll),
                message: anyTimeout
                    ? "Délai dépassé sur `claudeplatform`."
                    : "Session platform.claude.com absente des navigateurs.",
                checkedAt: now
            )])
        }

        var billings: [CachedPlatformBilling] = []
        var diags: [CollectorDiagnostic] = []
        let profileOrder = Dictionary(uniqueKeysWithValues: profiles.enumerated().map { ($0.element.id, $0.offset) })
        let sortedEntries = matchedByProfile.values.sorted {
            (profileOrder[$0.result.matchedProfileID] ?? 999) < (profileOrder[$1.result.matchedProfileID] ?? 999)
        }

        for entry in sortedEntries {
            let parsed = entry.result
            billings.append(parsed.billing)
            let promoMsg: String = parsed.billing.promotionalCredit.map {
                "Offerts : \(AIMFormat.amount($0.remainingUSD, unit: "USD")) / \(AIMFormat.amount($0.grantedUSD, unit: "USD"))"
            } ?? "Soldes lus"
            let purchMsg: String = parsed.billing.purchasedCredit.map {
                " · Prépayé \(AIMFormat.amount($0.remainingUSD, unit: "USD"))"
            } ?? ""
            diags.append(CollectorDiagnostic(
                id: "claudeplatform-\(parsed.matchedProfileID)",
                name: "Console Anthropic · \(parsed.organizationName)",
                status: .ok,
                snapshotCount: 1,
                durationMs: entry.outcome.durationMs,
                message: "Org « \(parsed.organizationName) » (\(entry.outcome.label)) → \(parsed.matchedProfileID) · \(promoMsg)\(purchMsg).",
                checkedAt: now
            ))
        }
        return (billings, diags)
    }

    private static func writeTempClaudePlatformConfig(cookieHeader: String) -> URL? {
        let payload: [String: Any] = [
            "version": 1,
            "providers": [
                [
                    "id": "claudeplatform",
                    "enabled": true,
                    "source": "web",
                    "cookieSource": "manual",
                    "cookieHeader": cookieHeader
                ]
            ]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("aim-cb-\(UUID().uuidString).json")
        guard FileManager.default.createFile(
            atPath: url.path,
            contents: data,
            attributes: [.posixPermissions: 0o600]
        ) else {
            return nil
        }
        return url
    }

    private func collectGoogleDeveloper(home: String, now: Date) async -> ([CachedPlatformBilling], CollectorDiagnostic?) {
        let start = Date()
        let res = await runner.run(
            executable: "codexbar",
            arguments: ["usage", "--provider", "googledeveloper", "--json-only", "--web-timeout", "6"],
            timeout: 12,
            currentDirectory: home
        )
        let ms = elapsedMs(since: start)
        guard res.launchError == nil, !res.timedOut,
              let billing = CodexBarParser.parseGoogleDeveloper(data: Data(res.stdout.utf8), now: now) else {
            return ([], nil)
        }
        let msg = billing.promotionalCredit.map {
            "Cloud credits : \(AIMFormat.amount($0.remainingUSD, unit: "USD")) / \(AIMFormat.amount($0.grantedUSD, unit: "USD"))"
        } ?? "Crédits lus."
        return (
            [billing],
            CollectorDiagnostic(
                id: "googledeveloper",
                name: "Google Cloud Developer",
                status: .ok,
                snapshotCount: 1,
                durationMs: ms,
                message: msg,
                checkedAt: now
            )
        )
    }

    // MARK: - Antigravity, Gemini Web, Codex, Grok

    private func collectAgy(home: String, now: Date) async -> ([AccountSnapshot], CollectorDiagnostic) {
        let start = Date()
        let result = await runner.run(executable: "agy", arguments: ["usage", "--json"], timeout: 10, currentDirectory: home)
        let ms = elapsedMs(since: start)
        if result.launchError != nil {
            return ([], CollectorDiagnostic(id: "agy", name: "Antigravity (agy)", status: .unavailable, snapshotCount: 0, durationMs: ms, message: "CLI agy non installée.", checkedAt: now))
        }
        if result.timedOut {
            return ([], CollectorDiagnostic(id: "agy", name: "Antigravity (agy)", status: .error, snapshotCount: 0, durationMs: ms, message: "Délai dépassé sur `agy usage --json`.", checkedAt: now))
        }
        let snapshots = AgyUsageParser.parse(data: Data(result.stdout.utf8), now: now)
        if snapshots.isEmpty {
            return ([], CollectorDiagnostic(id: "agy", name: "Antigravity (agy)", status: .empty, snapshotCount: 0, durationMs: ms, message: "Réponse agy sans quota exploitable.", checkedAt: now))
        }
        return (snapshots, CollectorDiagnostic(id: "agy", name: "Antigravity (agy)", status: .ok, snapshotCount: snapshots.count, durationMs: ms, message: "\(snapshots.count) groupe(s) lus (Gemini & Claude/GPT).", checkedAt: now))
    }

    private func collectGeminiWeb(home: String, now: Date) async -> ([AccountSnapshot], CollectorDiagnostic) {
        let start = Date()
        let result = await runner.run(executable: "codexbar", arguments: ["usage", "--provider", "gemini", "--source", "web", "--json-only", "--web-timeout", "6"], timeout: 12, currentDirectory: home)
        let ms = elapsedMs(since: start)
        if result.launchError != nil {
            return ([], CollectorDiagnostic(id: "gemini-web", name: "Gemini Web", status: .unavailable, snapshotCount: 0, durationMs: ms, message: "CodexBar non installé.", checkedAt: now))
        }
        if result.timedOut {
            return ([], CollectorDiagnostic(id: "gemini-web", name: "Gemini Web", status: .error, snapshotCount: 0, durationMs: ms, message: "Délai dépassé sur Gemini Web.", checkedAt: now))
        }
        guard let snap = CodexBarParser.parseGeminiWeb(data: Data(result.stdout.utf8), now: now) else {
            return ([], CollectorDiagnostic(id: "gemini-web", name: "Gemini Web", status: .empty, snapshotCount: 0, durationMs: ms, message: "Session Gemini Web introuvable dans le navigateur.", checkedAt: now))
        }
        return ([snap], CollectorDiagnostic(id: "gemini-web", name: "Gemini Web", status: .ok, snapshotCount: 1, durationMs: ms, message: "Quotas 5 h & Hebdo lus en direct.", checkedAt: now))
    }

    private func collectCodex(home: String, now: Date) async -> ([AccountSnapshot], [CollectorDiagnostic]) {
        var snapshots: [AccountSnapshot] = []
        var diagnostics: [CollectorDiagnostic] = []

        // Live CodexBar OAuth/web first (exact live % + free Reset Credit expiry!)
        let start = Date()
        let res = await runner.run(executable: "codexbar", arguments: ["usage", "--provider", "codex", "--json-only", "--web-timeout", "6"], timeout: 12, currentDirectory: home)
        let ms = elapsedMs(since: start)
        if res.launchError == nil && !res.timedOut,
           let live = CodexBarParser.parseCodex(data: Data(res.stdout.utf8), now: now) {
            snapshots.append(live)
            diagnostics.append(CollectorDiagnostic(id: "codexbar-codex", name: "ChatGPT / Codex (live)", status: .ok, snapshotCount: 1, durationMs: ms, message: "Quota exact, crédits et crédit de reset lus.", checkedAt: now))
        } else if res.launchError != nil {
            diagnostics.append(CollectorDiagnostic(id: "codexbar-codex", name: "ChatGPT / Codex (CodexBar)", status: .unavailable, snapshotCount: 0, durationMs: ms, message: "CodexBar absent — repli sur sessions locales.", checkedAt: now))
        } else {
            diagnostics.append(CollectorDiagnostic(id: "codexbar-codex", name: "ChatGPT / Codex (live)", status: .empty, snapshotCount: 0, durationMs: ms, message: "Repli sur sessions locales ~/.codex/sessions.", checkedAt: now))
        }

        // Local JSONL fallback only if live CodexBar didn't succeed
        if snapshots.isEmpty {
            let (localSnaps, localDiag) = collectLocalCodex(home: home, now: now)
            snapshots.append(contentsOf: localSnaps)
            diagnostics.append(localDiag)
        }
        return (snapshots, diagnostics)
    }

    private func collectGrok(home: String, now: Date) async -> ([AccountSnapshot], CollectorDiagnostic) {
        let start = Date()
        let result = await runner.run(executable: "grok", arguments: ["usage", "--json"], timeout: 20, currentDirectory: home)
        let ms = elapsedMs(since: start)
        if result.launchError != nil {
            return ([], CollectorDiagnostic(id: "grok", name: "Grok / Grok Build", status: .unavailable, snapshotCount: 0, durationMs: ms, message: "CLI grok non installée.", checkedAt: now))
        }
        if result.timedOut {
            return ([], CollectorDiagnostic(id: "grok", name: "Grok / Grok Build", status: .error, snapshotCount: 0, durationMs: ms, message: "Délai dépassé sur `grok usage --json`.", checkedAt: now))
        }
        let snapshots = GrokUsageParser.parse(data: Data(result.stdout.utf8), now: now)
        if snapshots.isEmpty {
            return ([], CollectorDiagnostic(id: "grok", name: "Grok / Grok Build", status: .empty, snapshotCount: 0, durationMs: ms, message: "Réponse grok sans quota lisible.", checkedAt: now))
        }
        return (snapshots, CollectorDiagnostic(id: "grok", name: "Grok / Grok Build", status: .ok, snapshotCount: snapshots.count, durationMs: ms, message: "Quota hebdo Grok lu en direct.", checkedAt: now))
    }

    private func collectLocalCodex(home: String, now: Date) -> ([AccountSnapshot], CollectorDiagnostic) {
        let start = Date()
        let rootPath = home + "/.codex/sessions"
        guard FileManager.default.fileExists(atPath: rootPath) else {
            return ([], CollectorDiagnostic(id: "local-codex", name: "Sessions Codex locales", status: .unavailable, snapshotCount: 0, durationMs: elapsedMs(since: start), message: "Dossier ~/.codex/sessions absent.", checkedAt: now))
        }
        let files = newestJSONLFiles(in: rootPath, limit: 12)
        var best: AccountSnapshot?
        for (filePath, modified) in files {
            guard let text = readTailUTF8(path: filePath, maxBytes: 260_000) else { continue }
            guard let snapshot = CodexSessionParser.latestSnapshot(inJSONL: text, fallbackDate: modified) else { continue }
            if let existing = best {
                if snapshot.capturedAt > existing.capturedAt { best = snapshot }
            } else {
                best = snapshot
            }
            if let current = best, now.timeIntervalSince(current.capturedAt) < 86_400 { break }
        }
        let ms = elapsedMs(since: start)
        guard let best else {
            return ([], CollectorDiagnostic(id: "local-codex", name: "Sessions Codex locales", status: .empty, snapshotCount: 0, durationMs: ms, message: "Aucun bloc `rate_limits` récent.", checkedAt: now))
        }
        return ([best], CollectorDiagnostic(id: "local-codex", name: "Sessions Codex locales", status: .ok, snapshotCount: 1, durationMs: ms, message: "Dernier relevé \(AIMFormat.relativeAge(from: best.capturedAt, now: now)).", checkedAt: now))
    }

    // MARK: - API Keys & Probes

    private func collectAnthropicAdminAPI(
        profile: AnthropicProfileConfig,
        key: String?,
        now: Date
    ) async -> ([AccountSnapshot], CachedPlatformBilling?, CollectorDiagnostic?) {
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            return ([], nil, nil)
        }
        let diagID = "anthropic-admin-\(profile.id)"
        let diagName = "API Admin Anthropic · \(profile.displayName)"
        if !key.hasPrefix("sk-ant-admin") {
            return ([], nil, CollectorDiagnostic(
                id: diagID,
                name: diagName,
                status: .unavailable,
                snapshotCount: 0,
                durationMs: 0,
                message: "Clé standard détectée. Une clé Admin (`sk-ant-admin…`) est requise pour lister clés, scopes et coûts.",
                checkedAt: now
            ))
        }
        let start = Date()
        let headers = ["x-api-key": key, "anthropic-version": "2023-06-01", "accept": "application/json"]

        // 1. Fetch Workspaces (`/v1/organizations/workspaces`)
        var workspaces: [String: String] = [:]
        if let wsURL = URL(string: "https://api.anthropic.com/v1/organizations/workspaces?limit=100") {
            let wsResp = await http.get(url: wsURL, headers: headers, timeout: 12)
            if wsResp.error == nil, (200..<300).contains(wsResp.status) {
                workspaces = AnthropicAdminParser.parseWorkspaces(wsResp.body)
            }
        }

        // 2. Fetch Cost Report grouped by workspace (`/v1/organizations/cost_report`)
        let cal = Calendar.current
        let monthStart = ResetCalendar.startOfMonth(containing: now, calendar: cal)
        let monthEnd = ResetCalendar.startOfNextMonth(after: now, calendar: cal)

        var totalSpend = 0.0
        var workspaceCosts: [String: Double] = [:]
        var anyData = false
        var pageToken: String? = nil
        var pagesFetched = 0

        while pagesFetched < 10 {
            var components = URLComponents(string: "https://api.anthropic.com/v1/organizations/cost_report")
            var items = [
                URLQueryItem(name: "starting_at", value: AIMDateParser.iso(monthStart)),
                URLQueryItem(name: "ending_at", value: AIMDateParser.iso(monthEnd)),
                URLQueryItem(name: "bucket_width", value: "1d"),
                URLQueryItem(name: "group_by[]", value: "workspace_id"),
                URLQueryItem(name: "limit", value: "31")
            ]
            if let pageToken { items.append(URLQueryItem(name: "page", value: pageToken)) }
            components?.queryItems = items
            guard let url = components?.url else { break }

            let response = await http.get(url: url, headers: headers, timeout: 15)
            pagesFetched += 1
            if let err = response.error {
                return ([], nil, CollectorDiagnostic(id: diagID, name: diagName, status: .error, snapshotCount: 0, durationMs: elapsedMs(since: start), message: "Injoignable : \(err)", checkedAt: now))
            }
            if response.status == 401 || response.status == 403 {
                return ([], nil, CollectorDiagnostic(id: diagID, name: diagName, status: .error, snapshotCount: 0, durationMs: elapsedMs(since: start), message: "Clé Admin refusée (HTTP \(response.status)).", checkedAt: now))
            }
            guard (200..<300).contains(response.status), let page = AnthropicCostParser.parsePage(response.body, workspaces: workspaces) else {
                return ([], nil, CollectorDiagnostic(id: diagID, name: diagName, status: .error, snapshotCount: 0, durationMs: elapsedMs(since: start), message: "Réponse HTTP \(response.status).", checkedAt: now))
            }
            totalSpend += page.spendUSD
            for (ws, cost) in page.byWorkspace {
                workspaceCosts[ws, default: 0] += cost
            }
            if page.hasEntries { anyData = true }
            if let next = page.nextPage, !next.isEmpty { pageToken = next } else { break }
        }

        // 3. Fetch Active API Keys (`/v1/organizations/api_keys`)
        var fetchedKeys: [APIKeyRecord] = []
        if let keysURL = URL(string: "https://api.anthropic.com/v1/organizations/api_keys?status=active&limit=100") {
            let kResp = await http.get(url: keysURL, headers: headers, timeout: 12)
            if kResp.error == nil, (200..<300).contains(kResp.status) {
                fetchedKeys = AnthropicAdminParser.parseAPIKeys(
                    kResp.body,
                    orgID: profile.id,
                    orgName: profile.resolvedOrganizationName,
                    accountEmail: profile.emailHint,
                    workspaces: workspaces,
                    workspaceCosts: workspaceCosts
                )
            }
        }

        let ms = elapsedMs(since: start)
        let spendValue = anyData ? totalSpend : 0.0
        let cap = profile.apiBudget.monthlyLimit ?? 200.0
        let expiry = profile.apiBudget.validUntil ?? profile.apiBudget.resetsAt ?? ResetCalendar.startOfNextMonth(after: now)

        let billing = CachedPlatformBilling(
            orgID: profile.id,
            organizationName: profile.resolvedOrganizationName,
            accountEmail: profile.emailHint,
            capturedAt: now,
            source: AIMSource.anthropicAPI,
            promotionalCredit: PromotionalCreditInfo(
                name: "API credit (Admin API)",
                grantedUSD: cap,
                remainingUSD: max(0, cap - spendValue),
                spentUSD: spendValue,
                dateGranted: profile.apiBudget.dateGranted,
                expiresAt: expiry,
                appliesTo: "Agent SDK, API, Batch API, Playground",
                isEstimated: profile.apiBudget.validUntil == nil
            ),
            purchasedCredit: profile.apiBudget.purchasedBalanceUSD.map { PurchasedCreditInfo(remainingUSD: $0) },
            totalBalanceUSD: nil,
            monthlySpendUSD: spendValue,
            adminKeys: fetchedKeys,
            workspaceCosts: workspaceCosts
        )

        let snap = ManualSnapshotBuilder.monthlyBudget(
            provider: .claudeProfile,
            accountID: profile.id,
            displayName: profile.displayName,
            label: "API offerts \(Int(cap)) $",
            config: profile.apiBudget,
            now: now,
            overrideSpendUSD: spendValue,
            source: AIMSource.anthropicAPI,
            note: "Dépense lue via Admin API (\(fetchedKeys.count) clé(s) actives)."
        )
        return (
            snap.map { [$0] } ?? [],
            billing,
            CollectorDiagnostic(
                id: diagID,
                name: diagName,
                status: .ok,
                snapshotCount: 1,
                durationMs: ms,
                message: "\(fetchedKeys.count) clé(s) · Dépense du mois : \(AIMFormat.amount(spendValue, unit: "USD")).",
                checkedAt: now
            )
        )
    }

    private func collectOpenAIOrg(
        org: OpenAIOrgConfig,
        secrets: ResolvedSecrets,
        now: Date
    ) async -> (CachedPlatformBilling?, CollectorDiagnostic?) {
        let key = secrets.openaiKey(for: org.id)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let adminKey = secrets.openaiAdminKey(for: org.id)?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (key?.isEmpty == false) || (adminKey?.isEmpty == false) else { return (nil, nil) }

        let start = Date()
        var modelCount: Int?
        var cycleSpend: Double?
        var projectCosts: [String: Double] = [:]
        var fetchedKeys: [APIKeyRecord] = []
        var hadError = false
        var messages: [String] = []

        if let key, !key.isEmpty, let url = URL(string: "https://api.openai.com/v1/models") {
            let resp = await http.get(url: url, headers: ["Authorization": "Bearer \(key)", "accept": "application/json"], timeout: 12)
            if let err = resp.error {
                hadError = true; messages.append("API OpenAI injoignable : \(err)")
            } else if resp.status == 401 || resp.status == 403 {
                hadError = true; messages.append("Clé API OpenAI refusée (HTTP \(resp.status)).")
            } else if (200..<300).contains(resp.status) {
                modelCount = OpenAIAPIParser.modelCount(from: resp.body)
                messages.append(modelCount.map { "Clé active · \($0) modèles" } ?? "Clé active")
            }
        }

        let cycle: (start: Date, end: Date, isEstimated: Bool, rolledOver: Bool) = org.hasPromotionalCredits
            ? ResetCalendar.monthlyBillingCycle(
                anchor: org.apiBudget.validUntil ?? org.apiBudget.resetsAt,
                dateGranted: org.apiBudget.dateGranted,
                now: now
            )
            : (ResetCalendar.startOfMonth(containing: now), ResetCalendar.startOfNextMonth(after: now), true, false)

        if let adminKey, !adminKey.isEmpty {
            let authHeaders = ["Authorization": "Bearer \(adminKey)", "accept": "application/json"]

            // 1. Optional Projects lookup (`/v1/organization/projects`)
            var projects: [String: String] = [:]
            if let projURL = URL(string: "https://api.openai.com/v1/organization/projects?limit=100") {
                let pResp = await http.get(url: projURL, headers: authHeaders, timeout: 10)
                if pResp.error == nil, (200..<300).contains(pResp.status) {
                    projects = OpenAIAPIParser.parseProjects(pResp.body)
                }
            }

            // 2. Costs over active credit cycle (`/v1/organization/costs`)
            let startUnix = Int(cycle.start.timeIntervalSince1970)
            var totalSpend = 0.0
            var anyPageRead = false
            var pageToken: String? = nil
            var pagesFetched = 0

            while pagesFetched < 4 {
                var components = URLComponents(string: "https://api.openai.com/v1/organization/costs")
                var items = [
                    URLQueryItem(name: "start_time", value: "\(startUnix)"),
                    URLQueryItem(name: "bucket_width", value: "1d"),
                    URLQueryItem(name: "group_by", value: "project_id"),
                    URLQueryItem(name: "limit", value: "31")
                ]
                if let pageToken { items.append(URLQueryItem(name: "page", value: pageToken)) }
                components?.queryItems = items
                guard let url = components?.url else { break }

                let resp = await http.get(url: url, headers: authHeaders, timeout: 12)
                pagesFetched += 1
                if let err = resp.error {
                    hadError = true; messages.append("Admin API OpenAI injoignable : \(err)")
                    break
                }
                if resp.status == 401 || resp.status == 403 {
                    hadError = true; messages.append("Clé Admin OpenAI refusée (HTTP \(resp.status)).")
                    break
                }
                guard (200..<300).contains(resp.status),
                      let parsed = OpenAIAPIParser.parseCostsPage(resp.body, projects: projects) else {
                    break
                }
                anyPageRead = true
                totalSpend += parsed.spendUSD
                for (proj, val) in parsed.byProject {
                    projectCosts[proj, default: 0] += val
                }
                if let next = parsed.nextPage, !next.isEmpty {
                    pageToken = next
                } else {
                    break
                }
            }

            if anyPageRead {
                cycleSpend = totalSpend
                let label = org.hasPromotionalCredits ? "Dépense du cycle" : "Dépense ce mois"
                messages.append("\(label) : \(AIMFormat.amount(totalSpend, unit: "USD"))")
            }

            // 3. Optional Project API Keys (`/v1/organization/projects/{id}/api_keys`)
            for (projID, projName) in projects.sorted(by: { $0.value < $1.value }).prefix(8) {
                guard let enc = projID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                      let keysURL = URL(string: "https://api.openai.com/v1/organization/projects/\(enc)/api_keys?limit=100") else {
                    continue
                }
                let kResp = await http.get(url: keysURL, headers: authHeaders, timeout: 10)
                if kResp.error == nil, (200..<300).contains(kResp.status) {
                    let parsedKeys = OpenAIAPIParser.parseProjectAPIKeys(
                        kResp.body,
                        orgID: org.id,
                        orgName: org.resolvedOrganizationName,
                        accountEmail: org.emailHint,
                        projectName: projName,
                        projectCostUSD: projectCosts[projName]
                    )
                    fetchedKeys.append(contentsOf: parsedKeys)
                }
            }
            if !fetchedKeys.isEmpty {
                messages.append("\(fetchedKeys.count) clé(s) projet")
            }
        }

        var billing: CachedPlatformBilling?
        if modelCount != nil || cycleSpend != nil || !fetchedKeys.isEmpty {
            let statusNote = modelCount.map { "Clé active · \($0) modèles" }
                ?? (!fetchedKeys.isEmpty ? "Admin API · \(fetchedKeys.count) clé(s)" : "Clé OpenAI active")
            let purchAmount = org.hasPromotionalCredits
                ? org.apiBudget.purchasedBalanceUSD
                : (org.apiBudget.purchasedBalanceUSD ?? org.apiBudget.manualBalance)
            let purchExp = org.hasPromotionalCredits
                ? org.apiBudget.purchasedExpiresAt
                : (org.apiBudget.purchasedExpiresAt ?? org.apiBudget.validUntil)
            let purch = purchAmount.map { PurchasedCreditInfo(remainingUSD: $0, expiresAt: purchExp) }

            var promo: PromotionalCreditInfo?
            if org.hasPromotionalCredits, let spend = cycleSpend {
                let granted = cycle.rolledOver
                    ? (org.recurringMonthlyUSD ?? org.apiBudget.monthlyLimit ?? 100.0)
                    : (org.apiBudget.monthlyLimit ?? org.recurringMonthlyUSD ?? 100.0)
                let cappedSpend = min(granted, max(0, spend))
                promo = PromotionalCreditInfo(
                    name: "Crédits API (abonnement ChatGPT)",
                    grantedUSD: granted,
                    remainingUSD: max(0, granted - cappedSpend),
                    spentUSD: cappedSpend,
                    dateGranted: cycle.rolledOver ? cycle.start : org.apiBudget.dateGranted,
                    expiresAt: cycle.end,
                    appliesTo: "API OpenAI (Responses, Agents, Images, Realtime · hors Codex via clé API)",
                    isEstimated: cycle.isEstimated
                )
            }

            billing = CachedPlatformBilling(
                orgID: org.id,
                organizationName: org.resolvedOrganizationName,
                accountEmail: statusNote,
                capturedAt: now,
                source: AIMSource.openaiAPI,
                promotionalCredit: promo,
                purchasedCredit: purch,
                totalBalanceUSD: promo.map { $0.remainingUSD + (purch?.remainingUSD ?? 0) } ?? purch?.remainingUSD,
                monthlySpendUSD: cycleSpend,
                adminKeys: fetchedKeys,
                workspaceCosts: projectCosts
            )
        }

        let diagTitle = org.hasPromotionalCredits
            ? "API OpenAI · \(org.displayName) (crédits offerts)"
            : (org.id == ProviderKind.openaiAPI.accountID ? "API OpenAI (payée)" : "API OpenAI · \(org.displayName)")
        let diag = CollectorDiagnostic(
            id: org.id,
            name: diagTitle,
            status: hadError ? .error : (billing == nil ? .empty : .ok),
            snapshotCount: billing == nil ? 0 : 1,
            durationMs: elapsedMs(since: start),
            message: messages.isEmpty ? "Clé OpenAI vérifiée." : messages.joined(separator: " · "),
            checkedAt: now
        )
        return (billing, diag)
    }

    /// Reads live OpenAI Platform credit grants (`dashboard/billing/credit_grants`) from signed-in
    /// Firefox and Safari browser sessions (`oai-auth:onboard`) and matches each account to its `OpenAIOrgConfig`.
    func collectOpenAIPlatformWeb(
        orgs: [OpenAIOrgConfig],
        home: String,
        now: Date,
        sessionsOverride: [OpenAIPlatformBrowserSession]? = nil
    ) async -> ([CachedPlatformBilling], [CollectorDiagnostic]) {
        guard !orgs.isEmpty else { return ([], []) }
        let sessions = sessionsOverride ?? BrowserCookieReader.openAIPlatformBrowserSessions(home: home)
        guard !sessions.isEmpty else { return ([], []) }

        struct WebOutcome: Sendable {
            var label: String
            var orgID: String
            var billing: CachedPlatformBilling
            var durationMs: Int
        }

        let baseHeaders: [String: String] = [
            "Accept": "application/json",
            "Content-Type": "application/json",
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)",
            "Origin": "https://platform.openai.com",
            "Referer": "https://platform.openai.com/"
        ]

        var outcomes: [WebOutcome] = []
        await withTaskGroup(of: WebOutcome?.self) { group in
            for session in sessions {
                group.addTask {
                    let start = Date()
                    guard let loginURL = URL(string: "https://api.openai.com/dashboard/onboarding/login"),
                          let grantsURL = URL(string: "https://api.openai.com/dashboard/billing/credit_grants") else {
                        return nil
                    }
                    var loginHeaders = baseHeaders
                    loginHeaders["Authorization"] = "Bearer \(session.accessToken)"
                    let loginResp = await self.http.post(
                        url: loginURL,
                        headers: loginHeaders,
                        body: Data("{}".utf8),
                        timeout: 12
                    )
                    guard loginResp.error == nil, (200..<300).contains(loginResp.status),
                          let login = OpenAIAPIParser.parseDashboardLogin(loginResp.body) else {
                        return nil
                    }

                    let orgHeader = session.activeOrgID ?? login.defaultOrgID
                    let orgTitle = orgHeader.flatMap { login.orgTitleByID[$0] }
                    guard let matched = OpenAIAPIParser.matchOpenAIOrg(
                        email: login.email,
                        orgTitle: orgTitle,
                        orgs: orgs
                    ) else {
                        return nil
                    }

                    var grantsHeaders = baseHeaders
                    grantsHeaders["Authorization"] = "Bearer \(login.sessionToken)"
                    if let orgHeader, !orgHeader.isEmpty {
                        grantsHeaders["OpenAI-Organization"] = orgHeader
                    }
                    let grantsResp = await self.http.get(url: grantsURL, headers: grantsHeaders, timeout: 12)
                    guard grantsResp.error == nil, (200..<300).contains(grantsResp.status),
                          let billing = OpenAIAPIParser.parseDashboardCreditGrants(
                            grantsResp.body,
                            orgID: matched.id,
                            organizationName: matched.resolvedOrganizationName,
                            email: login.email ?? matched.emailHint,
                            now: now
                          ) else {
                        return nil
                    }

                    return WebOutcome(
                        label: session.label,
                        orgID: matched.id,
                        billing: billing,
                        durationMs: self.elapsedMs(since: start)
                    )
                }
            }
            for await outcome in group {
                if let outcome { outcomes.append(outcome) }
            }
        }

        let order = Dictionary(uniqueKeysWithValues: orgs.enumerated().map { ($0.element.id, $0.offset) })
        outcomes.sort { (order[$0.orgID] ?? 999) < (order[$1.orgID] ?? 999) }

        var seen = Set<String>()
        var billings: [CachedPlatformBilling] = []
        var diags: [CollectorDiagnostic] = []
        for item in outcomes where seen.insert(item.orgID).inserted {
            billings.append(item.billing)
            let promoMsg = item.billing.promotionalCredit.map {
                "Offerts : \(AIMFormat.amount($0.remainingUSD, unit: "USD")) / \(AIMFormat.amount($0.grantedUSD, unit: "USD"))"
            } ?? "Soldes lus"
            let purchMsg = item.billing.purchasedCredit.map {
                " · Prépayé \(AIMFormat.amount($0.remainingUSD, unit: "USD"))"
            } ?? ""
            diags.append(CollectorDiagnostic(
                id: "openai-web-\(item.orgID)",
                name: "OpenAI Platform · \(item.billing.organizationName)",
                status: .ok,
                snapshotCount: 1,
                durationMs: item.durationMs,
                message: "\(item.label) → \(item.orgID) · \(promoMsg)\(purchMsg).",
                checkedAt: now
            ))
        }
        return (billings, diags)
    }

    private func collectXAI(settings: AppSettings, secrets: ResolvedSecrets, home: String, now: Date) async -> ([AccountSnapshot], [CachedPlatformBilling], [CollectorDiagnostic]) {
        let key = secrets.xai?.trimmingCharacters(in: .whitespacesAndNewlines)
        let mgmt = secrets.xaiManagement?.trimmingCharacters(in: .whitespacesAndNewlines)
        let probe = settings.xaiAPI.probeCommand?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (key?.isEmpty == false) || (mgmt?.isEmpty == false) || (probe?.isEmpty == false) else { return ([], [], []) }

        let start = Date()
        var snapshots: [AccountSnapshot] = []
        var billings: [CachedPlatformBilling] = []
        var keyInfo: XAIAPIParser.KeyInfo?
        var mgmtInfo: XAIAPIParser.ManagementKeyValidation?
        var fetchedKeys: [APIKeyRecord] = []
        var keyListForbidden = false
        var headers: [String: String] = [:]
        var prepaid: XAIAPIParser.PrepaidBalance?
        var messages: [String] = []
        var hadError = false

        if let key, !key.isEmpty {
            let auth = ["Authorization": "Bearer \(key)", "accept": "application/json"]
            if let url = URL(string: "https://api.x.ai/v1/api-key") {
                let resp = await http.get(url: url, headers: auth, timeout: 12)
                headers.merge(resp.headers) { _, new in new }
                if resp.error == nil, (200..<300).contains(resp.status) {
                    keyInfo = XAIAPIParser.parseKeyInfo(resp.body)
                    if keyInfo?.blocked == true { hadError = true; messages.append("Clé xAI bloquée.") }
                } else if resp.status == 401 || resp.status == 403 {
                    hadError = true; messages.append("Clé API xAI refusée (HTTP \(resp.status)).")
                }
            }
            if let url = URL(string: "https://api.x.ai/v1/models") {
                let resp = await http.get(url: url, headers: auth, timeout: 12)
                headers.merge(resp.headers) { _, new in new }
                if resp.error == nil, (200..<300).contains(resp.status), keyInfo == nil {
                    keyInfo = XAIAPIParser.KeyInfo(name: nil, teamID: nil, blocked: false, remainingUSD: nil, spentUSD: nil, grantedUSD: nil)
                }
            }
            if let info = keyInfo {
                let hint = (info.redactedKey?.isEmpty == false) ? info.redactedKey! : APIKeyRecord.redactIfRaw(key)
                let keyName = (info.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? info.name!.trimmingCharacters(in: .whitespacesAndNewlines)
                    : "xai-default"
                fetchedKeys.append(APIKeyRecord(
                    id: "xai-direct:\(info.id ?? keyName)",
                    orgID: ProviderKind.xaiAPI.accountID,
                    name: keyName,
                    keyHint: hint,
                    linkedAccount: "xAI Console",
                    scope: info.blocked ? "Bloquée" : "Pay-as-you-go",
                    status: info.blocked ? "blocked" : "active",
                    createdAt: info.createdAt,
                    source: "admin-api"
                ))
            }
        }

        if let mgmt, !mgmt.isEmpty,
           let valURL = URL(string: "https://management-api.x.ai/auth/management-keys/validation") {
            let valResp = await http.get(url: valURL, headers: ["Authorization": "Bearer \(mgmt)", "accept": "application/json"], timeout: 10)
            if valResp.error == nil, (200..<300).contains(valResp.status) {
                mgmtInfo = XAIAPIParser.parseManagementValidation(valResp.body)
            } else if valResp.status == 401 || valResp.status == 403 {
                hadError = true
                messages.append("Clé Management xAI refusée (HTTP \(valResp.status)).")
            }
        }

        let teamID = settings.xaiTeamID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? keyInfo?.teamID
            ?? mgmtInfo?.teamID
        if let mgmt, !mgmt.isEmpty, let teamID, !teamID.isEmpty,
           let encodedTeam = teamID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
            let mgmtHeaders = ["Authorization": "Bearer \(mgmt)", "accept": "application/json"]

            if let url = URL(string: "https://management-api.x.ai/v1/billing/teams/\(encodedTeam)/prepaid/balance") {
                let resp = await http.get(url: url, headers: mgmtHeaders, timeout: 12)
                if resp.error == nil, (200..<300).contains(resp.status), let parsed = XAIAPIParser.parsePrepaidBalance(resp.body) {
                    prepaid = parsed
                } else {
                    messages.append("Solde prépayé xAI indisponible (HTTP \(resp.status)).")
                }
            }

            if let keysURL = URL(string: "https://management-api.x.ai/auth/teams/\(encodedTeam)/api-keys?pageSize=100") {
                let keysResp = await http.get(url: keysURL, headers: mgmtHeaders, timeout: 12)
                if keysResp.error == nil, (200..<300).contains(keysResp.status) {
                    let teamKeys = XAIAPIParser.parseTeamAPIKeys(keysResp.body)
                    var existingHints = Set(fetchedKeys.map { $0.keyHint.lowercased() })
                    for tk in teamKeys where tk.keyHint.isEmpty || existingHints.insert(tk.keyHint.lowercased()).inserted {
                        fetchedKeys.append(tk)
                    }
                } else if keysResp.status == 403 {
                    keyListForbidden = true
                }
            }
        }

        // Surface the validated Management key itself when no inference key is configured or readable yet.
        if fetchedKeys.isEmpty, let mgmtInfo {
            let mgmtName = (mgmtInfo.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? mgmtInfo.name!.trimmingCharacters(in: .whitespacesAndNewlines)
                : "xai-management"
            let mgmtHint = (mgmtInfo.redactedKey?.isEmpty == false)
                ? mgmtInfo.redactedKey!
                : (mgmt.map(APIKeyRecord.redactIfRaw) ?? "")
            let scopeLabel = keyListForbidden ? "Management · BillingRead" : "Management"
            fetchedKeys.append(APIKeyRecord(
                id: "xai-mgmt-token:\(mgmtInfo.id ?? mgmtName)",
                orgID: ProviderKind.xaiAPI.accountID,
                name: mgmtName,
                keyHint: mgmtHint,
                linkedAccount: "xAI Console",
                scope: scopeLabel,
                status: "active",
                createdAt: mgmtInfo.createdAt,
                source: "admin-api"
            ))
        }

        if let probe, !probe.isEmpty {
            let res = await runner.runShell(probe, timeout: 8, currentDirectory: home)
            if let snap = CustomProbeParser.parse(data: Data(res.stdout.utf8), accountID: ProviderKind.xaiAPI.accountID, provider: .xaiAPI, displayName: ProviderKind.xaiAPI.displayName, now: now, defaultKind: .monthly) {
                snapshots.append(snap)
            }
        }

        if keyInfo != nil || prepaid != nil || mgmtInfo != nil {
            let paidRem = prepaid?.remainingUSD ?? keyInfo?.remainingUSD ?? settings.xaiAPI.purchasedBalanceUSD ?? settings.xaiAPI.manualBalance
            let statusNote: String = {
                if let prepaid, prepaid.owedUSD > 0 { return "Dû : \(AIMFormat.amount(prepaid.owedUSD, unit: "USD"))" }
                if let name = keyInfo?.name, !name.isEmpty { return "Clé active · \(name)" }
                if keyListForbidden && keyInfo == nil {
                    return "Solde Management lu · ajoute XAI_API_KEY ou le droit ApiKeyRead pour les clés d'inférence"
                }
                return prepaid != nil ? "Solde lu via API Management xAI" : "Clé xAI active"
            }()
            if keyListForbidden && keyInfo == nil {
                messages.append("Solde lu ; droit ApiKeyRead requis sur console.x.ai (ou XAI_API_KEY locale) pour lister les clés d'inférence.")
            }
            billings.append(CachedPlatformBilling(
                orgID: ProviderKind.xaiAPI.accountID,
                organizationName: "xAI API",
                accountEmail: statusNote,
                capturedAt: now,
                source: AIMSource.xaiAPI,
                promotionalCredit: nil,
                purchasedCredit: paidRem.map { PurchasedCreditInfo(remainingUSD: $0) },
                totalBalanceUSD: paidRem,
                monthlySpendUSD: keyInfo?.spentUSD,
                adminKeys: fetchedKeys
            ))
        }

        let diag = CollectorDiagnostic(
            id: "xai-api",
            name: "API xAI (payée)",
            status: hadError ? .error : (billings.isEmpty && snapshots.isEmpty ? .empty : .ok),
            snapshotCount: billings.count + snapshots.count,
            durationMs: elapsedMs(since: start),
            message: messages.isEmpty ? "Clé xAI valide." : messages.joined(separator: " "),
            checkedAt: now
        )
        return (snapshots, billings, [diag])
    }

    /// Reads X Developer Console (`console.x.com`) free & purchased API credits from Firefox/Safari localStorage cache.
    func collectXDeveloperWeb(
        home: String,
        now: Date,
        cachesOverride: [XDeveloperBrowserCache]? = nil
    ) -> ([CachedPlatformBilling], [CollectorDiagnostic]) {
        let start = Date()
        let caches = cachesOverride ?? BrowserCookieReader.xDeveloperConsoleCaches(home: home)
        guard !caches.isEmpty else { return ([], []) }

        var latestByOrg: [String: (label: String, billing: CachedPlatformBilling)] = [:]
        for cache in caches {
            for billing in XDeveloperConsoleParser.parseQueryCache(cache.rawJSON, browserLabel: cache.label, now: now) {
                if let cur = latestByOrg[billing.orgID] {
                    if billing.capturedAt > cur.billing.capturedAt {
                        latestByOrg[billing.orgID] = (cache.label, billing)
                    }
                } else {
                    latestByOrg[billing.orgID] = (cache.label, billing)
                }
            }
        }
        guard !latestByOrg.isEmpty else { return ([], []) }

        let ordered = latestByOrg.values.sorted { $0.billing.orgID < $1.billing.orgID }
        let billings = ordered.map(\.billing)
        let summaries = ordered.map { item -> String in
            let b = item.billing
            let freePart = b.promotionalCredit.map { "Gratuits \(AIMFormat.amount($0.remainingUSD, unit: "USD"))" }
            let paidPart = b.purchasedCredit.map { "Prépayé \(AIMFormat.amount($0.remainingUSD, unit: "USD"))" }
            let amounts = [freePart, paidPart].compactMap { $0 }.joined(separator: " + ")
            return "\(b.organizationName) (\(item.label)) : \(amounts)"
        }
        let diag = CollectorDiagnostic(
            id: "x-developer-web",
            name: "X Developer Console",
            status: .ok,
            snapshotCount: billings.count,
            durationMs: elapsedMs(since: start),
            message: summaries.joined(separator: " · "),
            checkedAt: now
        )
        return (billings, [diag])
    }

    private func collectGeminiAPI(settings: AppSettings, secrets: ResolvedSecrets, home: String, now: Date) async -> ([AccountSnapshot], [CachedPlatformBilling], [CollectorDiagnostic]) {
        let key = secrets.gemini?.trimmingCharacters(in: .whitespacesAndNewlines)
        let probe = settings.geminiAPI.probeCommand?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (key?.isEmpty == false) || (probe?.isEmpty == false) else { return ([], [], []) }

        let start = Date()
        var snapshots: [AccountSnapshot] = []
        var billings: [CachedPlatformBilling] = []
        var message = ""
        var status: DiagnosticStatus = .empty

        if let probe, !probe.isEmpty {
            let res = await runner.runShell(probe, timeout: 8, currentDirectory: home)
            if let snap = CustomProbeParser.parse(data: Data(res.stdout.utf8), accountID: ProviderKind.geminiAPI.accountID, provider: .geminiAPI, displayName: ProviderKind.geminiAPI.displayName, now: now, defaultKind: .monthly) {
                snapshots.append(snap)
                status = .ok
                message = "Sonde Gemini API lue."
            }
        }

        if let key, !key.isEmpty, let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models") {
            let resp = await http.get(url: url, headers: ["x-goog-api-key": key, "accept": "application/json"], timeout: 12)
            if let err = resp.error {
                status = .error; message = "API Gemini injoignable : \(err)"
            } else if GeminiAPIParser.isInvalidKey(status: resp.status, body: resp.body) || !(200..<300).contains(resp.status) {
                status = .error; message = "Clé API Gemini refusée (HTTP \(resp.status))."
            } else {
                let count = GeminiAPIParser.generativeModelCount(from: resp.body)
                var windows: [QuotaWindow] = []
                if let rpm = RateLimitHeaderParser.requestWindow(headers: resp.headers, now: now) { windows.append(rpm) }
                if let tpm = RateLimitHeaderParser.tokenWindow(headers: resp.headers, now: now) { windows.append(tpm) }
                let countText = count.map { "\($0) modèles génératifs" } ?? "modèles disponibles"
                let tier = GeminiAPIParser.tierLabel(settings.geminiAPITier)
                snapshots.append(AccountSnapshot(
                    accountID: ProviderKind.geminiAPI.accountID,
                    provider: .geminiAPI,
                    displayName: ProviderKind.geminiAPI.displayName,
                    capturedAt: now,
                    source: AIMSource.geminiAPI,
                    windows: windows,
                    planLabel: tier,
                    note: "Clé valide · \(countText). Google AI Studio n'expose pas la conso en API.",
                    launchCLI: "gemini"
                ))
                let paidBal = settings.geminiPaidAPI.purchasedBalanceUSD ?? settings.geminiPaidAPI.manualBalance
                billings.append(CachedPlatformBilling(
                    orgID: "gemini-paid",
                    organizationName: "Google Gemini API",
                    accountEmail: "Clé active · \(countText) (\(tier))",
                    capturedAt: now,
                    source: AIMSource.geminiAPI,
                    promotionalCredit: nil,
                    purchasedCredit: paidBal.map { PurchasedCreditInfo(remainingUSD: $0) },
                    totalBalanceUSD: paidBal,
                    monthlySpendUSD: settings.geminiPaidAPI.manualSpend
                ))
                status = .ok; message = "Clé valide · \(countText) (\(tier))."
            }
        }

        return (snapshots, billings, [CollectorDiagnostic(id: "gemini-api", name: "API Gemini", status: status, snapshotCount: max(snapshots.count, billings.count), durationMs: elapsedMs(since: start), message: message.isEmpty ? "Vérifiée." : message, checkedAt: now)])
    }

    private func collectElevenLabs(secrets: ResolvedSecrets, now: Date) async -> ([AccountSnapshot], [CollectorDiagnostic]) {
        guard let key = secrets.elevenLabs?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            return ([], [])
        }
        let start = Date()
        guard let url = URL(string: "https://api.elevenlabs.io/v1/user/subscription") else { return ([], []) }
        let resp = await http.get(url: url, headers: ["xi-api-key": key, "accept": "application/json"], timeout: 12)
        let ms = elapsedMs(since: start)

        if let err = resp.error {
            return ([], [CollectorDiagnostic(id: "elevenlabs", name: "API ElevenLabs", status: .error, snapshotCount: 0, durationMs: ms, message: "API ElevenLabs injoignable : \(err)", checkedAt: now)])
        }
        if resp.status == 401 || resp.status == 403 {
            return ([], [CollectorDiagnostic(id: "elevenlabs", name: "API ElevenLabs", status: .error, snapshotCount: 0, durationMs: ms, message: "Clé API ElevenLabs refusée (HTTP \(resp.status)).", checkedAt: now)])
        }
        guard (200..<300).contains(resp.status),
              let snap = ElevenLabsAPIParser.parseSnapshot(resp.body, now: now),
              let sub = ElevenLabsAPIParser.parseSubscription(resp.body) else {
            return ([], [CollectorDiagnostic(id: "elevenlabs", name: "API ElevenLabs", status: .empty, snapshotCount: 0, durationMs: ms, message: "Réponse /v1/user/subscription illisible (HTTP \(resp.status)).", checkedAt: now)])
        }
        let plan = AIMFormat.planDisplayName(sub.tier) ?? sub.tier?.capitalized ?? "Actif"
        let rem = AIMFormat.amount(sub.remainingCharacters, unit: nil)
        let lim = AIMFormat.amount(sub.characterLimit, unit: "crédits")
        let resetText = sub.resetsAt.map { " · reset le \(AIMFormat.shortDate($0))" } ?? ""
        return (
            [snap],
            [CollectorDiagnostic(id: "elevenlabs", name: "API ElevenLabs", status: .ok, snapshotCount: 1, durationMs: ms, message: "Plan \(plan) · \(rem) / \(lim) restants\(resetText).", checkedAt: now)]
        )
    }

    private func collectMammouth(settings: AppSettings, secrets: ResolvedSecrets, home: String, now: Date) async -> ([AccountSnapshot], [CollectorDiagnostic]) {
        let key = secrets.mammouth?.trimmingCharacters(in: .whitespacesAndNewlines)
        let probe = settings.mammouth.probeCommand?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (key?.isEmpty == false) || (probe?.isEmpty == false) else { return ([], []) }

        let start = Date()
        var snapshots: [AccountSnapshot] = []
        var modelCount: Int?
        var status: DiagnosticStatus = .empty
        var message = ""

        if let probe, !probe.isEmpty {
            let res = await runner.runShell(probe, timeout: 8, currentDirectory: home)
            if var snap = CustomProbeParser.parse(data: Data(res.stdout.utf8), accountID: ProviderKind.mammouth.accountID, provider: .mammouth, displayName: ProviderKind.mammouth.displayName, now: now, defaultKind: .monthly) {
                snap.planLabel = settings.mammouth.planName
                snap.launchURL = "https://mammouth.ai/app"
                snapshots.append(snap)
                status = .ok; message = "Sonde Mammouth lue."
            } else {
                status = .error; message = "Sonde Mammouth illisible."
            }
        }

        if let key, !key.isEmpty, let url = URL(string: "https://api.mammouth.ai/v1/models") {
            let resp = await http.get(url: url, headers: ["Authorization": "Bearer \(key)", "accept": "application/json"], timeout: 12)
            if let err = resp.error {
                status = .error; message = "API Mammouth injoignable : \(err)"
            } else if resp.status == 401 || resp.status == 403 {
                status = .error; message = "Clé API Mammouth refusée (HTTP \(resp.status))."
            } else if (200..<300).contains(resp.status) {
                modelCount = MammouthAPIParser.modelCount(from: resp.body)
                status = .ok
                message = modelCount.map { "Clé Mammouth active · \($0) modèles." } ?? "Clé Mammouth active."
                if snapshots.isEmpty, let snap = ManualSnapshotBuilder.mammouth(config: settings.mammouth, apiModelCount: modelCount, now: now) {
                    snapshots.append(snap)
                }
            }
        }

        return (snapshots, [CollectorDiagnostic(id: "mammouth", name: "Mammouth AI", status: status, snapshotCount: snapshots.count, durationMs: elapsedMs(since: start), message: message.isEmpty ? "Vérifié." : message, checkedAt: now)])
    }

    private func collectProbes(settings: AppSettings, home: String, now: Date) async -> ([AccountSnapshot], [CollectorDiagnostic]) {
        var snapshots: [AccountSnapshot] = []
        var diagnostics: [CollectorDiagnostic] = []

        if settings.geminiOpenClaw.enabled,
           let cmd = settings.geminiOpenClaw.probeCommand?.trimmingCharacters(in: .whitespacesAndNewlines), !cmd.isEmpty {
            let start = Date()
            let res = await runner.runShell(cmd, timeout: 12, currentDirectory: home)
            let rawData = Data(res.stdout.utf8)
            var parsedSnaps = OpenClawUsageParser.parseAll(
                data: rawData,
                now: now,
                defaultGoogleKind: settings.geminiOpenClaw.windowKind,
                googleValidUntil: settings.geminiOpenClaw.validUntil
            )
            if parsedSnaps.isEmpty,
               let fallback = CustomProbeParser.parse(
                data: rawData,
                accountID: ProviderKind.geminiOpenClaw.accountID,
                provider: .geminiOpenClaw,
                displayName: ProviderKind.geminiOpenClaw.displayName,
                now: now,
                defaultKind: settings.geminiOpenClaw.windowKind,
                validUntil: settings.geminiOpenClaw.validUntil
               ) {
                parsedSnaps = [fallback]
            }

            if !parsedSnaps.isEmpty {
                let customNote = settings.geminiOpenClaw.note?.trimmingCharacters(in: .whitespacesAndNewlines)
                for idx in parsedSnaps.indices {
                    if parsedSnaps[idx].provider == .geminiOpenClaw, let customNote, !customNote.isEmpty {
                        if let liveNote = parsedSnaps[idx].note, !liveNote.isEmpty {
                            parsedSnaps[idx].note = "\(liveNote) · \(customNote)"
                        } else {
                            parsedSnaps[idx].note = customNote
                        }
                    }
                }
                let summaryParts = parsedSnaps.compactMap { snap -> String? in
                    guard let rem = snap.windows.first?.remainingPercent else { return snap.displayName }
                    return "\(snap.displayName) \(AIMFormat.percent(rem))"
                }
                snapshots.append(contentsOf: parsedSnaps)
                diagnostics.append(CollectorDiagnostic(
                    id: "probe-openclaw",
                    name: "OpenClaw",
                    status: .ok,
                    snapshotCount: parsedSnaps.count,
                    durationMs: elapsedMs(since: start),
                    message: summaryParts.isEmpty ? "Quotas OpenClaw lus." : summaryParts.joined(separator: " · "),
                    checkedAt: now
                ))
            } else {
                let errDetail = res.timedOut ? "Délai dépassé (12 s)." : "Sonde OpenClaw illisible."
                diagnostics.append(CollectorDiagnostic(id: "probe-openclaw", name: "OpenClaw", status: .error, snapshotCount: 0, durationMs: elapsedMs(since: start), message: errDetail, checkedAt: now))
            }
        }

        if let cmd = settings.geminiMonthly.probeCommand?.trimmingCharacters(in: .whitespacesAndNewlines), !cmd.isEmpty {
            let start = Date()
            let res = await runner.runShell(cmd, timeout: 8, currentDirectory: home)
            if var snap = CustomProbeParser.parse(
                data: Data(res.stdout.utf8),
                accountID: ProviderKind.geminiMonthlyCredits.accountID,
                provider: .geminiMonthlyCredits,
                displayName: ProviderKind.geminiMonthlyCredits.displayName,
                now: now,
                defaultKind: .monthly
            ) {
                snap.note = "Cycle mensuel lu par sonde."
                snapshots.append(snap)
                diagnostics.append(CollectorDiagnostic(id: "probe-gemini-monthly", name: "Sonde Crédits Gemini", status: .ok, snapshotCount: 1, durationMs: elapsedMs(since: start), message: "Sonde lue.", checkedAt: now))
            } else {
                diagnostics.append(CollectorDiagnostic(id: "probe-gemini-monthly", name: "Sonde Crédits Gemini", status: .error, snapshotCount: 0, durationMs: elapsedMs(since: start), message: "Sonde illisible.", checkedAt: now))
            }
        }

        for offer in settings.customOffers {
            guard let cmd = offer.probeCommand?.trimmingCharacters(in: .whitespacesAndNewlines), !cmd.isEmpty else { continue }
            let start = Date()
            let res = await runner.runShell(cmd, timeout: 8, currentDirectory: home)
            if var snap = CustomProbeParser.parse(data: Data(res.stdout.utf8), accountID: "custom:\(offer.id)", provider: .custom, displayName: offer.name, now: now, defaultKind: offer.windowKind) {
                snap.launchCLI = offer.launchCLI
                snap.launchURL = offer.webURL
                snap.note = offer.note
                snapshots.append(snap)
                diagnostics.append(CollectorDiagnostic(id: "probe-custom-\(offer.id)", name: "Sonde · \(offer.name)", status: .ok, snapshotCount: 1, durationMs: elapsedMs(since: start), message: "Sonde lue.", checkedAt: now))
            } else {
                diagnostics.append(CollectorDiagnostic(id: "probe-custom-\(offer.id)", name: "Sonde · \(offer.name)", status: .error, snapshotCount: 0, durationMs: elapsedMs(since: start), message: "Sonde illisible.", checkedAt: now))
            }
        }
        return (snapshots, diagnostics)
    }

    // MARK: - Filesystem Helpers

    private func newestJSONLFiles(in rootPath: String, limit: Int) -> [(String, Date)] {
        let rootURL = URL(fileURLWithPath: rootPath)
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var found: [(String, Date)] = []
        while let url = enumerator.nextObject() as? URL {
            guard url.pathExtension.lowercased() == "jsonl" else { continue }
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            found.append((url.path, values?.contentModificationDate ?? .distantPast))
        }
        return Array(found.sorted { $0.1 > $1.1 }.prefix(limit))
    }

    private func readTailUTF8(path: String, maxBytes: UInt64) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let size = handle.seekToEndOfFile()
        let start = size > maxBytes ? size - maxBytes : 0
        handle.seek(toFileOffset: start)
        let data = handle.readDataToEndOfFile()
        guard !data.isEmpty else { return nil }
        var text = String(decoding: data, as: UTF8.self)
        if start > 0, let newline = text.firstIndex(of: "\n") {
            text = String(text[text.index(after: newline)...])
        }
        return text
    }

    private func elapsedMs(since start: Date) -> Int {
        Int((Date().timeIntervalSince(start) * 1000).rounded())
    }
}

// MARK: - Manual & Profile Overlay Snapshots

public enum ManualSnapshots {
    public static func build(settings: AppSettings, home: String, now: Date, existing: [AccountSnapshot]) -> [AccountSnapshot] {
        var out: [AccountSnapshot] = []

        // Every Anthropic profile gets its 200 $/mois API credits + Essai Claude Duet merged alongside live quotas
        for profile in settings.anthropicProfiles {
            let liveWindows = existing.filter { $0.accountID == profile.id }.flatMap(\.windows)
            let extras = ManualSnapshotBuilder.anthropicProfileExtras(profile: profile, existingWindows: liveWindows, now: now, home: home)
            if !extras.windows.isEmpty || !extras.validities.isEmpty {
                out.append(extras)
            }
        }

        // Gemini · OpenClaw (always visible if enabled, unless a probe already filled it)
        if !existing.contains(where: { $0.accountID == ProviderKind.geminiOpenClaw.accountID }),
           let claw = ManualSnapshotBuilder.openClaw(config: settings.geminiOpenClaw, now: now) {
            out.append(claw)
        }

        // API Gemini · 100 $/mois
        if !hasBudgetSignal(existing, accountID: ProviderKind.geminiAPI.accountID),
           let geminiAPI = ManualSnapshotBuilder.monthlyBudget(
            provider: .geminiAPI,
            label: "API \(Int(settings.geminiAPI.monthlyLimit ?? 100)) $/mois",
            config: settings.geminiAPI,
            now: now,
            note: "Crédits API Gemini (\(GeminiAPIParser.tierLabel(settings.geminiAPITier))). Ajustable avec −10 / +10 ou le crayon."
           ) {
            out.append(geminiAPI)
        }

        // Crédits mensuels Gemini (only if configured)
        if !hasBudgetSignal(existing, accountID: ProviderKind.geminiMonthlyCredits.accountID),
           let monthly = ManualSnapshotBuilder.monthlyBudget(
            provider: .geminiMonthlyCredits,
            label: "Mensuel",
            config: settings.geminiMonthly,
            now: now,
            note: "Cycle mensuel Google AI Pro / Ultra."
           ) {
            out.append(monthly)
        }

        // Mammouth AI (visible when enabled in Settings or when API key / probe responded)
        if !existing.contains(where: { $0.accountID == ProviderKind.mammouth.accountID }),
           let mam = ManualSnapshotBuilder.mammouth(config: settings.mammouth, now: now) {
            out.append(mam)
        }

        for offer in settings.customOffers {
            let id = "custom:\(offer.id)"
            if existing.contains(where: { $0.accountID == id && $0.source == AIMSource.probe }) { continue }
            if let snap = ManualSnapshotBuilder.customOffer(offer, now: now) {
                out.append(snap)
            }
        }
        return out
    }

    private static func hasBudgetSignal(_ snapshots: [AccountSnapshot], accountID: String) -> Bool {
        snapshots.contains { snap in
            snap.accountID == accountID && snap.windows.contains { w in
                (w.kind == .monthly || w.kind == .balance) && (w.usedPercent != nil || w.balance != nil || w.usedAmount != nil)
            }
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
