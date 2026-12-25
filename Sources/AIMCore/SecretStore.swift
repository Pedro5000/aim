import Foundation
import Security

/// A keychain / environment slot. Anthropic Admin keys get one slot per profile:
/// profile `claude` uses `anthropic`, profile `claude-work` uses `anthropic-work`.
public struct SecretAccount: Hashable, Sendable, Identifiable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public var id: String { rawValue }

    public static let anthropic = SecretAccount(rawValue: "anthropic")
    public static let openai = SecretAccount(rawValue: "openai")
    public static let openaiAdmin = SecretAccount(rawValue: "openai-admin")
    public static let xai = SecretAccount(rawValue: "xai")
    public static let xaiManagement = SecretAccount(rawValue: "xai-management")
    public static let gemini = SecretAccount(rawValue: "gemini")
    public static let elevenLabs = SecretAccount(rawValue: "elevenlabs")
    public static let mammouth = SecretAccount(rawValue: "mammouth")

    /// Slots that exist whatever the profile list.
    public static let fixed: [SecretAccount] = [.anthropic, .openai, .openaiAdmin, .xai, .xaiManagement, .gemini, .elevenLabs, .mammouth]

    public static func anthropicAdmin(profileID: String) -> SecretAccount {
        let suffix = profileSuffix(profileID)
        return suffix.isEmpty ? .anthropic : SecretAccount(rawValue: "anthropic-\(suffix)")
    }

    public static func anthropicConsoleCookie(profileID: String) -> SecretAccount {
        let suffix = profileSuffix(profileID)
        return suffix.isEmpty ? SecretAccount(rawValue: "claude-console-cookie") : SecretAccount(rawValue: "claude-console-cookie-\(suffix)")
    }

    public static func openaiAPI(orgID: String) -> SecretAccount {
        let suffix = openaiOrgSuffix(orgID)
        if suffix.isEmpty { return .openai }
        if suffix == "admin" || suffix.hasPrefix("admin-") {
            return SecretAccount(rawValue: "openai-key-\(suffix)")
        }
        return SecretAccount(rawValue: "openai-\(suffix)")
    }

    public static func openaiAdmin(orgID: String) -> SecretAccount {
        let suffix = openaiOrgSuffix(orgID)
        return suffix.isEmpty ? .openaiAdmin : SecretAccount(rawValue: "openai-admin-\(suffix)")
    }

    /// Every slot the app reads for the given Anthropic profiles and OpenAI organizations, primary first.
    public static func all(
        profiles: [AnthropicProfileConfig],
        openaiOrgs: [OpenAIOrgConfig] = []
    ) -> [SecretAccount] {
        var out: [SecretAccount] = [.anthropic]
        for profile in profiles {
            let account = anthropicAdmin(profileID: profile.id)
            if !out.contains(account) { out.append(account) }
            let cookie = anthropicConsoleCookie(profileID: profile.id)
            if !out.contains(cookie) { out.append(cookie) }
        }
        out.append(contentsOf: [.openai, .openaiAdmin])
        for org in openaiOrgs {
            let apiSlot = openaiAPI(orgID: org.id)
            if !out.contains(apiSlot) { out.append(apiSlot) }
            let adminSlot = openaiAdmin(orgID: org.id)
            if !out.contains(adminSlot) { out.append(adminSlot) }
        }
        out.append(contentsOf: [.xai, .xaiManagement, .gemini, .elevenLabs, .mammouth])
        return out
    }

    /// `claude` -> "", `claude-work` -> "work", `team` -> "team".
    static func profileSuffix(_ profileID: String) -> String {
        let trimmed = profileID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty || trimmed == "claude" { return "" }
        if trimmed.hasPrefix("claude-") { return String(trimmed.dropFirst("claude-".count)) }
        return trimmed
    }

    /// `openai-api` / `openai` -> "", `openai-openclaw` -> "openclaw", `work` -> "work".
    static func openaiOrgSuffix(_ orgID: String) -> String {
        let trimmed = orgID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty || trimmed == "openai" || trimmed == "openai-api" { return "" }
        if trimmed.hasPrefix("openai-") { return String(trimmed.dropFirst("openai-".count)) }
        return trimmed
    }

    /// Suffix of an Anthropic Admin slot ("" for the primary one), nil for other providers.
    public var anthropicSuffix: String? {
        if rawValue == "anthropic" { return "" }
        if rawValue.hasPrefix("anthropic-") { return String(rawValue.dropFirst("anthropic-".count)) }
        return nil
    }

    /// Suffix of an Anthropic Console cookie slot ("" for `claude-console-cookie`), nil for other slots.
    public var anthropicConsoleCookieSuffix: String? {
        if rawValue == "claude-console-cookie" { return "" }
        if rawValue.hasPrefix("claude-console-cookie-") {
            return String(rawValue.dropFirst("claude-console-cookie-".count))
        }
        return nil
    }

    /// Suffix of an OpenAI Admin slot ("" for `openai-admin`), nil for other slots.
    public var openaiAdminSuffix: String? {
        if rawValue == "openai-admin" { return "" }
        if rawValue.hasPrefix("openai-admin-") { return String(rawValue.dropFirst("openai-admin-".count)) }
        return nil
    }

    /// Suffix of an OpenAI standard API key slot ("" for `openai`), nil for other slots.
    public var openaiKeySuffix: String? {
        if rawValue == "openai" { return "" }
        if openaiAdminSuffix != nil { return nil }
        if rawValue.hasPrefix("openai-key-") { return String(rawValue.dropFirst("openai-key-".count)) }
        if rawValue.hasPrefix("openai-") { return String(rawValue.dropFirst("openai-".count)) }
        return nil
    }

    public var isAnthropicAdmin: Bool { anthropicSuffix != nil }
    public var isAnthropicConsoleCookie: Bool { anthropicConsoleCookieSuffix != nil }
    public var isOpenAIAdmin: Bool { openaiAdminSuffix != nil }
    public var isOpenAIKey: Bool { openaiKeySuffix != nil }

    public var environmentNames: [String] {
        if let suffix = anthropicSuffix {
            if suffix.isEmpty { return ["ANTHROPIC_ADMIN_KEY", "ANTHROPIC_API_KEY"] }
            let envSuffix = suffix.uppercased().map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
            return ["ANTHROPIC_ADMIN_KEY_\(envSuffix)"]
        }
        if let suffix = anthropicConsoleCookieSuffix {
            if suffix.isEmpty { return ["ANTHROPIC_CONSOLE_COOKIE"] }
            let envSuffix = suffix.uppercased().map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
            return ["ANTHROPIC_CONSOLE_COOKIE_\(envSuffix)"]
        }
        if let suffix = openaiAdminSuffix {
            if suffix.isEmpty { return ["OPENAI_ADMIN_KEY"] }
            let envSuffix = suffix.uppercased().map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
            return ["OPENAI_ADMIN_KEY_\(envSuffix)"]
        }
        if let suffix = openaiKeySuffix {
            if suffix.isEmpty { return ["OPENAI_API_KEY"] }
            let envSuffix = suffix.uppercased().map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
            return ["OPENAI_API_KEY_\(envSuffix)"]
        }
        switch rawValue {
        case "xai": return ["XAI_API_KEY"]
        case "xai-management": return ["XAI_MANAGEMENT_KEY"]
        case "gemini": return ["GEMINI_API_KEY", "GOOGLE_API_KEY"]
        case "elevenlabs": return ["ELEVENLABS_API_KEY", "XI_API_KEY"]
        case "mammouth": return ["MAMMOUTH_API_KEY"]
        default: return []
        }
    }

    public var primaryEnvironmentName: String {
        if isAnthropicAdmin { return "ANTHROPIC_API_KEY" }
        if isAnthropicConsoleCookie { return "ANTHROPIC_CONSOLE_COOKIE" }
        if isOpenAIAdmin { return "OPENAI_ADMIN_KEY" }
        if isOpenAIKey { return "OPENAI_API_KEY" }
        switch rawValue {
        case "xai": return "XAI_API_KEY"
        case "xai-management": return "XAI_MANAGEMENT_KEY"
        case "gemini": return "GEMINI_API_KEY"
        case "elevenlabs": return "ELEVENLABS_API_KEY"
        case "mammouth": return "MAMMOUTH_API_KEY"
        default: return rawValue.uppercased()
        }
    }

    public var title: String {
        if let suffix = anthropicSuffix {
            return suffix.isEmpty ? "Clé Admin Anthropic (claude)" : "Clé Admin Anthropic (claude-\(suffix))"
        }
        if let suffix = anthropicConsoleCookieSuffix {
            return suffix.isEmpty ? "Cookie Console Anthropic (claude)" : "Cookie Console Anthropic (claude-\(suffix))"
        }
        if let suffix = openaiAdminSuffix {
            return suffix.isEmpty ? "Clé Admin OpenAI" : "Clé Admin OpenAI (openai-\(suffix))"
        }
        if let suffix = openaiKeySuffix {
            return suffix.isEmpty ? "Clé API OpenAI" : "Clé API OpenAI (openai-\(suffix))"
        }
        switch rawValue {
        case "xai": return "Clé API xAI"
        case "xai-management": return "Clé Management xAI"
        case "gemini": return "Clé API Gemini"
        case "elevenlabs": return "Clé API ElevenLabs"
        case "mammouth": return "Clé API Mammouth AI"
        default: return rawValue
        }
    }
}

public struct ResolvedSecrets: Equatable, Sendable {
    /// Anthropic Admin keys keyed by slot (`anthropic`, `anthropic-work`, …).
    public var anthropicAdmin: [String: String]
    /// Anthropic Console session cookies keyed by slot (`claude-console-cookie`, `claude-console-cookie-enp`, …).
    public var anthropicConsoleCookies: [String: String]
    /// OpenAI API keys keyed by slot (`openai`, `openai-openclaw`, …).
    public var openaiKeys: [String: String]
    /// OpenAI Admin keys keyed by slot (`openai-admin`, `openai-admin-openclaw`, …).
    public var openaiAdmins: [String: String]
    public var xai: String?
    public var xaiManagement: String?
    public var gemini: String?
    public var elevenLabs: String?
    public var mammouth: String?

    public init(
        anthropic: String? = nil,
        anthropicAdmin: [String: String] = [:],
        anthropicConsoleCookies: [String: String] = [:],
        openai: String? = nil,
        openaiAdmin: String? = nil,
        openaiKeys: [String: String] = [:],
        openaiAdmins: [String: String] = [:],
        xai: String? = nil,
        xaiManagement: String? = nil,
        gemini: String? = nil,
        elevenLabs: String? = nil,
        mammouth: String? = nil
    ) {
        var admin = anthropicAdmin
        if let anthropic { admin[SecretAccount.anthropic.rawValue] = anthropic }
        self.anthropicAdmin = admin
        self.anthropicConsoleCookies = anthropicConsoleCookies

        var oKeys = openaiKeys
        if let openai { oKeys[SecretAccount.openai.rawValue] = openai }
        self.openaiKeys = oKeys

        var oAdmins = openaiAdmins
        if let openaiAdmin { oAdmins[SecretAccount.openaiAdmin.rawValue] = openaiAdmin }
        self.openaiAdmins = oAdmins

        self.xai = xai
        self.xaiManagement = xaiManagement
        self.gemini = gemini
        self.elevenLabs = elevenLabs
        self.mammouth = mammouth
    }

    public var anthropic: String? { anthropicAdmin[SecretAccount.anthropic.rawValue] }
    public var openai: String? { openaiKeys[SecretAccount.openai.rawValue] }
    public var openaiAdmin: String? { openaiAdmins[SecretAccount.openaiAdmin.rawValue] }

    public func value(for account: SecretAccount) -> String? {
        if account.isOpenAIKey { return openaiKeys[account.rawValue] }
        if account.isOpenAIAdmin { return openaiAdmins[account.rawValue] }
        if account.isAnthropicConsoleCookie { return anthropicConsoleCookies[account.rawValue] }
        if account.isAnthropicAdmin { return anthropicAdmin[account.rawValue] }
        switch account {
        case .xai: return xai
        case .xaiManagement: return xaiManagement
        case .gemini: return gemini
        case .elevenLabs: return elevenLabs
        case .mammouth: return mammouth
        default: return anthropicAdmin[account.rawValue]
        }
    }

    public func anthropicAdminKey(for profileID: String) -> String? {
        anthropicAdmin[SecretAccount.anthropicAdmin(profileID: profileID).rawValue]
    }

    public func anthropicConsoleCookie(for profileID: String) -> String? {
        anthropicConsoleCookies[SecretAccount.anthropicConsoleCookie(profileID: profileID).rawValue]
    }

    public func openaiKey(for orgID: String) -> String? {
        openaiKeys[SecretAccount.openaiAPI(orgID: orgID).rawValue]
    }

    public func openaiAdminKey(for orgID: String) -> String? {
        openaiAdmins[SecretAccount.openaiAdmin(orgID: orgID).rawValue]
    }
}

public enum SecretOrigin: Equatable, Sendable {
    case keychain
    case keychainPending
    case environment(String)
    case sharedEnvFile(String)
    case absent

    public var label: String {
        switch self {
        case .keychain: return "Trousseau macOS"
        case .keychainPending: return "Trousseau en attente"
        case .environment(let name): return "Variable \(name)"
        case .sharedEnvFile(let name): return "Fichier env partagé (\(name))"
        case .absent: return "Non configurée"
        }
    }

    public var isConfigured: Bool {
        self != .absent && self != .keychainPending
    }
}

public protocol SecretStoring: Sendable {
    func read(_ account: SecretAccount) -> String?
    func readForRefresh(_ account: SecretAccount) -> (value: String?, pending: Bool)
    func write(_ account: SecretAccount, value: String?) throws
}

public extension SecretStoring {
    func readForRefresh(_ account: SecretAccount) -> (value: String?, pending: Bool) {
        (read(account), false)
    }
}

public final class MemorySecretStore: SecretStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [SecretAccount: String] = [:]

    public init(initial: [SecretAccount: String] = [:]) {
        self.values = initial
    }

    public func read(_ account: SecretAccount) -> String? {
        lock.lock(); defer { lock.unlock() }
        return values[account]
    }

    public func write(_ account: SecretAccount, value: String?) throws {
        lock.lock(); defer { lock.unlock() }
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            values.removeValue(forKey: account)
        } else {
            values[account] = trimmed
        }
    }
}

/// A macOS authorization sheet can keep SecItemCopyMatching blocked indefinitely.
/// Share the outstanding read across refreshes without blocking unrelated collectors.
final class BackgroundSecretStore: SecretStoring, @unchecked Sendable {
    private final class Request: @unchecked Sendable {
        let done = DispatchGroup()
        var value: String?
    }

    private let store: SecretStoring
    private let lock = NSLock()
    private var pending: [SecretAccount: Request] = [:]
    private let timeout: DispatchTimeInterval

    init(_ store: SecretStoring, timeout: DispatchTimeInterval = .milliseconds(100)) {
        self.store = store
        self.timeout = timeout
    }

    func readForRefresh(_ account: SecretAccount) -> (value: String?, pending: Bool) {
        let (request, started) = lock.withLock { () -> (Request, Bool) in
            if let request = pending[account] { return (request, false) }
            let request = Request()
            pending[account] = request
            request.done.enter()
            DispatchQueue.global(qos: .utility).async { [store] in
                request.value = store.read(account)
                request.done.leave()
            }
            return (request, true)
        }

        guard request.done.wait(timeout: started ? .now() + timeout : .now()) == .success else {
            return (nil, true)
        }
        return lock.withLock {
            guard pending[account] === request else { return (nil, true) }
            pending[account] = nil
            return (request.value, false)
        }
    }

    func read(_ account: SecretAccount) -> String? {
        readForRefresh(account).value
    }

    func write(_ account: SecretAccount, value: String?) throws {
        try store.write(account, value: value)
        lock.withLock { pending[account] = nil }
    }
}

public final class KeychainSecretStore: SecretStoring, @unchecked Sendable {
    public let service: String

    public init(service: String = AIMVersion.keychainService) {
        self.service = service
    }

    public func read(_ account: SecretAccount) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        let value = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (value?.isEmpty == false) ? value : nil
    }

    public func write(_ account: SecretAccount, value: String?) throws {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account.rawValue
        ]
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            let status = SecItemDelete(base as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {
                throw AIMError.message("Impossible d'effacer « \(account.title) » du trousseau (code \(status)).")
            }
            return
        }
        let update: [String: Any] = [
            kSecValueData as String: Data(trimmed.utf8)
        ]
        let updateStatus = SecItemUpdate(base as CFDictionary, update as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            SecItemDelete(base as CFDictionary)
        }
        var add = base
        add[kSecValueData as String] = Data(trimmed.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw AIMError.message("Impossible d'enregistrer « \(account.title) » dans le trousseau (code \(addStatus)).")
        }
    }
}

public enum SecretResolver {
    public static func resolve(
        store: SecretStoring,
        profiles: [AnthropicProfileConfig] = AnthropicProfileConfig.defaultProfiles,
        openaiOrgs: [OpenAIOrgConfig] = [],
        environment: [String: String] = ProcessInfo.processInfo.environment,
        sharedEnvPath: String? = defaultSharedEnvPath()
    ) -> ResolvedSecrets {
        let envFile = sharedEnvPath.flatMap(parseDotEnv(at:)) ?? [:]
        var admin: [String: String] = [:]
        var cookies: [String: String] = [:]
        var oKeys: [String: String] = [:]
        var oAdmins: [String: String] = [:]
        for account in SecretAccount.all(profiles: profiles, openaiOrgs: openaiOrgs) {
            if account.isAnthropicAdmin {
                if let value = lookup(account, store: store, environment: environment, envFile: envFile).value {
                    admin[account.rawValue] = value
                }
            } else if account.isAnthropicConsoleCookie {
                if let value = lookup(account, store: store, environment: environment, envFile: envFile).value {
                    cookies[account.rawValue] = value
                }
            } else if account.isOpenAIKey {
                if let value = lookup(account, store: store, environment: environment, envFile: envFile).value {
                    oKeys[account.rawValue] = value
                }
            } else if account.isOpenAIAdmin {
                if let value = lookup(account, store: store, environment: environment, envFile: envFile).value {
                    oAdmins[account.rawValue] = value
                }
            }
        }
        return ResolvedSecrets(
            anthropicAdmin: admin,
            anthropicConsoleCookies: cookies,
            openaiKeys: oKeys,
            openaiAdmins: oAdmins,
            xai: lookup(.xai, store: store, environment: environment, envFile: envFile).value,
            xaiManagement: lookup(.xaiManagement, store: store, environment: environment, envFile: envFile).value,
            gemini: lookup(.gemini, store: store, environment: environment, envFile: envFile).value,
            elevenLabs: lookup(.elevenLabs, store: store, environment: environment, envFile: envFile).value,
            mammouth: lookup(.mammouth, store: store, environment: environment, envFile: envFile).value
        )
    }

    public static func origin(
        store: SecretStoring,
        account: SecretAccount,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        sharedEnvPath: String? = defaultSharedEnvPath()
    ) -> SecretOrigin {
        let envFile = sharedEnvPath.flatMap(parseDotEnv(at:)) ?? [:]
        return lookup(account, store: store, environment: environment, envFile: envFile).origin
    }

    public static func defaultSharedEnvPath() -> String {
        AppSettings.default.sharedEnvFilePath(home: FileManager.default.homeDirectoryForCurrentUser.path)
    }

    private static func lookup(
        _ account: SecretAccount,
        store: SecretStoring,
        environment: [String: String],
        envFile: [String: String]
    ) -> (value: String?, origin: SecretOrigin) {
        let result = store.readForRefresh(account)
        // A pending keychain item still takes precedence over an environment variable.
        if result.pending { return (nil, .keychainPending) }
        if let stored = result.value?.trimmingCharacters(in: .whitespacesAndNewlines), !stored.isEmpty {
            return (stored, .keychain)
        }
        for name in account.environmentNames {
            if let value = environment[name]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return (value, .environment(name))
            }
        }
        for name in account.environmentNames {
            if let value = envFile[name]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return (value, .sharedEnvFile(name))
            }
        }
        return (nil, .absent)
    }

    /// Read-only parser for KEY=VALUE files (such as ~/.config/aim/env). Never writes to disk.
    static func parseDotEnv(at path: String) -> [String: String] {
        guard FileManager.default.isReadableFile(atPath: path),
              let content = try? String(contentsOfFile: path, encoding: .utf8) else {
            return [:]
        }
        var result: [String: String] = [:]
        for rawLine in content.split(whereSeparator: \.isNewline) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("export ") {
                line = String(line.dropFirst("export ".count)).trimmingCharacters(in: .whitespaces)
            }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
            var value = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if (value.hasPrefix("\"") && value.hasSuffix("\"")) || (value.hasPrefix("'") && value.hasSuffix("'")),
               value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            if !key.isEmpty && !value.isEmpty {
                result[key] = value
            }
        }
        return result
    }
}
