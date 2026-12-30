import XCTest
@testable import AIMCore

final class APIAndSecretTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_797_616_800)

    func testAnthropicCostPaginationSumsAllPages() async {
        let http = MockHTTP { url, _ in
            if url.absoluteString.contains("page=p2") {
                return HTTPResponse(status: 200, body: Data(#"{"data":[{"results":[{"amount":"750"}]}],"has_more":false}"#.utf8))
            }
            return HTTPResponse(status: 200, body: Data(#"{"data":[{"results":[{"amount":"1250"}]}],"has_more":true,"next_page":"p2"}"#.utf8))
        }
        let coord = QuotaCoordinator(runner: StubRunner(), http: http)
        let report = await coord.collect(
            settings: .default,
            secrets: ResolvedSecrets(anthropic: "sk-ant-admin-test"),
            home: FileManager.default.temporaryDirectory.path,
            now: now
        )
        let snap = report.snapshots.first { $0.source == AIMSource.anthropicAPI }
        XCTAssertNotNil(snap)
        XCTAssertEqual(snap?.windows.first?.usedAmount ?? -1, 20.0, accuracy: 0.01)
    }

    func testStandardAnthropicKeyDoesNotProduceFalseErrorOnCostReport() async {
        let http = MockHTTP { _, _ in
            XCTFail("Should not hit cost_report with a non-admin key")
            return HTTPResponse(status: 403, body: Data())
        }
        let coord = QuotaCoordinator(runner: StubRunner(), http: http)
        let report = await coord.collect(
            settings: .default,
            secrets: ResolvedSecrets(anthropic: "sk-ant-api03-standard"),
            home: FileManager.default.temporaryDirectory.path,
            now: now
        )
        XCTAssertEqual(report.diagnostics.first(where: { $0.id == "anthropic-admin-claude" })?.status, .unavailable)
    }

    func testXAIPrepaidSignDistinguishesCreditFromOwed() {
        let credit = XAIAPIParser.parsePrepaidBalance(Data(#"{"total":{"val":"-1850"}}"#.utf8))
        XCTAssertEqual(credit?.remainingUSD ?? -1, 18.5, accuracy: 0.01)
        XCTAssertEqual(credit?.owedUSD ?? -1, 0, accuracy: 0.01)

        let owed = XAIAPIParser.parsePrepaidBalance(Data(#"{"total":{"val":"325"}}"#.utf8))
        XCTAssertEqual(owed?.remainingUSD ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(owed?.owedUSD ?? -1, 3.25, accuracy: 0.01)
    }

    func testEnglishExpiryDateParsingHandlesBothYearAndMonthDay() {
        let withYear = AIMFormat.parseEnglishExpiryDate(from: "$3.70 of $5.50 left · Expires Dec 17, 2027 (UTC)", relativeTo: now)
        XCTAssertNotNil(withYear)
        XCTAssertEqual(Calendar(identifier: .gregorian).component(.year, from: withYear!), 2027)

        let nextYear = AIMFormat.parseEnglishExpiryDate(from: "Expires Mar 9 at 3:59 PM", relativeTo: now)
        XCTAssertNotNil(nextYear)
        XCTAssertEqual(Calendar(identifier: .gregorian).component(.year, from: nextYear!), 2027)
    }

    func testPendingKeychainReadDoesNotBlockOtherSourcesOrSwitchAPIKeys() async throws {
        let underlying = DelayedSecretStore()
        let store = BackgroundSecretStore(underlying, timeout: .milliseconds(50))
        defer { underlying.unlock.signal() }
        let env = ["XAI_API_KEY": "different-account"]
        let resolved = SecretResolver.resolve(store: store, environment: env, sharedEnvPath: nil)
        XCTAssertNil(resolved.xai)
        XCTAssertEqual(resolved.elevenLabs, "available")
        for _ in 0..<3 {
            let origin = SecretResolver.origin(store: store, account: .xai, environment: env, sharedEnvPath: nil)
            XCTAssertEqual(origin, .keychainPending)
        }
        XCTAssertEqual(underlying.started.wait(timeout: .now() + 1), .success)
        XCTAssertEqual(underlying.started.wait(timeout: .now()), .timedOut)
        underlying.unlock.signal()
        for _ in 0..<100 {
            let result = store.readForRefresh(.xai)
            if !result.pending {
                XCTAssertEqual(result.value, "authorized")
                return
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("The completed keychain read was lost")
    }

    func testSecretResolverOrderKeychainEnvSharedFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aim-env-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let sharedEnv = dir.appendingPathComponent("env").path
        try "export GEMINI_API_KEY=\"shared-gem-key\"\n".write(toFile: sharedEnv, atomically: true, encoding: .utf8)

        let store = MemorySecretStore(initial: [.xai: "kc-xai-key"])
        let resolved = SecretResolver.resolve(store: store, environment: ["ANTHROPIC_ADMIN_KEY": "env-ant-key"], sharedEnvPath: sharedEnv)
        XCTAssertEqual(resolved.xai, "kc-xai-key")
        XCTAssertEqual(resolved.anthropic, "env-ant-key")
        XCTAssertEqual(resolved.gemini, "shared-gem-key")
    }

    func testAnthropicAdminSlotsFollowProfileIDs() {
        XCTAssertEqual(SecretAccount.anthropicAdmin(profileID: "claude").rawValue, "anthropic")
        XCTAssertEqual(SecretAccount.anthropicAdmin(profileID: "claude-work").rawValue, "anthropic-work")
        XCTAssertEqual(SecretAccount.anthropicAdmin(profileID: "team").rawValue, "anthropic-team")
        XCTAssertEqual(SecretAccount.anthropic.environmentNames, ["ANTHROPIC_ADMIN_KEY", "ANTHROPIC_API_KEY"])
        XCTAssertEqual(SecretAccount.anthropicAdmin(profileID: "claude-work").environmentNames, ["ANTHROPIC_ADMIN_KEY_WORK"])
        XCTAssertEqual(SecretAccount.anthropicAdmin(profileID: "claude-my-org").environmentNames, ["ANTHROPIC_ADMIN_KEY_MY_ORG"])
        XCTAssertNil(SecretAccount.xai.anthropicSuffix)

        let accounts = SecretAccount.all(profiles: DemoData.sampleProfiles).map(\.rawValue)
        XCTAssertEqual(accounts, [
            "anthropic", "claude-console-cookie",
            "anthropic-work", "claude-console-cookie-work",
            "anthropic-client", "claude-console-cookie-client",
            "openai", "openai-admin", "xai", "xai-management", "gemini", "elevenlabs", "mammouth"
        ])

        XCTAssertEqual(SecretAccount.anthropicConsoleCookie(profileID: "claude").rawValue, "claude-console-cookie")
        XCTAssertEqual(SecretAccount.anthropicConsoleCookie(profileID: "claude-team").rawValue, "claude-console-cookie-team")
        XCTAssertEqual(SecretAccount.anthropicConsoleCookie(profileID: "claude-team").environmentNames, ["ANTHROPIC_CONSOLE_COOKIE_TEAM"])
        XCTAssertNil(SecretAccount.anthropicConsoleCookie(profileID: "claude-team").anthropicSuffix)
    }

    func testPerProfileAdminKeysResolveFromKeychainAndEnvironment() {
        let store = MemorySecretStore(initial: [SecretAccount(rawValue: "anthropic-work"): "kc-work-admin"])
        let resolved = SecretResolver.resolve(
            store: store,
            profiles: DemoData.sampleProfiles,
            environment: ["ANTHROPIC_ADMIN_KEY_CLIENT": "env-client-admin", "ANTHROPIC_API_KEY": "env-primary"],
            sharedEnvPath: nil
        )
        XCTAssertEqual(resolved.anthropicAdminKey(for: "claude"), "env-primary")
        XCTAssertEqual(resolved.anthropicAdminKey(for: "claude-work"), "kc-work-admin")
        XCTAssertEqual(resolved.anthropicAdminKey(for: "claude-client"), "env-client-admin")
        XCTAssertNil(resolved.anthropicAdminKey(for: "claude-unknown"))
    }

    func testEnvDirectorySettingDrivesSharedFileAndScanner() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("aim-home-\(UUID().uuidString)")
        let dir = home.appendingPathComponent(".config/keys")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try "ANTHROPIC_API_KEY=sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUV\n".write(to: dir.appendingPathComponent("env"), atomically: true, encoding: .utf8)
        try "GEMINI_API_KEY=AIzaSyABCDEFGHIJKLMNOPQRSTUVWXYZ\n".write(to: dir.appendingPathComponent("tool.env"), atomically: true, encoding: .utf8)

        var settings = AppSettings.default
        XCTAssertEqual(settings.envDirectory, "~/.config/aim")
        settings.envDirectory = "~/.config/keys"
        XCTAssertEqual(settings.sharedEnvFilePath(home: home.path), dir.appendingPathComponent("env").path)

        let found = LocalEnvKeyScanner.scan(home: home.path, directory: settings.envDirectory)
        XCTAssertEqual(found.map(\.filePath), ["~/.config/keys/env", "~/.config/keys/tool.env"])
        XCTAssertFalse(found.contains { $0.keyHint.contains("ABCDEFGHIJKLMNOPQRSTUV") })

        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
        XCTAssertEqual(decoded.envDirectory, "~/.config/keys")
        let legacy = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"refreshMinutes":5}"#.utf8))
        XCTAssertEqual(legacy.envDirectory, "~/.config/aim")
    }

    func testOrganizationMatchIgnoresApostropheStyleAndHasNoBuiltInNames() {
        let profiles = DemoData.sampleProfiles
        XCTAssertEqual(CodexBarParser.matchAnthropicProfile(organizationName: "Alex\u{2019}s Individual Org", email: nil, profiles: profiles)?.id, "claude")
        XCTAssertEqual(CodexBarParser.matchAnthropicProfile(organizationName: "Northwind Labs", email: nil, profiles: profiles)?.id, "claude-client")
        XCTAssertEqual(CodexBarParser.matchAnthropicProfile(organizationName: "Unknown Org", email: "alex@acme.example", profiles: profiles)?.id, "claude-work")
        XCTAssertEqual(CodexBarParser.matchAnthropicProfile(organizationName: "Unknown Org", email: nil, profiles: profiles)?.id, "claude")
    }

    func testMakeProfileValidatesIDAndDefaultsConfigDir() {
        let p = AnthropicProfileConfig.makeProfile(id: " claude-work ", organizationName: "Acme", configDir: "")
        XCTAssertEqual(p?.id, "claude-work")
        XCTAssertEqual(p?.configDir, "~/.claude-work")
        XCTAssertEqual(p?.organizationName, "Acme")
        XCTAssertEqual(p?.codexBarSource, "cli")
        XCTAssertNil(AnthropicProfileConfig.makeProfile(id: "bad id/..", organizationName: nil, configDir: nil))
        XCTAssertEqual(AnthropicProfileConfig.defaultProfiles.map(\.id), ["claude"])
        XCTAssertNil(AnthropicProfileConfig.defaultProfiles[0].emailHint)
    }
}

final class StubRunner: CommandRunning {
    let responses: [String: CommandResult]

    init(responses: [String: CommandResult] = [:]) {
        self.responses = responses
    }

    func run(executable: String, arguments: [String], timeout: TimeInterval, currentDirectory: String?, environment: [String: String]) async -> CommandResult {
        let envPrefix = environment["CLAUDE_CONFIG_DIR"].map { "[\(($0 as NSString).lastPathComponent)] " } ?? ""
        let key = envPrefix + ([executable] + arguments).joined(separator: " ")
        if let exact = responses[key] { return exact }
        let plainKey = ([executable] + arguments).joined(separator: " ")
        return responses[plainKey] ?? CommandResult(exitCode: 127, stdout: "", stderr: "", launchError: "\(executable) introuvable")
    }

    func runShell(_ command: String, timeout: TimeInterval, currentDirectory: String?) async -> CommandResult {
        responses[command] ?? CommandResult(exitCode: 127, stdout: "", stderr: "", launchError: "absent")
    }
}

final class MockHTTP: HTTPFetching {
    let handler: @Sendable (URL, [String: String]) -> HTTPResponse

    init(handler: @escaping @Sendable (URL, [String: String]) -> HTTPResponse) {
        self.handler = handler
    }

    func get(url: URL, headers: [String: String], timeout: TimeInterval) async -> HTTPResponse {
        handler(url, headers)
    }
}

private final class DelayedSecretStore: SecretStoring {
    let started = DispatchSemaphore(value: 0)
    let unlock = DispatchSemaphore(value: 0)

    func read(_ account: SecretAccount) -> String? {
        if account == .elevenLabs { return "available" }
        guard account == .xai else { return nil }
        started.signal()
        guard unlock.wait(timeout: .now() + 3) == .success else { return nil }
        return "authorized"
    }

    func write(_ account: SecretAccount, value: String?) throws {}
}
