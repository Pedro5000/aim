import Foundation

// MARK: - Loss risk

/// What happens to the unused part of a quota or credit if nothing changes before its deadline.
/// Ordered by how much it calls for action, from no usable data up to an imminent loss.
public enum LossRisk: String, Codable, Comparable, Sendable {
    case unknown
    case blocked
    case exhausted
    case onPace
    case available
    case likely
    case imminent

    /// Below this share of a quota, an approaching reset is not worth an alert.
    public static let meaningfulRemainingPercent = 5.0
    public static let imminentHorizon: TimeInterval = 24 * 3600

    private var rank: Int {
        switch self {
        case .unknown: return 0
        case .blocked: return 1
        case .exhausted: return 2
        case .onPace: return 3
        case .available: return 4
        case .likely: return 5
        case .imminent: return 6
        }
    }

    public static func < (lhs: LossRisk, rhs: LossRisk) -> Bool {
        lhs.rank < rhs.rank
    }

    /// Nothing left to use, or nothing reliable to act on.
    public var isInactive: Bool {
        self == .unknown || self == .blocked || self == .exhausted
    }

    public var isUrgent: Bool {
        self == .imminent || self == .likely
    }

    public var label: String {
        switch self {
        case .imminent: return "Urgent"
        case .likely: return "À utiliser bientôt"
        case .available: return "Disponible"
        case .onPace: return "Dans le rythme"
        case .exhausted: return "Épuisé"
        case .blocked: return "Bloqué"
        case .unknown: return "Inconnu"
        }
    }
}

extension WindowMetrics {
    /// Earliest moment the remaining balance stops being usable (reset or end of validity).
    public var lossDeadline: Date? {
        [resetsAt, validUntil].compactMap { $0 }.min()
    }

    /// Remaining share expected at this point of the cycle if consumption were perfectly regular.
    public var expectedRemainingPercent: Double? {
        guard !isExpired, !isBlockedByParent, kind != .trial, let elapsedPercent else { return nil }
        return max(0, 100 - elapsedPercent)
    }

    public func lossRisk(now: Date) -> LossRisk {
        if isBlockedByParent { return .blocked }
        guard hasSignal, !isExpired else { return .unknown }
        if isExhausted { return .exhausted }
        guard let remaining = remainingPercent else {
            return balanceText != nil ? .available : .unknown
        }

        let timeLeft = lossDeadline.map { $0.timeIntervalSince(now) }
        let duration = windowSeconds ?? kind.defaultDuration ?? LossRisk.imminentHorizon * 4
        let horizon = min(LossRisk.imminentHorizon, duration * 0.25)
        if let timeLeft, timeLeft > 0, timeLeft <= horizon, remaining >= LossRisk.meaningfulRemainingPercent {
            return .imminent
        }

        if isUnderUsed {
            let lateInCycle = (elapsedPercent ?? 0) >= 50 || (timeLeft.map { $0 <= 72 * 3600 } ?? false)
            return lateInCycle ? .likely : .available
        }
        guard kind != .trial, let used = usedPercent, let elapsed = elapsedPercent else { return .available }
        return used + 5 >= elapsed ? .onPace : .available
    }

    /// Status wording; distinguishes a quota consumed faster than the cycle from one on pace.
    public func riskLabel(now: Date) -> String {
        let risk = lossRisk(now: now)
        if risk == .onPace, let used = usedPercent, let elapsed = elapsedPercent, used > elapsed + 8 {
            return "Rythme soutenu"
        }
        return risk.label
    }
}

extension AccountReport {
    /// The window that drives the account status: the weekly quota for Claude profiles,
    /// otherwise the primary window that calls the most for action.
    public func riskWindow(now: Date) -> WindowMetrics? {
        if provider == .claudeProfile { return currentWeekly }
        let primaries = windows.filter {
            $0.hasSignal && !$0.isBlockedByParent
                && ($0.kind == .weekly || $0.kind == .daily || $0.kind == .monthly || $0.kind == .session)
        }
        guard !primaries.isEmpty else { return headline ?? windows.first(where: \.hasSignal) }
        return primaries.max { a, b in
            let ra = a.lossRisk(now: now), rb = b.lossRisk(now: now)
            if ra != rb { return ra < rb }
            return (a.lossDeadline ?? .distantFuture) > (b.lossDeadline ?? .distantFuture)
        }
    }

    public func lossRisk(now: Date) -> LossRisk {
        if isClaudeWeeklyUnknown { return .unknown }
        if isExhausted { return .exhausted }
        return riskWindow(now: now)?.lossRisk(now: now) ?? .unknown
    }
}

// MARK: - What to use now

public struct UsageAction: Equatable, Sendable, Identifiable {
    public enum Target: Equatable, Sendable {
        case launch(accountID: String)
        case openDuet(accountID: String)
        case openAPICredits(orgID: String)
    }

    public var id: String
    public var family: ProviderFamily
    public var risk: LossRisk
    public var statusLabel: String
    public var title: String
    public var resource: String
    public var amount: String
    public var notes: [String]
    public var deadline: Date?
    public var deadlineIsEstimated: Bool
    public var target: Target
    public var opportunityID: String?
    public var taskTitle: String?
    /// Remaining share or amount, used to order rows of the same urgency.
    public var weight: Double

    public init(
        id: String,
        family: ProviderFamily,
        risk: LossRisk,
        statusLabel: String? = nil,
        title: String,
        resource: String,
        amount: String,
        notes: [String] = [],
        deadline: Date?,
        deadlineIsEstimated: Bool = false,
        target: Target,
        opportunityID: String? = nil,
        taskTitle: String? = nil,
        weight: Double
    ) {
        self.id = id
        self.family = family
        self.risk = risk
        self.statusLabel = statusLabel ?? risk.label
        self.title = title
        self.resource = resource
        self.amount = amount
        self.notes = notes
        self.deadline = deadline
        self.deadlineIsEstimated = deadlineIsEstimated
        self.target = target
        self.opportunityID = opportunityID
        self.taskTitle = taskTitle
        self.weight = weight
    }
}

public enum UsageActionEngine {
    /// A quota that is neither at risk nor nearly gone is listed once this much of it is left.
    public static let availableThresholdPercent = 25.0
    /// Offered API credits take longer to spend than a quota, so they surface at least a week ahead.
    public static let minimumCreditHorizonDays = 7

    public static func actions(in state: DashboardState, family: ProviderFamily? = nil, now: Date) -> [UsageAction] {
        let all = actions(
            accounts: state.activeAccounts,
            pools: state.promotionalPools,
            opportunities: state.opportunities,
            expiryWarningDays: state.settings.expiryWarningDays,
            now: now
        )
        guard let family else { return all }
        return all.filter { $0.family == family }
    }

    public static func actions(
        accounts: [AccountReport],
        pools: [APICreditPoolReport],
        opportunities: [PassiveOpportunity],
        expiryWarningDays: Int,
        now: Date
    ) -> [UsageAction] {
        let warning = Double(max(1, expiryWarningDays)) * 86_400
        let creditWarning = Double(max(expiryWarningDays, minimumCreditHorizonDays)) * 86_400
        var out: [UsageAction] = []

        for account in accounts where account.hasSignal {
            // API-billed accounts are covered by their credit pool.
            switch account.provider {
            case .xaiAPI, .openaiAPI, .geminiAPI, .anthropicAPI: continue
            default: break
            }
            guard account.launchCLI != nil || account.launchURL != nil else { continue }

            if let action = quotaAction(for: account, opportunities: opportunities, now: now) {
                out.append(action)
            }
            if account.provider == .claudeProfile, let action = duetAction(for: account, warning: warning, now: now) {
                out.append(action)
            }
        }

        for pool in pools where pool.billingKind == .promotional {
            guard let promo = pool.promotionalCredit, promo.remainingUSD >= 1,
                  let expiry = promo.expiresAt else { continue }
            let timeLeft = expiry.timeIntervalSince(now)
            guard timeLeft > 0, timeLeft <= creditWarning else { continue }
            let family = ProviderFamily.allCases.first { $0.matches(poolFamily: pool.providerFamily) } ?? .other
            out.append(UsageAction(
                id: "pool:\(pool.orgID)",
                family: family,
                risk: timeLeft <= LossRisk.imminentHorizon ? .imminent : .likely,
                title: pool.displayName,
                resource: "Crédits API offerts",
                amount: AIMFormat.amount(promo.remainingUSD, unit: "USD"),
                deadline: expiry,
                deadlineIsEstimated: promo.isEstimated,
                target: .openAPICredits(orgID: pool.orgID),
                weight: promo.remainingUSD
            ))
        }

        return out.sorted { a, b in
            if a.risk != b.risk { return a.risk > b.risk }
            if a.risk.isUrgent {
                let da = a.deadline ?? .distantFuture, db = b.deadline ?? .distantFuture
                if da != db { return da < db }
            }
            if a.weight != b.weight { return a.weight > b.weight }
            return a.title < b.title
        }
    }

    private static func quotaAction(
        for account: AccountReport,
        opportunities: [PassiveOpportunity],
        now: Date
    ) -> UsageAction? {
        guard !account.isClaudeWeeklyUnknown, !account.isExhausted,
              let window = account.riskWindow(now: now),
              let remaining = window.remainingPercent else { return nil }
        let risk = window.lossRisk(now: now)
        switch risk {
        case .imminent, .likely: break
        case .available, .onPace: guard remaining >= availableThresholdPercent else { return nil }
        case .unknown, .blocked, .exhausted: return nil
        }

        var notes: [String] = []
        if account.provider == .claudeProfile,
           let scoped = account.windows.first(where: { $0.kind == .scopedWeekly && $0.hasSignal && !$0.isExpired }) {
            if scoped.isExhausted {
                notes.append("hors \(scoped.label)")
            } else if let scopedRemaining = scoped.remainingPercent {
                notes.append("\(scoped.label) \(AIMFormat.percent(scopedRemaining))")
            }
        }
        if let capturedAt = account.capturedAt, account.isStale || account.source == AIMSource.localClaude {
            notes.append("relevé \(AIMFormat.relativeAge(from: capturedAt, now: now))")
        }

        let opportunity = opportunities.first {
            $0.accountID == account.accountID && $0.windowLabel == window.label && $0.suggestion != nil
        }

        return UsageAction(
            id: "quota:\(account.accountID)|\(window.label)",
            family: account.provider.family,
            risk: risk,
            statusLabel: window.riskLabel(now: now),
            title: account.displayName,
            resource: window.label,
            amount: AIMFormat.percent(remaining),
            notes: notes,
            deadline: window.lossDeadline,
            target: .launch(accountID: account.accountID),
            opportunityID: opportunity?.id,
            taskTitle: opportunity?.suggestion?.title,
            weight: remaining
        )
    }

    private static func duetAction(for account: AccountReport, warning: TimeInterval, now: Date) -> UsageAction? {
        guard let duet = account.windows.first(where: { $0.kind == .trial && $0.hasSignal && !$0.isExpired }),
              let balance = duet.balanceText,
              let remaining = duet.remainingPercent, remaining >= 2 else { return nil }
        let deadline = duet.lossDeadline
        let timeLeft = deadline.map { $0.timeIntervalSince(now) }
        let risk: LossRisk
        if let timeLeft, timeLeft > 0, timeLeft <= LossRisk.imminentHorizon {
            risk = .imminent
        } else if let timeLeft, timeLeft > 0, timeLeft <= warning {
            risk = .likely
        } else {
            risk = .available
        }
        let amount = balance.components(separatedBy: " / ").first ?? balance
        return UsageAction(
            id: "duet:\(account.accountID)",
            family: account.provider.family,
            risk: risk,
            title: account.displayName,
            resource: "Claude Duet",
            amount: amount.hasSuffix("$") ? amount : "\(amount) $",
            deadline: deadline,
            target: .openDuet(accountID: account.accountID),
            weight: remaining
        )
    }
}

// MARK: - Unused quota at the end of each cycle

public struct CycleLoss: Equatable, Sendable, Identifiable {
    public var id: String { "\(accountID)|\(Int(cycleEnd.timeIntervalSince1970))" }
    public var accountID: String
    public var windowLabel: String
    public var cycleEnd: Date
    /// Last reliable reading before the reset; nil when no reading is close enough to the end.
    public var unusedPercent: Double?
    public var lastReadingAt: Date?

    public var isDocumented: Bool { unusedPercent != nil }
}

public struct AccountLossSummary: Equatable, Sendable, Identifiable {
    public var id: String { accountID }
    public var accountID: String
    public var accountName: String
    public var cycles: [CycleLoss]

    public var documentedCycles: [CycleLoss] { cycles.filter(\.isDocumented) }

    public var averageUnusedPercent: Double? {
        let values = documentedCycles.compactMap(\.unusedPercent)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }
}

public enum WasteLedger {
    /// A reading older than this before the reset says too little about what was left.
    public static let closingTolerance: TimeInterval = 12 * 3600

    public static func cycles(for account: AccountReport, now: Date, since: Date) -> [CycleLoss] {
        // Scoped sub-quotas are part of the weekly total and session windows are too short to matter.
        let samples = account.history.filter {
            ($0.windowKind == .weekly || $0.windowKind == .daily || $0.windowKind == .monthly)
                && $0.resetsAt != nil
        }
        let closed = samples
            .filter { sample in
                guard let end = sample.resetsAt else { return false }
                return end <= now && end >= since && sample.capturedAt <= end
            }
            .sorted { ($0.resetsAt ?? .distantPast) < ($1.resetsAt ?? .distantPast) }

        // Reported reset times drift by a few seconds or minutes between readings of the same cycle.
        var groups: [[UsageSample]] = []
        for sample in closed {
            if let anchor = groups.last?.first?.resetsAt, let end = sample.resetsAt,
               end.timeIntervalSince(anchor) <= 3 * 3600 {
                groups[groups.count - 1].append(sample)
            } else {
                groups.append([sample])
            }
        }

        return groups.compactMap { group -> CycleLoss? in
            guard let end = group.compactMap(\.resetsAt).max(),
                  let last = group.max(by: { $0.capturedAt < $1.capturedAt }) else { return nil }
            let reliable = end.timeIntervalSince(last.capturedAt) <= closingTolerance
            return CycleLoss(
                accountID: account.accountID,
                windowLabel: last.label,
                cycleEnd: end,
                unusedPercent: reliable ? QuotaMath.clampPercent(100 - last.usedPercent) : nil,
                lastReadingAt: last.capturedAt
            )
        }
    }

    public static func summary(accounts: [AccountReport], now: Date, days: Int = 30) -> [AccountLossSummary] {
        let since = now.addingTimeInterval(-Double(days) * 86_400)
        return accounts.compactMap { account in
            let cycles = cycles(for: account, now: now, since: since)
            guard !cycles.isEmpty else { return nil }
            return AccountLossSummary(accountID: account.accountID, accountName: account.displayName, cycles: cycles)
        }
        .sorted { ($0.averageUnusedPercent ?? -1) > ($1.averageUnusedPercent ?? -1) }
    }
}
