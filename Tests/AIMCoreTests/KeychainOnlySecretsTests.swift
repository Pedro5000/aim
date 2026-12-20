import Foundation
import Testing
@testable import AIMCore

/// Records every write so a test can tell what reached the "keychain".
final class SpySecretStore: SecretStoring, @unchecked Sendable {
    private let inner: MemorySecretStore
    private let lock = NSLock()
    private(set) var writes: [SecretAccount] = []

    init(initial: [SecretAccount: String] = [:]) {
        inner = MemorySecretStore(initial: initial)
    }

    func read(_ account: SecretAccount) -> String? {
        inner.read(account)
    }

    func write(_ account: SecretAccount, value: String?) throws {
        lock.lock(); writes.append(account); lock.unlock()
        try inner.write(account, value: value)
    }
}

@Suite("Secrets: keychain only, import, no leak")
struct KeychainOnlySecretsTests {
    // Long enough that the redacted hint (14 first + 4 last characters) cannot contain the marker.
    static let keychainOpenAI = "sk-proj-AAAAAAAAAAAAAA-KEYCHAINMARKER-0001"
    static let envFileGemini = "AIzaSyBBBBBBBBBBBBBB-ENVFILEMARKER-0002"
    static let envFileAdmin = "sk-ant-admin01-CCCCCCCC-ADMINMARKER-0003"
    static let toolElevenLabs = "sk_eleven_DDDDDDDDDDDD-TOOLMARKER-0004"
    static let processXAI = "xai-EEEEEEEEEEEEEEEEE-PROCESSMARKER-0005"
    static let markers = ["KEYCHAINMARKER", "ENVFILEMARKER", "ADMINMARKER", "TOOLMARKER", "PROCESSMARKER"]

    struct Sandbox {
        let home: URL
        let envDir: URL
        let exportPath: String

        init() throws {
            home = FileManager.default.temporaryDirectory.appendingPathComponent("aim-secrets-\(UUID().uuidString)")
            envDir = home.appendingPathComponent(".config/aim")
            try FileManager.default.createDirectory(at: envDir, withIntermediateDirectories: true)
            exportPath = home.appendingPathComponent("export/quotas.json").path
            try """
            export GEMINI_API_KEY="\(KeychainOnlySecretsTests.envFileGemini)"
            ANTHROPIC_ADMIN_KEY=\(KeychainOnlySecretsTests.envFileAdmin)
            """.write(to: envDir.appendingPathComponent("env"), atomically: true, encoding: .utf8)
            try "ELEVENLABS_API_KEY=\(KeychainOnlySecretsTests.toolElevenLabs)\n"
                .write(to: envDir.appendingPathComponent("tool.env"), atomically: true, encoding: .utf8)
        }

        var sharedEnvPath: String { envDir.appendingPathComponent("env").path }
        var toolEnvPath: String { envDir.appendingPathComponent("tool.env").path }

        func engine(secrets: SecretStoring) -> AIMEngine {
            AIMEngine(store: MemoryStore(), secrets: secrets, home: home.path, agentExportPath: exportPath)
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: home)
        }
    }

    static func fileFingerprint(_ path: String) throws -> (Data, Date?) {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let modified = try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date
        return (data, modified)
    }

    // MARK: Keychain only

    @Test("Keychain-only resolution ignores the process environment and the env file")
    func keychainOnlyResolverIgnoresFallbacks() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let store = MemorySecretStore(initial: [.openai: Self.keychainOpenAI])
        let environment = ["XAI_API_KEY": Self.processXAI, "ELEVENLABS_API_KEY": Self.toolElevenLabs]

        let open = SecretResolver.resolve(store: store, environment: environment, sharedEnvPath: box.sharedEnvPath)
        #expect(open.xai == Self.processXAI)
        #expect(open.gemini == Self.envFileGemini)
        #expect(open.anthropic == Self.envFileAdmin)

        let locked = SecretResolver.resolve(store: store, environment: environment, sharedEnvPath: box.sharedEnvPath, keychainOnly: true)
        #expect(locked.openai == Self.keychainOpenAI)
        #expect(locked.xai == nil)
        #expect(locked.gemini == nil)
        #expect(locked.anthropic == nil)
        #expect(locked.elevenLabs == nil)

        for account in SecretAccount.fixed where account != .openai {
            let origin = SecretResolver.origin(store: store, account: account, environment: environment, sharedEnvPath: box.sharedEnvPath, keychainOnly: true)
            #expect(origin == .absent, "\(account.rawValue) should not come from a fallback")
        }
        #expect(SecretResolver.origin(store: store, account: .openai, environment: environment, sharedEnvPath: box.sharedEnvPath, keychainOnly: true) == .keychain)
    }

    @Test("Keychain-only engine stops reading the .env folder for origins and key hints")
    func keychainOnlyEngineSkipsEnvFolder() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let engine = box.engine(secrets: MemorySecretStore(initial: [.openai: Self.keychainOpenAI]))

        var state = await engine.updateSettings { $0.keychainOnlySecrets = false }
        #expect(!state.localEnvKeys.isEmpty)
        var origins = await engine.secretOrigins()
        // The test process may carry its own GEMINI_API_KEY; either way it is a plain-text fallback.
        #expect(origins[.gemini]?.isPlainTextFallback == true)

        state = await engine.updateSettings { $0.keychainOnlySecrets = true }
        #expect(state.settings.keychainOnlySecrets)
        #expect(state.localEnvKeys.isEmpty)
        origins = await engine.secretOrigins()
        #expect(origins[.openai] == .keychain)
        #expect(origins[.gemini] == .absent)
        #expect(origins[.anthropic] == .absent)
        #expect(origins[.elevenLabs] == .absent)
        #expect(origins[.xai] == .absent)
    }

    @Test("The keychain-only setting persists and defaults to off for existing settings")
    func keychainOnlySettingPersists() throws {
        #expect(AppSettings.default.keychainOnlySecrets == false)
        let legacy = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"refreshMinutes":5}"#.utf8))
        #expect(legacy.keychainOnlySecrets == false)

        var settings = AppSettings.default
        settings.keychainOnlySecrets = true
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.keychainOnlySecrets)
    }

    // MARK: Import

    @Test("Importing from the env file writes to the store, leaves the file untouched and exposes no value")
    func importFromEnvFile() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let before = try Self.fileFingerprint(box.sharedEnvPath)
        let store = SpySecretStore()

        let source = try #require(SecretImporter.fallbackSource(for: .gemini, environment: [:], sharedEnvPath: box.sharedEnvPath))
        #expect(source == .envFile(path: box.sharedEnvPath, variable: "GEMINI_API_KEY"))
        try SecretImporter.importSecret(.gemini, from: source, into: store, environment: [:])

        #expect(store.read(.gemini) == Self.envFileGemini)
        #expect(store.writes == [.gemini])
        let after = try Self.fileFingerprint(box.sharedEnvPath)
        #expect(after.0 == before.0)
        #expect(after.1 == before.1)
        for text in [source.label, String(describing: source)] {
            #expect(!text.contains("ENVFILEMARKER"))
        }
    }

    @Test("Importing from the process environment copies the value without exposing it")
    func importFromEnvironment() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let store = SpySecretStore()
        let engine = box.engine(secrets: store)

        let source = try await engine.importFallbackSecret(.xai, environment: ["XAI_API_KEY": Self.processXAI])
        #expect(source == .environment(variable: "XAI_API_KEY"))
        #expect(store.read(.xai) == Self.processXAI)
        #expect(store.writes == [.xai])
        #expect(!String(describing: source).contains("PROCESSMARKER"))
        #expect(await engine.secretOrigins()[.xai] == .keychain)
    }

    @Test("Import errors never quote a key, and an existing different keychain value is not overwritten")
    func importErrorsStayRedacted() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let store = SpySecretStore(initial: [.gemini: Self.keychainOpenAI])

        let conflict = #expect(throws: AIMError.self) {
            try SecretImporter.importSecret(.gemini, from: .envFile(path: box.sharedEnvPath, variable: "GEMINI_API_KEY"), into: store)
        }
        let missing = #expect(throws: AIMError.self) {
            try SecretImporter.importSecret(.mammouth, from: .environment(variable: "MAMMOUTH_API_KEY"), into: store, environment: [:])
        }
        #expect(store.read(.gemini) == Self.keychainOpenAI)
        #expect(store.writes.isEmpty)
        for error in [conflict, missing].compactMap({ $0 }) {
            let text = "\(error) \(error.localizedDescription)"
            for marker in Self.markers { #expect(!text.contains(marker)) }
        }

        // Same value already stored: nothing to do, no error.
        let same = SpySecretStore(initial: [.gemini: Self.envFileGemini])
        try SecretImporter.importSecret(.gemini, from: .envFile(path: box.sharedEnvPath, variable: "GEMINI_API_KEY"), into: same)
        #expect(same.writes.isEmpty)
    }

    @Test("A key from another .env file of the folder imports into its own slot only")
    func importLocalEnvCandidate() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let before = try Self.fileFingerprint(box.toolEnvPath)
        let store = SpySecretStore()
        let engine = box.engine(secrets: store)

        let imported = try await engine.importLocalEnvKey(candidateID: "tool.env|ELEVENLABS_API_KEY")
        #expect(imported.account == .elevenLabs)
        #expect(store.read(.elevenLabs) == Self.toolElevenLabs)
        #expect(store.writes == [.elevenLabs])
        let after = try Self.fileFingerprint(box.toolEnvPath)
        #expect(after.0 == before.0)
        #expect(after.1 == before.1)
        #expect(!String(describing: imported).contains("TOOLMARKER"))

        // An Admin key needs an Anthropic profile to land in; unassigned, it is refused.
        await #expect(throws: AIMError.self) {
            try await engine.importLocalEnvKey(candidateID: "env|ANTHROPIC_ADMIN_KEY")
        }
        #expect(store.writes == [.elevenLabs])
    }

    @Test("Import targets: exact variable names, Anthropic Admin keys only when assigned to a profile")
    func candidateKeychainTargets() {
        func candidate(_ envVar: String, _ family: String, _ hint: String, assigned: String? = nil) -> LocalEnvKeyCandidate {
            LocalEnvKeyCandidate(fileName: "x.env", filePath: "~/.config/aim/x.env", envVar: envVar, providerFamily: family, keyHint: hint, assignedOrgID: assigned)
        }
        #expect(candidate("OPENAI_API_KEY", "openai", "sk-proj-abc").keychainTarget == .openai)
        #expect(candidate("OPENAI_ADMIN_KEY", "openai", "sk-admin-abc").keychainTarget == .openaiAdmin)
        #expect(candidate("XI_API_KEY", "elevenlabs", "sk_abc").keychainTarget == .elevenLabs)
        #expect(candidate("OPENAI_API_KEY_VOXCUT", "openai", "sk-proj-abc").keychainTarget == nil)
        #expect(candidate("ANTHROPIC_API_KEY", "anthropic", "sk-ant-api03-ABCDEFGHIJKLMNOP", assigned: "claude").keychainTarget == nil)
        #expect(candidate("ANTHROPIC_ADMIN_KEY", "anthropic", "sk-ant-admin01-ABCDEFGHIJKLMNOP").keychainTarget == nil)
        #expect(candidate("ANTHROPIC_ADMIN_KEY", "anthropic", "sk-ant-admin01-ABCDEFGHIJKLMNOP", assigned: "claude-work").keychainTarget
                == SecretAccount.anthropicAdmin(profileID: "claude-work"))
    }

    // MARK: quotas.json

    @Test("quotas.json holds no secret, with or without keychain-only, before and after an import")
    func agentExportHasNoSecret() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let store = SpySecretStore(initial: [.openai: Self.keychainOpenAI])
        let engine = box.engine(secrets: store)

        func exportText() throws -> String {
            try String(contentsOfFile: box.exportPath, encoding: .utf8)
        }
        func expectClean(_ text: String) {
            #expect(!text.isEmpty)
            for marker in Self.markers { #expect(!text.contains(marker), "quotas.json leaked \(marker)") }
        }

        var state = await engine.updateSettings { $0.keychainOnlySecrets = false }
        #expect(!state.localEnvKeys.isEmpty)
        expectClean(try exportText())

        _ = try await engine.importLocalEnvKey(candidateID: "tool.env|ELEVENLABS_API_KEY")
        _ = try await engine.importFallbackSecret(.xai, environment: ["XAI_API_KEY": Self.processXAI])
        state = await engine.updateSettings { $0.refreshMinutes = 15 }
        expectClean(try exportText())

        state = await engine.updateSettings { $0.keychainOnlySecrets = true }
        expectClean(try exportText())

        let settingsJSON = String(decoding: try JSONEncoder().encode(state.settings), as: UTF8.self)
        expectClean(settingsJSON)
    }
}
