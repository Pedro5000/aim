import Foundation

public struct SurplusEngine: Sendable {
    public var minimumElapsedPercent: Double
    public var minimumSurplusPercent: Double
    public var rollingDays: Int

    public init(minimumElapsedPercent: Double = 20, minimumSurplusPercent: Double = 15, rollingDays: Int = 7) {
        self.minimumElapsedPercent = minimumElapsedPercent
        self.minimumSurplusPercent = minimumSurplusPercent
        self.rollingDays = max(2, rollingDays)
    }

    public func metrics(for window: QuotaWindow, now: Date) -> WindowMetrics {
        let normalized = QuotaMath.normalize(window)
        let used = normalized.usedPercent
        let remaining = normalized.remainingPercent
        let isExpired = normalized.resetsAt.map { $0 <= now } ?? false
        let elapsed = isExpired ? 100.0 : QuotaMath.elapsedPercent(window: normalized, now: now)

        var surplus: Double?
        var paceRatio: Double?
        var underUsed = false
        var summaryLine: String?

        if let used, let elapsed, !isExpired {
            surplus = max(0, elapsed - used)
            if elapsed >= 5 {
                paceRatio = used / elapsed
            }
            underUsed = elapsed >= minimumElapsedPercent && (elapsed - used) >= minimumSurplusPercent
            summaryLine = AIMFormat.surplusSummary(used: used, elapsed: elapsed)
        } else if isExpired, let used {
            summaryLine = "Fenêtre échue (\(AIMFormat.percent(used)) utilisés avant reset)"
        }

        let hasSignal = used != nil || normalized.balance != nil || normalized.usedAmount != nil
        let health = QuotaHealth.evaluate(usedPercent: used, elapsedPercent: elapsed, underUsed: underUsed, hasSignal: hasSignal)

        var balanceText: String?
        if let balance = normalized.balance {
            if let limit = normalized.limitAmount, limit > 0 {
                balanceText = "\(AIMFormat.amount(balance, unit: nil)) / \(AIMFormat.amount(limit, unit: normalized.unit))"
            } else {
                balanceText = AIMFormat.amount(balance, unit: normalized.unit)
            }
        } else if let usedAmount = normalized.usedAmount {
            if let limit = normalized.limitAmount, limit > 0 {
                balanceText = "\(AIMFormat.amount(usedAmount, unit: nil)) / \(AIMFormat.amount(limit, unit: normalized.unit)) consommés"
            } else {
                balanceText = "\(AIMFormat.amount(usedAmount, unit: normalized.unit)) consommés"
            }
        }

        return WindowMetrics(
            kind: normalized.kind,
            label: normalized.label,
            hasSignal: hasSignal,
            usedPercent: used,
            remainingPercent: remaining,
            elapsedPercent: elapsed,
            surplusPercent: surplus,
            paceRatio: paceRatio,
            isUnderUsed: underUsed,
            isExpired: isExpired,
            isBlockedByParent: false,
            blockedReason: nil,
            resetsAt: normalized.resetsAt,
            validUntil: normalized.validUntil,
            windowSeconds: normalized.windowSeconds ?? normalized.kind.defaultDuration,
            balanceText: balanceText,
            detail: normalized.detail,
            summaryLine: summaryLine,
            health: health
        )
    }

    /// Gates scoped sub-windows (such as Claude's `Fable` quota) against their parent `.weekly` window.
    /// When the parent weekly quota is exhausted, the scoped sub-quota cannot be consumed at all;
    /// when the parent has less remaining headroom than the scoped window, usable surplus is capped by the parent.
    public func applyParentGating(_ windows: [WindowMetrics]) -> [WindowMetrics] {
        guard let parentWeekly = windows.first(where: { $0.kind == .weekly && $0.hasSignal && !$0.isExpired }) else {
            return windows
        }
        let parentUsed = parentWeekly.usedPercent ?? 0
        let parentRemaining = parentWeekly.remainingPercent ?? max(0, 100 - parentUsed)
        let parentExhausted = parentUsed >= 99.5 || parentRemaining <= 0.5

        return windows.map { win in
            guard win.kind == .scopedWeekly && win.hasSignal else { return win }
            var copy = win
            if parentExhausted {
                copy.isBlockedByParent = true
                copy.blockedReason = "Bloqué par \(parentWeekly.label)"
                copy.isUnderUsed = false
                copy.surplusPercent = nil
                copy.health = .silent
                copy.summaryLine = "Inutilisable tant que \(parentWeekly.label) est épuisé"
                return copy
            }
            if win.isExhausted && !win.isExpired {
                copy.summaryLine = "Il reste \(AIMFormat.percent(parentRemaining)) hors \(win.label)"
                return copy
            }
            if let scopedRem = copy.remainingPercent, parentRemaining < scopedRem {
                if let rawSurplus = copy.surplusPercent {
                    let capped = min(rawSurplus, parentRemaining)
                    copy.surplusPercent = capped
                    let elapsed = copy.elapsedPercent ?? 0
                    copy.isUnderUsed = !copy.isExpired && elapsed >= minimumElapsedPercent && capped >= minimumSurplusPercent
                    copy.health = QuotaHealth.evaluate(usedPercent: copy.usedPercent, elapsedPercent: copy.elapsedPercent, underUsed: copy.isUnderUsed, hasSignal: copy.hasSignal)
                }
                // The two percentages may not share the same base, so the parent is shown as a limit rather than a converted figure.
                let capNote = "limité par \(parentWeekly.label) (\(AIMFormat.percent(parentRemaining)) restants)"
                if let existing = copy.summaryLine, !existing.isEmpty {
                    copy.summaryLine = "\(existing) · \(capNote)"
                } else {
                    copy.summaryLine = capNote
                }
            }
            return copy
        }
    }

    public func rollingStats(
        samples: [UsageSample],
        now: Date,
        paceUsed: Double?,
        paceElapsed: Double?,
        remainingPercent: Double? = nil,
        resetsAt: Date? = nil
    ) -> RollingStats? {
        let cutoff = now.addingTimeInterval(-Double(rollingDays) * 86_400)
        let ordered = samples
            .filter { $0.capturedAt >= cutoff && $0.capturedAt <= now.addingTimeInterval(60) }
            .sorted { $0.capturedAt < $1.capturedAt }
        guard ordered.count >= 2 else { return nil }

        var total = 0.0
        for index in 1..<ordered.count {
            let prev = ordered[index - 1].usedPercent
            let curr = ordered[index].usedPercent
            if curr + 0.5 < prev {
                total += max(0, curr)
            } else {
                total += max(0, curr - prev)
            }
        }

        let spanSeconds = ordered.last!.capturedAt.timeIntervalSince(ordered.first!.capturedAt)
        let observedDays = min(Double(rollingDays), max(1.0, spanSeconds / 86_400))
        let daily = total / observedDays

        var pace: Double?
        if let paceUsed, let paceElapsed, paceElapsed >= 5 {
            pace = paceUsed / paceElapsed
        }

        let spanLabel = observedDays < Double(rollingDays) - 0.5
            ? "\(AIMFormat.number(observedDays, digits: 1)) j observés"
            : "\(rollingDays) j"
        let pacePart = pace.map { " · \(AIMFormat.pace($0))" } ?? ""
        let summary = "Moy. (\(spanLabel)) : \(AIMFormat.number(daily, digits: 1)) % / j\(pacePart)"

        // Recent burn-rate ETA over the last 12h (only surfaced when projected to exhaust before reset)
        let recentCutoff = now.addingTimeInterval(-12 * 3600)
        let recent = ordered.filter { $0.capturedAt >= recentCutoff }
        var recentRatePerHour: Double?
        var etaHours: Double?
        if recent.count >= 2, let rem = remainingPercent, rem > 0.5 {
            var recentConsumed = 0.0
            for idx in 1..<recent.count {
                let prev = recent[idx - 1].usedPercent
                let curr = recent[idx].usedPercent
                if curr + 0.5 < prev {
                    recentConsumed += max(0, curr)
                } else {
                    recentConsumed += max(0, curr - prev)
                }
            }
            let recentHours = recent.last!.capturedAt.timeIntervalSince(recent.first!.capturedAt) / 3600.0
            if recentHours >= 0.25 && recentConsumed >= 1.5 {
                let rate = recentConsumed / recentHours
                recentRatePerHour = rate
                let projected = rem / rate
                let exhaustsBeforeReset: Bool = {
                    guard let resetsAt else { return true }
                    let secsToReset = resetsAt.timeIntervalSince(now)
                    return secsToReset > 0 && projected * 3600 < secsToReset * 0.92
                }()
                if projected <= 72 && exhaustsBeforeReset {
                    etaHours = projected
                }
            }
        }

        return RollingStats(
            configuredDays: rollingDays,
            observedDays: observedDays,
            sampleCount: ordered.count,
            totalConsumedPercent: total,
            averageDailyPercent: daily,
            paceRatio: pace,
            summary: summary,
            recentBurnRatePerHour: recentRatePerHour,
            estimatedHoursToExhaustion: etaHours
        )
    }

    public func rank(reports: [AccountReport], includeSessionWindows: Bool = true) -> [SurplusRank] {
        var ranks: [SurplusRank] = []
        var seenPools = Set<String>()

        // Rank per best usable window on each account (excluding parent-blocked sub-windows and paid API keys).
        for report in reports where report.hasSignal {
            if report.provider == .xaiAPI || report.provider == .openaiAPI { continue }
            let eligible = report.windows.filter { win in
                guard win.hasSignal && !win.isExpired && !win.isBlockedByParent else { return false }
                if !includeSessionWindows && win.kind == .session { return false }
                guard (win.surplusPercent ?? 0) >= 1 && win.kind != .rateLimit else { return false }
                if report.provider == .claudeProfile && (win.kind == .monthly || win.kind == .trial) {
                    return false
                }
                return true
            }
            let bestWindow = eligible.max { ($0.surplusPercent ?? 0) < ($1.surplusPercent ?? 0) }
            guard let best = bestWindow, let surplus = best.surplusPercent, surplus >= 1 else { continue }

            if let pool = report.sharesPoolID {
                guard seenPools.insert(pool).inserted else { continue }
                ranks.append(SurplusRank(
                    id: pool,
                    title: "Grok / X (pool partagé)",
                    accountIDs: [report.accountID],
                    surplusPercent: surplus,
                    remainingPercent: best.remainingPercent ?? 0,
                    windowLabel: best.label,
                    resetsAt: best.resetsAt,
                    summaryLine: best.summaryLine ?? "",
                    isUnderUsed: best.isUnderUsed
                ))
            } else {
                let title = best.kind == .scopedWeekly
                    ? "\(report.displayName) · \(best.label)"
                    : report.displayName
                ranks.append(SurplusRank(
                    id: "\(report.accountID)|\(best.label)",
                    title: title,
                    accountIDs: [report.accountID],
                    surplusPercent: surplus,
                    remainingPercent: best.remainingPercent ?? 0,
                    windowLabel: best.label,
                    resetsAt: best.resetsAt,
                    summaryLine: best.summaryLine ?? "",
                    isUnderUsed: best.isUnderUsed
                ))
            }
        }
        return ranks.sorted { a, b in
            if a.surplusPercent == b.surplusPercent { return a.title < b.title }
            return a.surplusPercent > b.surplusPercent
        }
    }
}

// MARK: - Timely Passive Opportunity Matcher

public enum OpportunityEngine {
    /// Identifies the best moments to launch passive tasks:
    /// 1. Quotas/credits/trials expiring or resetting soon with significant unused capacity.
    /// 2. Accounts with substantial under-used surplus right now.
    /// Pairs each opportunity with the highest-priority passive suggestion matching the provider & effort.
    public static func detect(
        reports: [AccountReport],
        validities: [ValidityNotice],
        suggestions: [Suggestion],
        expiryWarningDays: Int,
        includeSessionWindows: Bool = true,
        now: Date
    ) -> [PassiveOpportunity] {
        var opportunities: [PassiveOpportunity] = []
        let warningSeconds = Double(max(1, expiryWarningDays)) * 86_400
        // Pair user-defined tasks and live Studio Review tasks — never noisy auto-scanned git folders.
        let passivePool = suggestions
            .enumerated()
            .filter { $0.element.origin == "manual" || $0.element.origin == "studio-review" }
            .sorted { lhs, rhs in
                let a = lhs.element, b = rhs.element
                if a.isPassive != b.isPassive { return a.isPassive }
                if a.priority.rank != b.priority.rank { return a.priority.rank < b.priority.rank }
                let aManual = a.origin == "manual"
                let bManual = b.origin == "manual"
                if aManual != bManual { return aManual }
                if aManual { return a.title < b.title }
                return lhs.offset < rhs.offset
            }
            .map(\.element)

        // 1. Expiring trials, monthly API credits, or free reset credits within `expiryWarningDays`.
        for notice in validities {
            let remaining = notice.date.timeIntervalSince(now)
            guard remaining > 0 && remaining <= warningSeconds else { continue }
            guard notice.kind == .trialExpiry || notice.kind == .creditRenewal || notice.kind == .resetCreditExpiry else { continue }
            if isClaudeDuetValidity(notice) { continue }

            let account = reports.first(where: { $0.accountID == notice.accountID })
            guard account?.launchCLI != nil else { continue }
            let matched = bestSuggestion(for: account, desiredEffort: .large, from: passivePool)
            let urgency: OpportunityUrgency = remaining <= 48 * 3600 ? .high : .medium
            let remText = notice.remainingSummary ?? AIMFormat.validityCountdown(to: notice.date, now: now)
            let dayBucket = Int(notice.date.timeIntervalSince1970 / 86_400)

            opportunities.append(PassiveOpportunity(
                id: "validity:\(notice.id)",
                accountID: notice.accountID,
                accountName: notice.accountName,
                windowLabel: notice.title,
                urgency: urgency,
                headline: "\(notice.title) expire le \(AIMFormat.shortDate(notice.date)) (\(AIMFormat.validityCountdown(to: notice.date, now: now)))",
                deadline: notice.date,
                remainingSummary: remText,
                suggestion: matched,
                notificationKey: "validity|\(notice.id)|\(dayBucket)"
            ))
        }

        // 2. Active CLI quota windows with significant unused headroom before reset.
        for report in reports where report.hasSignal && report.launchCLI != nil {
            if report.provider == .xaiAPI || report.provider == .openaiAPI || report.provider == .geminiAPI { continue }
            for win in report.windows where win.hasSignal && !win.isExpired && !win.isBlockedByParent && win.kind != .rateLimit && win.kind != .balance {
                if !includeSessionWindows && win.kind == .session { continue }
                if report.provider == .claudeProfile && (win.kind == .monthly || win.kind == .trial) { continue }
                guard let rem = win.remainingPercent, rem >= 25 else { continue }
                let timeLeft = win.resetsAt.map { $0.timeIntervalSince(now) }
                let surplus = win.surplusPercent ?? 0

                let isUrgentSession = (win.kind == .session) && rem >= 40 && (timeLeft ?? 99_999) <= 2.5 * 3600
                let isUrgentWeekly = (win.kind == .weekly || win.kind == .scopedWeekly) && rem >= 30 && (timeLeft ?? 999_999) <= 48 * 3600
                let isBigSurplus = win.isUnderUsed && surplus >= 25

                guard isUrgentSession || isUrgentWeekly || isBigSurplus else { continue }

                let urgency: OpportunityUrgency
                if isUrgentWeekly && rem >= 50 {
                    urgency = .high
                } else if isUrgentSession || isUrgentWeekly || surplus >= 35 {
                    urgency = .medium
                } else {
                    urgency = .low
                }

                let desiredEffort: Effort = win.kind == .session ? .small : .large
                let matched = bestSuggestion(for: report, desiredEffort: desiredEffort, from: passivePool)
                let label = win.kind == .scopedWeekly ? "\(report.displayName) · \(win.label)" : "\(report.displayName) (\(win.label))"
                let resetPart = win.resetsAt.map { " · reset dans \(AIMFormat.countdown(to: $0, now: now))" } ?? ""
                let cycleStamp = win.resetsAt.map { Int($0.timeIntervalSince1970 / 3600) } ?? 0

                opportunities.append(PassiveOpportunity(
                    id: "window:\(report.accountID):\(win.label)",
                    accountID: report.accountID,
                    accountName: label,
                    windowLabel: win.label,
                    urgency: urgency,
                    headline: "\(AIMFormat.percent(rem)) restant\(resetPart)",
                    deadline: win.resetsAt,
                    remainingSummary: win.balanceText ?? "\(AIMFormat.percent(rem)) dispo",
                    suggestion: matched,
                    notificationKey: "window|\(report.accountID)|\(win.kind.rawValue)|\(cycleStamp)"
                ))
            }
        }

        // Deduplicate, sort by urgency then earliest deadline, and diversify suggestions across cards.
        var seen = Set<String>()
        var sorted = opportunities
            .filter { seen.insert($0.id).inserted }
            .sorted { a, b in
                if a.urgency != b.urgency { return a.urgency > b.urgency }
                return (a.deadline ?? .distantFuture) < (b.deadline ?? .distantFuture)
            }

        var usedSuggestionIDs = Set<String>()
        for idx in sorted.indices {
            let acc = reports.first(where: { $0.accountID == sorted[idx].accountID })
            let unusedPool = passivePool.filter { !usedSuggestionIDs.contains($0.id) }
            if let pick = bestSuggestion(for: acc, desiredEffort: .medium, from: unusedPool.isEmpty ? passivePool : unusedPool) {
                sorted[idx].suggestion = pick
                usedSuggestionIDs.insert(pick.id)
            }
        }
        return Array(sorted.prefix(8))
    }

    private static func bestSuggestion(
        for account: AccountReport?,
        desiredEffort: Effort,
        from pool: [Suggestion]
    ) -> Suggestion? {
        guard !pool.isEmpty else { return nil }
        let affinityMatches = pool.filter { suggestion in
            guard let account else { return true }
            return matches(affinity: suggestion.affinity, provider: account.provider)
        }
        let candidates = affinityMatches.isEmpty ? pool : affinityMatches
        return candidates.first(where: { $0.effort == desiredEffort }) ?? candidates.first
    }

    private static func isClaudeDuetValidity(_ notice: ValidityNotice) -> Bool {
        notice.id.hasSuffix("|duet-credit")
            || notice.id.hasSuffix("|duet-trial")
            || notice.id.hasSuffix("|duet")
            || notice.title.localizedCaseInsensitiveContains("duet")
            || notice.accountName.localizedCaseInsensitiveContains("duet")
    }

    static func matches(affinity: AccountAffinity, provider: ProviderKind) -> Bool {
        switch affinity {
        case .auto: return true
        case .claude: return provider == .claudeProfile || provider == .antigravityClaude
        case .gemini: return provider == .antigravityGemini || provider == .geminiWeb || provider == .geminiOpenClaw || provider == .geminiCLI || provider == .geminiMonthlyCredits
        case .codex: return provider == .chatgptCodex
        case .grok: return provider == .grok || provider == .grokExternal
        case .api: return provider == .anthropicAPI || provider == .geminiAPI || provider == .xaiAPI
        }
    }
}

// MARK: - Anti-Waste Autopilot Engine

public struct AutopilotCandidate: Equatable, Sendable, Identifiable {
    public var id: String { cycleKey }
    public var cycleKey: String
    public var account: AccountReport
    public var window: WindowMetrics
    public var task: ManualTask
    public var hoursUntilReset: Double
    public var remainingPercent: Double
    public var reason: String

    public init(
        cycleKey: String,
        account: AccountReport,
        window: WindowMetrics,
        task: ManualTask,
        hoursUntilReset: Double,
        remainingPercent: Double,
        reason: String
    ) {
        self.cycleKey = cycleKey
        self.account = account
        self.window = window
        self.task = task
        self.hoursUntilReset = hoursUntilReset
        self.remainingPercent = remainingPercent
        self.reason = reason
    }
}

public enum AutopilotEngine {
    /// Selects expiring weekly/monthly CLI quotas that have remaining capacity within the anti-waste window
    /// and pairs each eligible account with the highest-priority open task explicitly marked `autoLaunch == true`.
    public static func evaluate(
        reports: [AccountReport],
        tasks: [ManualTask],
        existingRuns: [AutopilotRunRecord],
        config: AutopilotConfig,
        now: Date
    ) -> [AutopilotCandidate] {
        guard config.enabled else { return [] }

        let taskCooldownSeconds: TimeInterval = 6 * 3600
        let eligibleTasks = tasks
            .filter { task in
                guard task.status == .open && task.autoLaunch else { return false }
                if let last = task.lastAutoLaunchedAt, now.timeIntervalSince(last) < taskCooldownSeconds {
                    return false
                }
                return true
            }
            .sorted { a, b in
                if a.priority.rank != b.priority.rank { return a.priority.rank < b.priority.rank }
                return a.createdAt < b.createdAt
            }
        guard !eligibleTasks.isEmpty else { return [] }

        let maxSeconds = max(1, config.triggerHoursBeforeReset) * 3600
        let minRemaining = config.minimumRemainingPercent

        struct TriggeredWindow {
            var account: AccountReport
            var window: WindowMetrics
            var cycleKey: String
            var hoursUntilReset: Double
            var remainingPercent: Double
        }

        var triggered: [TriggeredWindow] = []
        for report in reports where report.hasSignal {
            if report.provider == .claudeProfile && (report.source == AIMSource.localClaude || report.isClaudeWeeklyUnknown) { continue }
            // Only accounts that can actually launch an interactive CLI session in a terminal tab.
            if report.provider == .xaiAPI || report.provider == .openaiAPI || report.provider == .anthropicAPI { continue }
            guard let cli = report.launchCLI, LaunchSafety.isSafeExecutable(cli), cli != "zsh" else { continue }

            let candidateWindows = report.windows.filter { win in
                guard win.hasSignal && !win.isExpired && !win.isBlockedByParent else { return false }
                guard win.kind == .weekly || win.kind == .scopedWeekly || win.kind == .monthly else { return false }
                if report.provider == .claudeProfile && win.kind == .monthly { return false }
                guard let rem = win.remainingPercent, rem >= minRemaining else { return false }
                guard let resetsAt = win.resetsAt else { return false }
                let timeLeft = resetsAt.timeIntervalSince(now)
                return timeLeft > 0 && timeLeft <= maxSeconds
            }

            // Pick the most urgent (earliest reset) qualifying window on this account.
            guard let best = candidateWindows.min(by: { ($0.resetsAt ?? .distantFuture) < ($1.resetsAt ?? .distantFuture) }),
                  let resetsAt = best.resetsAt,
                  let rem = best.remainingPercent else { continue }

            let cycleStamp = Int(resetsAt.timeIntervalSince1970 / 3600)
            let cycleKey = "\(report.accountID)|\(best.kind.rawValue)|\(cycleStamp)"

            let priorCount = existingRuns.filter { run in
                guard run.cycleKey == cycleKey else { return false }
                return run.succeeded || now.timeIntervalSince(run.launchedAt) < 3600
            }.count
            guard priorCount < config.maxLaunchesPerCycle else { continue }

            triggered.append(TriggeredWindow(
                account: report,
                window: best,
                cycleKey: cycleKey,
                hoursUntilReset: resetsAt.timeIntervalSince(now) / 3600.0,
                remainingPercent: rem
            ))
        }

        triggered.sort { a, b in
            if abs(a.hoursUntilReset - b.hoursUntilReset) > 0.05 {
                return a.hoursUntilReset < b.hoursUntilReset
            }
            return a.remainingPercent > b.remainingPercent
        }

        var usedTaskIDs = Set<String>()
        var results: [AutopilotCandidate] = []
        for item in triggered {
            guard let picked = eligibleTasks.first(where: { task in
                !usedTaskIDs.contains(task.id) && OpportunityEngine.matches(affinity: task.affinity, provider: item.account.provider)
            }) else {
                continue
            }
            usedTaskIDs.insert(picked.id)
            let countdown = item.window.resetsAt.map { AIMFormat.countdown(to: $0, now: now) } ?? ""
            let reason = "\(item.account.displayName) (\(item.window.label)) : \(AIMFormat.percent(item.remainingPercent)) restant · reset dans \(countdown)"
            results.append(AutopilotCandidate(
                cycleKey: item.cycleKey,
                account: item.account,
                window: item.window,
                task: picked,
                hoursUntilReset: item.hoursUntilReset,
                remainingPercent: item.remainingPercent,
                reason: reason
            ))
        }
        return results
    }
}
