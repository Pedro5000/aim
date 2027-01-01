import Foundation

public enum AIMVersion {
    public static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    public static let keychainService = "com.aim.monitor"
}

// MARK: - Providers & Profiles

public enum ProviderKind: String, Codable, CaseIterable, Sendable {
    // Anthropic (supports multiple named profiles: claude, claude-work, …)
    case claudeProfile
    case claudeDuet
    case anthropicAPI

    // Google & Gemini family
    case antigravityGemini
    case antigravityClaude
    case geminiWeb
    case geminiOpenClaw
    case geminiCLI
    case geminiMonthlyCredits
    case geminiAPI

    // OpenAI
    case chatgptCodex
    case openaiAPI

    // xAI & Grok
    case grok
    case grokExternal
    case xaiAPI

    // Other
    case elevenLabs
    case mammouth
    case cursor
    case custom

    public var accountID: String {
        switch self {
        case .claudeProfile: return "claude"
        case .claudeDuet: return "claude-duet"
        case .anthropicAPI: return "anthropic-api"
        case .antigravityGemini: return "antigravity-gemini"
        case .antigravityClaude: return "antigravity-claude"
        case .geminiWeb: return "gemini-web"
        case .geminiOpenClaw: return "gemini-openclaw"
        case .geminiCLI: return "gemini-cli"
        case .geminiMonthlyCredits: return "gemini-monthly-credits"
        case .geminiAPI: return "gemini-api"
        case .chatgptCodex: return "chatgpt-codex"
        case .openaiAPI: return "openai-api"
        case .grok: return "grok"
        case .grokExternal: return "grok-external"
        case .xaiAPI: return "xai-api"
        case .elevenLabs: return "elevenlabs"
        case .mammouth: return "mammouth"
        case .cursor: return "cursor"
        case .custom: return "custom"
        }
    }

    public var displayName: String {
        switch self {
        case .claudeProfile: return "Claude"
        case .claudeDuet: return "Claude Duet"
        case .anthropicAPI: return "API Anthropic"
        case .antigravityGemini: return "Antigravity · Gemini"
        case .antigravityClaude: return "Antigravity · Claude / GPT"
        case .geminiWeb: return "Gemini Web"
        case .geminiOpenClaw: return "Gemini · OpenClaw"
        case .geminiCLI: return "Gemini CLI"
        case .geminiMonthlyCredits: return "Crédits mensuels Gemini"
        case .geminiAPI: return "API Gemini · 100 $/mois"
        case .chatgptCodex: return "ChatGPT / Codex"
        case .openaiAPI: return "API OpenAI"
        case .grok: return "Grok / Grok Build"
        case .grokExternal: return "Grok · Pay-as-you-go"
        case .xaiAPI: return "API xAI"
        case .elevenLabs: return "ElevenLabs"
        case .mammouth: return "Mammouth AI"
        case .cursor: return "Cursor"
        case .custom: return "Offre perso"
        }
    }

    public var subtitle: String {
        switch self {
        case .claudeProfile: return "Abonnement Claude & Claude Code"
        case .claudeDuet: return "Essai complémentaire Claude Duet"
        case .anthropicAPI: return "Crédits API Anthropic (200 $/mois)"
        case .antigravityGemini: return "Modèles Gemini via Antigravity (agy)"
        case .antigravityClaude: return "Claude Opus & Sonnet inclus dans Antigravity"
        case .geminiWeb: return "Application web Gemini (5 h & Hebdo)"
        case .geminiOpenClaw: return "Quota Gemini dédié OpenClaw"
        case .geminiCLI: return "Quota Gemini en ligne de commande"
        case .geminiMonthlyCredits: return "Crédits mensuels Google AI Pro / Ultra"
        case .geminiAPI: return "Google AI Studio (100 $/mois · GEMINI_API_KEY)"
        case .chatgptCodex: return "Abonnement ChatGPT & Codex CLI"
        case .openaiAPI: return "Organisations API OpenAI (crédits offerts & prépayé)"
        case .grok: return "Forfait hebdomadaire Grok / Grok Build"
        case .grokExternal: return "Modèles externes et pay-as-you-go"
        case .xaiAPI: return "Clé API xAI (crédit prépayé)"
        case .elevenLabs: return "Crédits voix & SFX (API ElevenLabs)"
        case .mammouth: return "Abonnement multi-modèles & API Mammouth AI"
        case .cursor: return "Abonnement Cursor"
        case .custom: return "Offre configurée manuellement ou par sonde"
        }
    }

    public var sectionTitle: String {
        switch self {
        case .claudeProfile, .claudeDuet, .anthropicAPI:
            return "Anthropic"
        case .antigravityGemini, .antigravityClaude, .geminiWeb, .geminiOpenClaw, .geminiCLI, .geminiMonthlyCredits, .geminiAPI:
            return "Google & Gemini"
        case .chatgptCodex, .openaiAPI:
            return "OpenAI"
        case .grok, .grokExternal, .xaiAPI:
            return "xAI & Grok"
        case .elevenLabs, .mammouth, .cursor:
            return "Autres outils"
        case .custom:
            return "Offres personnalisées"
        }
    }

    public var symbolName: String {
        switch self {
        case .claudeProfile, .claudeDuet, .anthropicAPI:
            return "cpu"
        case .antigravityGemini, .geminiWeb, .geminiCLI, .geminiMonthlyCredits, .geminiAPI:
            return "sparkles"
        case .antigravityClaude:
            return "cpu.fill"
        case .geminiOpenClaw:
            return "flame"
        case .chatgptCodex, .openaiAPI:
            return "terminal"
        case .grok, .grokExternal, .xaiAPI:
            return "bolt.horizontal.circle"
        case .elevenLabs:
            return "waveform"
        case .mammouth:
            return "bubble.left.and.text.bubble.right"
        case .cursor:
            return "cursorarrow.rays"
        case .custom:
            return "slider.horizontal.3"
        }
    }

    public var defaultLaunchCLI: String? {
        switch self {
        case .claudeProfile: return "claude"
        case .antigravityGemini, .antigravityClaude: return "agy"
        case .chatgptCodex: return "codex"
        case .grok, .grokExternal: return "grok"
        case .geminiCLI, .geminiAPI: return "gemini"
        case .xaiAPI, .openaiAPI: return "zsh"
        case .cursor: return "cursor"
        case .claudeDuet, .anthropicAPI, .geminiWeb, .geminiOpenClaw, .geminiMonthlyCredits, .elevenLabs, .mammouth, .custom: return nil
        }
    }

    public var defaultLaunchURL: String? {
        switch self {
        case .claudeDuet: return "https://claude.ai/new"
        case .anthropicAPI: return "https://console.anthropic.com/settings/billing"
        case .geminiWeb, .geminiMonthlyCredits, .geminiOpenClaw: return "https://gemini.google.com/app"
        case .openaiAPI: return "https://platform.openai.com/settings/organization/billing/overview"
        case .elevenLabs: return "https://elevenlabs.io/app/subscription"
        case .mammouth: return "https://mammouth.ai/app"
        default: return nil
        }
    }

    public static var sectionOrder: [String] {
        ["Anthropic", "Google & Gemini", "OpenAI", "xAI & Grok", "Autres outils", "Offres personnalisées"]
    }

    public static var quietCatalogOrder: [ProviderKind] {
        [.elevenLabs, .mammouth, .geminiCLI, .geminiMonthlyCredits]
    }

    public var family: ProviderFamily {
        switch self {
        case .claudeProfile, .claudeDuet, .anthropicAPI:
            return .anthropic
        case .antigravityGemini, .antigravityClaude, .geminiWeb, .geminiOpenClaw, .geminiCLI, .geminiMonthlyCredits, .geminiAPI:
            return .gemini
        case .chatgptCodex, .openaiAPI:
            return .openai
        case .grok, .grokExternal, .xaiAPI:
            return .xai
        case .elevenLabs, .mammouth, .cursor, .custom:
            return .other
        }
    }
}

public enum ProviderFamily: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case anthropic
    case gemini
    case openai
    case xai
    case other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .anthropic: return "Anthropic"
        case .gemini: return "Google & Gemini"
        case .openai: return "OpenAI"
        case .xai: return "xAI & Grok"
        case .other: return "Autres outils"
        }
    }

    public var shortName: String {
        switch self {
        case .anthropic: return "Anthropic"
        case .gemini: return "Gemini"
        case .openai: return "OpenAI"
        case .xai: return "xAI"
        case .other: return "Autres"
        }
    }

    public var subtitle: String {
        switch self {
        case .anthropic: return "Comptes Claude, Fable, essais Duet et crédits API offerts"
        case .gemini: return "Antigravity, Gemini Web, OpenClaw et crédits API Google"
        case .openai: return "ChatGPT / Codex, crédits API offerts et clés OpenAI"
        case .xai: return "Grok / Grok Build et solde prépayé xAI"
        case .other: return "ElevenLabs, Mammouth AI et offres complémentaires"
        }
    }

    public var symbolName: String {
        switch self {
        case .anthropic: return "cpu"
        case .gemini: return "sparkles"
        case .openai: return "terminal"
        case .xai: return "bolt.horizontal.circle"
        case .other: return "square.grid.2x2"
        }
    }

    public func matches(_ provider: ProviderKind) -> Bool {
        provider.family == self
    }

    public func matches(poolFamily: String) -> Bool {
        switch poolFamily.lowercased() {
        case "anthropic", "claude":
            return self == .anthropic
        case "gemini", "google", "googledeveloper":
            return self == .gemini
        case "openai", "chatgpt", "codex":
            return self == .openai
        case "xai", "grok":
            return self == .xai
        default:
            return self == .other
        }
    }

    public static func from(sectionTitle: String) -> ProviderFamily? {
        switch sectionTitle {
        case "Anthropic": return .anthropic
        case "Google & Gemini": return .gemini
        case "OpenAI": return .openai
        case "xAI & Grok": return .xai
        case "Autres outils", "Offres personnalisées": return .other
        default: return nil
        }
    }
}

public struct ProviderFocusSummary: Equatable, Sendable {
    public var family: ProviderFamily
    public var accounts: [AccountReport]
    public var silentAccounts: [AccountReport]
    public var promotionalPools: [APICreditPoolReport]
    public var paidPools: [APICreditPoolReport]
    public var localEnvKeys: [LocalEnvKeyCandidate]
    public var validities: [ValidityNotice]
    public var opportunities: [PassiveOpportunity]
    public var worstHealth: QuotaHealth
    public var bestAccountID: String?
    public var bestAccountName: String?
    public var bestWindowLabel: String?
    public var bestRemainingPercent: Double?
    public var bestSurplusPercent: Double?
    public var promotionalRemainingUSD: Double
    public var promotionalGrantedUSD: Double
    public var paidBalanceUSD: Double
    public var nextValidity: ValidityNotice?

    public var hasContent: Bool {
        !accounts.isEmpty || !promotionalPools.isEmpty || !paidPools.isEmpty
    }
}

public enum WindowKind: String, Codable, CaseIterable, Sendable {
    case session
    case daily
    case weekly
    case scopedWeekly
    case monthly
    case trial
    case rateLimit
    case balance
    case other

    public var defaultLabel: String {
        switch self {
        case .session: return "5 h"
        case .daily: return "24 h"
        case .weekly: return "Hebdo"
        case .scopedWeekly: return "Fable"
        case .monthly: return "Mensuel"
        case .trial: return "Essai Duet"
        case .rateLimit: return "Débit RPM"
        case .balance: return "Crédits"
        case .other: return "Fenêtre"
        }
    }

    public var defaultDuration: TimeInterval? {
        switch self {
        case .session: return 5 * 3600
        case .daily: return 24 * 3600
        case .weekly, .scopedWeekly: return 7 * 24 * 3600
        case .monthly: return 30 * 24 * 3600
        case .trial: return 30 * 24 * 3600
        case .rateLimit: return 60
        case .balance, .other: return nil
        }
    }

    public var sortRank: Int {
        switch self {
        case .session: return 0
        case .daily: return 1
        case .weekly: return 2
        case .scopedWeekly: return 3
        case .monthly: return 4
        case .trial: return 5
        case .rateLimit: return 6
        case .balance: return 7
        case .other: return 8
        }
    }
}

public enum ValidityKind: String, Codable, Sendable {
    case trialExpiry
    case creditRenewal
    case resetCreditExpiry
    case subscriptionRenewal
    case quotaReset

    public var label: String {
        switch self {
        case .trialExpiry: return "Fin d'essai"
        case .creditRenewal: return "Validité crédits"
        case .resetCreditExpiry: return "Crédit de reset"
        case .subscriptionRenewal: return "Renouvellement"
        case .quotaReset: return "Reset quota"
        }
    }

    public var symbolName: String {
        switch self {
        case .trialExpiry: return "hourglass"
        case .creditRenewal: return "dollarsign.circle"
        case .resetCreditExpiry: return "arrow.counterclockwise.circle"
        case .subscriptionRenewal: return "calendar.badge.clock"
        case .quotaReset: return "clock.arrow.circlepath"
        }
    }
}

public struct ValidityNotice: Equatable, Sendable, Identifiable {
    public var id: String
    public var accountID: String
    public var accountName: String
    public var title: String
    public var kind: ValidityKind
    public var date: Date
    public var remainingSummary: String?
    public var isEstimated: Bool

    public init(
        id: String,
        accountID: String,
        accountName: String,
        title: String,
        kind: ValidityKind,
        date: Date,
        remainingSummary: String? = nil,
        isEstimated: Bool = false
    ) {
        self.id = id
        self.accountID = accountID
        self.accountName = accountName
        self.title = title
        self.kind = kind
        self.date = date
        self.remainingSummary = remainingSummary
        self.isEstimated = isEstimated
    }
}

public struct QuotaWindow: Equatable, Sendable {
    public var kind: WindowKind
    public var label: String
    public var usedPercent: Double?
    public var remainingPercent: Double?
    public var usedAmount: Double?
    public var limitAmount: Double?
    public var unit: String?
    public var resetsAt: Date?
    public var validUntil: Date?
    public var windowSeconds: TimeInterval?
    public var balance: Double?
    public var detail: String?

    public init(
        kind: WindowKind,
        label: String? = nil,
        usedPercent: Double? = nil,
        remainingPercent: Double? = nil,
        usedAmount: Double? = nil,
        limitAmount: Double? = nil,
        unit: String? = nil,
        resetsAt: Date? = nil,
        validUntil: Date? = nil,
        windowSeconds: TimeInterval? = nil,
        balance: Double? = nil,
        detail: String? = nil
    ) {
        self.kind = kind
        self.label = label ?? kind.defaultLabel
        self.usedPercent = usedPercent
        self.remainingPercent = remainingPercent
        self.usedAmount = usedAmount
        self.limitAmount = limitAmount
        self.unit = unit
        self.resetsAt = resetsAt
        self.validUntil = validUntil
        self.windowSeconds = windowSeconds
        self.balance = balance
        self.detail = detail
    }
}

public struct AccountSnapshot: Equatable, Sendable {
    public var accountID: String
    public var provider: ProviderKind
    public var displayName: String
    public var capturedAt: Date
    public var source: String
    public var windows: [QuotaWindow]
    public var validities: [ValidityNotice]
    public var planLabel: String?
    public var accountEmail: String?
    public var note: String?
    public var launchCLI: String?
    public var launchURL: String?
    public var launchEnvOverrides: [String: String]

    public init(
        accountID: String,
        provider: ProviderKind,
        displayName: String,
        capturedAt: Date,
        source: String,
        windows: [QuotaWindow],
        validities: [ValidityNotice] = [],
        planLabel: String? = nil,
        accountEmail: String? = nil,
        note: String? = nil,
        launchCLI: String? = nil,
        launchURL: String? = nil,
        launchEnvOverrides: [String: String] = [:]
    ) {
        self.accountID = accountID
        self.provider = provider
        self.displayName = displayName
        self.capturedAt = capturedAt
        self.source = source
        self.windows = windows
        self.validities = validities
        self.planLabel = planLabel
        self.accountEmail = accountEmail
        self.note = note
        self.launchCLI = launchCLI
        self.launchURL = launchURL
        self.launchEnvOverrides = launchEnvOverrides
    }
}

// MARK: - Settings & Profile Configuration

public enum TerminalApp: String, Codable, CaseIterable, Sendable {
    case terminal
    case iterm2
    case ghostty

    public var title: String {
        switch self {
        case .terminal: return "Terminal"
        case .iterm2: return "iTerm2"
        case .ghostty: return "Ghostty"
        }
    }
}

public enum AppearanceMode: String, Codable, CaseIterable, Sendable {
    case system
    case dark
    case light

    public var title: String {
        switch self {
        case .system: return "Système"
        case .dark: return "Sombre"
        case .light: return "Clair"
        }
    }
}

public enum ManualBudgetMode: String, Codable, CaseIterable, Sendable {
    case balance
    case spend

    public var title: String {
        switch self {
        case .balance: return "Par solde restant"
        case .spend: return "Par dépense cumulée"
        }
    }
}

public struct ManualBudgetConfig: Codable, Equatable, Sendable {
    public var monthlyLimit: Double?
    public var mode: ManualBudgetMode
    public var manualBalance: Double?
    public var manualSpend: Double?
    public var unit: String
    public var resetsAt: Date?
    public var dateGranted: Date?
    public var validUntil: Date?
    public var purchasedBalanceUSD: Double?
    public var purchasedExpiresAt: Date?
    public var probeCommand: String?

    public init(
        monthlyLimit: Double? = nil,
        mode: ManualBudgetMode = .balance,
        manualBalance: Double? = nil,
        manualSpend: Double? = nil,
        unit: String = "USD",
        resetsAt: Date? = nil,
        dateGranted: Date? = nil,
        validUntil: Date? = nil,
        purchasedBalanceUSD: Double? = nil,
        purchasedExpiresAt: Date? = nil,
        probeCommand: String? = nil
    ) {
        self.monthlyLimit = monthlyLimit
        self.mode = mode
        self.manualBalance = manualBalance
        self.manualSpend = manualSpend
        self.unit = unit
        self.resetsAt = resetsAt
        self.dateGranted = dateGranted
        self.validUntil = validUntil
        self.purchasedBalanceUSD = purchasedBalanceUSD
        self.purchasedExpiresAt = purchasedExpiresAt
        self.probeCommand = probeCommand
    }

    public var hasManualNumbers: Bool {
        monthlyLimit != nil || manualBalance != nil || manualSpend != nil
    }

    /// A spending limit alone contains no information about usage.
    func reportedCredit(defaultLimit: Double) -> (limit: Double, remaining: Double, spent: Double)? {
        let limit = monthlyLimit ?? defaultLimit
        switch mode {
        case .balance:
            guard let balance = manualBalance else { return nil }
            return (limit, balance, max(0, limit - balance))
        case .spend:
            guard let spend = manualSpend else { return nil }
            return (limit, max(0, limit - spend), spend)
        }
    }

    public mutating func adjustRemaining(by delta: Double) {
        mode = .balance
        let base = manualBalance ?? monthlyLimit ?? 0
        var next = base + delta
        if let cap = monthlyLimit, cap > 0 {
            next = min(cap, next)
        }
        manualBalance = max(0, next)
    }
}

public struct DuetTrialConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var usedPercent: Double?
    public var validUntil: Date?
    public var resetsAt: Date?
    public var note: String?
    public var probeCommand: String?

    public init(
        enabled: Bool = true,
        usedPercent: Double? = 0,
        validUntil: Date? = nil,
        resetsAt: Date? = nil,
        note: String? = nil,
        probeCommand: String? = nil
    ) {
        self.enabled = enabled
        self.usedPercent = usedPercent
        self.validUntil = validUntil
        self.resetsAt = resetsAt
        self.note = note
        self.probeCommand = probeCommand
    }
}

public struct AnthropicProfileConfig: Codable, Equatable, Sendable, Identifiable {
    public var id: String                   // "claude", "claude-work"
    public var displayName: String          // "claude", "claude-work"
    public var organizationName: String?    // Console organization name, used to match billing data
    public var configDir: String            // "~/.claude", "~/.claude-work"
    public var emailHint: String?           // optional display hint
    public var codexBarSource: String       // "web" or "cli"
    public var usesClaudePlatformWeb: Bool  // legacy flag; claudeplatform now matches org automatically
    public var consoleBrowser: String?      // optional browser pin ("firefox", "safari", "chrome") for disambiguating same-name orgs
    public var apiBudget: ManualBudgetConfig
    public var duetTrial: DuetTrialConfig
    public var subscriptionValidUntil: Date?

    func claudeEnvironment(home: String) -> [String: String] {
        guard configDir != "~/.claude" else { return [:] }
        let directory = configDir.hasPrefix("~/")
            ? (home as NSString).appendingPathComponent(String(configDir.dropFirst(2)))
            : configDir
        return ["CLAUDE_CONFIG_DIR": directory]
    }

    public var resolvedOrganizationName: String {
        if let org = organizationName?.trimmingCharacters(in: .whitespacesAndNewlines), !org.isEmpty {
            return org
        }
        return displayName
    }

    public var adminSecretAccount: SecretAccount {
        SecretAccount.anthropicAdmin(profileID: id)
    }

    public var consoleCookieSecretAccount: SecretAccount {
        SecretAccount.anthropicConsoleCookie(profileID: id)
    }

    public init(
        id: String,
        displayName: String,
        organizationName: String? = nil,
        configDir: String,
        emailHint: String? = nil,
        codexBarSource: String = "cli",
        usesClaudePlatformWeb: Bool = false,
        consoleBrowser: String? = nil,
        apiBudget: ManualBudgetConfig = ManualBudgetConfig(monthlyLimit: 200, mode: .balance, manualBalance: 200, unit: "USD"),
        duetTrial: DuetTrialConfig = DuetTrialConfig(enabled: true, usedPercent: 0),
        subscriptionValidUntil: Date? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.organizationName = organizationName
        self.configDir = configDir
        self.emailHint = emailHint
        self.codexBarSource = codexBarSource
        self.usesClaudePlatformWeb = usesClaudePlatformWeb
        self.consoleBrowser = consoleBrowser
        self.apiBudget = apiBudget
        self.duetTrial = duetTrial
        self.subscriptionValidUntil = subscriptionValidUntil
    }

    /// A single profile on the stock `~/.claude` directory. Extra accounts are added in Settings.
    public static var defaultProfiles: [AnthropicProfileConfig] {
        [
            AnthropicProfileConfig(
                id: "claude",
                displayName: "claude",
                configDir: "~/.claude",
                codexBarSource: "web",
                usesClaudePlatformWeb: true,
                apiBudget: ManualBudgetConfig(monthlyLimit: 200, mode: .spend, manualSpend: nil, unit: "USD"),
                duetTrial: DuetTrialConfig(enabled: true, usedPercent: 0)
            )
        ]
    }

    /// Builds a profile for an extra Claude Code config directory (`claude-work` -> `~/.claude-work`).
    public static func makeProfile(id rawID: String, organizationName: String?, configDir: String?) -> AnthropicProfileConfig? {
        let id = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        let dir = configDir?.trimmingCharacters(in: .whitespacesAndNewlines)
        let org = organizationName?.trimmingCharacters(in: .whitespacesAndNewlines)
        return AnthropicProfileConfig(
            id: id,
            displayName: id,
            organizationName: (org?.isEmpty == false) ? org : nil,
            configDir: (dir?.isEmpty == false) ? dir! : "~/.\(id)",
            codexBarSource: "cli",
            usesClaudePlatformWeb: false
        )
    }
}

/// Configuration for an OpenAI Platform organization. Supports multiple accounts/orgs
/// (each optionally linked to a ChatGPT Pro / Business subscription granting monthly expiring API credits).
public struct OpenAIOrgConfig: Codable, Equatable, Sendable, Identifiable {
    public var id: String                       // "openai-api", "openai-openclaw", "openai-work", …
    public var displayName: String              // "API OpenAI", "openai-openclaw", …
    public var organizationName: String?        // OpenAI Platform org name ("Personal", …)
    public var emailHint: String?               // optional account email hint
    public var linkedAccountID: String?         // "chatgpt-codex", "chatgpt-openclaw", …
    public var subscriptionBenefitEnabled: Bool // true when ChatGPT subscription API credit benefit is linked
    public var recurringMonthlyUSD: Double?     // full monthly tier grant (100 / 200 / 500) used after prorated first cycle rolls over
    public var apiBudget: ManualBudgetConfig    // current cycle grant (`monthlyLimit`), remaining/spend, `dateGranted`, `validUntil`, `purchasedBalanceUSD`

    public var hasPromotionalCredits: Bool {
        subscriptionBenefitEnabled || (apiBudget.monthlyLimit ?? 0) > 0
    }

    public var resolvedOrganizationName: String {
        if let org = organizationName?.trimmingCharacters(in: .whitespacesAndNewlines), !org.isEmpty {
            return org
        }
        return id == ProviderKind.openaiAPI.accountID ? "OpenAI Platform" : displayName
    }

    public var apiKeySecretAccount: SecretAccount {
        SecretAccount.openaiAPI(orgID: id)
    }

    public var adminSecretAccount: SecretAccount {
        SecretAccount.openaiAdmin(orgID: id)
    }

    public init(
        id: String,
        displayName: String,
        organizationName: String? = nil,
        emailHint: String? = nil,
        linkedAccountID: String? = nil,
        subscriptionBenefitEnabled: Bool = false,
        recurringMonthlyUSD: Double? = nil,
        apiBudget: ManualBudgetConfig = ManualBudgetConfig(unit: "USD")
    ) {
        self.id = id
        self.displayName = displayName
        self.organizationName = organizationName
        self.emailHint = emailHint
        self.linkedAccountID = linkedAccountID
        self.subscriptionBenefitEnabled = subscriptionBenefitEnabled
        self.recurringMonthlyUSD = recurringMonthlyUSD
        self.apiBudget = apiBudget
    }

    public static func primary(from legacyBudget: ManualBudgetConfig = ManualBudgetConfig(unit: "USD")) -> OpenAIOrgConfig {
        let hasPromo = (legacyBudget.monthlyLimit ?? 0) > 0
        return OpenAIOrgConfig(
            id: ProviderKind.openaiAPI.accountID,
            displayName: "API OpenAI",
            organizationName: "OpenAI Platform",
            linkedAccountID: ProviderKind.chatgptCodex.accountID,
            subscriptionBenefitEnabled: hasPromo,
            recurringMonthlyUSD: hasPromo ? legacyBudget.monthlyLimit : nil,
            apiBudget: legacyBudget
        )
    }

    public static var defaultOrgs: [OpenAIOrgConfig] {
        [primary()]
    }

    /// Suggested organization ID for a secondary `chatgptCodex` account (`chatgpt-openclaw` -> `openai-openclaw`).
    public static func suggestedOrgID(forChatGPTAccountID accountID: String) -> String {
        if accountID == ProviderKind.chatgptCodex.accountID {
            return ProviderKind.openaiAPI.accountID
        }
        if accountID.hasPrefix("chatgpt-") {
            let suffix = String(accountID.dropFirst("chatgpt-".count))
            if !suffix.isEmpty && suffix != "codex" {
                return "openai-\(suffix)"
            }
        }
        return "openai-\(accountID)"
    }

    public static func inferredMonthlyTierUSD(fromPlanLabel planLabel: String?) -> Double {
        let low = (planLabel ?? "").lowercased()
        if low.contains("500") { return 500 }
        if low.contains("pro") && !low.contains("lite") { return 200 }
        return 100
    }

    public static func makeOrg(
        id rawID: String,
        organizationName: String?,
        emailHint: String? = nil,
        linkedAccountID: String? = nil,
        subscriptionBenefitEnabled: Bool = true,
        monthlyUSD: Double? = 100
    ) -> OpenAIOrgConfig? {
        var id = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        if !id.lowercased().hasPrefix("openai") {
            id = "openai-\(id)"
        }
        let org = organizationName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = emailHint?.trimmingCharacters(in: .whitespacesAndNewlines)
        let linked = linkedAccountID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let grant = subscriptionBenefitEnabled ? (monthlyUSD ?? 100) : nil
        return OpenAIOrgConfig(
            id: id,
            displayName: id == ProviderKind.openaiAPI.accountID ? "API OpenAI" : id,
            organizationName: (org?.isEmpty == false) ? org : nil,
            emailHint: (email?.isEmpty == false) ? email : nil,
            linkedAccountID: (linked?.isEmpty == false) ? linked : nil,
            subscriptionBenefitEnabled: subscriptionBenefitEnabled,
            recurringMonthlyUSD: grant,
            apiBudget: ManualBudgetConfig(
                monthlyLimit: grant,
                mode: .balance,
                manualBalance: grant,
                unit: "USD"
            )
        )
    }
}

public struct OpenClawQuotaConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var usedPercent: Double?
    public var windowKind: WindowKind
    public var resetsAt: Date?
    public var validUntil: Date?
    public var note: String?
    public var probeCommand: String?

    public init(
        enabled: Bool = true,
        usedPercent: Double? = nil,
        windowKind: WindowKind = .daily,
        resetsAt: Date? = nil,
        validUntil: Date? = nil,
        note: String? = "Quota Gemini OpenClaw (suivi séparé d'Antigravity et Web)",
        probeCommand: String? = nil
    ) {
        self.enabled = enabled
        self.usedPercent = usedPercent
        self.windowKind = windowKind
        self.resetsAt = resetsAt
        self.validUntil = validUntil
        self.note = note
        self.probeCommand = probeCommand
    }
}

public struct MammouthConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var planName: String
    public var usedPercent: Double?
    public var resetsAt: Date?
    public var validUntil: Date?
    public var apiCredits: ManualBudgetConfig
    public var note: String?
    public var probeCommand: String?

    public init(
        enabled: Bool = false,
        planName: String = "Standard",
        usedPercent: Double? = nil,
        resetsAt: Date? = nil,
        validUntil: Date? = nil,
        apiCredits: ManualBudgetConfig = ManualBudgetConfig(unit: "USD"),
        note: String? = "Compte Mammouth AI (chat multi-modèles + API)",
        probeCommand: String? = nil
    ) {
        self.enabled = enabled
        self.planName = planName
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
        self.validUntil = validUntil
        self.apiCredits = apiCredits
        self.note = note
        self.probeCommand = probeCommand
    }
}

public struct CustomOffer: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var usedPercent: Double?
    public var windowKind: WindowKind
    public var resetsAt: Date?
    public var validUntil: Date?
    public var probeCommand: String?
    public var launchCLI: String?
    public var webURL: String?
    public var note: String?

    public init(
        id: String = UUID().uuidString,
        name: String,
        usedPercent: Double? = nil,
        windowKind: WindowKind = .weekly,
        resetsAt: Date? = nil,
        validUntil: Date? = nil,
        probeCommand: String? = nil,
        launchCLI: String? = nil,
        webURL: String? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.name = name
        self.usedPercent = usedPercent
        self.windowKind = windowKind
        self.resetsAt = resetsAt
        self.validUntil = validUntil
        self.probeCommand = probeCommand
        self.launchCLI = launchCLI
        self.webURL = webURL
        self.note = note
    }
}

public struct AutopilotConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    /// Trigger automatic launch when a weekly/monthly quota resets within this many hours.
    public var triggerHoursBeforeReset: Double
    /// Require at least this remaining percentage before auto-launching.
    public var minimumRemainingPercent: Double
    /// Safety cap: maximum automatic launches per account per reset cycle.
    public var maxLaunchesPerCycle: Int
    /// Whether to reveal/activate the iTerm2 Hotkey Window on automatic launch (false = silent tab).
    public var revealHotkeyWindow: Bool

    public init(
        enabled: Bool = false,
        triggerHoursBeforeReset: Double = 12,
        minimumRemainingPercent: Double = 15,
        maxLaunchesPerCycle: Int = 1,
        revealHotkeyWindow: Bool = false
    ) {
        self.enabled = enabled
        self.triggerHoursBeforeReset = max(1, triggerHoursBeforeReset)
        self.minimumRemainingPercent = max(1, min(95, minimumRemainingPercent))
        self.maxLaunchesPerCycle = max(1, maxLaunchesPerCycle)
        self.revealHotkeyWindow = revealHotkeyWindow
    }
}

public struct AutopilotRunRecord: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var cycleKey: String
    public var launchedAt: Date
    public var accountID: String
    public var accountName: String
    public var windowLabel: String
    public var remainingPercent: Double
    public var hoursUntilReset: Double
    public var taskID: String
    public var taskTitle: String
    public var projectPath: String?
    public var promptFilePath: String?
    public var succeeded: Bool
    public var summary: String

    public init(
        id: String = UUID().uuidString,
        cycleKey: String,
        launchedAt: Date = Date(),
        accountID: String,
        accountName: String,
        windowLabel: String,
        remainingPercent: Double,
        hoursUntilReset: Double,
        taskID: String,
        taskTitle: String,
        projectPath: String? = nil,
        promptFilePath: String? = nil,
        succeeded: Bool,
        summary: String
    ) {
        self.id = id
        self.cycleKey = cycleKey
        self.launchedAt = launchedAt
        self.accountID = accountID
        self.accountName = accountName
        self.windowLabel = windowLabel
        self.remainingPercent = remainingPercent
        self.hoursUntilReset = hoursUntilReset
        self.taskID = taskID
        self.taskTitle = taskTitle
        self.projectPath = projectPath
        self.promptFilePath = promptFilePath
        self.succeeded = succeeded
        self.summary = summary
    }
}

public enum MenuBarBadgeMode: String, Codable, CaseIterable, Sendable {
    case iconOnly
    case pinnedAccount
    case cliSurplus
    case alertsOnly

    public var title: String {
        switch self {
        case .iconOnly: return "Icône seule (jauge + point)"
        case .pinnedAccount: return "Compte épinglé (%)"
        case .cliSurplus: return "Marge CLI (+%)"
        case .alertsOnly: return "Compte à rebours d'urgence"
        }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var appearance: AppearanceMode
    public var demoMode: Bool
    public var autoDemoFallback: Bool
    public var showIdentity: Bool
    public var showSessionWindows: Bool
    public var globalHotkeyEnabled: Bool
    public var showInDockWhenOpen: Bool
    public var menuBarBadgeMode: MenuBarBadgeMode
    public var pinnedMenuBarAccountID: String?
    public var dismissedSuggestionIDs: [String]
    public var refreshMinutes: Int
    public var terminal: TerminalApp
    public var itermOpenInHotkeyWindow: Bool
    public var passAPIKeyToSession: Bool
    public var grokSharesXWeeklyPool: Bool
    public var projectRoots: [String]
    public var includeGitHubIssues: Bool
    public var includeStudioReviewTasks: Bool
    public var underUsedMinElapsed: Double
    public var underUsedMinSurplus: Double
    public var rollingDays: Int

    // Passive-mode, opportunity notifications & anti-waste autopilot
    public var enableOpportunityNotifications: Bool
    public var expiryWarningDays: Int
    public var autopilot: AutopilotConfig

    // Multi-account Anthropic + Gemini family + multi-org OpenAI + xAI paid keys + Mammouth
    public var anthropicProfiles: [AnthropicProfileConfig]
    public var openaiOrgs: [OpenAIOrgConfig]
    public var geminiOpenClaw: OpenClawQuotaConfig
    public var geminiMonthly: ManualBudgetConfig
    public var geminiAPI: ManualBudgetConfig
    public var geminiAPITier: String
    public var geminiPaidAPI: ManualBudgetConfig
    public var openaiAPI: ManualBudgetConfig
    public var xaiAPI: ManualBudgetConfig
    public var xaiTeamID: String?
    public var mammouth: MammouthConfig
    public var customOffers: [CustomOffer]

    // API key metadata directory (hints only, never raw secrets) & local `.env` org assignments
    public var manualAPIKeys: [APIKeyRecord]
    public var localKeyAssignments: [String: String]

    /// Folder of `.env` files read for key hints; its `env` file is also a fallback secret source.
    public var envDirectory: String

    /// Returns configured OpenAI orgs, merging any legacy `openaiAPI` balance onto the primary org if needed.
    public var effectiveOpenAIOrgs: [OpenAIOrgConfig] {
        var list = openaiOrgs.isEmpty ? [OpenAIOrgConfig.primary(from: openaiAPI)] : openaiOrgs
        let emptyBudget = ManualBudgetConfig(unit: "USD")
        if let idx = list.firstIndex(where: { $0.id == ProviderKind.openaiAPI.accountID }),
           !list[idx].hasPromotionalCredits,
           list[idx].apiBudget == emptyBudget,
           openaiAPI != emptyBudget {
            list[idx].apiBudget = openaiAPI
            if (openaiAPI.monthlyLimit ?? 0) > 0 {
                list[idx].subscriptionBenefitEnabled = true
                list[idx].recurringMonthlyUSD = list[idx].recurringMonthlyUSD ?? openaiAPI.monthlyLimit
            }
        }
        return list
    }

    public static var `default`: AppSettings {
        AppSettings(
            appearance: .dark,
            demoMode: false,
            autoDemoFallback: true,
            showIdentity: true,
            showSessionWindows: false,
            globalHotkeyEnabled: true,
            showInDockWhenOpen: true,
            menuBarBadgeMode: .iconOnly,
            pinnedMenuBarAccountID: "claude",
            dismissedSuggestionIDs: [],
            refreshMinutes: 10,
            terminal: .iterm2,
            itermOpenInHotkeyWindow: true,
            passAPIKeyToSession: true,
            grokSharesXWeeklyPool: false,
            projectRoots: ["~/Coding"],
            includeGitHubIssues: false,
            includeStudioReviewTasks: true,
            underUsedMinElapsed: 20,
            underUsedMinSurplus: 15,
            rollingDays: 7,
            enableOpportunityNotifications: true,
            expiryWarningDays: 5,
            autopilot: AutopilotConfig(),
            anthropicProfiles: AnthropicProfileConfig.defaultProfiles,
            openaiOrgs: OpenAIOrgConfig.defaultOrgs,
            geminiOpenClaw: OpenClawQuotaConfig(),
            geminiMonthly: ManualBudgetConfig(unit: "crédits"),
            geminiAPI: ManualBudgetConfig(monthlyLimit: 100, mode: .balance, manualBalance: 100, unit: "USD"),
            geminiAPITier: "paid",
            geminiPaidAPI: ManualBudgetConfig(unit: "USD"),
            openaiAPI: ManualBudgetConfig(unit: "USD"),
            xaiAPI: ManualBudgetConfig(unit: "USD"),
            xaiTeamID: nil,
            mammouth: MammouthConfig(),
            customOffers: [],
            manualAPIKeys: [],
            localKeyAssignments: [:],
            envDirectory: "~/.config/aim"
        )
    }

    public init(
        appearance: AppearanceMode = .dark,
        demoMode: Bool = false,
        autoDemoFallback: Bool = true,
        showIdentity: Bool = true,
        showSessionWindows: Bool = false,
        globalHotkeyEnabled: Bool = true,
        showInDockWhenOpen: Bool = true,
        menuBarBadgeMode: MenuBarBadgeMode = .iconOnly,
        pinnedMenuBarAccountID: String? = "claude",
        dismissedSuggestionIDs: [String] = [],
        refreshMinutes: Int = 10,
        terminal: TerminalApp = .iterm2,
        itermOpenInHotkeyWindow: Bool = true,
        passAPIKeyToSession: Bool = true,
        grokSharesXWeeklyPool: Bool = false,
        projectRoots: [String] = ["~/Coding"],
        includeGitHubIssues: Bool = false,
        includeStudioReviewTasks: Bool = true,
        underUsedMinElapsed: Double = 20,
        underUsedMinSurplus: Double = 15,
        rollingDays: Int = 7,
        enableOpportunityNotifications: Bool = true,
        expiryWarningDays: Int = 5,
        autopilot: AutopilotConfig = AutopilotConfig(),
        anthropicProfiles: [AnthropicProfileConfig] = AnthropicProfileConfig.defaultProfiles,
        openaiOrgs: [OpenAIOrgConfig]? = nil,
        geminiOpenClaw: OpenClawQuotaConfig = OpenClawQuotaConfig(),
        geminiMonthly: ManualBudgetConfig = ManualBudgetConfig(unit: "crédits"),
        geminiAPI: ManualBudgetConfig = ManualBudgetConfig(monthlyLimit: 100, mode: .balance, manualBalance: 100, unit: "USD"),
        geminiAPITier: String = "paid",
        geminiPaidAPI: ManualBudgetConfig = ManualBudgetConfig(unit: "USD"),
        openaiAPI: ManualBudgetConfig = ManualBudgetConfig(unit: "USD"),
        xaiAPI: ManualBudgetConfig = ManualBudgetConfig(unit: "USD"),
        xaiTeamID: String? = nil,
        mammouth: MammouthConfig = MammouthConfig(),
        customOffers: [CustomOffer] = [],
        manualAPIKeys: [APIKeyRecord] = [],
        localKeyAssignments: [String: String] = [:],
        envDirectory: String = "~/.config/aim"
    ) {
        self.appearance = appearance
        self.demoMode = demoMode
        self.autoDemoFallback = autoDemoFallback
        self.showIdentity = showIdentity
        self.showSessionWindows = showSessionWindows
        self.globalHotkeyEnabled = globalHotkeyEnabled
        self.showInDockWhenOpen = showInDockWhenOpen
        self.menuBarBadgeMode = menuBarBadgeMode
        self.pinnedMenuBarAccountID = pinnedMenuBarAccountID
        self.dismissedSuggestionIDs = dismissedSuggestionIDs
        self.refreshMinutes = refreshMinutes
        self.terminal = terminal
        self.itermOpenInHotkeyWindow = itermOpenInHotkeyWindow
        self.passAPIKeyToSession = passAPIKeyToSession
        self.grokSharesXWeeklyPool = grokSharesXWeeklyPool
        self.projectRoots = projectRoots
        self.includeGitHubIssues = includeGitHubIssues
        self.includeStudioReviewTasks = includeStudioReviewTasks
        self.underUsedMinElapsed = underUsedMinElapsed
        self.underUsedMinSurplus = underUsedMinSurplus
        self.rollingDays = rollingDays
        self.enableOpportunityNotifications = enableOpportunityNotifications
        self.expiryWarningDays = expiryWarningDays
        self.autopilot = autopilot
        self.anthropicProfiles = anthropicProfiles
        self.openaiOrgs = (openaiOrgs?.isEmpty == false) ? openaiOrgs! : [OpenAIOrgConfig.primary(from: openaiAPI)]
        self.geminiOpenClaw = geminiOpenClaw
        self.geminiMonthly = geminiMonthly
        self.geminiAPI = geminiAPI
        self.geminiAPITier = geminiAPITier
        self.geminiPaidAPI = geminiPaidAPI
        self.openaiAPI = openaiAPI
        self.xaiAPI = xaiAPI
        self.xaiTeamID = xaiTeamID
        self.mammouth = mammouth
        self.customOffers = customOffers
        self.manualAPIKeys = manualAPIKeys
        self.localKeyAssignments = localKeyAssignments
        self.envDirectory = envDirectory
    }

    public func expandedEnvDirectory(home: String) -> String {
        let trimmed = envDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        let dir = trimmed.isEmpty ? "~/.config/aim" : trimmed
        if dir == "~" { return home }
        if dir.hasPrefix("~/") { return (home as NSString).appendingPathComponent(String(dir.dropFirst(2))) }
        return dir
    }

    public func sharedEnvFilePath(home: String) -> String {
        (expandedEnvDirectory(home: home) as NSString).appendingPathComponent("env")
    }

    private enum CodingKeys: String, CodingKey {
        case appearance, demoMode, autoDemoFallback, showIdentity, showSessionWindows, globalHotkeyEnabled, refreshMinutes
        case showInDockWhenOpen, menuBarBadgeMode, pinnedMenuBarAccountID, dismissedSuggestionIDs
        case terminal, itermOpenInHotkeyWindow, passAPIKeyToSession, grokSharesXWeeklyPool
        case projectRoots, includeGitHubIssues, includeStudioReviewTasks
        case underUsedMinElapsed, underUsedMinSurplus, rollingDays
        case enableOpportunityNotifications, expiryWarningDays, autopilot
        case anthropicProfiles, openaiOrgs, geminiOpenClaw, geminiMonthly, geminiAPI, geminiAPITier, geminiPaidAPI
        case openaiAPI, xaiAPI, xaiTeamID, mammouth, customOffers, manualAPIKeys, localKeyAssignments
        case envDirectory
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings.default
        appearance = try c.decodeIfPresent(AppearanceMode.self, forKey: .appearance) ?? d.appearance
        demoMode = try c.decodeIfPresent(Bool.self, forKey: .demoMode) ?? d.demoMode
        autoDemoFallback = try c.decodeIfPresent(Bool.self, forKey: .autoDemoFallback) ?? d.autoDemoFallback
        showIdentity = try c.decodeIfPresent(Bool.self, forKey: .showIdentity) ?? d.showIdentity
        showSessionWindows = try c.decodeIfPresent(Bool.self, forKey: .showSessionWindows) ?? d.showSessionWindows
        globalHotkeyEnabled = try c.decodeIfPresent(Bool.self, forKey: .globalHotkeyEnabled) ?? d.globalHotkeyEnabled
        showInDockWhenOpen = try c.decodeIfPresent(Bool.self, forKey: .showInDockWhenOpen) ?? d.showInDockWhenOpen
        menuBarBadgeMode = try c.decodeIfPresent(MenuBarBadgeMode.self, forKey: .menuBarBadgeMode) ?? d.menuBarBadgeMode
        pinnedMenuBarAccountID = try c.decodeIfPresent(String.self, forKey: .pinnedMenuBarAccountID) ?? d.pinnedMenuBarAccountID
        dismissedSuggestionIDs = try c.decodeIfPresent([String].self, forKey: .dismissedSuggestionIDs) ?? d.dismissedSuggestionIDs
        refreshMinutes = try c.decodeIfPresent(Int.self, forKey: .refreshMinutes) ?? d.refreshMinutes
        terminal = try c.decodeIfPresent(TerminalApp.self, forKey: .terminal) ?? d.terminal
        itermOpenInHotkeyWindow = try c.decodeIfPresent(Bool.self, forKey: .itermOpenInHotkeyWindow) ?? d.itermOpenInHotkeyWindow
        passAPIKeyToSession = try c.decodeIfPresent(Bool.self, forKey: .passAPIKeyToSession) ?? d.passAPIKeyToSession
        grokSharesXWeeklyPool = try c.decodeIfPresent(Bool.self, forKey: .grokSharesXWeeklyPool) ?? d.grokSharesXWeeklyPool
        projectRoots = try c.decodeIfPresent([String].self, forKey: .projectRoots) ?? d.projectRoots
        includeGitHubIssues = try c.decodeIfPresent(Bool.self, forKey: .includeGitHubIssues) ?? d.includeGitHubIssues
        includeStudioReviewTasks = try c.decodeIfPresent(Bool.self, forKey: .includeStudioReviewTasks) ?? d.includeStudioReviewTasks
        underUsedMinElapsed = try c.decodeIfPresent(Double.self, forKey: .underUsedMinElapsed) ?? d.underUsedMinElapsed
        underUsedMinSurplus = try c.decodeIfPresent(Double.self, forKey: .underUsedMinSurplus) ?? d.underUsedMinSurplus
        rollingDays = try c.decodeIfPresent(Int.self, forKey: .rollingDays) ?? d.rollingDays
        enableOpportunityNotifications = try c.decodeIfPresent(Bool.self, forKey: .enableOpportunityNotifications) ?? d.enableOpportunityNotifications
        expiryWarningDays = try c.decodeIfPresent(Int.self, forKey: .expiryWarningDays) ?? d.expiryWarningDays
        autopilot = try c.decodeIfPresent(AutopilotConfig.self, forKey: .autopilot) ?? d.autopilot
        anthropicProfiles = try c.decodeIfPresent([AnthropicProfileConfig].self, forKey: .anthropicProfiles) ?? d.anthropicProfiles
        geminiOpenClaw = try c.decodeIfPresent(OpenClawQuotaConfig.self, forKey: .geminiOpenClaw) ?? d.geminiOpenClaw
        geminiMonthly = try c.decodeIfPresent(ManualBudgetConfig.self, forKey: .geminiMonthly) ?? d.geminiMonthly
        geminiAPI = try c.decodeIfPresent(ManualBudgetConfig.self, forKey: .geminiAPI) ?? d.geminiAPI
        geminiAPITier = try c.decodeIfPresent(String.self, forKey: .geminiAPITier) ?? d.geminiAPITier
        geminiPaidAPI = try c.decodeIfPresent(ManualBudgetConfig.self, forKey: .geminiPaidAPI) ?? d.geminiPaidAPI
        let decodedOpenAI = try c.decodeIfPresent(ManualBudgetConfig.self, forKey: .openaiAPI) ?? d.openaiAPI
        openaiAPI = decodedOpenAI
        if let decodedOrgs = try c.decodeIfPresent([OpenAIOrgConfig].self, forKey: .openaiOrgs), !decodedOrgs.isEmpty {
            openaiOrgs = decodedOrgs
        } else {
            openaiOrgs = [OpenAIOrgConfig.primary(from: decodedOpenAI)]
        }
        xaiAPI = try c.decodeIfPresent(ManualBudgetConfig.self, forKey: .xaiAPI) ?? d.xaiAPI
        xaiTeamID = try c.decodeIfPresent(String.self, forKey: .xaiTeamID)
        mammouth = try c.decodeIfPresent(MammouthConfig.self, forKey: .mammouth) ?? d.mammouth
        customOffers = try c.decodeIfPresent([CustomOffer].self, forKey: .customOffers) ?? []
        manualAPIKeys = try c.decodeIfPresent([APIKeyRecord].self, forKey: .manualAPIKeys) ?? []
        localKeyAssignments = try c.decodeIfPresent([String: String].self, forKey: .localKeyAssignments) ?? [:]
        envDirectory = try c.decodeIfPresent(String.self, forKey: .envDirectory) ?? d.envDirectory
    }
}

// MARK: - Computed Metrics & Reports

public enum QuotaHealth: String, Codable, Comparable, Sendable {
    case silent
    case surplus
    case healthy
    case moderate
    case warm
    case critical

    private var severity: Int {
        switch self {
        case .silent: return 0
        case .surplus: return 1
        case .healthy: return 2
        case .moderate: return 3
        case .warm: return 4
        case .critical: return 5
        }
    }

    public static func < (lhs: QuotaHealth, rhs: QuotaHealth) -> Bool {
        lhs.severity < rhs.severity
    }

    public static func evaluate(
        usedPercent: Double?,
        elapsedPercent: Double? = nil,
        underUsed: Bool,
        hasSignal: Bool
    ) -> QuotaHealth {
        guard hasSignal, let usedPercent else { return .silent }
        if usedPercent >= 99.5 { return .critical }
        if underUsed { return .surplus }
        if usedPercent >= 90 {
            if let elapsed = elapsedPercent, elapsed >= 85, usedPercent <= elapsed + 4 {
                return .warm
            }
            return .critical
        }
        if usedPercent >= 75 {
            if let elapsed = elapsedPercent, elapsed >= 80, usedPercent <= elapsed + 2 {
                return .moderate
            }
            return .warm
        }
        if usedPercent >= 50 { return .moderate }
        return .healthy
    }
}

public struct WindowMetrics: Equatable, Sendable, Identifiable {
    public var id: String { kind.rawValue + "|" + label }
    public var kind: WindowKind
    public var label: String
    public var hasSignal: Bool
    public var usedPercent: Double?
    public var remainingPercent: Double?
    public var elapsedPercent: Double?
    public var surplusPercent: Double?
    public var paceRatio: Double?
    public var isUnderUsed: Bool
    public var isExpired: Bool
    public var isBlockedByParent: Bool
    public var blockedReason: String?
    public var resetsAt: Date?
    public var validUntil: Date?
    public var windowSeconds: TimeInterval?
    public var balanceText: String?
    public var detail: String?
    public var summaryLine: String?
    public var health: QuotaHealth

    public var isCurrentWeekly: Bool {
        kind == .weekly && hasSignal && !isExpired && !isBlockedByParent && remainingPercent != nil
    }

    public var isExhausted: Bool {
        guard hasSignal, !isBlockedByParent else { return false }
        if let rem = remainingPercent, rem <= 0.5 { return true }
        if let used = usedPercent, used >= 99.5 { return true }
        return false
    }

    public var isEndOfCycleOnPace: Bool {
        guard hasSignal, !isExhausted, !isBlockedByParent,
              let used = usedPercent, let elapsed = elapsedPercent else { return false }
        return used >= 85 && elapsed >= 85 && used <= elapsed + 4
    }

    public init(
        kind: WindowKind,
        label: String,
        hasSignal: Bool,
        usedPercent: Double?,
        remainingPercent: Double?,
        elapsedPercent: Double?,
        surplusPercent: Double?,
        paceRatio: Double?,
        isUnderUsed: Bool,
        isExpired: Bool,
        isBlockedByParent: Bool = false,
        blockedReason: String? = nil,
        resetsAt: Date?,
        validUntil: Date? = nil,
        windowSeconds: TimeInterval?,
        balanceText: String?,
        detail: String?,
        summaryLine: String?,
        health: QuotaHealth
    ) {
        self.kind = kind
        self.label = label
        self.hasSignal = hasSignal
        self.usedPercent = usedPercent
        self.remainingPercent = remainingPercent
        self.elapsedPercent = elapsedPercent
        self.surplusPercent = surplusPercent
        self.paceRatio = paceRatio
        self.isUnderUsed = isUnderUsed
        self.isExpired = isExpired
        self.isBlockedByParent = isBlockedByParent
        self.blockedReason = blockedReason
        self.resetsAt = resetsAt
        self.validUntil = validUntil
        self.windowSeconds = windowSeconds
        self.balanceText = balanceText
        self.detail = detail
        self.summaryLine = summaryLine
        self.health = health
    }
}

public struct RollingStats: Equatable, Sendable {
    public var configuredDays: Int
    public var observedDays: Double
    public var sampleCount: Int
    public var totalConsumedPercent: Double
    public var averageDailyPercent: Double
    public var paceRatio: Double?
    public var summary: String
    public var recentBurnRatePerHour: Double?
    public var estimatedHoursToExhaustion: Double?

    public init(
        configuredDays: Int,
        observedDays: Double,
        sampleCount: Int,
        totalConsumedPercent: Double,
        averageDailyPercent: Double,
        paceRatio: Double?,
        summary: String,
        recentBurnRatePerHour: Double? = nil,
        estimatedHoursToExhaustion: Double? = nil
    ) {
        self.configuredDays = configuredDays
        self.observedDays = observedDays
        self.sampleCount = sampleCount
        self.totalConsumedPercent = totalConsumedPercent
        self.averageDailyPercent = averageDailyPercent
        self.paceRatio = paceRatio
        self.summary = summary
        self.recentBurnRatePerHour = recentBurnRatePerHour
        self.estimatedHoursToExhaustion = estimatedHoursToExhaustion
    }

    /// Compact French burn-rate alert shown when the current pace will exhaust the quota before reset.
    public var exhaustionLabel: String? {
        exhaustionDuration.map { "\($0) à ce rythme" }
    }

    public var exhaustionDuration: String? {
        guard let hours = estimatedHoursToExhaustion, hours.isFinite, hours > 0 else { return nil }
        if hours < 1.0 {
            let mins = max(5, Int((hours * 60).rounded()))
            return "~\(mins) min"
        }
        if hours < 24.0 {
            return "~\(Int(hours.rounded())) h"
        }
        let days = hours / 24.0
        return "~\(AIMFormat.number(days, digits: 1)) j"
    }
}

public struct UsageSample: Equatable, Sendable, Identifiable {
    public var id: String { "\(accountID)|\(windowKind.rawValue)|\(label)|\(Int(capturedAt.timeIntervalSince1970))" }
    public var accountID: String
    public var windowKind: WindowKind
    public var label: String
    public var capturedAt: Date
    public var usedPercent: Double
    public var usedAmount: Double?
    public var resetsAt: Date?

    public init(
        accountID: String,
        windowKind: WindowKind,
        label: String,
        capturedAt: Date,
        usedPercent: Double,
        usedAmount: Double? = nil,
        resetsAt: Date? = nil
    ) {
        self.accountID = accountID
        self.windowKind = windowKind
        self.label = label
        self.capturedAt = capturedAt
        self.usedPercent = usedPercent
        self.usedAmount = usedAmount
        self.resetsAt = resetsAt
    }
}

public struct AccountReport: Equatable, Sendable, Identifiable {
    public var id: String { accountID }
    public var accountID: String
    public var profileID: String?
    public var provider: ProviderKind
    public var displayName: String
    public var subtitle: String
    public var sectionTitle: String
    public var hasSignal: Bool
    public var isStale: Bool
    public var capturedAt: Date?
    public var source: String
    public var sourceLabel: String
    public var planLabel: String?
    public var accountEmail: String?
    public var note: String?
    public var sharesPoolID: String?
    public var windows: [WindowMetrics]
    public var validities: [ValidityNotice]
    public var headline: WindowMetrics?
    public var worstHealth: QuotaHealth
    public var rolling: RollingStats?
    public var history: [UsageSample]
    public var isUnderUsed: Bool
    public var surplusPercent: Double?
    public var launchCLI: String?
    public var launchURL: String?
    public var launchEnvironmentName: String?
    public var launchEnvOverrides: [String: String]

    public var currentWeekly: WindowMetrics? {
        windows.first(where: \.isCurrentWeekly)
    }

    public var isClaudeWeeklyUnknown: Bool {
        provider == .claudeProfile && currentWeekly == nil
    }

    public var isExhausted: Bool {
        if provider == .claudeProfile { return currentWeekly?.isExhausted == true }
        let primaries = windows.filter {
            !$0.isBlockedByParent && $0.hasSignal && (
                $0.kind == .weekly || $0.kind == .daily || $0.kind == .monthly
            )
        }
        if !primaries.isEmpty {
            return primaries.allSatisfy(\.isExhausted)
        }
        return headline?.isExhausted == true
    }

    public var isEndOfCycleOnPace: Bool {
        if provider == .claudeProfile { return currentWeekly?.isEndOfCycleOnPace == true }
        guard !isExhausted else { return false }
        return headline?.isEndOfCycleOnPace == true
            || windows.contains(where: { ($0.kind == .weekly || $0.kind == .daily) && $0.isEndOfCycleOnPace })
    }

    public init(
        accountID: String,
        profileID: String? = nil,
        provider: ProviderKind,
        displayName: String,
        subtitle: String,
        sectionTitle: String,
        hasSignal: Bool,
        isStale: Bool,
        capturedAt: Date?,
        source: String,
        sourceLabel: String,
        planLabel: String?,
        accountEmail: String?,
        note: String?,
        sharesPoolID: String?,
        windows: [WindowMetrics],
        validities: [ValidityNotice] = [],
        headline: WindowMetrics?,
        worstHealth: QuotaHealth,
        rolling: RollingStats?,
        history: [UsageSample],
        isUnderUsed: Bool,
        surplusPercent: Double?,
        launchCLI: String?,
        launchURL: String?,
        launchEnvironmentName: String? = nil,
        launchEnvOverrides: [String: String] = [:]
    ) {
        self.accountID = accountID
        self.profileID = profileID
        self.provider = provider
        self.displayName = displayName
        self.subtitle = subtitle
        self.sectionTitle = sectionTitle
        self.hasSignal = hasSignal
        self.isStale = isStale
        self.capturedAt = capturedAt
        self.source = source
        self.sourceLabel = sourceLabel
        self.planLabel = planLabel
        self.accountEmail = accountEmail
        self.note = note
        self.sharesPoolID = sharesPoolID
        self.windows = windows
        self.validities = validities
        self.headline = headline
        self.worstHealth = worstHealth
        self.rolling = rolling
        self.history = history
        self.isUnderUsed = isUnderUsed
        self.surplusPercent = surplusPercent
        self.launchCLI = launchCLI
        self.launchURL = launchURL
        self.launchEnvironmentName = launchEnvironmentName
        self.launchEnvOverrides = launchEnvOverrides
    }
}

public struct SurplusRank: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var accountIDs: [String]
    public var surplusPercent: Double
    public var remainingPercent: Double
    public var windowLabel: String
    public var resetsAt: Date?
    public var summaryLine: String
    public var isUnderUsed: Bool

    public init(
        id: String,
        title: String,
        accountIDs: [String],
        surplusPercent: Double,
        remainingPercent: Double,
        windowLabel: String,
        resetsAt: Date?,
        summaryLine: String,
        isUnderUsed: Bool
    ) {
        self.id = id
        self.title = title
        self.accountIDs = accountIDs
        self.surplusPercent = surplusPercent
        self.remainingPercent = remainingPercent
        self.windowLabel = windowLabel
        self.resetsAt = resetsAt
        self.summaryLine = summaryLine
        self.isUnderUsed = isUnderUsed
    }
}

public struct AccountSection: Equatable, Sendable, Identifiable {
    public var id: String { title }
    public var title: String
    public var accounts: [AccountReport]

    public init(title: String, accounts: [AccountReport]) {
        self.title = title
        self.accounts = accounts
    }
}

// MARK: - Diagnostics

public enum DiagnosticStatus: String, Codable, Sendable {
    case ok
    case empty
    case unavailable
    case error

    public var label: String {
        switch self {
        case .ok: return "Actif"
        case .empty: return "Vide"
        case .unavailable: return "Absent"
        case .error: return "Erreur"
        }
    }
}

public struct CollectorDiagnostic: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var status: DiagnosticStatus
    public var snapshotCount: Int
    public var durationMs: Int
    public var message: String
    public var checkedAt: Date

    public init(
        id: String,
        name: String,
        status: DiagnosticStatus,
        snapshotCount: Int,
        durationMs: Int,
        message: String,
        checkedAt: Date
    ) {
        self.id = id
        self.name = name
        self.status = status
        self.snapshotCount = snapshotCount
        self.durationMs = durationMs
        self.message = message
        self.checkedAt = checkedAt
    }
}

// MARK: - Passive Projects, Tasks & Timely Opportunities

public enum SuggestionCategory: String, Codable, CaseIterable, Sendable {
    case projects
    case bugs
    case research
    case improvements

    public var title: String {
        switch self {
        case .projects: return "Projets en cours"
        case .bugs: return "Bugs & correctifs"
        case .research: return "Recherche & planification"
        case .improvements: return "Améliorations"
        }
    }

    public var symbolName: String {
        switch self {
        case .projects: return "folder"
        case .bugs: return "ladybug"
        case .research: return "magnifyingglass"
        case .improvements: return "wrench.and.screwdriver"
        }
    }
}

public enum Effort: String, Codable, CaseIterable, Sendable {
    case small
    case medium
    case large

    public var label: String {
        switch self {
        case .small: return "S · rapide"
        case .medium: return "M · 1 session"
        case .large: return "L · approfondi"
        }
    }
}

public enum TaskPriority: String, Codable, CaseIterable, Sendable {
    case high
    case normal
    case low

    public var label: String {
        switch self {
        case .high: return "Haute"
        case .normal: return "Normale"
        case .low: return "Basse"
        }
    }

    public var rank: Int {
        switch self {
        case .high: return 0
        case .normal: return 1
        case .low: return 2
        }
    }
}

public enum AccountAffinity: String, Codable, CaseIterable, Sendable {
    case auto
    case claude
    case gemini
    case codex
    case grok
    case api

    public var label: String {
        switch self {
        case .auto: return "Automatique"
        case .claude: return "Claude / Fable"
        case .gemini: return "Gemini / Antigravity"
        case .codex: return "ChatGPT / Codex"
        case .grok: return "Grok"
        case .api: return "Crédits API"
        }
    }
}

public enum TaskStatus: String, Codable, Sendable {
    case open
    case done
}

public struct ManualTask: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var details: String
    public var category: SuggestionCategory
    public var projectPath: String?
    public var effort: Effort
    public var isPassive: Bool
    public var autoLaunch: Bool
    public var lastAutoLaunchedAt: Date?
    public var priority: TaskPriority
    public var affinity: AccountAffinity
    public var createdAt: Date
    public var status: TaskStatus

    public init(
        id: String = UUID().uuidString,
        title: String,
        details: String = "",
        category: SuggestionCategory = .improvements,
        projectPath: String? = nil,
        effort: Effort = .medium,
        isPassive: Bool = true,
        autoLaunch: Bool = false,
        lastAutoLaunchedAt: Date? = nil,
        priority: TaskPriority = .normal,
        affinity: AccountAffinity = .auto,
        createdAt: Date = Date(),
        status: TaskStatus = .open
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.category = category
        self.projectPath = projectPath
        self.effort = effort
        self.isPassive = isPassive
        self.autoLaunch = autoLaunch
        self.lastAutoLaunchedAt = lastAutoLaunchedAt
        self.priority = priority
        self.affinity = affinity
        self.createdAt = createdAt
        self.status = status
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, details, category, projectPath, effort, isPassive, autoLaunch, lastAutoLaunchedAt, priority, affinity, createdAt, status
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        details = try c.decodeIfPresent(String.self, forKey: .details) ?? ""
        category = try c.decodeIfPresent(SuggestionCategory.self, forKey: .category) ?? .improvements
        projectPath = try c.decodeIfPresent(String.self, forKey: .projectPath)
        effort = try c.decodeIfPresent(Effort.self, forKey: .effort) ?? .medium
        isPassive = try c.decodeIfPresent(Bool.self, forKey: .isPassive) ?? true
        autoLaunch = try c.decodeIfPresent(Bool.self, forKey: .autoLaunch) ?? false
        lastAutoLaunchedAt = try c.decodeIfPresent(Date.self, forKey: .lastAutoLaunchedAt)
        priority = try c.decodeIfPresent(TaskPriority.self, forKey: .priority) ?? .normal
        affinity = try c.decodeIfPresent(AccountAffinity.self, forKey: .affinity) ?? .auto
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        status = try c.decodeIfPresent(TaskStatus.self, forKey: .status) ?? .open
    }
}

public enum StudioReviewTaskState: String, Codable, Equatable, Sendable {
    case todo = "a_faire"
    case paused = "a_l_arret"

    public var label: String {
        switch self {
        case .todo: return "À faire"
        case .paused: return "À l'arrêt"
        }
    }
}

public struct Suggestion: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var detail: String
    public var category: SuggestionCategory
    public var effort: Effort
    public var isPassive: Bool
    public var autoLaunch: Bool
    public var lastAutoLaunchedAt: Date?
    public var priority: TaskPriority
    public var affinity: AccountAffinity
    public var projectPath: String?
    public var projectName: String?
    public var recommendedAccountID: String?
    public var recommendedAccountName: String?
    public var surplusPercent: Double?
    public var rationale: String
    public var origin: String
    public var studioReviewState: StudioReviewTaskState?

    public init(
        id: String,
        title: String,
        detail: String,
        category: SuggestionCategory,
        effort: Effort,
        isPassive: Bool = true,
        autoLaunch: Bool = false,
        lastAutoLaunchedAt: Date? = nil,
        priority: TaskPriority = .normal,
        affinity: AccountAffinity = .auto,
        projectPath: String?,
        projectName: String?,
        recommendedAccountID: String?,
        recommendedAccountName: String?,
        surplusPercent: Double?,
        rationale: String,
        origin: String,
        studioReviewState: StudioReviewTaskState? = nil
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.category = category
        self.effort = effort
        self.isPassive = isPassive
        self.autoLaunch = autoLaunch
        self.lastAutoLaunchedAt = lastAutoLaunchedAt
        self.priority = priority
        self.affinity = affinity
        self.projectPath = projectPath
        self.projectName = projectName
        self.recommendedAccountID = recommendedAccountID
        self.recommendedAccountName = recommendedAccountName
        self.surplusPercent = surplusPercent
        self.rationale = rationale
        self.origin = origin
        self.studioReviewState = studioReviewState
    }
}

public enum OpportunityUrgency: String, Codable, Comparable, Sendable {
    case low
    case medium
    case high

    private var rank: Int {
        switch self {
        case .low: return 0
        case .medium: return 1
        case .high: return 2
        }
    }

    public static func < (lhs: OpportunityUrgency, rhs: OpportunityUrgency) -> Bool {
        lhs.rank < rhs.rank
    }

    public var label: String {
        switch self {
        case .high: return "Expire bientôt"
        case .medium: return "Bon créneau"
        case .low: return "Disponible"
        }
    }
}

/// A timely match between a quota/credit that is about to expire or reset with unused headroom
/// and the best passive task/project ready to consume it right now.
public struct PassiveOpportunity: Equatable, Sendable, Identifiable {
    public var id: String
    public var accountID: String
    public var accountName: String
    public var windowLabel: String
    public var urgency: OpportunityUrgency
    public var headline: String
    public var deadline: Date?
    public var remainingSummary: String
    public var suggestion: Suggestion?
    public var notificationKey: String

    public init(
        id: String,
        accountID: String,
        accountName: String,
        windowLabel: String,
        urgency: OpportunityUrgency,
        headline: String,
        deadline: Date?,
        remainingSummary: String,
        suggestion: Suggestion?,
        notificationKey: String
    ) {
        self.id = id
        self.accountID = accountID
        self.accountName = accountName
        self.windowLabel = windowLabel
        self.urgency = urgency
        self.headline = headline
        self.deadline = deadline
        self.remainingSummary = remainingSummary
        self.suggestion = suggestion
        self.notificationKey = notificationKey
    }
}

// MARK: - Complete Dashboard State

public struct DashboardState: Equatable, Sendable {
    public var generatedAt: Date
    public var usingDemoData: Bool
    public var demoIsFallback: Bool
    public var settings: AppSettings
    public var activeAccounts: [AccountReport]
    public var silentAccounts: [AccountReport]
    public var activeSections: [AccountSection]
    public var ranking: [SurplusRank]
    public var validities: [ValidityNotice]
    public var opportunities: [PassiveOpportunity]
    public var apiPools: [APICreditPoolReport]
    public var localEnvKeys: [LocalEnvKeyCandidate]
    public var agentExportPath: String
    public var discoveredProjects: [ProjectInsight]
    public var suggestions: [Suggestion]
    public var autopilotRuns: [AutopilotRunRecord]
    public var diagnostics: [CollectorDiagnostic]
    public var startupWarning: String?

    public var allAccounts: [AccountReport] {
        activeAccounts + silentAccounts
    }

    public var promotionalPools: [APICreditPoolReport] {
        apiPools.filter { $0.billingKind == .promotional }
    }

    public var paidPools: [APICreditPoolReport] {
        apiPools.filter { $0.billingKind == .paidPrepaid }
    }

    public var totalPromotionalRemainingUSD: Double {
        promotionalPools.reduce(0) { $0 + $1.promotionalRemainingUSD }
    }

    public var totalPromotionalGrantedUSD: Double {
        promotionalPools.reduce(0) { $0 + $1.promotionalGrantedUSD }
    }

    public var totalPromotionalSpentUSD: Double {
        promotionalPools.reduce(0) { $0 + $1.promotionalSpentUSD }
    }

    public var totalPaidBalanceUSD: Double {
        paidPools.reduce(0) { $0 + ($1.purchasedCredit?.remainingUSD ?? 0) }
    }

    public var availableProviderFamilies: [ProviderFamily] {
        ProviderFamily.allCases.filter { family in
            activeAccounts.contains(where: { family.matches($0.provider) })
                || apiPools.contains(where: { family.matches(poolFamily: $0.providerFamily) })
        }
    }

    public func providerFocus(for family: ProviderFamily, now: Date = Date()) -> ProviderFocusSummary {
        let matchingActive = activeAccounts.filter { family.matches($0.provider) }
        let matchingSilent = silentAccounts.filter { family.matches($0.provider) }
        let matchingPromo = promotionalPools.filter { family.matches(poolFamily: $0.providerFamily) }
        let matchingPaid = paidPools.filter { family.matches(poolFamily: $0.providerFamily) }
        let matchingEnvKeys = localEnvKeys.filter { family.matches(poolFamily: $0.providerFamily) }

        var memberIDs = Set(matchingActive.map(\.accountID))
        memberIDs.formUnion(matchingSilent.map(\.accountID))
        memberIDs.formUnion(matchingPromo.map(\.orgID))
        memberIDs.formUnion(matchingPaid.map(\.orgID))

        let matchingValidities = validities
            .filter { memberIDs.contains($0.accountID) }
            .sorted { $0.date < $1.date }
        let matchingOpportunities = opportunities.filter { memberIDs.contains($0.accountID) }

        let worstHealth = matchingActive.map(\.worstHealth).max() ?? .silent

        // Pick the best usable (non-blocked) window with the highest remaining percentage
        var bestAcc: AccountReport?
        var bestWin: WindowMetrics?
        for acc in matchingActive {
            for win in acc.windows where !win.isBlockedByParent {
                if acc.provider == .claudeProfile && !win.isCurrentWeekly { continue }
                guard let rem = win.remainingPercent else { continue }
                if let current = bestWin?.remainingPercent {
                    if rem > current {
                        bestAcc = acc
                        bestWin = win
                    }
                } else {
                    bestAcc = acc
                    bestWin = win
                }
            }
        }

        let upcomingValidity = matchingValidities.first { $0.date > now } ?? matchingValidities.first

        return ProviderFocusSummary(
            family: family,
            accounts: matchingActive,
            silentAccounts: matchingSilent,
            promotionalPools: matchingPromo,
            paidPools: matchingPaid,
            localEnvKeys: matchingEnvKeys,
            validities: matchingValidities,
            opportunities: matchingOpportunities,
            worstHealth: worstHealth,
            bestAccountID: bestAcc?.accountID,
            bestAccountName: bestAcc?.displayName,
            bestWindowLabel: bestWin?.label,
            bestRemainingPercent: bestWin?.remainingPercent,
            bestSurplusPercent: bestWin?.surplusPercent,
            promotionalRemainingUSD: matchingPromo.reduce(0) { $0 + $1.promotionalRemainingUSD },
            promotionalGrantedUSD: matchingPromo.reduce(0) { $0 + $1.promotionalGrantedUSD },
            paidBalanceUSD: matchingPaid.reduce(0) { $0 + ($1.purchasedCredit?.remainingUSD ?? 0) },
            nextValidity: upcomingValidity
        )
    }

    public init(
        generatedAt: Date,
        usingDemoData: Bool,
        demoIsFallback: Bool,
        settings: AppSettings,
        activeAccounts: [AccountReport],
        silentAccounts: [AccountReport],
        activeSections: [AccountSection],
        ranking: [SurplusRank],
        validities: [ValidityNotice] = [],
        opportunities: [PassiveOpportunity] = [],
        apiPools: [APICreditPoolReport] = [],
        localEnvKeys: [LocalEnvKeyCandidate] = [],
        agentExportPath: String = AIMPaths.agentExportPath,
        discoveredProjects: [ProjectInsight] = [],
        suggestions: [Suggestion],
        autopilotRuns: [AutopilotRunRecord] = [],
        diagnostics: [CollectorDiagnostic],
        startupWarning: String?
    ) {
        self.generatedAt = generatedAt
        self.usingDemoData = usingDemoData
        self.demoIsFallback = demoIsFallback
        self.settings = settings
        self.activeAccounts = activeAccounts
        self.silentAccounts = silentAccounts
        self.activeSections = activeSections
        self.ranking = ranking
        self.validities = validities
        self.opportunities = opportunities
        self.apiPools = apiPools
        self.localEnvKeys = localEnvKeys
        self.agentExportPath = agentExportPath
        self.discoveredProjects = discoveredProjects
        self.suggestions = suggestions
        self.autopilotRuns = autopilotRuns
        self.diagnostics = diagnostics
        self.startupWarning = startupWarning
    }
}

// MARK: - Paths & Errors

public enum AIMPaths {
    public static func supportDirectory() -> String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("AIM", isDirectory: true).path
    }

    public static var databasePath: String {
        supportDirectory() + "/aim.sqlite"
    }

    public static func agentExportDirectory(home: String = FileManager.default.homeDirectoryForCurrentUser.path) -> String {
        (home as NSString).appendingPathComponent(".local/share/AIM")
    }

    public static var agentExportPath: String {
        agentExportDirectory() + "/quotas.json"
    }

    public static func autopilotPromptsDirectory(home: String = FileManager.default.homeDirectoryForCurrentUser.path) -> String {
        (agentExportDirectory(home: home) as NSString).appendingPathComponent("prompts")
    }

    public static func studioReviewDataDirectory(home: String = FileManager.default.homeDirectoryForCurrentUser.path) -> String {
        (home as NSString).appendingPathComponent(".local/share/studio-review")
    }

    public static func studioReviewConfigPath(home: String = FileManager.default.homeDirectoryForCurrentUser.path) -> String {
        (home as NSString).appendingPathComponent(".config/studio-review/studio-review.toml")
    }
}

public enum AIMError: Error, LocalizedError, CustomStringConvertible {
    case sqlite(String)
    case message(String)

    public var description: String {
        switch self {
        case .sqlite(let text): return text
        case .message(let text): return text
        }
    }

    public var errorDescription: String? { description }
}
