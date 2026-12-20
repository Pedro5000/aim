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

    /// Every slot the app reads for the given Anthropic profiles, primary first.
    public static func all(profiles: [AnthropicProfileConfig]) -> [SecretAccount] {
        var out: [SecretAccount] = [.anthropic]
        for profile in profiles {
            let account = anthropicAdmin(profileID: profile.id)
            if !out.contains(account) { out.append(account) }
        }
        out.append(contentsOf: [.openai, .openaiAdmin, .xai, .xaiManagement, .gemini, .elevenLabs, .mammouth])
        return out
    }

    /// `claude` -> "", `claude-work` -> "work", `team` -> "team".
    static func profileSuffix(_ profileID: String) -> String {
        let trimmed = profileID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty || trimmed == "claude" { return "" }
        if trimmed.hasPrefix("claude-") { return String(trimmed.dropFirst("claude-".count)) }
        return trimmed
    }

    /// Suffix of an Anthropic Admin slot ("" for the primary one), nil for other providers.
    public var anthropicSuffix: String? {
        if rawValue == "anthropic" { return "" }
        if rawValue.hasPrefix("anthropic-") { return String(rawValue.dropFirst("anthropic-".count)) }
        return nil
    }

    public var isAnthropicAdmin: Bool { anthropicSuffix != nil }

    public var environmentNames: [String] {
        if let suffix = anthropicSuffix {
            if suffix.isEmpty { return ["ANTHROPIC_ADMIN_KEY", "ANTHROPIC_API_KEY"] }
            let envSuffix = suffix.uppercased().map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
            return ["ANTHROPIC_ADMIN_KEY_\(envSuffix)"]
        }
        switch rawValue {
        case "openai": return ["OPENAI_API_KEY"]
        case "openai-admin": return ["OPENAI_ADMIN_KEY"]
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
        switch rawValue {
        case "openai": return "OPENAI_API_KEY"
        case "openai-admin": return "OPENAI_ADMIN_KEY"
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
        switch rawValue {
        case "openai": return "Clé API OpenAI"
        case "openai-admin": return "Clé Admin OpenAI"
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
    public var openai: String?
    public var openaiAdmin: String?
    public var xai: String?
    public var xaiManagement: String?
    public var gemini: String?
    public var elevenLabs: String?
    public var mammouth: String?

    public init(
        anthropic: String? = nil,
        anthropicAdmin: [String: String] = [:],
        openai: String? = nil,
        openaiAdmin: String? = nil,
        xai: String? = nil,
        xaiManagement: String? = nil,
        gemini: String? = nil,
        elevenLabs: String? = nil,
        mammouth: String? = nil
    ) {
        var admin = anthropicAdmin
        if let anthropic { admin[SecretAccount.anthropic.rawValue] = anthropic }
        self.anthropicAdmin = admin
        self.openai = openai
        self.openaiAdmin = openaiAdmin
        self.xai = xai
        self.xaiManagement = xaiManagement
        self.gemini = gemini
        self.elevenLabs = elevenLabs
        self.mammouth = mammouth
    }

    public var anthropic: String? { anthropicAdmin[SecretAccount.anthropic.rawValue] }

    public func value(for account: SecretAccount) -> String? {
        switch account {
        case .openai: return openai
        case .openaiAdmin: return openaiAdmin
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
}

public enum SecretOrigin: Equatable, Sendable {
    case keychain
    case environment(String)
    case sharedEnvFile(String)
    case absent

    public var label: String {
        switch self {
        case .keychain: return "Trousseau macOS"
        case .environment(let name): return "Variable \(name)"
        case .sharedEnvFile(let name): return "Fichier env partagé (\(name))"
        case .absent: return "Non configurée"
        }
    }

    public var isConfigured: Bool {
        if case .absent = self { return false }
        return true
    }

    public var isPlainTextFallback: Bool {
        switch self {
        case .environment, .sharedEnvFile: return true
        case .keychain, .absent: return false
        }
    }
}

public protocol SecretStoring: Sendable {
    func read(_ account: SecretAccount) -> String?
    func write(_ account: SecretAccount, value: String?) throws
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
        environment: [String: String] = ProcessInfo.processInfo.environment,
        sharedEnvPath: String? = defaultSharedEnvPath(),
        keychainOnly: Bool = false
    ) -> ResolvedSecrets {
        let environment = keychainOnly ? [:] : environment
        let envFile = keychainOnly ? [:] : (sharedEnvPath.flatMap(parseDotEnv(at:)) ?? [:])
        var admin: [String: String] = [:]
        for account in SecretAccount.all(profiles: profiles) where account.isAnthropicAdmin {
            if let value = lookup(account, store: store, environment: environment, envFile: envFile).value {
                admin[account.rawValue] = value
            }
        }
        return ResolvedSecrets(
            anthropicAdmin: admin,
            openai: lookup(.openai, store: store, environment: environment, envFile: envFile).value,
            openaiAdmin: lookup(.openaiAdmin, store: store, environment: environment, envFile: envFile).value,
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
        sharedEnvPath: String? = defaultSharedEnvPath(),
        keychainOnly: Bool = false
    ) -> SecretOrigin {
        if keychainOnly {
            return store.read(account)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? .keychain : .absent
        }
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
        if let stored = store.read(account)?.trimmingCharacters(in: .whitespacesAndNewlines), !stored.isEmpty {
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

// MARK: - Import into the keychain

/// Where a plain-text key to import lives. Only names travel through here, never values.
public enum SecretImportSource: Equatable, Sendable {
    case environment(variable: String)
    case envFile(path: String, variable: String)

    public var label: String {
        switch self {
        case .environment(let variable): return "variable \(variable)"
        case .envFile(let path, let variable): return "\((path as NSString).lastPathComponent) (\(variable))"
        }
    }
}

public enum SecretImporter {
    /// Copies a plain-text key into `store`. The source file is only read, and the value is
    /// never returned nor put in an error message.
    public static func importSecret(
        _ account: SecretAccount,
        from source: SecretImportSource,
        into store: SecretStoring,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws {
        let found: String?
        switch source {
        case .environment(let variable):
            found = environment[variable]
        case .envFile(let path, let variable):
            found = SecretResolver.parseDotEnv(at: path)[variable]
        }
        guard let value = found?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            throw AIMError.message("Aucune valeur trouvée pour \(source.label).")
        }
        if let existing = store.read(account)?.trimmingCharacters(in: .whitespacesAndNewlines), !existing.isEmpty {
            if existing == value { return }
            throw AIMError.message("« \(account.title) » a déjà une autre valeur dans le trousseau. Efface-la d'abord pour importer \(source.label).")
        }
        try store.write(account, value: value)
    }

    /// The fallback source currently feeding `account`, if it does not come from the keychain.
    public static func fallbackSource(
        for account: SecretAccount,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        sharedEnvPath: String?
    ) -> SecretImportSource? {
        switch SecretResolver.origin(store: MemorySecretStore(), account: account, environment: environment, sharedEnvPath: sharedEnvPath) {
        case .environment(let name):
            return .environment(variable: name)
        case .sharedEnvFile(let name):
            return sharedEnvPath.map { .envFile(path: $0, variable: name) }
        case .keychain, .absent:
            return nil
        }
    }
}

extension LocalEnvKeyCandidate {
    /// Keychain slot this key can be imported into. Matches on the exact variable name; an
    /// Anthropic key qualifies only if it is an Admin key of a profile it is assigned to, since
    /// the Anthropic slots hold Admin keys and a plain `ANTHROPIC_API_KEY` usually is not one.
    public var keychainTarget: SecretAccount? {
        let variable = envVar.uppercased()
        if providerFamily == "anthropic" {
            guard keyHint.hasPrefix("sk-ant-admin"),
                  let profileID = assignedOrgID?.trimmingCharacters(in: .whitespaces), !profileID.isEmpty else {
                return nil
            }
            return SecretAccount.anthropicAdmin(profileID: profileID)
        }
        return SecretAccount.fixed.first { !$0.isAnthropicAdmin && $0.environmentNames.contains(variable) }
    }
}
