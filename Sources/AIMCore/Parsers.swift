import Foundation

public enum AIMSource {
    public static let codexbar = "codexbar"
    public static let codexbarWeb = "codexbar-web"
    public static let codexbarCLI = "codexbar-cli"
    public static let codexbarPlatform = "codexbar-platform"
    public static let codexbarGoogleDev = "codexbar-googledev"
    public static let agy = "agy"
    public static let grok = "grok"
    public static let localCodex = "local-codex"
    public static let localClaude = "local-claude"
    public static let anthropicAPI = "anthropic-api"
    public static let openaiAPI = "openai-api"
    public static let openaiPlatformWeb = "openai-platform-web"
    public static let xaiAPI = "xai-api"
    public static let xDeveloperWeb = "x-developer-web"
    public static let geminiAPI = "gemini-api"
    public static let elevenLabsAPI = "elevenlabs-api"
    public static let mammouth = "mammouth"
    public static let openClaw = "openclaw"
    public static let probe = "probe"
    public static let manual = "manual"
    public static let demo = "demo"
}

public enum SourcePriority {
    public static func rank(_ source: String) -> Int {
        switch source {
        case AIMSource.probe, AIMSource.openClaw: return 95
        case AIMSource.codexbarWeb, AIMSource.codexbarCLI, AIMSource.codexbar, AIMSource.codexbarPlatform, AIMSource.codexbarGoogleDev, AIMSource.openaiPlatformWeb, AIMSource.xDeveloperWeb: return 90
        case AIMSource.anthropicAPI, AIMSource.openaiAPI, AIMSource.xaiAPI, AIMSource.geminiAPI, AIMSource.elevenLabsAPI, AIMSource.mammouth: return 85
        case AIMSource.agy, AIMSource.grok: return 80
        case AIMSource.localCodex, AIMSource.localClaude: return 60
        case AIMSource.manual: return 40
        case AIMSource.demo: return 0
        default: return 30
        }
    }
}

public enum SnapshotMerge {
    public static func merge(_ snapshots: [AccountSnapshot]) -> [AccountSnapshot] {
        let ordered = snapshots.sorted { a, b in
            let ra = SourcePriority.rank(a.source)
            let rb = SourcePriority.rank(b.source)
            if ra == rb { return a.capturedAt > b.capturedAt }
            return ra > rb
        }
        var result: [String: AccountSnapshot] = [:]
        var seenWindows: [String: Set<String>] = [:]
        var seenValidities: [String: Set<String>] = [:]
        var orderKeys: [String] = []

        for snapshot in ordered {
            let key = snapshot.accountID
            if result[key] == nil {
                result[key] = snapshot
                seenWindows[key] = Set(snapshot.windows.map(windowKey))
                seenValidities[key] = Set(snapshot.validities.map(\.id))
                orderKeys.append(key)
                continue
            }
            var existing = result[key]!
            var wKeys = seenWindows[key] ?? []
            for window in snapshot.windows {
                let wk = windowKey(window)
                if wKeys.contains(wk) { continue }
                // A billing refresh must not change the age or source of a subscription reading.
                if snapshot.provider == .claudeProfile && window.kind == .weekly {
                    existing.source = snapshot.source
                    existing.capturedAt = snapshot.capturedAt
                }
                existing.windows.append(window)
                wKeys.insert(wk)
            }
            var vKeys = seenValidities[key] ?? []
            for v in snapshot.validities {
                if vKeys.insert(v.id).inserted {
                    existing.validities.append(v)
                }
            }
            if existing.planLabel == nil { existing.planLabel = snapshot.planLabel }
            if existing.accountEmail == nil { existing.accountEmail = snapshot.accountEmail }
            if existing.note == nil { existing.note = snapshot.note }
            if existing.launchCLI == nil { existing.launchCLI = snapshot.launchCLI }
            if existing.launchURL == nil { existing.launchURL = snapshot.launchURL }
            if existing.launchEnvOverrides.isEmpty { existing.launchEnvOverrides = snapshot.launchEnvOverrides }
            result[key] = existing
            seenWindows[key] = wKeys
            seenValidities[key] = vKeys
        }
        return orderKeys.compactMap { result[$0] }
    }

    private static func windowKey(_ window: QuotaWindow) -> String {
        switch window.kind {
        case .other, .balance, .rateLimit, .scopedWeekly, .monthly, .trial:
            return window.kind.rawValue + "|" + window.label
        default:
            return window.kind.rawValue
        }
    }
}

// MARK: - Window Builder

enum WindowFactory {
    static func fromObject(
        _ object: JSONValue,
        fallbackKind: WindowKind? = nil,
        labelOverride: String? = nil
    ) -> QuotaWindow? {
        var used = JSONWalk.firstNumber(object, keys: ["usedPercent", "used_percent", "usedPct", "used_pct", "percentUsed"])
        var remaining = JSONWalk.firstNumber(object, keys: ["remainingPercent", "remaining_percent", "remainingPct", "remaining_pct", "leftPercent"])

        if remaining == nil, let frac = JSONWalk.firstNumber(object, keys: ["remaining_fraction", "remainingFraction"]) {
            remaining = frac <= 1.0 ? frac * 100 : frac
        }
        if used == nil, let frac = JSONWalk.firstNumber(object, keys: ["used_fraction", "usedFraction"]) {
            used = frac <= 1.0 ? frac * 100 : frac
        }

        let minutes = JSONWalk.firstNumber(object, keys: ["windowMinutes", "window_minutes", "minutes"])
        let seconds = JSONWalk.firstNumber(object, keys: ["windowSeconds", "window_seconds", "seconds"])
        let resets = JSONWalk.firstDate(object, keys: ["resetsAt", "resets_at", "resetAt", "reset_at", "reset_time", "resetTime", "resets"])
        let balance = JSONWalk.firstNumber(object, keys: ["balance", "remaining", "remainingCredits"])
        let limit = JSONWalk.firstNumber(object, keys: ["limit", "allowance", "cap"])
        let usedAmount = JSONWalk.firstNumber(object, keys: ["used", "usedAmount", "spend"])
        let unit = JSONWalk.firstString(object, keys: ["unit", "currency", "currencyCode"])
        let detail = JSONWalk.firstString(object, keys: ["description", "resetDescription", "detail"])

        guard used != nil || remaining != nil || balance != nil || usedAmount != nil else { return nil }

        let explicitName = JSONWalk.firstString(object, keys: ["period", "window", "kind", "id"])?.lowercased()
        let namedKind = classifyKind(fromName: explicitName)

        let duration: TimeInterval?
        if let seconds, seconds > 0 {
            duration = seconds
        } else if let minutes, minutes > 0 {
            duration = minutes * 60
        } else {
            duration = nil
        }

        let durationKind = duration.map(QuotaMath.kind(forSeconds:))
        let resolvedKind: WindowKind
        if let namedKind {
            resolvedKind = namedKind
        } else if let durationKind {
            resolvedKind = durationKind
        } else if used == nil && remaining == nil && limit == nil && balance != nil {
            resolvedKind = .balance
        } else {
            resolvedKind = fallbackKind ?? .other
        }

        let finalDuration = duration ?? resolvedKind.defaultDuration
        let resolvedLabel = labelOverride ?? QuotaMath.label(kind: resolvedKind, seconds: finalDuration)

        return QuotaMath.normalize(
            QuotaWindow(
                kind: resolvedKind,
                label: resolvedLabel,
                usedPercent: used,
                remainingPercent: remaining,
                usedAmount: usedAmount,
                limitAmount: limit,
                unit: unit,
                resetsAt: resets,
                windowSeconds: finalDuration,
                balance: (used == nil && remaining == nil) ? balance : (limit != nil ? balance : nil),
                detail: detail
            )
        )
    }

    static func classifyKind(fromName raw: String?) -> WindowKind? {
        guard let name = raw?.lowercased(), !name.isEmpty else { return nil }
        if name.contains("week") || name.contains("hebdo") || name.contains("7d") { return .weekly }
        if name.contains("month") || name.contains("mensuel") || name.contains("30d") { return .monthly }
        if name.contains("day") || name.contains("daily") || name.contains("24h") { return .daily }
        if name.contains("5h") || name.contains("session") || name.contains("hour") || name.contains("horaire") { return .session }
        if name.contains("rpm") || name.contains("rate") { return .rateLimit }
        if name.contains("credit") || name.contains("balance") { return .balance }
        return nil
    }
}

// MARK: - Antigravity (`agy usage --json`)

public enum AgyUsageParser {
    public static func parse(data: Data, now: Date) -> [AccountSnapshot] {
        guard let root = JSON.parse(data) else { return [] }

        if let groups = root["command"]?["data"]?["groups"]?.array ?? root["groups"]?.array, !groups.isEmpty {
            var snapshots: [AccountSnapshot] = []
            for group in groups {
                let groupName = JSONWalk.firstString(group, keys: ["name", "title"]) ?? ""
                let rawDesc = JSONWalk.firstString(group, keys: ["description"])
                let groupDesc = rawDesc?.replacingOccurrences(of: "Models within this group:", with: "Modèles :")
                let lower = groupName.lowercased()
                let provider: ProviderKind = (lower.contains("claude") || lower.contains("3p") || lower.contains("gpt") || lower.contains("opus"))
                    ? .antigravityClaude
                    : .antigravityGemini
                guard let buckets = group["buckets"]?.array else { continue }
                var windows: [QuotaWindow] = []
                for bucket in buckets {
                    if let window = WindowFactory.fromObject(bucket) {
                        windows.append(window)
                    }
                }
                guard !windows.isEmpty else { continue }
                windows.sort { $0.kind.sortRank < $1.kind.sortRank }
                snapshots.append(AccountSnapshot(
                    accountID: provider.accountID,
                    provider: provider,
                    displayName: provider.displayName,
                    capturedAt: now,
                    source: AIMSource.agy,
                    windows: windows,
                    note: groupDesc,
                    launchCLI: "agy"
                ))
            }
            if !snapshots.isEmpty { return snapshots }
        }
        return []
    }
}

// MARK: - Grok (`grok usage --json`)

public enum GrokUsageParser {
    public static func parse(data: Data, now: Date) -> [AccountSnapshot] {
        guard let root = OpenClawUsageParser.parseJSONSkippingNoise(data), root.object != nil else { return [] }
        let plan = AIMFormat.planDisplayName(root["plan"]?.string)
        var snapshots: [AccountSnapshot] = []
        var mainWindows: [QuotaWindow] = []

        if let direct = WindowFactory.fromObject(root, fallbackKind: .weekly) {
            mainWindows.append(direct)
        }

        var noteParts: [String] = []
        if let payg = root["payAsYouGo"]?.object {
            let mode = payg["mode"]?.string
            let usedCents = payg["usedCents"]?.double ?? 0
            let usedUSD = usedCents / 100.0
            if usedCents > 0 {
                let limitUSD = payg["limitCents"]?.double.map { $0 / 100.0 }
                let paygWindow = QuotaMath.normalize(QuotaWindow(
                    kind: .balance,
                    label: "Pay-as-you-go",
                    usedAmount: usedUSD,
                    limitAmount: limitUSD,
                    unit: "USD",
                    detail: mode.map { "Mode : \($0)" }
                ))
                snapshots.append(AccountSnapshot(
                    accountID: ProviderKind.grokExternal.accountID,
                    provider: .grokExternal,
                    displayName: ProviderKind.grokExternal.displayName,
                    capturedAt: now,
                    source: AIMSource.grok,
                    windows: [paygWindow],
                    planLabel: plan,
                    note: "Consommation additionnelle facturée hors forfait.",
                    launchCLI: "grok"
                ))
            } else if let mode, !mode.isEmpty {
                noteParts.append("Pay-as-you-go : \(mode) (0 $ dépensés)")
            }
        }

        if !mainWindows.isEmpty {
            snapshots.insert(AccountSnapshot(
                accountID: ProviderKind.grok.accountID,
                provider: .grok,
                displayName: ProviderKind.grok.displayName,
                capturedAt: now,
                source: AIMSource.grok,
                windows: mainWindows,
                planLabel: plan,
                note: noteParts.isEmpty ? nil : noteParts.joined(separator: " · "),
                launchCLI: "grok"
            ), at: 0)
        }
        return snapshots
    }
}

// MARK: - Local Codex Sessions (`~/.codex/sessions/**/*.jsonl`)

public enum CodexSessionParser {
    public static func latestSnapshot(inJSONL text: String, fallbackDate: Date) -> AccountSnapshot? {
        var latest: AccountSnapshot?
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, line.contains("rate_limits"), let root = JSON.parse(line) else { continue }
            let eventDate = AIMDateParser.parse(root["timestamp"]) ?? fallbackDate
            let payload = root["payload"] ?? root
            guard let rateLimits = payload["rate_limits"] ?? root["rate_limits"], rateLimits.object != nil else { continue }

            var windows: [QuotaWindow] = []
            if let primary = rateLimits["primary"], case .object = primary,
               let win = WindowFactory.fromObject(primary, fallbackKind: .session) {
                windows.append(win)
            }
            if let secondary = rateLimits["secondary"], case .object = secondary,
               let win = WindowFactory.fromObject(secondary, fallbackKind: .weekly) {
                windows.append(win)
            }
            if let credits = rateLimits["credits"]?.object, let balance = credits["balance"]?.double {
                windows.append(QuotaWindow(kind: .balance, label: "Crédits", unit: "crédits", balance: balance))
            }
            guard !windows.isEmpty else { continue }
            windows.sort { $0.kind.sortRank < $1.kind.sortRank }
            latest = AccountSnapshot(
                accountID: ProviderKind.chatgptCodex.accountID,
                provider: .chatgptCodex,
                displayName: ProviderKind.chatgptCodex.displayName,
                capturedAt: eventDate,
                source: AIMSource.localCodex,
                windows: windows,
                planLabel: AIMFormat.planDisplayName(rateLimits["plan_type"]?.string),
                launchCLI: "codex"
            )
        }
        return latest
    }
}

// MARK: - CodexBar 0.87+ Real Schema Parser

public enum CodexBarParser {
    /// Parses `codexbar usage --provider claude --json-only` for a specific Anthropic profile
    /// (`claude` or any extra profile such as `claude-work`). Extracts Weekly, Fable (`extraRateWindows`),
    /// Extra usage balance, `subscriptionRenewsAt`, and `Limit Reset Credits` expiry!
    public static func parseClaudeProfile(
        data: Data,
        profile: AnthropicProfileConfig,
        sourceTag: String,
        home: String,
        now: Date
    ) -> AccountSnapshot? {
        guard let root = JSON.parse(data), let obj = firstValidProviderObject(root) else { return nil }
        return parseClaudeProfileObject(obj, profile: profile, sourceTag: sourceTag, home: home, now: now)
    }

    /// Parses all Anthropic profiles and their Claude Duet credits from a single
    /// `codexbar usage --provider claude --source web --all-accounts --json-only` payload,
    /// matching each returned account strictly by email or organization.
    public static func parseClaudeAllAccounts(
        data: Data,
        profiles: [AnthropicProfileConfig],
        home: String,
        now: Date
    ) -> (snapshots: [AccountSnapshot], billings: [CachedPlatformBilling]) {
        guard let root = JSON.parse(data) else { return ([], []) }
        let items: [JSONValue]
        if let arr = root.array {
            items = arr
        } else if root.object != nil {
            items = [root]
        } else {
            return ([], [])
        }

        var snapshots: [AccountSnapshot] = []
        var seenProfileIDs = Set<String>()
        for obj in items {
            guard obj.object != nil, obj["error"] == nil else { continue }
            let usage = obj["usage"] ?? obj
            let identity = usage["identity"] ?? obj["identity"] ?? obj
            let rawOrg = JSONWalk.firstString(usage, keys: ["accountOrganization"])
                ?? JSONWalk.firstString(identity, keys: ["accountOrganization"])
            let rawEmail = JSONWalk.firstString(usage, keys: ["accountEmail"])
                ?? JSONWalk.firstString(identity, keys: ["accountEmail"])
            guard let profile = matchAnthropicProfile(organizationName: rawOrg, email: rawEmail, profiles: profiles),
                  !seenProfileIDs.contains(profile.id) else { continue }
            if let snap = parseClaudeProfileObject(obj, profile: profile, sourceTag: AIMSource.codexbarWeb, home: home, now: now) {
                seenProfileIDs.insert(profile.id)
                snapshots.append(snap)
            }
        }
        let billings = parseClaudeWebDuetBillings(data: data, profiles: profiles, now: now)
        return (snapshots, billings)
    }

    private static func parseClaudeProfileObject(
        _ obj: JSONValue,
        profile: AnthropicProfileConfig,
        sourceTag: String,
        home: String,
        now: Date
    ) -> AccountSnapshot? {
        let usage = obj["usage"] ?? obj
        let identity = usage["identity"] ?? obj["identity"] ?? obj
        let reportedEmail = JSONWalk.firstString(identity, keys: ["accountEmail", "email"])
            ?? JSONWalk.firstString(usage, keys: ["accountEmail"])
        if let hint = profile.emailHint?.trimmingCharacters(in: .whitespacesAndNewlines), !hint.isEmpty {
            let actual = reportedEmail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if sourceTag == AIMSource.codexbarCLI || !actual.isEmpty {
                guard hint.caseInsensitiveCompare(actual) == .orderedSame else { return nil }
            }
        }
        let email = reportedEmail ?? profile.emailHint
        let plan = AIMFormat.planDisplayName(
            JSONWalk.firstString(identity, keys: ["loginMethod", "plan"])
                ?? JSONWalk.firstString(usage, keys: ["loginMethod", "plan"])
        )
        let captured = AIMDateParser.parse(usage["updatedAt"]) ?? now

        var windows: [QuotaWindow] = []
        var validities: [ValidityNotice] = []
        var notes: [String] = []

        if let primary = usage["primary"], case .object = primary,
           let w = WindowFactory.fromObject(primary, fallbackKind: .session) {
            windows.append(w)
        }
        if let secondary = usage["secondary"], case .object = secondary,
           let w = WindowFactory.fromObject(secondary, fallbackKind: .weekly) {
            windows.append(w)
        }

        // Unwrap nested `extraRateWindows[].window` (e.g. "Fable only")!
        if let extras = usage["extraRateWindows"]?.array {
            for item in extras {
                let rawTitle = JSONWalk.firstString(item, keys: ["title", "label", "name"]) ?? "Fable"
                let cleanTitle = rawTitle.replacingOccurrences(of: " only", with: "")
                let inner = item["window"] ?? item
                if var w = WindowFactory.fromObject(inner, fallbackKind: .scopedWeekly, labelOverride: cleanTitle) {
                    w.kind = .scopedWeekly
                    w.label = cleanTitle
                    windows.append(w)
                }
            }
        }

        // Extra usage balance (e.g. $10)
        if let cost = usage["providerCost"]?.object, let bal = cost["balance"]?.double, bal > 0 {
            let unit = cost["currencyCode"]?.string ?? "USD"
            windows.append(QuotaWindow(
                kind: .balance,
                label: "Extra usage",
                unit: unit,
                balance: bal
            ))
        }

        // Subscription renewal date
        if let renewsAt = AIMDateParser.parse(usage["subscriptionRenewsAt"]) {
            validities.append(ValidityNotice(
                id: "\(profile.id)|sub-renew",
                accountID: profile.id,
                accountName: profile.displayName,
                title: "Renouvellement \(plan ?? "Claude")",
                kind: .subscriptionRenewal,
                date: renewsAt,
                remainingSummary: "Renouvellement abonnement"
            ))
        }

        // Limit Reset Credits in `details[].rows[]`
        if let details = usage["details"]?.array {
            for section in details {
                for row in section["rows"]?.array ?? [] {
                    let label = row["label"]?.string ?? ""
                    let value = row["value"]?.string ?? ""
                    let secondary = row["secondaryValue"]?.string ?? ""
                    if label.lowercased().contains("reset credit") && !value.isEmpty {
                        if let exp = AIMFormat.parseEnglishExpiryDate(from: secondary, relativeTo: now) {
                            validities.append(ValidityNotice(
                                id: "\(profile.id)|reset-credit",
                                accountID: profile.id,
                                accountName: profile.displayName,
                                title: "Crédits de reset (\(value))",
                                kind: .resetCreditExpiry,
                                date: exp,
                                remainingSummary: value
                            ))
                        } else {
                            notes.append("Crédits de reset : \(value)\(secondary.isEmpty ? "" : " (\(secondary))")")
                        }
                    }
                }
            }
        }

        // Live weekly Claude Duet promotional credit (`Claude Duet credit` detail row or `maple_sundial`).
        // Only attach directly when the response matches this profile (otherwise `parseClaudeWebDuetBilling`
        // routes it to the matching profile's cache).
        let matchesThisProfile: Bool = {
            if let hint = profile.emailHint?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               !hint.isEmpty,
               let actual = email?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               !actual.isEmpty {
                return actual == hint
            }
            return true
        }()
        if matchesThisProfile, let duet = parseDuetCredit(from: usage, now: now) {
            let builtDuet = buildDuetWindowAndValidity(from: duet, profile: profile, now: now)
            windows.append(builtDuet.window)
            if let notice = builtDuet.validity {
                validities.append(notice)
            }
        }

        guard !windows.isEmpty else { return nil }
        windows.sort { $0.kind.sortRank < $1.kind.sortRank }

        return AccountSnapshot(
            accountID: profile.id,
            provider: .claudeProfile,
            displayName: profile.displayName,
            capturedAt: captured,
            source: sourceTag,
            windows: windows,
            validities: validities,
            planLabel: plan,
            accountEmail: email,
            note: notes.isEmpty ? nil : notes.joined(separator: " · "),
            launchCLI: "claude",
            launchEnvOverrides: profile.claudeEnvironment(home: home)
        )
    }

    public struct ClaudePlatformResult: Equatable, Sendable {
        public var matchedProfileID: String
        public var organizationName: String
        public var billing: CachedPlatformBilling
        public var windows: [QuotaWindow]
        public var validities: [ValidityNotice]
        public var note: String?
    }

    /// Matches a Console organization name or account email to the right AnthropicProfileConfig
    /// so switching org in the browser updates the exact org.
    public static func matchAnthropicProfile(
        organizationName: String?,
        email: String?,
        profiles: [AnthropicProfileConfig]
    ) -> AnthropicProfileConfig? {
        guard !profiles.isEmpty else { return nil }
        let orgLow = normalizedOrgName(organizationName)
        let emailLow = (email ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if !emailLow.isEmpty,
           let byEmail = profiles.first(where: { ($0.emailHint ?? "").lowercased() == emailLow }) {
            return byEmail
        }
        if !orgLow.isEmpty {
            if let exact = profiles.first(where: { normalizedOrgName($0.resolvedOrganizationName) == orgLow }) {
                return exact
            }
            if let partial = profiles.first(where: {
                let target = normalizedOrgName($0.resolvedOrganizationName)
                return !target.isEmpty && (orgLow.contains(target) || target.contains(orgLow))
            }) {
                return partial
            }
        }
        return profiles.first(where: { $0.usesClaudePlatformWeb }) ?? profiles.first
    }

    /// The Console uses typographic apostrophes ("Alex’s Individual Org"); settings usually hold ASCII ones.
    static func normalizedOrgName(_ name: String?) -> String {
        (name ?? "")
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    /// Parses `codexbar usage --provider claudeplatform --json-only` with full promotional credit
    /// (`API credit`) vs purchased credit (`Purchased credit`) separation and organization matching.
    public static func parseClaudePlatformBilling(
        data: Data,
        profiles: [AnthropicProfileConfig],
        forcedProfile: AnthropicProfileConfig? = nil,
        now: Date
    ) -> ClaudePlatformResult? {
        guard let root = JSON.parse(data), let obj = firstValidProviderObject(root) else { return nil }
        let usage = obj["usage"] ?? obj
        let identity = usage["identity"] ?? obj["identity"] ?? obj
        let labels = obj["rateWindowLabels"]
        let primaryLabel = labels?["primary"]?.string ?? ""
        let secondaryLabel = labels?["secondary"]?.string ?? ""

        let rawOrg = JSONWalk.firstString(usage, keys: ["accountOrganization"])
            ?? JSONWalk.firstString(identity, keys: ["accountOrganization"])
        let rawEmail = JSONWalk.firstString(usage, keys: ["accountEmail"])
            ?? JSONWalk.firstString(identity, keys: ["accountEmail"])

        guard let profile = forcedProfile ?? matchAnthropicProfile(organizationName: rawOrg, email: rawEmail, profiles: profiles) else {
            return nil
        }
        let orgName = rawOrg?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? rawOrg!.trimmingCharacters(in: .whitespacesAndNewlines)
            : profile.resolvedOrganizationName

        let captured = AIMDateParser.parse(usage["updatedAt"]) ?? now

        // Parse "This month (UTC)" spend from details
        var monthlySpend: Double?
        for section in usage["details"]?.array ?? [] {
            for row in section["rows"]?.array ?? [] {
                let lbl = (row["label"]?.string ?? "").lowercased()
                if lbl.contains("this month") || lbl.contains("ce mois") {
                    monthlySpend = row["value"]?.double
                }
            }
        }

        // Parse primary & secondary credit descriptions
        let primaryDesc = usage["primary"]?["resetDescription"]?.string ?? ""
        let secondaryDesc = usage["secondary"]?["resetDescription"]?.string ?? ""
        let primaryParsed = AIMFormat.parseCreditDescription(primaryDesc, relativeTo: now)
        let secondaryParsed = AIMFormat.parseCreditDescription(secondaryDesc, relativeTo: now)
        let totalBalance = usage["providerCost"]?["balance"]?.double

        var promoCredit: PromotionalCreditInfo?
        var purchasedCredit: PurchasedCreditInfo?

        let primaryIsPurchased = primaryLabel.lowercased().contains("purchased")
        let secondaryIsPromo = secondaryLabel.lowercased().contains("api credit") || secondaryLabel.lowercased().contains("promo")

        if let p = primaryParsed {
            if primaryIsPurchased {
                purchasedCredit = PurchasedCreditInfo(remainingUSD: p.remainingUSD, grantedUSD: p.grantedUSD, expiresAt: p.expiresAt)
            } else {
                let promoName = primaryLabel.isEmpty ? "API credit (Ultra)" : primaryLabel
                promoCredit = PromotionalCreditInfo(
                    name: promoName,
                    grantedUSD: p.grantedUSD,
                    remainingUSD: p.remainingUSD,
                    spentUSD: max(0, p.grantedUSD - p.remainingUSD),
                    dateGranted: profile.apiBudget.dateGranted,
                    expiresAt: p.expiresAt ?? profile.apiBudget.validUntil,
                    appliesTo: "Agent SDK, API, Batch API, Playground, Managed Agents",
                    isEstimated: false
                )
            }
        }

        if let s = secondaryParsed {
            if secondaryIsPromo && promoCredit == nil {
                promoCredit = PromotionalCreditInfo(
                    name: secondaryLabel.isEmpty ? "API credit" : secondaryLabel,
                    grantedUSD: s.remainingUSD > s.grantedUSD ? s.remainingUSD : s.grantedUSD,
                    remainingUSD: s.remainingUSD,
                    spentUSD: max(0, s.grantedUSD - s.remainingUSD),
                    dateGranted: profile.apiBudget.dateGranted,
                    expiresAt: s.expiresAt ?? profile.apiBudget.validUntil,
                    appliesTo: "Agent SDK, API, Batch API, Playground, Managed Agents",
                    isEstimated: false
                )
            } else if purchasedCredit == nil {
                purchasedCredit = PurchasedCreditInfo(remainingUSD: s.remainingUSD, grantedUSD: s.grantedUSD, expiresAt: s.expiresAt)
            }
        }

        // When promotional credit is fully exhausted on an org, Claude Console omits `primary`
        // and reports monthly spend in `This month (UTC)` (e.g. $199.91 of $200.00).
        if promoCredit == nil, let spend = monthlySpend {
            let cap = profile.apiBudget.monthlyLimit ?? 200.0
            let fallbackExpiry = profile.apiBudget.validUntil ?? profile.apiBudget.resetsAt ?? ResetCalendar.startOfNextMonth(after: now)
            promoCredit = PromotionalCreditInfo(
                name: "Crédits API offerts",
                grantedUSD: cap,
                remainingUSD: max(0, cap - spend),
                spentUSD: min(cap, max(0, spend)),
                dateGranted: profile.apiBudget.dateGranted,
                expiresAt: fallbackExpiry,
                appliesTo: "Agent SDK, API, Batch API, Playground",
                isEstimated: profile.apiBudget.validUntil == nil
            )
        }

        // Fallback for purchased balance when secondary string was absent
        if purchasedCredit == nil, let totalBalance, totalBalance > 0 {
            let promoLeft = promoCredit?.remainingUSD ?? 0
            let remainder = max(0, totalBalance - promoLeft)
            if remainder >= 0.01 {
                let expiry = AIMFormat.parseEnglishExpiryDate(from: secondaryDesc, relativeTo: now)
                purchasedCredit = PurchasedCreditInfo(remainingUSD: remainder, expiresAt: expiry)
            }
        }

        let billing = CachedPlatformBilling(
            orgID: profile.id,
            organizationName: orgName,
            accountEmail: rawEmail ?? profile.emailHint,
            capturedAt: captured,
            source: AIMSource.codexbarPlatform,
            promotionalCredit: promoCredit,
            purchasedCredit: purchasedCredit,
            totalBalanceUSD: totalBalance,
            monthlySpendUSD: monthlySpend
        )

        let built = buildWindowsAndValidities(from: billing, profile: profile, now: now)
        guard !built.windows.isEmpty || promoCredit != nil || purchasedCredit != nil else { return nil }
        return ClaudePlatformResult(
            matchedProfileID: profile.id,
            organizationName: orgName,
            billing: billing,
            windows: built.windows,
            validities: built.validities,
            note: built.note
        )
    }

    /// Converts a live or cached `CachedPlatformBilling` into AccountSnapshot windows & validities.
    public static func buildWindowsAndValidities(
        from billing: CachedPlatformBilling,
        profile: AnthropicProfileConfig,
        now: Date
    ) -> (windows: [QuotaWindow], validities: [ValidityNotice], note: String?) {
        var windows: [QuotaWindow] = []
        var validities: [ValidityNotice] = []
        var notes: [String] = []

        if let promo = billing.promotionalCredit {
            let monthStart = promo.dateGranted ?? ResetCalendar.startOfMonth(containing: now)
            let expiry = promo.expiresAt ?? profile.apiBudget.validUntil ?? ResetCalendar.startOfNextMonth(after: now)
            let duration = max(24 * 3600, expiry.timeIntervalSince(monthStart))
            let win = QuotaMath.normalize(QuotaWindow(
                kind: .monthly,
                label: "API offerts \(Int(promo.grantedUSD.rounded())) $",
                usedAmount: promo.spentUSD,
                limitAmount: promo.grantedUSD,
                unit: "USD",
                resetsAt: expiry,
                validUntil: expiry,
                windowSeconds: duration,
                balance: promo.remainingUSD,
                detail: "Dépensé \(AIMFormat.amount(promo.spentUSD, unit: "USD")) · Console"
            ))
            windows.append(win)
            validities.append(ValidityNotice(
                id: "\(profile.id)|api-promo",
                accountID: profile.id,
                accountName: "\(profile.displayName) · API offerts",
                title: "\(promo.name) (\(Int(promo.grantedUSD.rounded())) $)",
                kind: .creditRenewal,
                date: expiry,
                remainingSummary: "\(AIMFormat.amount(promo.remainingUSD, unit: "USD")) restants (\(AIMFormat.amount(promo.spentUSD, unit: "USD")) dépensés)",
                isEstimated: promo.isEstimated
            ))
        }

        if let purch = billing.purchasedCredit, purch.remainingUSD >= 0.01 {
            notes.append("Prépayé acheté : \(AIMFormat.amount(purch.remainingUSD, unit: "USD"))\(purch.expiresAt.map { " (exp. \(AIMFormat.shortDate($0)))" } ?? "")")
            if let expiry = purch.expiresAt {
                validities.append(ValidityNotice(
                    id: "\(profile.id)|console-prepaid",
                    accountID: profile.id,
                    accountName: "\(profile.displayName) · Prépayé",
                    title: "Crédits prépayés achetés",
                    kind: .creditRenewal,
                    date: expiry,
                    remainingSummary: AIMFormat.amount(purch.remainingUSD, unit: "USD")
                ))
            }
        }

        if let duet = billing.duetCredit, (duet.resetsAt.map { $0 > now } ?? true) {
            let builtDuet = buildDuetWindowAndValidity(from: duet, profile: profile, now: now)
            windows.append(builtDuet.window)
            if let notice = builtDuet.validity {
                validities.append(notice)
            }
        }

        return (windows, validities, notes.isEmpty ? nil : notes.joined(separator: " · "))
    }

    /// Parses weekly Claude Duet promotional credits from CodexBar Claude Web JSON
    /// (`usage.details` `"Claude Duet credit"` row or raw `maple_sundial` block).
    public static func parseDuetCredit(from usage: JSONValue, now: Date) -> DuetCreditInfo? {
        // 1. CodexBar structured detail row (`usage.details[].rows[]`)
        if let details = usage["details"]?.array {
            for section in details {
                let sectionTitle = (section["title"]?.string ?? "").lowercased()
                for row in section["rows"]?.array ?? [] {
                    let rowID = (row["id"]?.string ?? "").lowercased()
                    let label = (row["label"]?.string ?? "").lowercased()
                    guard rowID == "claude-duet-credit" || sectionTitle.contains("duet") || label.contains("duet") else {
                        continue
                    }
                    let valueText = row["value"]?.string ?? ""
                    let secondary = row["secondaryValue"]?.string ?? ""
                    let parsedText = parseDuetValueText(valueText)

                    let limit = row["progress"]?["total"]?.double ?? parsedText?.limitUSD
                    guard let limit, limit.isFinite, limit > 0 else { continue }

                    let usedFromProgress = row["progress"]?["used"]?.double
                    let remaining: Double? = row["usageValue"]?.double
                        ?? parsedText?.remainingUSD
                        ?? usedFromProgress.map { max(0, limit - $0) }
                    guard let remaining, remaining.isFinite, remaining >= 0, remaining <= limit + 0.01 else { continue }

                    let used = usedFromProgress ?? max(0, limit - remaining)
                    let timing = parseDuetSecondaryTiming(secondary, relativeTo: now)
                    if let deadline = timing.date, deadline <= now {
                        continue
                    }
                    return DuetCreditInfo(
                        limitUSD: limit,
                        remainingUSD: min(limit, remaining),
                        spentUSD: max(0, used),
                        resetsAt: timing.date,
                        isExpiry: timing.isExpiry
                    )
                }
            }
        }

        // 2. Raw Claude Web `maple_sundial` object if directly present
        if let block = usage["maple_sundial"], block.object != nil {
            let started = block["started"]?.bool ?? false
            guard started,
                  let limit = block["limit_dollars"]?.double, limit.isFinite, limit > 0,
                  let remaining = block["remaining_dollars"]?.double, remaining.isFinite,
                  remaining >= 0, remaining <= limit else {
                return nil
            }
            let resetsAt = AIMDateParser.parse(block["resets_at"])
            let endsAt = AIMDateParser.parse(block["ends_at"])
            let deadline: Date?
            let isExpiry: Bool
            switch (resetsAt, endsAt) {
            case let (r?, e?):
                if e <= r {
                    deadline = e; isExpiry = true
                } else {
                    deadline = r; isExpiry = false
                }
            case let (r?, nil):
                deadline = r; isExpiry = false
            case let (nil, e?):
                deadline = e; isExpiry = true
            case (nil, nil):
                deadline = nil; isExpiry = false
            }
            if let deadline, deadline <= now { return nil }
            return DuetCreditInfo(
                limitUSD: limit,
                remainingUSD: remaining,
                spentUSD: max(0, limit - remaining),
                resetsAt: deadline,
                isExpiry: isExpiry
            )
        }
        return nil
    }

    /// Extracts all per-profile cached Duet balances from `codexbar --provider claude --source web [--all-accounts] --json-only`,
    /// matching each returned account to its Anthropic profile by `accountEmail` or `accountOrganization`.
    public static func parseClaudeWebDuetBillings(
        data: Data,
        profiles: [AnthropicProfileConfig],
        now: Date
    ) -> [CachedPlatformBilling] {
        guard let root = JSON.parse(data) else { return [] }
        let items: [JSONValue]
        if let arr = root.array {
            items = arr
        } else if root.object != nil {
            items = [root]
        } else {
            return []
        }

        var out: [CachedPlatformBilling] = []
        var seenOrgIDs = Set<String>()
        for obj in items {
            guard obj.object != nil, obj["error"] == nil else { continue }
            let usage = obj["usage"] ?? obj
            let identity = usage["identity"] ?? obj["identity"] ?? obj
            guard let duet = parseDuetCredit(from: usage, now: now) else { continue }

            let rawOrg = JSONWalk.firstString(usage, keys: ["accountOrganization"])
                ?? JSONWalk.firstString(identity, keys: ["accountOrganization"])
            let rawEmail = JSONWalk.firstString(usage, keys: ["accountEmail"])
                ?? JSONWalk.firstString(identity, keys: ["accountEmail"])
            guard let profile = matchAnthropicProfile(organizationName: rawOrg, email: rawEmail, profiles: profiles),
                  seenOrgIDs.insert(profile.id).inserted else {
                continue
            }

            let captured = AIMDateParser.parse(usage["updatedAt"]) ?? now
            out.append(CachedPlatformBilling(
                orgID: profile.id,
                organizationName: rawOrg?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                    ? rawOrg!.trimmingCharacters(in: .whitespacesAndNewlines)
                    : profile.resolvedOrganizationName,
                accountEmail: rawEmail ?? profile.emailHint,
                capturedAt: captured,
                source: AIMSource.codexbarWeb,
                duetCredit: duet
            ))
        }
        return out
    }

    /// Single-account convenience wrapper over `parseClaudeWebDuetBillings`.
    public static func parseClaudeWebDuetBilling(
        data: Data,
        profiles: [AnthropicProfileConfig],
        now: Date
    ) -> CachedPlatformBilling? {
        parseClaudeWebDuetBillings(data: data, profiles: profiles, now: now).first
    }

    private static func buildDuetWindowAndValidity(
        from duet: DuetCreditInfo,
        profile: AnthropicProfileConfig,
        now: Date
    ) -> (window: QuotaWindow, validity: ValidityNotice?) {
        let win = QuotaMath.normalize(QuotaWindow(
            kind: .trial,
            label: "Claude Duet",
            usedPercent: duet.usedPercent,
            usedAmount: duet.spentUSD,
            limitAmount: duet.limitUSD,
            unit: "USD",
            resetsAt: duet.resetsAt,
            validUntil: duet.resetsAt,
            windowSeconds: 7 * 86_400,
            balance: duet.remainingUSD,
            detail: "Dép. \(AIMFormat.amount(duet.spentUSD, unit: "USD"))"
        ))
        let notice: ValidityNotice? = duet.resetsAt.map { date in
            ValidityNotice(
                id: "\(profile.id)|duet-credit",
                accountID: profile.id,
                accountName: "\(profile.displayName) · Duet",
                title: duet.isExpiry ? "Fin crédits Claude Duet" : "Reset crédits Claude Duet",
                kind: duet.isExpiry ? .trialExpiry : .creditRenewal,
                date: date,
                remainingSummary: "\(AIMFormat.amount(duet.remainingUSD, unit: "USD")) / \(AIMFormat.amount(duet.limitUSD, unit: "USD"))"
            )
        }
        return (win, notice)
    }

    private static func parseDuetValueText(_ text: String) -> (remainingUSD: Double, limitUSD: Double)? {
        let normalized = text
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "\u{202F}", with: " ")
        guard let regex = try? NSRegularExpression(
            pattern: #"\$?([0-9]+(?:\.[0-9]+)?)\s+of\s+\$?([0-9]+(?:\.[0-9]+)?)\s+(?:remaining|left)"#,
            options: .caseInsensitive
        ),
              let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)),
              let r1 = Range(match.range(at: 1), in: normalized),
              let r2 = Range(match.range(at: 2), in: normalized),
              let rem = Double(normalized[r1]),
              let lim = Double(normalized[r2]),
              lim > 0 else {
            return nil
        }
        return (rem, lim)
    }

    private static func parseDuetSecondaryTiming(_ text: String, relativeTo now: Date) -> (date: Date?, isExpiry: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, false) }
        let lower = trimmed.lowercased()
        let isExpiry = lower.hasPrefix("expires") || lower.hasPrefix("expire")
        if let space = trimmed.firstIndex(of: " ") {
            let tail = String(trimmed[trimmed.index(after: space)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if let iso = AIMDateParser.parseISO(tail) {
                return (iso, isExpiry)
            }
        }
        if let eng = AIMFormat.parseEnglishExpiryDate(from: trimmed, relativeTo: now) {
            return (eng, isExpiry)
        }
        return (nil, isExpiry)
    }

    /// Compatibility wrapper used by callers/tests passing a single profile.
    public static func parseClaudePlatform(
        data: Data,
        profile: AnthropicProfileConfig,
        now: Date
    ) -> (windows: [QuotaWindow], validities: [ValidityNotice], note: String?)? {
        guard let res = parseClaudePlatformBilling(data: data, profiles: [profile], now: now) else { return nil }
        return (res.windows, res.validities, res.note)
    }

    /// Parses `codexbar usage --provider googledeveloper --json-only` (Google Cloud developer credits).
    public static func parseGoogleDeveloper(data: Data, now: Date) -> CachedPlatformBilling? {
        guard let root = JSON.parse(data), let obj = firstValidProviderObject(root) else { return nil }
        let usage = obj["usage"] ?? obj
        let identity = usage["identity"] ?? obj["identity"] ?? obj
        let email = JSONWalk.firstString(usage, keys: ["accountEmail"])
            ?? JSONWalk.firstString(identity, keys: ["accountEmail"])
        let desc = usage["primary"]?["resetDescription"]?.string ?? ""
        guard let parsed = AIMFormat.parseCreditDescription(desc, relativeTo: now) else { return nil }

        var grantedDate: Date?
        for section in usage["details"]?.array ?? [] {
            for row in section["rows"]?.array ?? [] {
                if (row["label"]?.string ?? "").lowercased() == "granted",
                   let raw = row["value"]?.string {
                    let f = DateFormatter()
                    f.locale = Locale(identifier: "en_US_POSIX")
                    f.timeZone = TimeZone(secondsFromGMT: 0)
                    f.dateFormat = "yyyy-MM-dd"
                    grantedDate = f.date(from: raw)
                }
            }
        }

        let promo = PromotionalCreditInfo(
            name: obj["rateWindowLabels"]?["primary"]?.string ?? "Google Cloud credits",
            grantedUSD: parsed.grantedUSD,
            remainingUSD: parsed.remainingUSD,
            spentUSD: max(0, parsed.grantedUSD - parsed.remainingUSD),
            dateGranted: grantedDate,
            expiresAt: parsed.expiresAt,
            appliesTo: "Google Cloud / Developer Program",
            isEstimated: false
        )

        return CachedPlatformBilling(
            orgID: "google-cloud",
            organizationName: "Google Cloud Developer",
            accountEmail: email,
            capturedAt: AIMDateParser.parse(usage["updatedAt"]) ?? now,
            source: AIMSource.codexbarGoogleDev,
            promotionalCredit: promo,
            purchasedCredit: nil,
            totalBalanceUSD: usage["providerCost"]?["balance"]?.double ?? parsed.remainingUSD,
            monthlySpendUSD: max(0, parsed.grantedUSD - parsed.remainingUSD)
        )
    }

    /// Parses `codexbar usage --provider codex --json-only` (live weekly %, credits, and free Reset Credits with exact expiry!).
    public static func parseCodex(data: Data, now: Date) -> AccountSnapshot? {
        guard let root = JSON.parse(data), let obj = firstValidProviderObject(root) else { return nil }
        let usage = obj["usage"] ?? obj
        let identity = usage["identity"] ?? obj["identity"] ?? obj
        let email = JSONWalk.firstString(identity, keys: ["accountEmail", "email"])
            ?? JSONWalk.firstString(usage, keys: ["accountEmail"])
        let plan = AIMFormat.planDisplayName(
            JSONWalk.firstString(identity, keys: ["loginMethod", "plan"])
                ?? JSONWalk.firstString(usage, keys: ["loginMethod", "plan"])
        )
        let captured = AIMDateParser.parse(usage["updatedAt"]) ?? now

        var windows: [QuotaWindow] = []
        var validities: [ValidityNotice] = []
        var notes: [String] = []

        if let primary = usage["primary"], case .object = primary,
           let w = WindowFactory.fromObject(primary, fallbackKind: .session) {
            windows.append(w)
        }
        if let secondary = usage["secondary"], case .object = secondary,
           let w = WindowFactory.fromObject(secondary, fallbackKind: .weekly) {
            windows.append(w)
        }
        if let remaining = obj["credits"]?["remaining"]?.double ?? usage["providerCost"]?["balance"]?.double {
            windows.append(QuotaWindow(kind: .balance, label: "Crédits", unit: "crédits", balance: remaining))
        }

        // Free Reset Credits with exact `expires_at`!
        if let resetCredits = usage["codexResetCredits"]?["credits"]?.array {
            for credit in resetCredits where (credit["status"]?.string ?? "available") == "available" {
                let title = credit["title"]?.string ?? "Réinitialisation complète Codex"
                if let exp = AIMDateParser.parse(credit["expires_at"]) {
                    notes.append("\(title) disponible · expire le \(AIMFormat.shortDate(exp))")
                    validities.append(ValidityNotice(
                        id: "codex|reset-credit|\(credit["id"]?.string ?? "0")",
                        accountID: ProviderKind.chatgptCodex.accountID,
                        accountName: ProviderKind.chatgptCodex.displayName,
                        title: title,
                        kind: .resetCreditExpiry,
                        date: exp,
                        remainingSummary: "1 crédit de reset gratuit"
                    ))
                }
            }
        } else if let avail = obj["resetCredits"]?["available"]?.double, avail > 0,
                  let exp = AIMDateParser.parse(obj["resetCredits"]?["nextExpiresAt"]) {
            notes.append("\(Int(avail)) crédit de reset · expire le \(AIMFormat.shortDate(exp))")
            validities.append(ValidityNotice(
                id: "codex|reset-credit|next",
                accountID: ProviderKind.chatgptCodex.accountID,
                accountName: ProviderKind.chatgptCodex.displayName,
                title: "Crédit de reset Codex",
                kind: .resetCreditExpiry,
                date: exp,
                remainingSummary: "\(Int(avail)) disponible"
            ))
        }

        guard !windows.isEmpty else { return nil }
        windows.sort { $0.kind.sortRank < $1.kind.sortRank }

        return AccountSnapshot(
            accountID: ProviderKind.chatgptCodex.accountID,
            provider: .chatgptCodex,
            displayName: ProviderKind.chatgptCodex.displayName,
            capturedAt: captured,
            source: AIMSource.codexbar,
            windows: windows,
            validities: validities,
            planLabel: plan,
            accountEmail: email,
            note: notes.isEmpty ? nil : notes.joined(separator: " · "),
            launchCLI: "codex"
        )
    }

    /// Parses `codexbar usage --provider gemini --source web --json-only` (live Gemini Web 5h + Weekly!).
    public static func parseGeminiWeb(data: Data, now: Date) -> AccountSnapshot? {
        guard let root = JSON.parse(data), let obj = firstValidProviderObject(root) else { return nil }
        let usage = obj["usage"] ?? obj
        let captured = AIMDateParser.parse(usage["updatedAt"]) ?? now

        var windows: [QuotaWindow] = []
        if let primary = usage["primary"], case .object = primary,
           let w = WindowFactory.fromObject(primary, fallbackKind: .session) {
            windows.append(w)
        }
        if let secondary = usage["secondary"], case .object = secondary,
           let w = WindowFactory.fromObject(secondary, fallbackKind: .weekly) {
            windows.append(w)
        }
        guard !windows.isEmpty else { return nil }
        windows.sort { $0.kind.sortRank < $1.kind.sortRank }

        return AccountSnapshot(
            accountID: ProviderKind.geminiWeb.accountID,
            provider: .geminiWeb,
            displayName: ProviderKind.geminiWeb.displayName,
            capturedAt: captured,
            source: AIMSource.codexbarWeb,
            windows: windows,
            planLabel: "Web",
            note: "Quota de l'application Gemini Web (distinct d'Antigravity et OpenClaw).",
            launchURL: "https://gemini.google.com/app"
        )
    }

    /// Parses `codexbar usage --provider grok --json-only` for email/plan enrichment.
    public static func parseGrokMeta(data: Data, now: Date) -> AccountSnapshot? {
        guard let root = JSON.parse(data), let obj = firstValidProviderObject(root) else { return nil }
        let usage = obj["usage"] ?? obj
        let identity = usage["identity"] ?? obj["identity"] ?? obj
        let email = JSONWalk.firstString(identity, keys: ["accountEmail", "email"])
            ?? JSONWalk.firstString(usage, keys: ["accountEmail"])
        let plan = AIMFormat.planDisplayName(JSONWalk.firstString(identity, keys: ["loginMethod", "plan"]))
        var windows: [QuotaWindow] = []
        if let primary = usage["primary"], case .object = primary,
           let w = WindowFactory.fromObject(primary, fallbackKind: .weekly) {
            windows.append(w)
        }
        guard !windows.isEmpty else { return nil }
        return AccountSnapshot(
            accountID: ProviderKind.grok.accountID,
            provider: .grok,
            displayName: ProviderKind.grok.displayName,
            capturedAt: AIMDateParser.parse(usage["updatedAt"]) ?? now,
            source: AIMSource.codexbar,
            windows: windows,
            planLabel: plan,
            accountEmail: email,
            launchCLI: "grok"
        )
    }

    private static func firstValidProviderObject(_ root: JSONValue) -> JSONValue? {
        let items: [JSONValue]
        if let arr = root.array {
            items = arr
        } else if root.object != nil {
            items = [root]
        } else {
            return nil
        }
        return items.first { $0["error"] == nil && $0["usage"] != nil }
    }
}

// MARK: - Custom Shell Probes

public enum OpenClawUsageParser {
    /// Parses all supported provider entries (Google Gemini + OpenAI ChatGPT/Codex) from
    /// `openclaw gateway call usage.status --json` or `openclaw status --usage --json`.
    public static func parseAll(
        data: Data,
        now: Date,
        defaultGoogleKind: WindowKind = .monthly,
        googleValidUntil: Date? = nil
    ) -> [AccountSnapshot] {
        guard let root = parseJSONSkippingNoise(data), root.object != nil else { return [] }
        let container = root["usage"]?.object != nil ? root["usage"]! : root
        guard let providers = container["providers"]?.array, !providers.isEmpty else { return [] }
        let capturedAt = AIMDateParser.parse(container["updatedAt"]) ?? now

        var snapshots: [AccountSnapshot] = []
        var openAIIndex = 0

        for entry in providers {
            let pKey = (entry["provider"]?.string ?? "").lowercased()
            let dName = (entry["displayName"]?.string ?? "").lowercased()
            if pKey == "google" || pKey.contains("gemini") || dName.contains("gemini") || dName.contains("google") {
                if let snap = buildSnapshot(
                    from: entry,
                    capturedAt: capturedAt,
                    accountID: ProviderKind.geminiOpenClaw.accountID,
                    provider: .geminiOpenClaw,
                    displayName: ProviderKind.geminiOpenClaw.displayName,
                    now: now,
                    defaultKind: defaultGoogleKind,
                    validUntil: googleValidUntil,
                    launchCLI: nil
                ) {
                    snapshots.append(snap)
                }
            } else if pKey == "openai" || pKey.contains("codex") || pKey.contains("chatgpt") {
                openAIIndex += 1
                let accID = openAIIndex == 1 ? "chatgpt-openclaw" : "chatgpt-openclaw-\(openAIIndex)"
                if let snap = buildSnapshot(
                    from: entry,
                    capturedAt: capturedAt,
                    accountID: accID,
                    provider: .chatgptCodex,
                    displayName: "ChatGPT · OpenClaw",
                    now: now,
                    defaultKind: .weekly,
                    validUntil: nil,
                    launchCLI: "codex"
                ) {
                    snapshots.append(snap)
                }
            }
        }
        return snapshots
    }

    /// Parses live quota output from `openclaw gateway call usage.status --json`
    /// or `openclaw status --usage --json`, tolerating leading non-JSON CLI warning lines.
    public static func parse(
        data: Data,
        accountID: String = ProviderKind.geminiOpenClaw.accountID,
        provider: ProviderKind = .geminiOpenClaw,
        displayName: String = ProviderKind.geminiOpenClaw.displayName,
        now: Date,
        defaultKind: WindowKind = .monthly,
        validUntil: Date? = nil,
        preferredProviderKey: String? = nil
    ) -> AccountSnapshot? {
        guard let root = parseJSONSkippingNoise(data), root.object != nil else { return nil }
        let container = root["usage"]?.object != nil ? root["usage"]! : root
        guard let providers = container["providers"]?.array, !providers.isEmpty else { return nil }

        let targetKey: String? = preferredProviderKey ?? (provider == .geminiOpenClaw ? "google" : nil)
        let entry: JSONValue?
        if let targetKey {
            entry = providers.first { item in
                let p = (item["provider"]?.string ?? "").lowercased()
                let name = (item["displayName"]?.string ?? "").lowercased()
                return p == targetKey || p.contains(targetKey) || (targetKey == "google" && name.contains("gemini"))
            }
        } else {
            entry = providers.first { !($0["windows"]?.array ?? []).isEmpty }
        }
        guard let entry else { return nil }
        let capturedAt = AIMDateParser.parse(container["updatedAt"]) ?? now
        return buildSnapshot(
            from: entry,
            capturedAt: capturedAt,
            accountID: accountID,
            provider: provider,
            displayName: displayName,
            now: now,
            defaultKind: defaultKind,
            validUntil: validUntil,
            launchCLI: provider.defaultLaunchCLI
        )
    }

    private static func buildSnapshot(
        from entry: JSONValue,
        capturedAt: Date,
        accountID: String,
        provider: ProviderKind,
        displayName: String,
        now: Date,
        defaultKind: WindowKind,
        validUntil: Date?,
        launchCLI: String?
    ) -> AccountSnapshot? {
        let rawWindows = entry["windows"]?.array ?? []
        let rawSummary = entry["summary"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
        let formattedSummary = formatSummary(rawSummary)

        var windows: [QuotaWindow] = []
        var validities: [ValidityNotice] = []
        for item in rawWindows {
            let rawLabel = item["label"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            let inferredKind = inferWindowKind(from: rawLabel) ?? defaultKind
            let label = localizedLabel(rawLabel: rawLabel, kind: inferredKind)
            guard let used = JSONWalk.firstNumber(item, keys: ["usedPercent", "used_percent", "usedPct"])
                ?? JSONWalk.firstNumber(item, keys: ["remainingPercent", "remaining_percent"]).map({ 100 - $0 }) else {
                continue
            }
            let resetsAt = JSONWalk.firstDate(item, keys: ["resetAt", "resetsAt", "reset_at", "resets_at"])
            let duration: TimeInterval?
            if inferredKind == .monthly, let resetsAt {
                let start = ResetCalendar.startOfMonth(containing: now)
                duration = max(24 * 3600, resetsAt.timeIntervalSince(start))
            } else {
                duration = inferredKind.defaultDuration
            }

            let window = QuotaMath.normalize(QuotaWindow(
                kind: inferredKind,
                label: label,
                usedPercent: used,
                resetsAt: resetsAt,
                validUntil: validUntil ?? resetsAt,
                windowSeconds: duration,
                detail: formattedSummary
            ))
            windows.append(window)

            if let resetsAt {
                let noticeTitle = provider == .geminiOpenClaw
                    ? "Renouvellement quota OpenClaw"
                    : "Reset \(label) · \(displayName)"
                validities.append(ValidityNotice(
                    id: "\(accountID)|openclaw-reset|\(inferredKind.rawValue)",
                    accountID: accountID,
                    accountName: displayName,
                    title: noticeTitle,
                    kind: provider == .geminiOpenClaw ? .creditRenewal : .quotaReset,
                    date: resetsAt,
                    remainingSummary: window.remainingPercent.map { "\(AIMFormat.percent($0)) restant" },
                    isEstimated: false
                ))
            }
        }

        // Optional billing balance entries (e.g. OpenAI credits balance in OpenClaw usage.status)
        if let billingItems = entry["billing"]?.array {
            for item in billingItems {
                let type = (item["type"]?.string ?? "").lowercased()
                guard type == "balance" || type == "credits",
                      let amount = item["amount"]?.double, amount.isFinite else { continue }
                let rawUnit = (item["unit"]?.string ?? "crédits").lowercased()
                let unit = (rawUnit == "credits" || rawUnit == "credit") ? "crédits" : (item["unit"]?.string ?? "crédits")
                windows.append(QuotaWindow(
                    kind: .balance,
                    label: "Crédits",
                    unit: unit,
                    balance: amount
                ))
            }
        }

        guard !windows.isEmpty else { return nil }

        if let validUntil {
            let matchesReset = windows.contains { w in
                guard let r = w.resetsAt else { return false }
                return abs(r.timeIntervalSince(validUntil)) < 3600 * 12
            }
            if !matchesReset {
                validities.append(ValidityNotice(
                    id: "\(accountID)|openclaw-valid",
                    accountID: accountID,
                    accountName: displayName,
                    title: "Fin quota pilote OpenClaw",
                    kind: .trialExpiry,
                    date: validUntil,
                    remainingSummary: windows.first?.remainingPercent.map { "\(AIMFormat.percent($0)) restant" },
                    isEstimated: false
                ))
            }
        }

        let plan = AIMFormat.planDisplayName(entry["plan"]?.string) ?? "OpenClaw"
        let email = entry["accountEmail"]?.string
        let noteParts = [formattedSummary].compactMap { $0 }

        return AccountSnapshot(
            accountID: accountID,
            provider: provider,
            displayName: displayName,
            capturedAt: capturedAt,
            source: AIMSource.openClaw,
            windows: windows,
            validities: validities,
            planLabel: plan,
            accountEmail: email,
            note: noteParts.isEmpty ? nil : noteParts.joined(separator: " · "),
            launchCLI: launchCLI,
            launchURL: provider.defaultLaunchURL
        )
    }

    static func parseJSONSkippingNoise(_ data: Data) -> JSONValue? {
        if let direct = JSON.parse(data) { return direct }
        guard let text = String(data: data, encoding: .utf8),
              let brace = text.firstIndex(of: "{") else { return nil }
        return JSON.parse(Data(text[brace...].utf8))
    }

    private static func inferWindowKind(from label: String?) -> WindowKind? {
        guard let lower = label?.lowercased(), !lower.isEmpty else { return nil }
        if lower.contains("month") || lower.contains("mensuel") || lower.contains("30d") { return .monthly }
        if lower.contains("week") || lower.contains("hebdo") || lower.contains("7d") || lower.contains("168h") { return .weekly }
        if lower.contains("day") || lower.contains("daily") || lower.contains("24h") { return .daily }
        if lower.contains("5h") || lower.contains("session") || lower.contains("hour") { return .session }
        return nil
    }

    private static func localizedLabel(rawLabel: String?, kind: WindowKind) -> String {
        guard let raw = rawLabel, !raw.isEmpty else { return kind.defaultLabel }
        let lower = raw.lowercased()
        if lower == "monthly allowance" || lower == "monthly" { return "Mensuel" }
        if lower == "168h" || lower == "weekly" || lower == "weekly allowance" { return "Hebdo" }
        if lower == "5h" { return "Session 5 h" }
        return raw
    }

    private static func formatSummary(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        return raw.replacingOccurrences(of: "Share of usage so far:", with: "Répartition :")
    }
}

public enum CustomProbeParser {
    public static func parse(
        data: Data,
        accountID: String,
        provider: ProviderKind,
        displayName: String,
        now: Date,
        defaultKind: WindowKind = .weekly,
        validUntil: Date? = nil
    ) -> AccountSnapshot? {
        if let openClaw = OpenClawUsageParser.parse(
            data: data,
            accountID: accountID,
            provider: provider,
            displayName: displayName,
            now: now,
            defaultKind: defaultKind,
            validUntil: validUntil
        ) {
            return openClaw
        }
        guard let root = OpenClawUsageParser.parseJSONSkippingNoise(data), root.object != nil else { return nil }
        var windows: [QuotaWindow] = []

        if let arr = root["windows"]?.array {
            for item in arr {
                if let w = WindowFactory.fromObject(item, fallbackKind: defaultKind) {
                    windows.append(w)
                }
            }
        }

        if windows.isEmpty {
            let hasExplicitPct = JSONWalk.firstNumber(root, keys: ["usedPercent", "used_percent", "remainingPercent", "remaining_percent"]) != nil
            let allowance = JSONWalk.firstNumber(root, keys: ["allowance", "limit", "cap"])
            let remaining = JSONWalk.firstNumber(root, keys: ["remaining", "balance"])
            let used = JSONWalk.firstNumber(root, keys: ["used", "usedAmount", "spend"])
            if !hasExplicitPct && (allowance != nil || remaining != nil || used != nil) {
                let resets = JSONWalk.firstDate(root, keys: ["resetsAt", "resets_at", "resetAt"])
                let validUntil = JSONWalk.firstDate(root, keys: ["validUntil", "expiresAt", "expires_at"]) ?? resets
                let unit = JSONWalk.firstString(root, keys: ["unit", "currency"]) ?? "crédits"
                let explicitKind = WindowFactory.classifyKind(fromName: JSONWalk.firstString(root, keys: ["period", "kind", "window"]))
                let kind = explicitKind ?? (allowance != nil ? .monthly : .balance)
                let start = ResetCalendar.startOfMonth(containing: now)
                let resolvedResets = resets ?? (kind == .monthly ? ResetCalendar.startOfNextMonth(after: now) : nil)
                let duration: TimeInterval? = resolvedResets.map { max(24 * 3600, $0.timeIntervalSince(start)) } ?? kind.defaultDuration

                if let allowance, allowance > 0, let remaining {
                    windows.append(QuotaMath.normalize(QuotaWindow(
                        kind: kind,
                        label: kind.defaultLabel,
                        usedAmount: max(0, allowance - remaining),
                        limitAmount: allowance,
                        unit: unit,
                        resetsAt: resolvedResets,
                        validUntil: validUntil,
                        windowSeconds: duration,
                        balance: remaining
                    )))
                } else if let allowance, allowance > 0, let used {
                    windows.append(QuotaMath.normalize(QuotaWindow(
                        kind: kind,
                        label: kind.defaultLabel,
                        usedAmount: used,
                        limitAmount: allowance,
                        unit: unit,
                        resetsAt: resolvedResets,
                        validUntil: validUntil,
                        windowSeconds: duration,
                        balance: max(0, allowance - used)
                    )))
                } else if let remaining {
                    windows.append(QuotaWindow(kind: .balance, label: "Crédits", unit: unit, resetsAt: resolvedResets, validUntil: validUntil, balance: remaining))
                }
            }
        }

        if windows.isEmpty, let win = WindowFactory.fromObject(root, fallbackKind: defaultKind) {
            windows.append(win)
        }

        guard !windows.isEmpty else { return nil }
        return AccountSnapshot(
            accountID: accountID,
            provider: provider,
            displayName: displayName,
            capturedAt: now,
            source: AIMSource.probe,
            windows: windows
        )
    }
}

// MARK: - API Parsers (Anthropic, xAI, Gemini, Rate-Limit Headers)

public enum RateLimitHeaderParser {
    public static func header(_ headers: [String: String], _ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    public static func requestWindow(headers: [String: String], now: Date) -> QuotaWindow? {
        let limit = number(header(headers, "x-ratelimit-limit-requests")) ?? number(header(headers, "x-ratelimit-limit"))
        let remaining = number(header(headers, "x-ratelimit-remaining-requests")) ?? number(header(headers, "x-ratelimit-remaining"))
        guard let limit, limit > 0, let remaining else { return nil }
        let reset = parseReset(
            header(headers, "x-ratelimit-reset-requests")
                ?? header(headers, "x-ratelimit-reset")
                ?? header(headers, "retry-after"),
            now: now
        )
        return QuotaMath.normalize(QuotaWindow(
            kind: .rateLimit,
            label: "Débit RPM",
            usedAmount: max(0, limit - remaining),
            limitAmount: limit,
            unit: "req/min",
            resetsAt: reset ?? now.addingTimeInterval(60),
            windowSeconds: 60,
            balance: remaining
        ))
    }

    public static func tokenWindow(headers: [String: String], now: Date) -> QuotaWindow? {
        let limit = number(header(headers, "x-ratelimit-limit-tokens"))
        let remaining = number(header(headers, "x-ratelimit-remaining-tokens"))
        guard let limit, limit > 0, let remaining else { return nil }
        let reset = parseReset(header(headers, "x-ratelimit-reset-tokens"), now: now)
        return QuotaMath.normalize(QuotaWindow(
            kind: .rateLimit,
            label: "Jetons / min",
            usedAmount: max(0, limit - remaining),
            limitAmount: limit,
            unit: "tok/min",
            resetsAt: reset ?? now.addingTimeInterval(60),
            windowSeconds: 60,
            balance: remaining
        ))
    }

    static func parseReset(_ raw: String?, now: Date) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if let iso = AIMDateParser.parseISO(raw) { return iso }
        let cleaned = raw.lowercased().replacingOccurrences(of: "s", with: "")
        guard let value = Double(cleaned) else { return nil }
        if value > 1_000_000_000_000 { return Date(timeIntervalSince1970: value / 1000) }
        if value > 1_000_000_000 { return Date(timeIntervalSince1970: value) }
        if value >= 0 { return now.addingTimeInterval(value) }
        return nil
    }

    private static func number(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        return Double(raw.filter { "0123456789.".contains($0) })
    }
}

public enum AnthropicCostParser {
    public struct PageResult: Equatable, Sendable {
        public var spendUSD: Double
        public var byWorkspace: [String: Double]
        public var hasEntries: Bool
        public var nextPage: String?
    }

    public static func parsePage(_ data: Data, workspaces: [String: String] = [:]) -> PageResult? {
        guard let root = JSON.parse(data), let buckets = root["data"]?.array else { return nil }
        var cents = 0.0
        var wsCents: [String: Double] = [:]
        var hasEntries = false
        for bucket in buckets {
            for item in bucket["results"]?.array ?? [] {
                if let amount = item["amount"]?.double {
                    cents += amount
                    hasEntries = true
                    let wsID = item["workspace_id"]?.string
                    let wsName = wsID.flatMap { workspaces[$0] } ?? (wsID == nil ? "Default" : wsID!)
                    wsCents[wsName, default: 0] += amount
                }
            }
        }
        let hasMore = root["has_more"]?.bool ?? false
        let nextPage = hasMore ? root["next_page"]?.string : nil
        let byWS = wsCents.mapValues { $0 / 100.0 }
        return PageResult(spendUSD: cents / 100.0, byWorkspace: byWS, hasEntries: hasEntries, nextPage: nextPage)
    }
}

/// Official Anthropic Admin API parsers for `/v1/organizations/workspaces` and `/v1/organizations/api_keys`.
public enum AnthropicAdminParser {
    public static func parseWorkspaces(_ data: Data) -> [String: String] {
        guard let root = JSON.parse(data), let items = root["data"]?.array else { return [:] }
        var map: [String: String] = [:]
        for item in items {
            if let id = item["id"]?.string, let name = item["name"]?.string, !id.isEmpty, !name.isEmpty {
                map[id] = name
            }
        }
        return map
    }

    public static func parseAPIKeys(
        _ data: Data,
        orgID: String,
        orgName: String,
        accountEmail: String?,
        workspaces: [String: String],
        workspaceCosts: [String: Double] = [:]
    ) -> [APIKeyRecord] {
        guard let root = JSON.parse(data), let items = root["data"]?.array else { return [] }
        var out: [APIKeyRecord] = []
        for item in items {
            guard let id = item["id"]?.string else { continue }
            let status = item["status"]?.string ?? "active"
            if status == "archived" { continue }
            let name = item["name"]?.string ?? id
            let hint = item["partial_key_hint"]?.string ?? ""
            let wsID = item["workspace_id"]?.string
            let scope = wsID.flatMap { workspaces[$0] } ?? (wsID == nil ? "Default" : wsID!)
            let created = AIMDateParser.parse(item["created_at"])
            let creator = item["created_by"]?["id"]?.string
            out.append(APIKeyRecord(
                id: "admin:\(orgID):\(id)",
                orgID: orgID,
                name: name,
                keyHint: hint,
                linkedAccount: orgName,
                linkedEmail: accountEmail,
                scope: scope,
                status: status,
                expiresAt: nil,
                createdAt: created,
                createdBy: creator,
                costUSD: workspaceCosts[scope],
                source: "admin-api"
            ))
        }
        return out
    }
}

public enum XAIAPIParser {
    public struct KeyInfo: Equatable, Sendable {
        public var id: String?
        public var name: String?
        public var redactedKey: String?
        public var teamID: String?
        public var createdAt: Date?
        public var blocked: Bool
        public var remainingUSD: Double?
        public var spentUSD: Double?
        public var grantedUSD: Double?

        public init(
            id: String? = nil,
            name: String?,
            redactedKey: String? = nil,
            teamID: String?,
            createdAt: Date? = nil,
            blocked: Bool,
            remainingUSD: Double?,
            spentUSD: Double?,
            grantedUSD: Double?
        ) {
            self.id = id
            self.name = name
            self.redactedKey = redactedKey
            self.teamID = teamID
            self.createdAt = createdAt
            self.blocked = blocked
            self.remainingUSD = remainingUSD
            self.spentUSD = spentUSD
            self.grantedUSD = grantedUSD
        }
    }

    public struct ManagementKeyValidation: Equatable, Sendable {
        public var id: String?
        public var name: String?
        public var teamID: String?
        public var redactedKey: String?
        public var createdAt: Date?
        public var acls: [String]

        public var hasAPIKeyRead: Bool {
            acls.contains { acl in
                let low = acl.lowercased()
                return low.contains("apikey") || low.contains("api-key") || low.contains("api_key") || low.hasSuffix(":*")
            }
        }
    }

    public struct PrepaidBalance: Equatable, Sendable {
        public var remainingUSD: Double
        public var owedUSD: Double
    }

    public static func parseKeyInfo(_ data: Data) -> KeyInfo? {
        guard let root = JSON.parse(data), root.object != nil else { return nil }
        let blocked = (root["api_key_blocked"]?.bool ?? false)
            || (root["api_key_disabled"]?.bool ?? false)
            || (root["team_blocked"]?.bool ?? false)
        let credits = root["credits"] ?? root
        return KeyInfo(
            id: root["api_key_id"]?.string ?? root["apiKeyId"]?.string,
            name: root["name"]?.string,
            redactedKey: root["redacted_api_key"]?.string ?? root["redactedApiKey"]?.string,
            teamID: root["team_id"]?.string ?? root["teamId"]?.string,
            createdAt: AIMDateParser.parse(root["create_time"] ?? root["createTime"]),
            blocked: blocked,
            remainingUSD: JSONWalk.firstNumber(credits, keys: ["remaining_balance", "remainingBalance", "credits_remaining", "remaining", "balance"]),
            spentUSD: JSONWalk.firstNumber(credits, keys: ["spent_balance", "spentBalance", "total_used", "spent", "used"]),
            grantedUSD: JSONWalk.firstNumber(credits, keys: ["total_granted", "totalGranted", "credit_limit", "granted", "limit"])
        )
    }

    public static func parseManagementValidation(_ data: Data) -> ManagementKeyValidation? {
        guard let root = JSON.parse(data), root.object != nil else { return nil }
        let teamID = root["teamId"]?.string ?? root["team_id"]?.string ?? root["scopeId"]?.string
        let acls = root["acls"]?.array?.compactMap(\.string) ?? []
        return ManagementKeyValidation(
            id: root["apiKeyId"]?.string ?? root["api_key_id"]?.string,
            name: root["name"]?.string,
            teamID: teamID,
            redactedKey: root["redactedApiKey"]?.string ?? root["redacted_api_key"]?.string,
            createdAt: AIMDateParser.parse(root["createTime"] ?? root["create_time"]),
            acls: acls
        )
    }

    public static func parseTeamAPIKeys(_ data: Data, orgID: String = ProviderKind.xaiAPI.accountID) -> [APIKeyRecord] {
        guard let root = JSON.parse(data) else { return [] }
        let items = root["apiKeys"]?.array
            ?? root["api_keys"]?.array
            ?? root["data"]?.array
            ?? []
        var out: [APIKeyRecord] = []
        for item in items {
            let disabled = (item["apiKeyDisabled"]?.bool ?? false) || (item["api_key_disabled"]?.bool ?? false) || (item["disabled"]?.bool ?? false)
            let blocked = (item["apiKeyBlocked"]?.bool ?? false) || (item["api_key_blocked"]?.bool ?? false) || (item["teamBlocked"]?.bool ?? false)
            if disabled { continue }
            let id = item["apiKeyId"]?.string ?? item["api_key_id"]?.string ?? UUID().uuidString
            let name = item["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hint = item["redactedApiKey"]?.string ?? item["redacted_api_key"]?.string ?? ""
            let created = AIMDateParser.parse(item["createTime"] ?? item["create_time"])
            out.append(APIKeyRecord(
                id: "xai-mgmt:\(id)",
                orgID: orgID,
                name: (name?.isEmpty == false) ? name! : id,
                keyHint: hint,
                linkedAccount: "xAI Console",
                scope: blocked ? "Bloquée" : "Pay-as-you-go",
                status: blocked ? "blocked" : "active",
                createdAt: created,
                source: "admin-api"
            ))
        }
        return out
    }

    public static func parsePrepaidBalance(_ data: Data) -> PrepaidBalance? {
        guard let root = JSON.parse(data) else { return nil }
        if let val = root["total"]?["val"]?.double {
            if val <= 0 {
                return PrepaidBalance(remainingUSD: -val / 100.0, owedUSD: 0)
            } else {
                return PrepaidBalance(remainingUSD: 0, owedUSD: val / 100.0)
            }
        }
        if let direct = root["balance"]?.double ?? root["prepaid_balance"]?.double {
            return PrepaidBalance(remainingUSD: abs(direct) / 100.0, owedUSD: 0)
        }
        return nil
    }
}

public enum XDeveloperConsoleParser {
    /// Parses `console-query-cache-v1` persisted in `console.x.com` localStorage (TanStack Query cache).
    /// Extracts Pay-Per-Use free credits (with expiry), purchased credits, identity handle, and client apps.
    public static func parseQueryCache(
        _ rawJSON: String,
        browserLabel: String,
        now: Date
    ) -> [CachedPlatformBilling] {
        guard let data = rawJSON.data(using: .utf8),
              let root = JSON.parse(data) else { return [] }

        let state = root["state"] ?? root["clientState"]
        guard let queries = state?["queries"]?.array, !queries.isEmpty else { return [] }

        let fallbackTimestamp = AIMDateParser.parse(root["timestamp"]) ?? now
        var username: String?
        var displayUser: String?

        struct ProjectAppInfo {
            var projectName: String
            var packageName: String
            var appIDs: [(id: String, environment: String)]
        }

        var projectsByAccount: [String: [ProjectAppInfo]] = [:]

        for query in queries {
            guard let keyArr = query["queryKey"]?.array,
                  let kind = keyArr.first?.string else { continue }
            let qData = query["state"]?["data"]

            if kind == "identity", let user = qData?["user"] {
                if let u = user["username"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty {
                    username = u
                }
                if let n = user["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
                    displayUser = n
                }
            } else if kind == "projects", keyArr.count >= 2,
                      let accountID = keyArr[1].string,
                      let projList = qData?["projects"]?.array {
                var parsedProjects: [ProjectAppInfo] = []
                for proj in projList {
                    let pName = proj["storedName"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Project"
                    let pkg = proj["packageName"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Pay Per Use"
                    var apps: [(String, String)] = []
                    for envBlock in proj["clientAppsByEnvironmentType"]?.array ?? [] {
                        let env = envBlock["environment"]?.string ?? "development"
                        for appID in envBlock["clientAppIds"]?.array?.compactMap(\.string) ?? [] where !appID.isEmpty {
                            apps.append((appID, env))
                        }
                    }
                    parsedProjects.append(ProjectAppInfo(projectName: pName, packageName: pkg, appIDs: apps))
                }
                projectsByAccount[accountID] = parsedProjects
            }
        }

        var out: [CachedPlatformBilling] = []
        for query in queries {
            guard let keyArr = query["queryKey"]?.array,
                  keyArr.count >= 2,
                  keyArr[0].string == "credits",
                  let accountID = keyArr[1].string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !accountID.isEmpty,
                  let qState = query["state"],
                  let qData = qState["data"],
                  qData.object != nil else {
                continue
            }

            let capturedAt = AIMDateParser.parse(qState["dataUpdatedAt"]) ?? fallbackTimestamp
            let paidBalance = max(0, qData["credits"]?["balance"]?.double ?? 0)

            var freeBalance = 0.0
            var freeExpiry: Date?
            if let freeObj = qData["freeCredits"], freeObj.object != nil {
                if let pools = freeObj["pools"]?.array, !pools.isEmpty {
                    for pool in pools {
                        let bal = max(0, pool["balance"]?.double ?? 0)
                        let exp = AIMDateParser.parse(pool["expiresAtMs"] ?? pool["expiresAt"])
                        if let exp, exp <= now { continue }
                        freeBalance += bal
                        if bal > 0, let exp {
                            if let cur = freeExpiry {
                                if exp < cur { freeExpiry = exp }
                            } else {
                                freeExpiry = exp
                            }
                        }
                    }
                } else {
                    let bal = max(0, freeObj["balance"]?.double ?? 0)
                    let exp = AIMDateParser.parse(freeObj["expiresAtMs"] ?? freeObj["expiresAt"])
                    if exp == nil || exp! > now {
                        freeBalance = bal
                        freeExpiry = exp
                    }
                }
            }

            guard freeBalance > 0 || paidBalance > 0 || projectsByAccount[accountID] != nil else {
                continue
            }

            let accountProjects = projectsByAccount[accountID] ?? []
            let packageLabel = accountProjects.first?.packageName ?? "Pay Per Use"
            let handle = username.map { "@\($0)" }
            let orgID = "x-console-\(accountID)"
            let orgTitle: String = {
                if let handle { return "X Developer Console · \(handle)" }
                if let displayUser { return "X Developer Console · \(displayUser)" }
                return "X Developer Console · \(accountID.suffix(6))"
            }()

            var appRecords: [APIKeyRecord] = []
            for proj in accountProjects {
                for app in proj.appIDs {
                    appRecords.append(APIKeyRecord(
                        id: "x-app:\(accountID):\(app.id)",
                        orgID: orgID,
                        name: proj.projectName,
                        keyHint: "App \(app.id)",
                        linkedAccount: orgTitle,
                        linkedEmail: handle,
                        scope: "\(proj.packageName) · \(app.environment)",
                        status: "active",
                        source: "admin-api"
                    ))
                }
            }

            let promo: PromotionalCreditInfo? = freeBalance > 0 ? PromotionalCreditInfo(
                name: "Crédits gratuits X",
                grantedUSD: freeBalance,
                remainingUSD: freeBalance,
                spentUSD: 0,
                expiresAt: freeExpiry,
                appliesTo: "API X · \(packageLabel)",
                isEstimated: freeExpiry == nil
            ) : nil

            let purchased: PurchasedCreditInfo? = (paidBalance > 0 || promo == nil)
                ? PurchasedCreditInfo(remainingUSD: paidBalance)
                : nil

            out.append(CachedPlatformBilling(
                orgID: orgID,
                organizationName: orgTitle,
                accountEmail: handle ?? "Account \(accountID)",
                capturedAt: capturedAt,
                source: AIMSource.xDeveloperWeb,
                promotionalCredit: promo,
                purchasedCredit: purchased,
                totalBalanceUSD: freeBalance + paidBalance,
                adminKeys: appRecords
            ))
        }
        return out
    }
}

public enum GeminiAPIParser {
    public static func generativeModelCount(from data: Data) -> Int? {
        guard let root = JSON.parse(data), let models = root["models"]?.array else { return nil }
        return models.filter { model in
            let methods = model["supportedGenerationMethods"]?.array?.compactMap(\.string) ?? []
            return methods.isEmpty || methods.contains("generateContent")
        }.count
    }

    public static func isInvalidKey(status: Int, body: Data) -> Bool {
        if status == 401 || status == 403 { return true }
        let text = String(decoding: body, as: UTF8.self).lowercased()
        return status == 400 && (text.contains("api_key_invalid") || text.contains("api key not valid") || text.contains("invalid api key"))
    }

    public static func tierLabel(_ tier: String) -> String {
        switch tier {
        case "free": return "Palier gratuit"
        case "paid": return "Palier payant"
        default: return "Palier auto"
        }
    }
}

public enum OpenAIAPIParser {
    public struct DashboardLoginInfo: Equatable, Sendable {
        public var sessionToken: String
        public var email: String?
        public var defaultOrgID: String?
        public var orgTitleByID: [String: String]
    }

    public static func parseDashboardLogin(_ data: Data) -> DashboardLoginInfo? {
        guard let root = JSON.parse(data),
              let user = root["user"],
              let sess = user["session"]?["sensitive_id"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !sess.isEmpty else {
            return nil
        }
        let email = user["email"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
        var titles: [String: String] = [:]
        var defaultOrgID: String?
        for item in user["orgs"]?["data"]?.array ?? [] {
            guard let id = item["id"]?.string, !id.isEmpty else { continue }
            if let title = item["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                titles[id] = title
            }
            if item["is_default"]?.bool == true {
                defaultOrgID = id
            }
        }
        return DashboardLoginInfo(
            sessionToken: sess,
            email: (email?.isEmpty == false) ? email : nil,
            defaultOrgID: defaultOrgID,
            orgTitleByID: titles
        )
    }

    public static func matchOpenAIOrg(
        email: String?,
        orgTitle: String?,
        orgs: [OpenAIOrgConfig]
    ) -> OpenAIOrgConfig? {
        guard !orgs.isEmpty else { return nil }
        let emailLow = (email ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !emailLow.isEmpty,
           let byEmail = orgs.first(where: { ($0.emailHint ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == emailLow }) {
            return byEmail
        }
        let titleLow = (orgTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !titleLow.isEmpty {
            if let exact = orgs.first(where: { $0.resolvedOrganizationName.lowercased() == titleLow }) {
                return exact
            }
            if let partial = orgs.first(where: {
                let target = $0.resolvedOrganizationName.lowercased()
                return !target.isEmpty && (titleLow.contains(target) || target.contains(titleLow))
            }) {
                return partial
            }
        }
        return orgs.count == 1 ? orgs.first : nil
    }

    /// Parses `GET https://api.openai.com/dashboard/billing/credit_grants` into a live `CachedPlatformBilling`
    /// with exact separation between expiring promotional/subscription grants (`chatgpt_api_credits_promo_*`)
    /// and purchased prepaid credits (`total_paid_available` / `in_*`).
    public static func parseDashboardCreditGrants(
        _ data: Data,
        orgID: String,
        organizationName: String,
        email: String?,
        now: Date
    ) -> CachedPlatformBilling? {
        guard let root = JSON.parse(data),
              let totalAvailable = root["total_available"]?.double else {
            return nil
        }

        struct GrantEntry {
            var id: String
            var amount: Double
            var used: Double
            var remaining: Double
            var effectiveAt: Date?
            var expiresAt: Date?
            var isPaid: Bool
        }

        var activePromo: [GrantEntry] = []
        var activePaid: [GrantEntry] = []

        for item in root["grants"]?["data"]?.array ?? [] {
            if item["is_scheduled"]?.bool == true { continue }
            let id = item["id"]?.string ?? ""
            let amount = item["grant_amount"]?.double ?? 0
            let used = item["used_amount"]?.double ?? 0
            let remaining = max(0, amount - used)
            let effectiveAt = item["effective_at"]?.double.map { Date(timeIntervalSince1970: $0) }
            let expiresAt = item["expires_at"]?.double.map { Date(timeIntervalSince1970: $0) }

            if let expiresAt, expiresAt <= now { continue }
            let isPaid: Bool = {
                if id.hasPrefix("in_") { return true }
                if id.lowercased().contains("promo") || id.lowercased().contains("chatgpt") { return false }
                if let eff = effectiveAt, let exp = expiresAt, exp.timeIntervalSince(eff) > 120 * 86_400 {
                    return true
                }
                return false
            }()

            if isPaid {
                if remaining > 0.004 {
                    activePaid.append(GrantEntry(id: id, amount: amount, used: used, remaining: remaining, effectiveAt: effectiveAt, expiresAt: expiresAt, isPaid: true))
                }
            } else {
                // Keep active promo grants (remaining > 0 or still within an unexpired cycle)
                if remaining > 0.004 || expiresAt != nil {
                    activePromo.append(GrantEntry(id: id, amount: amount, used: used, remaining: remaining, effectiveAt: effectiveAt, expiresAt: expiresAt, isPaid: false))
                }
            }
        }

        activePromo.sort { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }
        activePaid.sort { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }

        let paidAvailable = root["total_paid_available"]?.double
            ?? activePaid.reduce(0.0) { $0 + $1.remaining }
        let paidCredit: PurchasedCreditInfo? = paidAvailable >= 0.01
            ? PurchasedCreditInfo(
                remainingUSD: paidAvailable,
                grantedUSD: activePaid.isEmpty ? nil : activePaid.reduce(0.0) { $0 + $1.amount },
                expiresAt: activePaid.compactMap(\.expiresAt).min()
            )
            : nil

        var promoCredit: PromotionalCreditInfo?
        if !activePromo.isEmpty {
            let granted = activePromo.reduce(0.0) { $0 + $1.amount }
            let used = activePromo.reduce(0.0) { $0 + $1.used }
            let remaining = max(0, activePromo.reduce(0.0) { $0 + $1.remaining })
            let earliestExpiry = activePromo.compactMap(\.expiresAt).min()
            let earliestEffective = activePromo.compactMap(\.effectiveAt).min()
            let detail: String
            let positivePromo = activePromo.filter { $0.remaining >= 0.01 }
            if positivePromo.count > 1 {
                let parts = positivePromo.map { g -> String in
                    let amt = AIMFormat.amount(g.remaining, unit: "USD")
                    if let exp = g.expiresAt {
                        return "\(amt) exp. \(AIMFormat.shortDate(exp))"
                    }
                    return amt
                }
                detail = parts.joined(separator: " · ") + " · hors Codex via clé API"
            } else {
                detail = "API OpenAI (crédits abonnement ChatGPT · hors Codex via clé API)"
            }
            promoCredit = PromotionalCreditInfo(
                name: "Crédits API (abonnement ChatGPT)",
                grantedUSD: granted,
                remainingUSD: remaining,
                spentUSD: used,
                dateGranted: earliestEffective,
                expiresAt: earliestExpiry,
                appliesTo: detail,
                isEstimated: false
            )
        } else if totalAvailable - paidAvailable > 0.01 {
            let promoRem = max(0, totalAvailable - paidAvailable)
            promoCredit = PromotionalCreditInfo(
                name: "Crédits API (abonnement ChatGPT)",
                grantedUSD: promoRem,
                remainingUSD: promoRem,
                spentUSD: 0,
                appliesTo: "API OpenAI (crédits abonnement ChatGPT · hors Codex via clé API)",
                isEstimated: true
            )
        }

        return CachedPlatformBilling(
            orgID: orgID,
            organizationName: organizationName,
            accountEmail: email,
            capturedAt: now,
            source: AIMSource.openaiPlatformWeb,
            promotionalCredit: promoCredit,
            purchasedCredit: paidCredit,
            totalBalanceUSD: totalAvailable,
            monthlySpendUSD: promoCredit?.spentUSD
        )
    }

    public static func modelCount(from data: Data) -> Int? {
        guard let root = JSON.parse(data), let items = root["data"]?.array else { return nil }
        return items.count
    }

    public static func parseOrganizationCosts(_ data: Data) -> (spendUSD: Double, hasEntries: Bool, nextPage: String?)? {
        guard let page = parseCostsPage(data, projects: [:]) else { return nil }
        return (page.spendUSD, page.hasEntries, page.nextPage)
    }

    public static func parseProjects(_ data: Data) -> [String: String] {
        guard let root = JSON.parse(data), let items = root["data"]?.array else { return [:] }
        var out: [String: String] = [:]
        for item in items {
            let status = (item["status"]?.string ?? "active").lowercased()
            guard status != "archived" else { continue }
            guard let id = item["id"]?.string, !id.isEmpty else { continue }
            let name = item["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            out[id] = (name?.isEmpty == false) ? name! : id
        }
        return out
    }

    public static func parseCostsPage(
        _ data: Data,
        projects: [String: String]
    ) -> (spendUSD: Double, byProject: [String: Double], hasEntries: Bool, nextPage: String?)? {
        guard let root = JSON.parse(data), let buckets = root["data"]?.array else { return nil }
        var total = 0.0
        var byProject: [String: Double] = [:]
        var hasEntries = false
        for bucket in buckets {
            for item in bucket["results"]?.array ?? [] {
                let rawAmount: Double? = item["amount"]?["value"]?.double
                    ?? item["amount"]?["value"]?.string.flatMap(Double.init)
                    ?? item["amount"]?.double
                guard let amount = rawAmount else { continue }
                total += amount
                hasEntries = true
                if let pid = item["project_id"]?.string, !pid.isEmpty {
                    let scope = projects[pid] ?? pid
                    byProject[scope, default: 0] += amount
                } else {
                    byProject["Default", default: 0] += amount
                }
            }
        }
        let hasMore = root["has_more"]?.bool ?? false
        let nextPage = (hasMore ? root["next_page"]?.string : nil) ?? root["next_page"]?.string
        return (total, byProject, hasEntries, nextPage)
    }

    public static func parseProjectAPIKeys(
        _ data: Data,
        orgID: String,
        orgName: String,
        accountEmail: String?,
        projectName: String,
        projectCostUSD: Double?
    ) -> [APIKeyRecord] {
        guard let root = JSON.parse(data), let items = root["data"]?.array else { return [] }
        var out: [APIKeyRecord] = []
        for item in items {
            guard let id = item["id"]?.string, !id.isEmpty else { continue }
            let rawName = item["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (rawName?.isEmpty == false) ? rawName! : id
            let hint = item["redacted_value"]?.string ?? ""
            let created: Date? = item["created_at"]?.double.flatMap { ts in
                ts > 1_000_000_000 ? Date(timeIntervalSince1970: ts) : nil
            } ?? AIMDateParser.parse(item["created_at"])
            out.append(APIKeyRecord(
                id: "openai-admin:\(id)",
                orgID: orgID,
                name: name,
                keyHint: hint,
                linkedAccount: orgName,
                linkedEmail: accountEmail,
                scope: projectName,
                status: "active",
                createdAt: created,
                costUSD: projectCostUSD,
                source: "admin-api"
            ))
        }
        return out
    }
}

public enum MammouthAPIParser {
    public static func modelCount(from data: Data) -> Int? {
        guard let root = JSON.parse(data), let items = root["data"]?.array else { return nil }
        return items.count
    }
}

public enum ElevenLabsAPIParser {
    public struct SubscriptionInfo: Equatable, Sendable {
        public var tier: String?
        public var status: String?
        public var characterCount: Double
        public var characterLimit: Double
        public var remainingCharacters: Double
        public var resetsAt: Date?
        public var durationSeconds: TimeInterval
        public var canExtend: Bool
    }

    public static func parseSubscription(_ data: Data) -> SubscriptionInfo? {
        guard let root = JSON.parse(data), root.object != nil else { return nil }
        guard let limit = root["character_limit"]?.double, limit > 0 else { return nil }
        let used = max(0, root["character_count"]?.double ?? 0)
        let remaining = max(0, limit - used)
        let resetsAt: Date? = root["next_character_count_reset_unix"]?.double.flatMap { ts in
            ts > 1_000_000_000 ? Date(timeIntervalSince1970: ts) : nil
        }
        let refreshPeriod = (root["character_refresh_period"]?.string ?? root["billing_period"]?.string ?? "").lowercased()
        let duration: TimeInterval = refreshPeriod.contains("annual") || refreshPeriod.contains("year")
            ? 365 * 86_400
            : 30 * 86_400
        return SubscriptionInfo(
            tier: root["tier"]?.string,
            status: root["status"]?.string,
            characterCount: used,
            characterLimit: limit,
            remainingCharacters: remaining,
            resetsAt: resetsAt,
            durationSeconds: duration,
            canExtend: root["can_extend_character_limit"]?.bool ?? false
        )
    }

    public static func parseSnapshot(_ data: Data, now: Date) -> AccountSnapshot? {
        guard let sub = parseSubscription(data) else { return nil }
        let usedPct = QuotaMath.clampPercent((sub.characterCount / sub.characterLimit) * 100.0)
        let planLabel = AIMFormat.planDisplayName(sub.tier) ?? sub.tier?.capitalized
        let remText = "\(AIMFormat.amount(sub.remainingCharacters, unit: nil)) / \(AIMFormat.amount(sub.characterLimit, unit: "crédits")) restants"

        let window = QuotaMath.normalize(QuotaWindow(
            kind: .monthly,
            label: "Crédits mensuels",
            usedPercent: usedPct,
            usedAmount: sub.characterCount,
            limitAmount: sub.characterLimit,
            unit: "crédits",
            resetsAt: sub.resetsAt,
            validUntil: sub.resetsAt,
            windowSeconds: sub.durationSeconds,
            balance: sub.remainingCharacters,
            detail: remText
        ))

        var validities: [ValidityNotice] = []
        if let resetsAt = sub.resetsAt {
            validities.append(ValidityNotice(
                id: "elevenlabs|reset",
                accountID: ProviderKind.elevenLabs.accountID,
                accountName: ProviderKind.elevenLabs.displayName,
                title: "Renouvellement crédits ElevenLabs",
                kind: .creditRenewal,
                date: resetsAt,
                remainingSummary: remText,
                isEstimated: false
            ))
        }

        let statusNote = sub.status.map { "Statut : \($0)" }
        let noteParts = [remText, statusNote].compactMap { $0 }
        return AccountSnapshot(
            accountID: ProviderKind.elevenLabs.accountID,
            provider: .elevenLabs,
            displayName: ProviderKind.elevenLabs.displayName,
            capturedAt: now,
            source: AIMSource.elevenLabsAPI,
            windows: [window],
            validities: validities,
            planLabel: planLabel,
            note: noteParts.joined(separator: " · "),
            launchURL: ProviderKind.elevenLabs.defaultLaunchURL
        )
    }
}

// MARK: - Manual & Profile Sub-Quota Builders

public enum ManualSnapshotBuilder {
    public static func monthlyBudgetWindow(
        config: ManualBudgetConfig,
        label: String,
        now: Date,
        overrideSpendUSD: Double? = nil,
        calendar: Calendar = .current
    ) -> QuotaWindow? {
        let limit = config.monthlyLimit
        let activeSpend: Double?
        let activeBalance: Double?

        if let overrideSpendUSD {
            activeSpend = overrideSpendUSD
            activeBalance = nil
        } else {
            switch config.mode {
            case .spend:
                activeSpend = config.manualSpend
                activeBalance = nil
            case .balance:
                activeBalance = config.manualBalance
                activeSpend = nil
            }
        }
        guard limit != nil || activeSpend != nil || activeBalance != nil else { return nil }

        let start = ResetCalendar.startOfMonth(containing: now, calendar: calendar)
        let resets = config.validUntil ?? config.resetsAt ?? ResetCalendar.startOfNextMonth(after: now, calendar: calendar)
        let duration = max(24 * 3600, resets.timeIntervalSince(start))

        var window = QuotaWindow(
            kind: .monthly,
            label: label,
            unit: config.unit,
            resetsAt: resets,
            validUntil: resets,
            windowSeconds: duration
        )
        if let limit, limit > 0 { window.limitAmount = limit }
        if let spend = activeSpend {
            window.usedAmount = max(0, spend)
            if let limit, limit > 0 {
                window.usedPercent = spend / limit * 100
                window.balance = max(0, limit - spend)
            }
        } else if let balance = activeBalance {
            window.balance = max(0, balance)
            if let limit, limit > 0 {
                window.usedAmount = max(0, limit - balance)
                window.usedPercent = (limit - balance) / limit * 100
            }
        }
        return QuotaMath.normalize(window)
    }

    public static func monthlyBudget(
        provider: ProviderKind,
        accountID: String? = nil,
        displayName: String? = nil,
        label: String = "Mensuel",
        config: ManualBudgetConfig,
        now: Date,
        overrideSpendUSD: Double? = nil,
        source: String = AIMSource.manual,
        note: String? = nil,
        calendar: Calendar = .current
    ) -> AccountSnapshot? {
        guard let window = monthlyBudgetWindow(config: config, label: label, now: now, overrideSpendUSD: overrideSpendUSD, calendar: calendar) else {
            return nil
        }
        let targetID = accountID ?? provider.accountID
        let targetName = displayName ?? provider.displayName
        var validities: [ValidityNotice] = []
        if let validUntil = window.validUntil {
            let remStr = window.balance.map { AIMFormat.amount($0, unit: window.unit) + " restants" }
            validities.append(ValidityNotice(
                id: "\(targetID)|monthly-credit",
                accountID: targetID,
                accountName: targetName,
                title: "Renouvellement \(label)",
                kind: .creditRenewal,
                date: validUntil,
                remainingSummary: remStr,
                isEstimated: config.validUntil == nil && config.resetsAt == nil
            ))
        }
        return AccountSnapshot(
            accountID: targetID,
            provider: provider,
            displayName: targetName,
            capturedAt: now,
            source: source,
            windows: [window],
            validities: validities,
            note: note
        )
    }

    /// Synthesizes the Anthropic profile's `API 200 $/mois` and `Essai Claude Duet` windows + validity notices
    /// so every Anthropic profile (`claude`, `claude-work`, …) shows its complete picture.
    public static func anthropicProfileExtras(
        profile: AnthropicProfileConfig,
        existingWindows: [QuotaWindow],
        now: Date,
        home: String
    ) -> AccountSnapshot {
        var windows: [QuotaWindow] = []
        var validities: [ValidityNotice] = []

        // 1. API 200 $/mois (unless live claudeplatform or API cost_report already populated `.monthly`)
        let hasLiveMonthly = existingWindows.contains { $0.kind == .monthly }
        if !hasLiveMonthly {
            let capLabel = "API \(Int(profile.apiBudget.monthlyLimit ?? 200)) $/mois"
            if let apiWin = monthlyBudgetWindow(config: profile.apiBudget, label: capLabel, now: now) {
                windows.append(apiWin)
                if let validUntil = apiWin.validUntil {
                    let remStr = apiWin.balance.map { AIMFormat.amount($0, unit: "USD") + " restants" }
                    validities.append(ValidityNotice(
                        id: "\(profile.id)|api-credit",
                        accountID: profile.id,
                        accountName: "\(profile.displayName) · API",
                        title: "Validité crédits \(capLabel)",
                        kind: .creditRenewal,
                        date: validUntil,
                        remainingSummary: remStr,
                        isEstimated: profile.apiBudget.validUntil == nil
                    ))
                }
            }
        }

        // 2. Essai Claude Duet (skip synthetic placeholder when live Duet credits already populated `.trial`)
        let hasLiveTrial = existingWindows.contains { $0.kind == .trial }
        if !hasLiveTrial && profile.duetTrial.enabled {
            let used = profile.duetTrial.usedPercent
            let duetWin = QuotaMath.normalize(QuotaWindow(
                kind: .trial,
                label: "Claude Duet",
                usedPercent: used,
                resetsAt: profile.duetTrial.resetsAt ?? profile.duetTrial.validUntil,
                validUntil: profile.duetTrial.validUntil,
                windowSeconds: WindowKind.trial.defaultDuration,
                detail: profile.duetTrial.validUntil.map { "Valable jusqu'au \(AIMFormat.shortDate($0))" }
                    ?? (profile.duetTrial.note ?? "Relevé via CodexBar Web (≥ 0.88)")
            ))
            windows.append(duetWin)
            if let exp = profile.duetTrial.validUntil {
                validities.append(ValidityNotice(
                    id: "\(profile.id)|duet-trial",
                    accountID: profile.id,
                    accountName: "\(profile.displayName) · Duet",
                    title: "Fin d'essai Claude Duet",
                    kind: .trialExpiry,
                    date: exp,
                    remainingSummary: used.map { "\(AIMFormat.percent(100 - $0)) restant" }
                ))
            }
        }

        // 3. Optional manual subscription renewal date
        if let subEnd = profile.subscriptionValidUntil {
            validities.append(ValidityNotice(
                id: "\(profile.id)|sub-valid",
                accountID: profile.id,
                accountName: profile.displayName,
                title: "Renouvellement \(profile.displayName)",
                kind: .subscriptionRenewal,
                date: subEnd
            ))
        }

        return AccountSnapshot(
            accountID: profile.id,
            provider: .claudeProfile,
            displayName: profile.displayName,
            capturedAt: now,
            source: AIMSource.manual,
            windows: windows,
            validities: validities,
            accountEmail: profile.emailHint,
            launchCLI: "claude",
            launchEnvOverrides: profile.claudeEnvironment(home: home)
        )
    }

    public static func openClaw(config: OpenClawQuotaConfig, now: Date) -> AccountSnapshot? {
        guard config.enabled else { return nil }
        var windows: [QuotaWindow] = []
        var validities: [ValidityNotice] = []
        if let used = config.usedPercent {
            windows.append(QuotaMath.normalize(QuotaWindow(
                kind: config.windowKind,
                label: config.windowKind.defaultLabel,
                usedPercent: used,
                resetsAt: config.resetsAt,
                validUntil: config.validUntil,
                windowSeconds: config.windowKind.defaultDuration,
                detail: config.resetsAt.map { "Reset prévu le \(AIMFormat.shortDate($0))" }
            )))
        } else {
            windows.append(QuotaWindow(
                kind: config.windowKind,
                label: config.windowKind.defaultLabel,
                resetsAt: config.resetsAt,
                validUntil: config.validUntil,
                windowSeconds: config.windowKind.defaultDuration,
                detail: "Suivi manuel ou sonde shell (clique le crayon pour saisir % / reset)"
            ))
        }
        if let exp = config.validUntil {
            validities.append(ValidityNotice(
                id: "gemini-openclaw|valid",
                accountID: ProviderKind.geminiOpenClaw.accountID,
                accountName: ProviderKind.geminiOpenClaw.displayName,
                title: "Validité quota OpenClaw",
                kind: .creditRenewal,
                date: exp,
                remainingSummary: config.usedPercent.map { "\(AIMFormat.percent(100 - $0)) restant" }
            ))
        }
        return AccountSnapshot(
            accountID: ProviderKind.geminiOpenClaw.accountID,
            provider: .geminiOpenClaw,
            displayName: ProviderKind.geminiOpenClaw.displayName,
            capturedAt: now,
            source: AIMSource.manual,
            windows: windows,
            validities: validities,
            planLabel: "OpenClaw",
            note: config.note,
            launchURL: "https://gemini.google.com/app"
        )
    }

    public static func mammouth(
        config: MammouthConfig,
        apiModelCount: Int? = nil,
        now: Date
    ) -> AccountSnapshot? {
        guard config.enabled || apiModelCount != nil else { return nil }
        var windows: [QuotaWindow] = []
        var validities: [ValidityNotice] = []
        let resets = config.resetsAt ?? config.validUntil ?? ResetCalendar.startOfNextMonth(after: now)
        let monthStart = ResetCalendar.startOfMonth(containing: now)
        let duration = max(24 * 3600, resets.timeIntervalSince(monthStart))

        if let used = config.usedPercent {
            windows.append(QuotaMath.normalize(QuotaWindow(
                kind: .monthly,
                label: "Forfait \(config.planName)",
                usedPercent: used,
                resetsAt: resets,
                validUntil: config.validUntil ?? resets,
                windowSeconds: duration,
                detail: config.resetsAt.map { "Reset prévu le \(AIMFormat.shortDate($0))" }
            )))
        } else {
            windows.append(QuotaWindow(
                kind: .monthly,
                label: "Forfait \(config.planName)",
                resetsAt: config.resetsAt,
                validUntil: config.validUntil,
                windowSeconds: duration,
                detail: apiModelCount.map { "Clé API active · \($0) modèles · saisis ton % via le crayon" }
                    ?? "Suivi manuel ou sonde shell (clique le crayon pour saisir % / reset)"
            ))
        }

        if let apiWin = monthlyBudgetWindow(config: config.apiCredits, label: "Crédits API", now: now) {
            windows.append(apiWin)
        }

        if let exp = config.validUntil ?? config.resetsAt {
            validities.append(ValidityNotice(
                id: "mammouth|renew",
                accountID: ProviderKind.mammouth.accountID,
                accountName: ProviderKind.mammouth.displayName,
                title: "Renouvellement Mammouth (\(config.planName))",
                kind: .subscriptionRenewal,
                date: exp,
                remainingSummary: config.usedPercent.map { "\(AIMFormat.percent(100 - $0)) restant" }
            ))
        }

        let noteText: String? = {
            if let count = apiModelCount {
                return "API Mammouth active (\(count) modèles) · \(config.note ?? "chat multi-modèles")"
            }
            return config.note
        }()

        return AccountSnapshot(
            accountID: ProviderKind.mammouth.accountID,
            provider: .mammouth,
            displayName: ProviderKind.mammouth.displayName,
            capturedAt: now,
            source: apiModelCount != nil ? AIMSource.mammouth : AIMSource.manual,
            windows: windows,
            validities: validities,
            planLabel: config.planName,
            note: noteText,
            launchURL: "https://mammouth.ai/app"
        )
    }

    public static func customOffer(_ offer: CustomOffer, now: Date) -> AccountSnapshot? {
        guard let used = offer.usedPercent else { return nil }
        let win = QuotaMath.normalize(QuotaWindow(
            kind: offer.windowKind,
            label: offer.windowKind.defaultLabel,
            usedPercent: used,
            resetsAt: offer.resetsAt,
            validUntil: offer.validUntil,
            windowSeconds: offer.windowKind.defaultDuration
        ))
        var validities: [ValidityNotice] = []
        if let exp = offer.validUntil {
            validities.append(ValidityNotice(
                id: "custom:\(offer.id)|valid",
                accountID: "custom:\(offer.id)",
                accountName: offer.name,
                title: "Validité \(offer.name)",
                kind: .creditRenewal,
                date: exp,
                remainingSummary: "\(AIMFormat.percent(100 - used)) restant"
            ))
        }
        return AccountSnapshot(
            accountID: "custom:\(offer.id)",
            provider: .custom,
            displayName: offer.name,
            capturedAt: now,
            source: AIMSource.manual,
            windows: [win],
            validities: validities,
            note: offer.note,
            launchCLI: offer.launchCLI,
            launchURL: offer.webURL
        )
    }
}
