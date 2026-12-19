import Foundation

public enum DemoData {
    /// Three fictional Anthropic profiles matching the demo snapshots.
    public static var sampleProfiles: [AnthropicProfileConfig] {
        [
            AnthropicProfileConfig(
                id: "claude",
                displayName: "claude",
                organizationName: "Alex's Individual Org",
                configDir: "~/.claude",
                emailHint: "alex@example.com",
                codexBarSource: "web",
                usesClaudePlatformWeb: true,
                apiBudget: ManualBudgetConfig(monthlyLimit: 200, mode: .spend, manualSpend: nil, unit: "USD")
            ),
            AnthropicProfileConfig(
                id: "claude-work",
                displayName: "claude-work",
                organizationName: "Acme Studio",
                configDir: "~/.claude-work",
                emailHint: "alex@acme.example"
            ),
            AnthropicProfileConfig(
                id: "claude-client",
                displayName: "claude-client",
                organizationName: "Northwind Labs",
                configDir: "~/.claude-client",
                emailHint: "dev@northwind.example"
            )
        ]
    }

    public static func snapshots(now: Date) -> [AccountSnapshot] {
        [
            AccountSnapshot(
                accountID: "claude",
                provider: .claudeProfile,
                displayName: "claude",
                capturedAt: now,
                source: AIMSource.demo,
                windows: [
                    window(.weekly, used: 61, elapsed: 40, now: now),
                    window(.scopedWeekly, label: "Fable", used: 67, elapsed: 40, now: now),
                    monthly(label: "API 200 $/mois", usedUSD: 145, limitUSD: 200, elapsed: 60, unit: "USD", now: now),
                    QuotaWindow(kind: .trial, label: "Essai Claude Duet", usedPercent: 15, validUntil: now.addingTimeInterval(4 * 86_400))
                ],
                validities: [
                    ValidityNotice(id: "demo-claude-duet", accountID: "claude", accountName: "claude · Duet", title: "Fin d'essai Claude Duet", kind: .trialExpiry, date: now.addingTimeInterval(4 * 86_400), remainingSummary: "85 % restant")
                ],
                planLabel: "Max 20×",
                accountEmail: "alex@example.com",
                launchCLI: "claude"
            ),
            AccountSnapshot(
                accountID: "claude-work",
                provider: .claudeProfile,
                displayName: "claude-work",
                capturedAt: now,
                source: AIMSource.demo,
                windows: [
                    window(.weekly, used: 67, elapsed: 78, now: now),
                    window(.scopedWeekly, label: "Fable", used: 37, elapsed: 78, now: now),
                    monthly(label: "API 200 $/mois", usedUSD: 20, limitUSD: 200, elapsed: 60, unit: "USD", now: now),
                    QuotaWindow(kind: .trial, label: "Essai Claude Duet", usedPercent: 0, validUntil: now.addingTimeInterval(6 * 86_400))
                ],
                planLabel: "Max 20×",
                accountEmail: "alex@acme.example",
                launchCLI: "claude"
            ),
            AccountSnapshot(
                accountID: "claude-client",
                provider: .claudeProfile,
                displayName: "claude-client",
                capturedAt: now,
                source: AIMSource.demo,
                windows: [
                    window(.weekly, used: 100, elapsed: 65, now: now),
                    window(.scopedWeekly, label: "Fable", used: 0, elapsed: 65, now: now),
                    monthly(label: "API 200 $/mois", usedUSD: 0, limitUSD: 200, elapsed: 60, unit: "USD", now: now),
                    QuotaWindow(kind: .trial, label: "Essai Claude Duet", usedPercent: 0, validUntil: now.addingTimeInterval(9 * 86_400))
                ],
                planLabel: "Max 20×",
                accountEmail: "dev@northwind.example",
                launchCLI: "claude"
            ),
            AccountSnapshot(
                accountID: ProviderKind.antigravityGemini.accountID,
                provider: .antigravityGemini,
                displayName: ProviderKind.antigravityGemini.displayName,
                capturedAt: now,
                source: AIMSource.demo,
                windows: [
                    window(.session, used: 14, elapsed: 55, now: now),
                    window(.weekly, used: 7, elapsed: 15, now: now)
                ],
                launchCLI: "agy"
            ),
            AccountSnapshot(
                accountID: ProviderKind.geminiWeb.accountID,
                provider: .geminiWeb,
                displayName: ProviderKind.geminiWeb.displayName,
                capturedAt: now,
                source: AIMSource.demo,
                windows: [
                    window(.session, used: 0, elapsed: 30, now: now),
                    window(.weekly, used: 0, elapsed: 55, now: now)
                ],
                planLabel: "Web",
                launchURL: "https://gemini.google.com/app"
            ),
            AccountSnapshot(
                accountID: ProviderKind.geminiOpenClaw.accountID,
                provider: .geminiOpenClaw,
                displayName: ProviderKind.geminiOpenClaw.displayName,
                capturedAt: now,
                source: AIMSource.demo,
                windows: [
                    window(.daily, used: 100, elapsed: 40, now: now)
                ],
                planLabel: "OpenClaw",
                launchURL: "https://gemini.google.com/app"
            ),
            AccountSnapshot(
                accountID: ProviderKind.geminiAPI.accountID,
                provider: .geminiAPI,
                displayName: ProviderKind.geminiAPI.displayName,
                capturedAt: now,
                source: AIMSource.demo,
                windows: [
                    monthly(label: "API 100 $/mois", usedUSD: 18, limitUSD: 100, elapsed: 60, unit: "USD", now: now)
                ],
                planLabel: "Palier payant",
                launchCLI: "gemini"
            ),
            AccountSnapshot(
                accountID: ProviderKind.chatgptCodex.accountID,
                provider: .chatgptCodex,
                displayName: ProviderKind.chatgptCodex.displayName,
                capturedAt: now,
                source: AIMSource.demo,
                windows: [
                    window(.weekly, used: 64, elapsed: 52, now: now),
                    QuotaWindow(kind: .balance, label: "Crédits", unit: "crédits", balance: 44_218)
                ],
                validities: [
                    ValidityNotice(id: "demo-codex-reset", accountID: "chatgpt-codex", accountName: "ChatGPT / Codex", title: "Réinitialisation complète", kind: .resetCreditExpiry, date: now.addingTimeInterval(7 * 86_400), remainingSummary: "1 crédit de reset gratuit")
                ],
                planLabel: "Pro Lite",
                launchCLI: "codex"
            ),
            AccountSnapshot(
                accountID: ProviderKind.grok.accountID,
                provider: .grok,
                displayName: ProviderKind.grok.displayName,
                capturedAt: now,
                source: AIMSource.demo,
                windows: [
                    window(.weekly, used: 48, elapsed: 82, now: now)
                ],
                planLabel: "Premium",
                launchCLI: "grok"
            )
        ]
    }

    public static func samples(now: Date) -> [UsageSample] {
        let series: [(String, WindowKind, String, [Double])] = [
            ("claude", .weekly, "Hebdo", [12, 22, 34, 41, 49, 55, 61]),
            ("claude-work", .scopedWeekly, "Fable", [5, 10, 15, 22, 28, 33, 37]),
            ("antigravity-gemini", .weekly, "Hebdo", [1, 2, 3, 4, 5, 6, 7]),
            ("chatgpt-codex", .weekly, "Hebdo", [15, 24, 35, 42, 51, 58, 64]),
            ("grok", .weekly, "Hebdo", [8, 15, 22, 30, 36, 42, 48])
        ]
        var out: [UsageSample] = []
        for (id, kind, label, values) in series {
            for (idx, val) in values.enumerated() {
                let daysAgo = Double(values.count - 1 - idx)
                out.append(UsageSample(
                    accountID: id, windowKind: kind, label: label,
                    capturedAt: now.addingTimeInterval(-daysAgo * 86_400),
                    usedPercent: val
                ))
            }
        }
        return out
    }

    public static func scan(now: Date) -> ProjectScanResult {
        ProjectScanResult(
            projects: [
                ProjectInsight(
                    path: "/Users/demo/Coding/atlas",
                    name: "atlas",
                    branch: "feature/export",
                    dirtyFiles: ["Sources/Export.swift"],
                    lastCommitAt: now.addingTimeInterval(-2 * 86_400),
                    markers: [CodeMarker(file: "Sources/Export.swift", line: 42, kind: .fixme, text: "Gérer le timeout d'export")],
                    taskItems: [TaskFileItem(file: "TACHES.md", text: "Ajouter les tests d'intégration", done: false)],
                    issues: []
                )
            ],
            notes: []
        )
    }

    public static func apiPools(now: Date) -> [APICreditPoolReport] {
        [
            APICreditPoolReport(
                orgID: "claude-work",
                profileID: "claude-work",
                providerFamily: "anthropic",
                displayName: "claude-work",
                organizationName: "Acme Studio",
                accountEmail: "alex@acme.example",
                promotionalCredit: PromotionalCreditInfo(
                    name: "API credit (Ultra)",
                    grantedUSD: 200.0,
                    remainingUSD: 199.99,
                    spentUSD: 0.01,
                    dateGranted: now.addingTimeInterval(-5 * 86_400),
                    expiresAt: now.addingTimeInterval(26 * 86_400),
                    appliesTo: "Agent SDK, API, Batch API, Playground, Managed Agents"
                ),
                purchasedCredit: PurchasedCreditInfo(remainingUSD: 4.68, grantedUSD: 5.0, expiresAt: now.addingTimeInterval(338 * 86_400)),
                totalBalanceUSD: 204.67,
                monthlySpendUSD: 0.01,
                syncedAt: now,
                isLive: true,
                sourceLabel: "Console Anthropic",
                hasAdminKey: true,
                keys: [
                    APIKeyRecord(id: "demo-k1", orgID: "claude-work", name: "backend", keyHint: "sk-ant-api03-Qm4…a1Bc", linkedAccount: "Acme Studio", linkedEmail: "alex@acme.example", scope: "Default", createdAt: now.addingTimeInterval(-70 * 86_400), costUSD: nil, source: "admin-api"),
                    APIKeyRecord(id: "demo-k2", orgID: "claude-work", name: "batch-jobs", keyHint: "sk-ant-api03-Zt8…f2De", linkedAccount: "Acme Studio", linkedEmail: "alex@acme.example", scope: "Production", createdAt: now.addingTimeInterval(-70 * 86_400), costUSD: 0.0, source: "admin-api"),
                    APIKeyRecord(id: "demo-k3", orgID: "claude-work", name: "support-bot", keyHint: "sk-ant-api03-Lr2…g3Hi", linkedAccount: "Acme Studio", linkedEmail: "alex@acme.example", scope: "Default", createdAt: now.addingTimeInterval(-70 * 86_400), costUSD: nil, source: "admin-api")
                ],
                consoleURL: "https://platform.claude.com/spending/billing"
            ),
            APICreditPoolReport(
                orgID: "claude",
                profileID: "claude",
                providerFamily: "anthropic",
                displayName: "claude",
                organizationName: "Alex's Individual Org",
                accountEmail: "alex@example.com",
                promotionalCredit: PromotionalCreditInfo(
                    name: "API credit (Ultra)",
                    grantedUSD: 200.0,
                    remainingUSD: 0.09,
                    spentUSD: 199.91,
                    dateGranted: now.addingTimeInterval(-25 * 86_400),
                    expiresAt: now.addingTimeInterval(5 * 86_400),
                    appliesTo: "Agent SDK, API, Batch API, Playground"
                ),
                purchasedCredit: PurchasedCreditInfo(remainingUSD: 3.70, grantedUSD: 5.50, expiresAt: now.addingTimeInterval(363 * 86_400)),
                totalBalanceUSD: 3.79,
                monthlySpendUSD: 199.91,
                syncedAt: now,
                isLive: true,
                sourceLabel: "Console Anthropic",
                hasAdminKey: false,
                keys: [
                    APIKeyRecord(id: "demo-k4", orgID: "claude", name: "anthropic-default", keyHint: "sk-ant-api03-Vx7…k5Mn", linkedAccount: "Alex's Individual Org", linkedEmail: "alex@example.com", scope: "Default", createdAt: now.addingTimeInterval(-60 * 86_400), costUSD: 199.91, localEnvFile: "~/.config/aim/env", localEnvVar: "ANTHROPIC_API_KEY", source: "local-env")
                ],
                consoleURL: "https://platform.claude.com/spending/billing"
            ),
            APICreditPoolReport(
                orgID: "gemini-api",
                providerFamily: "gemini",
                displayName: "API Gemini · 100 $/mois",
                organizationName: "Google AI Studio",
                promotionalCredit: PromotionalCreditInfo(
                    name: "Crédits API Gemini",
                    grantedUSD: 100.0,
                    remainingUSD: 82.0,
                    spentUSD: 18.0,
                    dateGranted: now.addingTimeInterval(-18 * 86_400),
                    expiresAt: now.addingTimeInterval(12 * 86_400),
                    appliesTo: "Google AI Studio · Gemini API"
                ),
                totalBalanceUSD: 82.0,
                monthlySpendUSD: 18.0,
                syncedAt: now,
                isLive: true,
                sourceLabel: "Clé vérifiée",
                keys: [
                    APIKeyRecord(id: "demo-g1", orgID: "gemini-api", name: "gemini-default", keyHint: "AIzaSyD-demo0…q9Wz", linkedAccount: "Google AI Studio", scope: "Palier payant", createdAt: now.addingTimeInterval(-40 * 86_400), localEnvFile: "~/.config/aim/env", localEnvVar: "GEMINI_API_KEY", source: "local-env")
                ],
                consoleURL: "https://aistudio.google.com/apikey"
            ),
            APICreditPoolReport(
                orgID: "openai-api",
                billingKind: .paidPrepaid,
                providerFamily: "openai",
                displayName: "API OpenAI",
                organizationName: "OpenAI Platform",
                purchasedCredit: PurchasedCreditInfo(remainingUSD: 24.50),
                totalBalanceUSD: 24.50,
                monthlySpendUSD: 3.10,
                syncedAt: now,
                isLive: true,
                sourceLabel: "API OpenAI",
                statusSummary: "Clé active · 82 modèles",
                keys: [
                    APIKeyRecord(id: "demo-o1", orgID: "openai-api", name: "openai-default", keyHint: "sk-proj-demo1…ab12", linkedAccount: "OpenAI Platform", scope: "Pay-as-you-go", createdAt: now.addingTimeInterval(-50 * 86_400), localEnvFile: "~/.config/aim/env", localEnvVar: "OPENAI_API_KEY", source: "local-env")
                ],
                consoleURL: "https://platform.openai.com/settings/organization/billing/overview"
            ),
            APICreditPoolReport(
                orgID: "xai-api",
                billingKind: .paidPrepaid,
                providerFamily: "xai",
                displayName: "API xAI",
                organizationName: "xAI Console",
                purchasedCredit: PurchasedCreditInfo(remainingUSD: 15.00),
                totalBalanceUSD: 15.00,
                syncedAt: now,
                isLive: true,
                sourceLabel: "API xAI",
                statusSummary: "Clé active · solde prépayé",
                consoleURL: "https://console.x.ai/"
            ),
            APICreditPoolReport(
                orgID: "gemini-paid",
                billingKind: .paidPrepaid,
                providerFamily: "gemini",
                displayName: "API Gemini (payée)",
                organizationName: "Google AI Studio · Pay-as-you-go",
                purchasedCredit: PurchasedCreditInfo(remainingUSD: 40.00),
                totalBalanceUSD: 40.00,
                syncedAt: now,
                isLive: true,
                sourceLabel: "API Gemini",
                statusSummary: "Clé active · 50 modèles génératifs",
                keys: [
                    APIKeyRecord(id: "demo-gp1", orgID: "gemini-paid", name: "gemini-default", keyHint: "AIzaSyD-demo0…q9Wz", linkedAccount: "Google AI Studio", scope: "Palier payant", createdAt: now.addingTimeInterval(-40 * 86_400), localEnvFile: "~/.config/aim/env", localEnvVar: "GEMINI_API_KEY", source: "local-env")
                ],
                consoleURL: "https://aistudio.google.com/apikey"
            )
        ]
    }

    public static func localEnvKeys(now: Date) -> [LocalEnvKeyCandidate] {
        [
            LocalEnvKeyCandidate(fileName: "env", filePath: "~/.config/aim/env", envVar: "ANTHROPIC_API_KEY", providerFamily: "anthropic", keyHint: "sk-ant-api03-Vx7…k5Mn", modifiedAt: now, assignedOrgID: "claude"),
            LocalEnvKeyCandidate(fileName: "env", filePath: "~/.config/aim/env", envVar: "GEMINI_API_KEY", providerFamily: "gemini", keyHint: "AIzaSyD-demo0…q9Wz", modifiedAt: now, assignedOrgID: "gemini-api")
        ]
    }

    private static func window(_ kind: WindowKind, label: String? = nil, used: Double, elapsed: Double, now: Date) -> QuotaWindow {
        let dur = kind.defaultDuration ?? (7 * 86_400)
        let resets = now.addingTimeInterval(max(60, (1 - elapsed / 100) * dur))
        return QuotaWindow(kind: kind, label: label ?? kind.defaultLabel, usedPercent: used, remainingPercent: 100 - used, resetsAt: resets, windowSeconds: dur)
    }

    private static func monthly(label: String, usedUSD: Double, limitUSD: Double, elapsed: Double, unit: String, now: Date) -> QuotaWindow {
        let dur: TimeInterval = 30 * 86_400
        let resets = now.addingTimeInterval(max(3600, (1 - elapsed / 100) * dur))
        return QuotaMath.normalize(QuotaWindow(kind: .monthly, label: label, usedAmount: usedUSD, limitAmount: limitUSD, unit: unit, resetsAt: resets, validUntil: resets, windowSeconds: dur, balance: max(0, limitUSD - usedUSD)))
    }
}
