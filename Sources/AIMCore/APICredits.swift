import Foundation

// MARK: - Promotional & Purchased API Credits

public struct PromotionalCreditInfo: Codable, Equatable, Sendable {
    public var name: String
    public var grantedUSD: Double
    public var remainingUSD: Double
    public var spentUSD: Double
    public var dateGranted: Date?
    public var expiresAt: Date?
    public var appliesTo: String?
    public var isEstimated: Bool

    public var usedPercent: Double {
        guard grantedUSD > 0 else { return 0 }
        return QuotaMath.clampPercent((spentUSD / grantedUSD) * 100.0)
    }

    public var remainingPercent: Double {
        QuotaMath.clampPercent(100.0 - usedPercent)
    }

    public init(
        name: String = "API credit (Ultra)",
        grantedUSD: Double,
        remainingUSD: Double,
        spentUSD: Double? = nil,
        dateGranted: Date? = nil,
        expiresAt: Date? = nil,
        appliesTo: String? = nil,
        isEstimated: Bool = false
    ) {
        self.name = name
        self.grantedUSD = max(0, grantedUSD)
        self.remainingUSD = max(0, remainingUSD)
        self.spentUSD = max(0, spentUSD ?? max(0, grantedUSD - remainingUSD))
        self.dateGranted = dateGranted
        self.expiresAt = expiresAt
        self.appliesTo = appliesTo
        self.isEstimated = isEstimated
    }
}

public struct PurchasedCreditInfo: Codable, Equatable, Sendable {
    public var remainingUSD: Double
    public var grantedUSD: Double?
    public var expiresAt: Date?

    public init(remainingUSD: Double, grantedUSD: Double? = nil, expiresAt: Date? = nil) {
        self.remainingUSD = max(0, remainingUSD)
        self.grantedUSD = grantedUSD.map { max(0, $0) }
        self.expiresAt = expiresAt
    }
}

/// Weekly promotional Claude Duet allowance reported by Claude Web (`maple_sundial` via CodexBar).
public struct DuetCreditInfo: Codable, Equatable, Sendable {
    public var limitUSD: Double
    public var remainingUSD: Double
    public var spentUSD: Double
    public var resetsAt: Date?
    public var isExpiry: Bool

    public var usedPercent: Double {
        guard limitUSD > 0 else { return 0 }
        return QuotaMath.clampPercent((spentUSD / limitUSD) * 100.0)
    }

    public var remainingPercent: Double {
        QuotaMath.clampPercent(100.0 - usedPercent)
    }

    public init(
        limitUSD: Double,
        remainingUSD: Double,
        spentUSD: Double? = nil,
        resetsAt: Date? = nil,
        isExpiry: Bool = false
    ) {
        let clampedLimit = max(0, limitUSD)
        let clampedRemaining = min(clampedLimit, max(0, remainingUSD))
        self.limitUSD = clampedLimit
        self.remainingUSD = clampedRemaining
        self.spentUSD = max(0, spentUSD ?? max(0, clampedLimit - clampedRemaining))
        self.resetsAt = resetsAt
        self.isExpiry = isExpiry
    }
}

// MARK: - API Key Directory & Local Env Discovery

/// Safe metadata record for an API key. Never stores raw secret key values — only redacted hints
/// (`sk-ant-api03-Ab1…xY9Z`) and local file/env references so agents know which key to select.
public struct APIKeyRecord: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var orgID: String
    public var name: String
    public var keyHint: String
    public var linkedAccount: String?
    public var linkedEmail: String?
    public var scope: String
    public var status: String
    public var expiresAt: Date?
    public var createdAt: Date?
    public var createdBy: String?
    public var costUSD: Double?
    public var localEnvFile: String?
    public var localEnvVar: String?
    public var source: String   // "admin-api", "local-env", "manual"

    public init(
        id: String = UUID().uuidString,
        orgID: String,
        name: String,
        keyHint: String,
        linkedAccount: String? = nil,
        linkedEmail: String? = nil,
        scope: String = "Default",
        status: String = "active",
        expiresAt: Date? = nil,
        createdAt: Date? = nil,
        createdBy: String? = nil,
        costUSD: Double? = nil,
        localEnvFile: String? = nil,
        localEnvVar: String? = nil,
        source: String = "manual"
    ) {
        self.id = id
        self.orgID = orgID
        self.name = name
        self.keyHint = Self.redactIfRaw(keyHint)
        self.linkedAccount = linkedAccount
        self.linkedEmail = linkedEmail
        self.scope = scope.isEmpty ? "Default" : scope
        self.status = status
        self.expiresAt = expiresAt
        self.createdAt = createdAt
        self.createdBy = createdBy
        self.costUSD = costUSD
        self.localEnvFile = localEnvFile
        self.localEnvVar = localEnvVar
        self.source = source
    }

    /// Defensive redaction: if a caller ever passes a full unredacted key string, compress it immediately
    /// to `<prefix>…<last4>` so raw credentials are never stored in settings, SQLite, or JSON exports.
    public static func redactIfRaw(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.contains("...") || trimmed.contains("…") {
            return trimmed
        }
        if trimmed.count > 22 {
            let prefix = String(trimmed.prefix(14))
            let suffix = String(trimmed.suffix(4))
            return "\(prefix)…\(suffix)"
        }
        return trimmed
    }

    /// Normalized prefix+suffix fingerprint used to correlate local `.env` files with Admin API key hints.
    public var matchFingerprint: (prefix: String, suffix: String)? {
        let clean = keyHint.replacingOccurrences(of: "…", with: "...")
        let parts = clean.components(separatedBy: "...")
        guard parts.count == 2, parts[0].count >= 8, parts[1].count >= 3 else { return nil }
        return (String(parts[0].prefix(12)), String(parts[1].suffix(4)))
    }
}

public struct LocalEnvKeyCandidate: Equatable, Sendable, Identifiable {
    public var id: String { "\(fileName)|\(envVar)" }
    public var fileName: String
    public var filePath: String
    public var envVar: String
    public var providerFamily: String   // "anthropic", "gemini", "openai", "xai"
    public var keyHint: String
    public var modifiedAt: Date?
    public var assignedOrgID: String?

    public init(
        fileName: String,
        filePath: String,
        envVar: String,
        providerFamily: String,
        keyHint: String,
        modifiedAt: Date? = nil,
        assignedOrgID: String? = nil
    ) {
        self.fileName = fileName
        self.filePath = filePath
        self.envVar = envVar
        self.providerFamily = providerFamily
        self.keyHint = APIKeyRecord.redactIfRaw(keyHint)
        self.modifiedAt = modifiedAt
        self.assignedOrgID = assignedOrgID
    }

    public var suggestedKeyName: String {
        if fileName == "env" {
            switch providerFamily {
            case "anthropic": return "anthropic-default"
            case "gemini": return "gemini-default"
            case "openai": return "openai-default"
            case "xai": return "xai-default"
            case "elevenlabs": return "elevenlabs-default"
            case "mammouth": return "mammouth-default"
            default: return "default"
            }
        }
        return fileName.replacingOccurrences(of: ".env", with: "")
    }
}

// MARK: - Persistent Live Platform Billing Cache (per Org)

public struct CachedPlatformBilling: Codable, Equatable, Sendable {
    public var orgID: String
    public var organizationName: String
    public var accountEmail: String?
    public var capturedAt: Date
    public var source: String
    public var promotionalCredit: PromotionalCreditInfo?
    public var purchasedCredit: PurchasedCreditInfo?
    public var duetCredit: DuetCreditInfo?
    public var totalBalanceUSD: Double?
    public var monthlySpendUSD: Double?
    public var adminKeys: [APIKeyRecord]
    public var workspaceCosts: [String: Double]

    public init(
        orgID: String,
        organizationName: String,
        accountEmail: String? = nil,
        capturedAt: Date,
        source: String,
        promotionalCredit: PromotionalCreditInfo? = nil,
        purchasedCredit: PurchasedCreditInfo? = nil,
        duetCredit: DuetCreditInfo? = nil,
        totalBalanceUSD: Double? = nil,
        monthlySpendUSD: Double? = nil,
        adminKeys: [APIKeyRecord] = [],
        workspaceCosts: [String: Double] = [:]
    ) {
        self.orgID = orgID
        self.organizationName = organizationName
        self.accountEmail = accountEmail
        self.capturedAt = capturedAt
        self.source = source
        self.promotionalCredit = promotionalCredit
        self.purchasedCredit = purchasedCredit
        self.duetCredit = duetCredit
        self.totalBalanceUSD = totalBalanceUSD
        self.monthlySpendUSD = monthlySpendUSD
        self.adminKeys = adminKeys
        self.workspaceCosts = workspaceCosts
    }
}

public enum APICreditKind: String, Codable, Equatable, Sendable {
    /// Included / promotional monthly credits that expire if unused (priority to spend).
    case promotional
    /// Paid prepaid / pay-as-you-go API keys funded out of pocket (keep track, do not rush to burn).
    case paidPrepaid = "paid_prepaid"
}

// MARK: - Unified API Credit Pool Report (UI + Agent Export)

public struct APICreditPoolReport: Equatable, Sendable, Identifiable {
    public var id: String { orgID }
    public var orgID: String                // "claude", "claude-work", "gemini-api", "openai-api", "xai-api", "gemini-paid"
    public var profileID: String?
    public var billingKind: APICreditKind
    public var providerFamily: String       // "anthropic", "gemini", "openai", "xai", "mammouth"
    public var displayName: String          // "claude-work", "API OpenAI", …
    public var organizationName: String     // Console organization / provider name
    public var accountEmail: String?
    public var promotionalCredit: PromotionalCreditInfo?
    public var purchasedCredit: PurchasedCreditInfo?
    public var totalBalanceUSD: Double?
    public var monthlySpendUSD: Double?
    public var syncedAt: Date?
    public var isLive: Bool
    public var sourceLabel: String
    public var statusSummary: String?
    public var hasAdminKey: Bool
    public var keys: [APIKeyRecord]
    public var consoleURL: String?

    public init(
        orgID: String,
        profileID: String? = nil,
        billingKind: APICreditKind = .promotional,
        providerFamily: String,
        displayName: String,
        organizationName: String,
        accountEmail: String? = nil,
        promotionalCredit: PromotionalCreditInfo? = nil,
        purchasedCredit: PurchasedCreditInfo? = nil,
        totalBalanceUSD: Double? = nil,
        monthlySpendUSD: Double? = nil,
        syncedAt: Date? = nil,
        isLive: Bool = false,
        sourceLabel: String = "Suivi manuel",
        statusSummary: String? = nil,
        hasAdminKey: Bool = false,
        keys: [APIKeyRecord] = [],
        consoleURL: String? = nil
    ) {
        self.orgID = orgID
        self.profileID = profileID
        self.billingKind = billingKind
        self.providerFamily = providerFamily
        self.displayName = displayName
        self.organizationName = organizationName
        self.accountEmail = accountEmail
        self.promotionalCredit = promotionalCredit
        self.purchasedCredit = purchasedCredit
        self.totalBalanceUSD = totalBalanceUSD
        self.monthlySpendUSD = monthlySpendUSD
        self.syncedAt = syncedAt
        self.isLive = isLive
        self.sourceLabel = sourceLabel
        self.statusSummary = statusSummary
        self.hasAdminKey = hasAdminKey
        self.keys = keys
        self.consoleURL = consoleURL
    }

    /// Available spendable balance prioritized for agents (promotional first, then purchased).
    public var usableBalanceUSD: Double {
        (promotionalCredit?.remainingUSD ?? 0) + (purchasedCredit?.remainingUSD ?? 0)
    }

    public var promotionalRemainingUSD: Double {
        promotionalCredit?.remainingUSD ?? 0
    }

    public var promotionalGrantedUSD: Double {
        promotionalCredit?.grantedUSD ?? 0
    }

    public var promotionalSpentUSD: Double {
        promotionalCredit?.spentUSD ?? 0
    }
}
