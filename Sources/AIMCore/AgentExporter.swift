import Foundation

// MARK: - Read-Only Local Env Key Scanner (`AppSettings.envDirectory`, `~/.config/aim/` by default)

public enum LocalEnvKeyScanner {
    /// Scans the env directory read-only and returns ONLY redacted key hints (`prefix14…suffix4`),
    /// file paths, and env var names. Never exposes raw secret strings.
    public static func scan(
        home: String,
        directory: String = AppSettings.default.envDirectory,
        assignments: [String: String] = [:]
    ) -> [LocalEnvKeyCandidate] {
        var settings = AppSettings.default
        settings.envDirectory = directory
        let dir = settings.expandedEnvDirectory(home: home)
        let displayDir = directory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AppSettings.default.envDirectory
            : directory.trimmingCharacters(in: .whitespacesAndNewlines)
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return [] }

        var results: [LocalEnvKeyCandidate] = []
        for name in names.sorted() {
            if name.hasPrefix(".") || name == "accounts" { continue }
            if name != "env" && !name.hasSuffix(".env") { continue }

            let fullPath = (dir as NSString).appendingPathComponent(name)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: fullPath, isDirectory: &isDir), !isDir.boolValue else { continue }
            guard fm.isReadableFile(atPath: fullPath) else { continue }

            let modified = (try? fm.attributesOfItem(atPath: fullPath)[.modificationDate]) as? Date
            let parsed = SecretResolver.parseDotEnv(at: fullPath)
            let tildePath = (displayDir as NSString).appendingPathComponent(name)

            for (envVar, rawValue) in parsed.sorted(by: { $0.key < $1.key }) {
                guard let family = providerFamily(for: envVar, value: rawValue) else { continue }
                let id = "\(name)|\(envVar)"
                let assigned = assignments[id] ?? defaultAssignment(fileName: name, family: family)
                results.append(LocalEnvKeyCandidate(
                    fileName: name,
                    filePath: tildePath,
                    envVar: envVar,
                    providerFamily: family,
                    keyHint: APIKeyRecord.redactIfRaw(rawValue),
                    modifiedAt: modified,
                    assignedOrgID: assigned
                ))
            }
        }
        return results
    }

    private static func providerFamily(for envVar: String, value: String) -> String? {
        let upper = envVar.uppercased()
        if upper.contains("ANTHROPIC") || value.hasPrefix("sk-ant-") {
            return "anthropic"
        }
        if upper.contains("GEMINI") || upper == "GOOGLE_API_KEY" {
            return "gemini"
        }
        if upper.contains("XAI") || upper.contains("GROK")
            || upper == "X_API_KEY" || upper == "X_BEARER_TOKEN"
            || upper == "TWITTER_API_KEY" || upper == "TWITTER_BEARER_TOKEN" {
            return "xai"
        }
        if upper.contains("OPENAI") {
            return "openai"
        }
        if upper.contains("ELEVENLABS") || upper == "XI_API_KEY" {
            return "elevenlabs"
        }
        if upper.contains("MAMMOUTH") {
            return "mammouth"
        }
        return nil
    }

    private static func defaultAssignment(fileName: String, family: String) -> String? {
        switch family {
        case "gemini":
            return ProviderKind.geminiAPI.accountID
        case "openai":
            return ProviderKind.openaiAPI.accountID
        case "xai":
            return ProviderKind.xaiAPI.accountID
        case "elevenlabs":
            return ProviderKind.elevenLabs.accountID
        case "mammouth":
            return ProviderKind.mammouth.accountID
        default:
            return nil
        }
    }
}

// MARK: - Machine-Readable Agent Export (`~/.local/share/AIM/quotas.json`)

public struct AgentQuotaExport: Codable, Sendable {
    public struct RecommendedCredit: Codable, Sendable {
        public var org_id: String
        public var org_name: String
        public var provider: String
        public var promotional_remaining_usd: Double
        public var promotional_granted_usd: Double
        public var promotional_spent_usd: Double
        public var purchased_balance_usd: Double
        public var expires_at: Date?
        public var days_until_expiry: Int?
        public var keys: [ExportKey]
    }

    public struct ExportPromo: Codable, Sendable {
        public var name: String
        public var granted_usd: Double
        public var spent_usd: Double
        public var remaining_usd: Double
        public var used_percent: Double
        public var date_granted: Date?
        public var expires_at: Date?
        public var days_until_expiry: Int?
        public var applies_to: String?
        public var is_estimated: Bool
    }

    public struct ExportKey: Codable, Sendable {
        public var name: String
        public var key_hint: String
        public var scope: String
        public var status: String
        public var linked_account: String?
        public var created_at: Date?
        public var expires_at: Date?
        public var cost_usd: Double?
        public var local_env_file: String?
        public var local_env_var: String?
        public var source: String
    }

    public struct ExportPool: Codable, Sendable {
        public var org_id: String
        public var billing_kind: String
        public var display_name: String
        public var org_name: String
        public var provider: String
        public var account_email: String?
        public var source: String
        public var status_summary: String?
        public var is_live: Bool
        public var synced_at: Date?
        public var promotional_credit: ExportPromo?
        public var purchased_balance_usd: Double?
        public var purchased_expires_at: Date?
        public var total_balance_usd: Double?
        public var monthly_spend_usd: Double?
        public var usable_balance_usd: Double
        public var keys: [ExportKey]
    }

    public struct ExportLocalKey: Codable, Sendable {
        public var file: String
        public var env_var: String
        public var provider: String
        public var key_hint: String
        public var assigned_org_id: String?
    }

    public struct ExportSubscription: Codable, Sendable {
        public var account_id: String
        public var display_name: String
        public var provider: String
        public var plan: String?
        public var source: String?
        public var captured_at: Date?
        public var is_stale: Bool?
        public var health: String
        public var is_under_used: Bool
        public var surplus_percent: Double?
        public var windows: [ExportWindow]
    }

    public struct ExportWindow: Codable, Sendable {
        public var kind: String
        public var label: String
        public var remaining_percent: Double?
        public var used_percent: Double?
        public var resets_at: Date?
        public var valid_until: Date?
        public var balance: String?
        public var is_blocked_by_parent: Bool
    }

    public var schema_version: Int
    public var generated_at: Date
    public var using_demo_data: Bool
    public var note: String
    public var recommended_api_credit: RecommendedCredit?
    public var api_credit_pools: [ExportPool]
    public var paid_api_keys: [ExportPool]
    public var local_env_keys: [ExportLocalKey]
    public var subscription_quotas: [ExportSubscription]
}

public enum AgentSnapshotExporter {
    public static func buildPayload(from state: DashboardState, now: Date = Date()) -> AgentQuotaExport {
        func mapPool(_ pool: APICreditPoolReport) -> AgentQuotaExport.ExportPool {
            let promo: AgentQuotaExport.ExportPromo? = pool.promotionalCredit.map { p in
                let days = p.expiresAt.map { max(0, Int(ceil($0.timeIntervalSince(now) / 86_400))) }
                return AgentQuotaExport.ExportPromo(
                    name: p.name,
                    granted_usd: round2(p.grantedUSD),
                    spent_usd: round2(p.spentUSD),
                    remaining_usd: round2(p.remainingUSD),
                    used_percent: round2(p.usedPercent),
                    date_granted: p.dateGranted,
                    expires_at: p.expiresAt,
                    days_until_expiry: days,
                    applies_to: p.appliesTo,
                    is_estimated: p.isEstimated
                )
            }
            let keys = pool.keys.map { k in
                AgentQuotaExport.ExportKey(
                    name: k.name,
                    key_hint: APIKeyRecord.redactIfRaw(k.keyHint),
                    scope: k.scope,
                    status: k.status,
                    linked_account: k.linkedEmail ?? k.linkedAccount,
                    created_at: k.createdAt,
                    expires_at: k.expiresAt,
                    cost_usd: k.costUSD.map(round2),
                    local_env_file: k.localEnvFile,
                    local_env_var: k.localEnvVar,
                    source: k.source
                )
            }
            return AgentQuotaExport.ExportPool(
                org_id: pool.orgID,
                billing_kind: pool.billingKind.rawValue,
                display_name: pool.displayName,
                org_name: pool.organizationName,
                provider: pool.providerFamily,
                account_email: pool.accountEmail,
                source: pool.sourceLabel,
                status_summary: pool.statusSummary,
                is_live: pool.isLive,
                synced_at: pool.syncedAt,
                promotional_credit: promo,
                purchased_balance_usd: pool.purchasedCredit.map { round2($0.remainingUSD) },
                purchased_expires_at: pool.purchasedCredit?.expiresAt,
                total_balance_usd: pool.totalBalanceUSD.map(round2),
                monthly_spend_usd: pool.monthlySpendUSD.map(round2),
                usable_balance_usd: round2(pool.usableBalanceUSD),
                keys: keys
            )
        }

        let promoPools = state.promotionalPools.map(mapPool)
        let paidPools = state.paidPools.map(mapPool)

        // Best pool for an agent to spend: strictly promotional credit > $1 (never paid prepaid keys!).
        let bestPool = state.promotionalPools
            .filter { $0.promotionalRemainingUSD >= 1.0 }
            .sorted { a, b in
                let expA = a.promotionalCredit?.expiresAt ?? Date.distantFuture
                let expB = b.promotionalCredit?.expiresAt ?? Date.distantFuture
                if abs(expA.timeIntervalSince(expB)) > 86_400 {
                    return expA < expB
                }
                return a.promotionalRemainingUSD > b.promotionalRemainingUSD
            }
            .first

        let recommended: AgentQuotaExport.RecommendedCredit? = bestPool.map { pool in
            let exp = pool.promotionalCredit?.expiresAt
            let days = exp.map { max(0, Int(ceil($0.timeIntervalSince(now) / 86_400))) }
            let exportKeys = pool.keys.map { k in
                AgentQuotaExport.ExportKey(
                    name: k.name,
                    key_hint: APIKeyRecord.redactIfRaw(k.keyHint),
                    scope: k.scope,
                    status: k.status,
                    linked_account: k.linkedEmail ?? k.linkedAccount,
                    created_at: k.createdAt,
                    expires_at: k.expiresAt,
                    cost_usd: k.costUSD.map(round2),
                    local_env_file: k.localEnvFile,
                    local_env_var: k.localEnvVar,
                    source: k.source
                )
            }
            return AgentQuotaExport.RecommendedCredit(
                org_id: pool.orgID,
                org_name: pool.organizationName,
                provider: pool.providerFamily,
                promotional_remaining_usd: round2(pool.promotionalRemainingUSD),
                promotional_granted_usd: round2(pool.promotionalGrantedUSD),
                promotional_spent_usd: round2(pool.promotionalSpentUSD),
                purchased_balance_usd: round2(pool.purchasedCredit?.remainingUSD ?? 0),
                expires_at: exp,
                days_until_expiry: days,
                keys: exportKeys
            )
        }

        let locals = state.localEnvKeys.map { c in
            AgentQuotaExport.ExportLocalKey(
                file: c.filePath,
                env_var: c.envVar,
                provider: c.providerFamily,
                key_hint: APIKeyRecord.redactIfRaw(c.keyHint),
                assigned_org_id: c.assignedOrgID
            )
        }

        let subs = state.activeAccounts.map { acc in
            AgentQuotaExport.ExportSubscription(
                account_id: acc.accountID,
                display_name: acc.displayName,
                provider: acc.provider.rawValue,
                plan: acc.planLabel,
                source: acc.source,
                captured_at: acc.capturedAt,
                is_stale: acc.isStale,
                health: acc.worstHealth.rawValue,
                is_under_used: acc.isUnderUsed,
                surplus_percent: acc.surplusPercent.map(round2),
                windows: acc.windows.map { w in
                    AgentQuotaExport.ExportWindow(
                        kind: w.kind.rawValue,
                        label: w.label,
                        remaining_percent: w.remainingPercent.map(round2),
                        used_percent: w.usedPercent.map(round2),
                        resets_at: w.resetsAt,
                        valid_until: w.validUntil,
                        balance: w.balanceText,
                        is_blocked_by_parent: w.isBlockedByParent
                    )
                }
            )
        }

        return AgentQuotaExport(
            schema_version: 2,
            generated_at: state.generatedAt,
            using_demo_data: state.usingDemoData,
            note: "Metadata only — no raw API keys are ever written here. Prefer api_credit_pools (expiring promotional credits) over paid_api_keys (out-of-pocket prepaid).",
            recommended_api_credit: recommended,
            api_credit_pools: promoPools,
            paid_api_keys: paidPools,
            local_env_keys: locals,
            subscription_quotas: subs
        )
    }

    public static func encodeJSON(from state: DashboardState, now: Date = Date()) -> Data? {
        let payload = buildPayload(from: state, now: now)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(payload)
    }

    public static func write(state: DashboardState, to path: String, now: Date = Date()) {
        guard !state.usingDemoData, let data = encodeJSON(from: state, now: now) else { return }
        let dir = (path as NSString).deletingLastPathComponent
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir)
        let url = URL(fileURLWithPath: path)
        try? data.write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
    }

    /// Generates a crisp Markdown summary ready to paste into any agent prompt.
    public static func markdownSummary(from state: DashboardState, now: Date = Date()) -> String {
        var lines: [String] = []
        lines.append("# AIM · Crédits API & Clés disponibles")
        lines.append("Source live JSON : `\(state.agentExportPath)`")
        lines.append("")
        lines.append("## Crédits API offerts (à consommer en priorité)")
        for pool in state.promotionalPools {
            let promoStr: String
            if let p = pool.promotionalCredit {
                let exp = p.expiresAt.map { " · expire \(AIMFormat.shortDate($0)) (\(AIMFormat.validityCountdown(to: $0, now: now)))" } ?? ""
                promoStr = "Offerts : **\(AIMFormat.amount(p.remainingUSD, unit: "USD"))** / \(AIMFormat.amount(p.grantedUSD, unit: "USD")) (dépensé \(AIMFormat.amount(p.spentUSD, unit: "USD"))\(exp))"
            } else {
                promoStr = "Offerts : non renseigné"
            }
            let purchStr = pool.purchasedCredit.map { " · Prépayé : \(AIMFormat.amount($0.remainingUSD, unit: "USD"))" } ?? ""
            lines.append("- **\(pool.organizationName)** (`\(pool.orgID)`) — \(promoStr)\(purchStr)")
            for key in pool.keys {
                let envPart = key.localEnvFile.map { " → `\($0)` (`\(key.localEnvVar ?? "API_KEY")`)" } ?? ""
                lines.append("  - Clé `\(key.name)` (`\(key.keyHint)`) · Scope `\(key.scope)`\(envPart)")
            }
        }
        if !state.paidPools.isEmpty {
            lines.append("")
            lines.append("## Clés API payées (crédit prépayé — hors quotas à écouler)")
            for pool in state.paidPools {
                let bal = pool.purchasedCredit.map { AIMFormat.amount($0.remainingUSD, unit: "USD") } ?? "solde non saisi"
                let status = pool.statusSummary.map { " · \($0)" } ?? ""
                lines.append("- **\(pool.displayName)** (`\(pool.orgID)`) — Prépayé : \(bal)\(status)")
                for key in pool.keys {
                    let envPart = key.localEnvFile.map { " → `\($0)` (`\(key.localEnvVar ?? "API_KEY")`)" } ?? ""
                    lines.append("  - Clé `\(key.name)` (`\(key.keyHint)`)\(envPart)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func round2(_ value: Double) -> Double {
        (value * 100.0).rounded() / 100.0
    }
}
