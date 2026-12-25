import XCTest
import SQLite3
import CommonCrypto
import CryptoKit
@testable import AIMCore

final class MultiBrowserAndGoogleDedupTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: - Browser cookie normalization & parsing

    func testNormalizeCookieHeaderAcceptsRawSessionKeyAndFullHeader() throws {
        let raw = try XCTUnwrap(BrowserCookieReader.normalizeCookieHeader("  sk-ant-sid01-abc123  "))
        XCTAssertEqual(raw.header, "sessionKey=sk-ant-sid01-abc123")
        XCTAssertEqual(raw.sessionKey, "sk-ant-sid01-abc123")

        let full = try XCTUnwrap(BrowserCookieReader.normalizeCookieHeader("Cookie: lastActiveOrg=org1; sessionKey=sk-ant-sid01-xyz; foo=bar"))
        XCTAssertEqual(full.header, "lastActiveOrg=org1; sessionKey=sk-ant-sid01-xyz; foo=bar")
        XCTAssertEqual(full.sessionKey, "sk-ant-sid01-xyz")

        XCTAssertNil(BrowserCookieReader.normalizeCookieHeader("foo=bar; baz=qux"))
        XCTAssertNil(BrowserCookieReader.normalizeCookieHeader("   "))
    }

    func testParseSafariBinaryCookiesExtractsMatchingHostsWithSpecificity() {
        let blob = makeSafariBinaryCookies([
            (host: ".claude.com", name: "sessionKey", value: "parent-key"),
            (host: "platform.claude.com", name: "sessionKey", value: "exact-key"),
            (host: "platform.claude.com", name: "lastActiveOrg", value: "org-123"),
            (host: "example.com", name: "sessionKey", value: "unrelated")
        ])
        let cookies = BrowserCookieReader.parseSafariBinaryCookies(blob, hosts: BrowserCookieReader.claudePlatformHosts)
        XCTAssertEqual(cookies["sessionKey"], "exact-key")
        XCTAssertEqual(cookies["lastActiveOrg"], "org-123")
        XCTAssertEqual(cookies.count, 2)
    }

    func testReadFirefoxCookiesCopiesAndQueriesSQLite() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aim-ff-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbPath = dir.appendingPathComponent("cookies.sqlite").path

        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbPath, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
        CREATE TABLE moz_cookies (host TEXT, name TEXT, value TEXT);
        INSERT INTO moz_cookies VALUES ('.claude.com', 'sessionKey', 'parent-ff');
        INSERT INTO moz_cookies VALUES ('platform.claude.com', 'sessionKey', 'exact-ff');
        INSERT INTO moz_cookies VALUES ('platform.claude.com', 'lastActiveOrg', 'org-ff');
        INSERT INTO moz_cookies VALUES ('other.org', 'sessionKey', 'ignore-me');
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)

        let cookies = BrowserCookieReader.readFirefoxCookies(databasePath: dbPath, hosts: BrowserCookieReader.claudePlatformHosts)
        XCTAssertEqual(cookies["sessionKey"], "exact-ff")
        XCTAssertEqual(cookies["lastActiveOrg"], "org-ff")
        XCTAssertEqual(cookies.count, 2)
    }

    func testReadChromeCookiesDecryptsV10WithV24DomainHashPrefix() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aim-ch-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbPath = dir.appendingPathComponent("Cookies").path

        let peanutsHex = try XCTUnwrap(BrowserCookieReader.deriveChromeMacKey(password: "peanuts"))
            .map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(peanutsHex, "d9a09d499b4e1b7461f28e67972c6dbd")

        let derivedKey = try XCTUnwrap(BrowserCookieReader.deriveChromeMacKey(password: "test-chrome-storage-secret"))
        let encParent = try encryptChromeV10(value: "parent-ch", hostKey: ".claude.com", includeV24Prefix: true, key: derivedKey)
        let encExact = try encryptChromeV10(value: "sk-ant-sid01-chrome", hostKey: ".platform.claude.com", includeV24Prefix: true, key: derivedKey)
        let encOrg = try encryptChromeV10(value: "org-gema-123", hostKey: ".claude.com", includeV24Prefix: true, key: derivedKey)
        let encV23 = try encryptChromeV10(value: "legacy-val", hostKey: "platform.claude.com", includeV24Prefix: false, key: derivedKey)

        // Direct v23 decryption without 32-byte hash prefix
        XCTAssertEqual(
            BrowserCookieReader.decryptChromeV10Value(encV23, hostKey: "platform.claude.com", dbVersion: 23, derivedKey: derivedKey),
            "legacy-val"
        )

        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbPath, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, """
        CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
        INSERT INTO meta VALUES ('version', '24');
        CREATE TABLE cookies (host_key TEXT, name TEXT, value TEXT, encrypted_value BLOB);
        """, nil, nil, nil), SQLITE_OK)

        func insert(host: String, name: String, enc: Data) {
            var stmt: OpaquePointer?
            XCTAssertEqual(sqlite3_prepare_v2(db, "INSERT INTO cookies VALUES (?, ?, '', ?);", -1, &stmt, nil), SQLITE_OK)
            defer { sqlite3_finalize(stmt) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            sqlite3_bind_text(stmt, 1, host, -1, transient)
            sqlite3_bind_text(stmt, 2, name, -1, transient)
            enc.withUnsafeBytes { buf in
                sqlite3_bind_blob(stmt, 3, buf.baseAddress, Int32(enc.count), transient)
            }
            XCTAssertEqual(sqlite3_step(stmt), SQLITE_DONE)
        }
        insert(host: ".claude.com", name: "sessionKey", enc: encParent)
        insert(host: ".platform.claude.com", name: "sessionKey", enc: encExact)
        insert(host: ".claude.com", name: "lastActiveOrg", enc: encOrg)

        let cookies = BrowserCookieReader.readChromeCookies(
            databasePath: dbPath,
            hosts: BrowserCookieReader.claudePlatformHosts,
            derivedKey: derivedKey
        )
        XCTAssertEqual(cookies["sessionKey"], "sk-ant-sid01-chrome")
        XCTAssertEqual(cookies["lastActiveOrg"], "org-gema-123")
        XCTAssertEqual(cookies.count, 2)
    }

    private func encryptChromeV10(value: String, hostKey: String, includeV24Prefix: Bool, key: Data) throws -> Data {
        var plaintext = Data()
        if includeV24Prefix {
            plaintext.append(contentsOf: SHA256.hash(data: Data(hostKey.utf8)))
        }
        plaintext.append(contentsOf: value.utf8)

        let iv = Data(repeating: 0x20, count: kCCBlockSizeAES128)
        var out = Data(count: plaintext.count + kCCBlockSizeAES128)
        var outLen: size_t = 0
        let status = out.withUnsafeMutableBytes { outBuf in
            plaintext.withUnsafeBytes { inBuf in
                key.withUnsafeBytes { keyBuf in
                    iv.withUnsafeBytes { ivBuf in
                        CCCrypt(
                            CCOperation(kCCEncrypt),
                            CCAlgorithm(kCCAlgorithmAES128),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBuf.baseAddress, kCCKeySizeAES128,
                            ivBuf.baseAddress,
                            inBuf.baseAddress, plaintext.count,
                            outBuf.baseAddress, outBuf.count,
                            &outLen
                        )
                    }
                }
            }
        }
        XCTAssertEqual(status, CCCryptorStatus(kCCSuccess))
        var blob = Data("v10".utf8)
        blob.append(out.prefix(outLen))
        return blob
    }

    // MARK: - Multi-browser Anthropic Console collection

    func testCollectClaudePlatformMergesAllThreeBrowsersAndExplicitCookies() async throws {
        let profiles = [
            AnthropicProfileConfig(id: "claude", displayName: "claude", organizationName: "Cnawak's Individual Org", configDir: "~/.claude"),
            AnthropicProfileConfig(id: "claude-enp", displayName: "claude-enp", organizationName: "Tropical Paradise", configDir: "~/.claude-enp"),
            AnthropicProfileConfig(id: "claude-gema", displayName: "claude-gema", organizationName: "Gema", configDir: "~/.claude-gema")
        ]

        let runner = CookieDispatchRunner(responsesBySessionKey: [
            "ff-key": Self.claudePlatformJSON(org: "Cnawak’s Individual Org", primary: nil, monthSpend: "$203.62"),
            "safari-key": Self.claudePlatformJSON(org: "Tropical Paradise", primary: "$186.47 of $200.00 left · Expires Jan 17, 2027 (UTC)", monthSpend: "$13.52"),
            "gema-cookie": Self.claudePlatformJSON(org: "Gema", primary: "$142.00 of $200.00 left · Expires Jan 20, 2027 (UTC)", monthSpend: "$58.00")
        ])
        let coordinator = QuotaCoordinator(runner: runner)
        let secrets = ResolvedSecrets(anthropicConsoleCookies: [
            SecretAccount.anthropicConsoleCookie(profileID: "claude-gema").rawValue: "gema-cookie"
        ])
        let browserCookies = [
            BrowserCookieCandidate(label: "Firefox", cookieHeader: "sessionKey=ff-key", sessionKey: "ff-key"),
            BrowserCookieCandidate(label: "Safari", cookieHeader: "sessionKey=safari-key", sessionKey: "safari-key")
        ]

        let (billings, diags) = await coordinator.collectClaudePlatform(
            profiles: profiles,
            secrets: secrets,
            home: FileManager.default.temporaryDirectory.path,
            now: now,
            browserCookiesOverride: browserCookies
        )

        XCTAssertEqual(billings.map(\.orgID), ["claude", "claude-enp", "claude-gema"])
        XCTAssertEqual(billings[0].promotionalCredit?.remainingUSD, 0)
        XCTAssertEqual(billings[1].promotionalCredit?.remainingUSD ?? -1, 186.47, accuracy: 0.01)
        XCTAssertEqual(billings[2].promotionalCredit?.remainingUSD ?? -1, 142.0, accuracy: 0.01)
        XCTAssertEqual(diags.count, 3)
        XCTAssertTrue(diags.allSatisfy { $0.status == .ok })
        // Every temporary CODEXBAR_CONFIG file created during the sweep must be removed.
        for path in runner.seenConfigPaths {
            XCTAssertFalse(FileManager.default.fileExists(atPath: path), "Leaked temp config \(path)")
        }
    }

    func testPinnedConsoleBrowserDisambiguatesIdenticalOrgNames() async throws {
        let profiles = [
            AnthropicProfileConfig(id: "claude", displayName: "claude", organizationName: "Cnawak's Individual Org", configDir: "~/.claude", consoleBrowser: "firefox"),
            AnthropicProfileConfig(id: "claude-enp", displayName: "claude-enp", organizationName: "Tropical Paradise", configDir: "~/.claude-enp", consoleBrowser: "safari"),
            AnthropicProfileConfig(id: "claude-gema", displayName: "claude-gema", organizationName: "Tropical Paradise", configDir: "~/.claude-gema", consoleBrowser: "chrome")
        ]

        let runner = CookieDispatchRunner(responsesBySessionKey: [
            "ff-key": Self.claudePlatformJSON(org: "Cnawak’s Individual Org", primary: nil, monthSpend: "$203.62"),
            "safari-key": Self.claudePlatformJSON(org: "Tropical Paradise", primary: "$186.19 of $200.00 left · Expires Jan 17, 2027 (UTC)", monthSpend: "$13.81"),
            "chrome-key": Self.claudePlatformJSON(org: "Tropical Paradise", primary: "$54.56 of $200.00 left · Expires Jan 19, 2027 (UTC)", monthSpend: "$145.44")
        ])
        let coordinator = QuotaCoordinator(runner: runner)
        let browserCookies = [
            BrowserCookieCandidate(label: "Firefox", cookieHeader: "sessionKey=ff-key", sessionKey: "ff-key"),
            BrowserCookieCandidate(label: "Safari", cookieHeader: "sessionKey=safari-key", sessionKey: "safari-key"),
            BrowserCookieCandidate(label: "Chrome", cookieHeader: "sessionKey=chrome-key", sessionKey: "chrome-key")
        ]

        let (billings, diags) = await coordinator.collectClaudePlatform(
            profiles: profiles,
            secrets: ResolvedSecrets(),
            home: FileManager.default.temporaryDirectory.path,
            now: now,
            browserCookiesOverride: browserCookies
        )

        XCTAssertEqual(billings.map(\.orgID), ["claude", "claude-enp", "claude-gema"])
        XCTAssertEqual(billings[0].promotionalCredit?.remainingUSD, 0)
        XCTAssertEqual(billings[1].promotionalCredit?.remainingUSD ?? -1, 186.19, accuracy: 0.01)
        XCTAssertEqual(billings[2].promotionalCredit?.remainingUSD ?? -1, 54.56, accuracy: 0.01)
        XCTAssertEqual(diags.count, 3)
    }

    // MARK: - Google Cloud Developer vs Google AI Studio deduplication

    func testGoogleCloudDeveloperDeduplicatesManualGeminiPoolAndKeepsPaidPrepaidSeparate() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("aim-gdedup-\(UUID().uuidString)")
        let envDir = home.appendingPathComponent(".config/aim")
        try FileManager.default.createDirectory(at: envDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try "GEMINI_API_KEY=AQ.Ab8RN6DemoKey0123456789ABCDEF\n".write(
            to: envDir.appendingPathComponent("env"), atomically: true, encoding: .utf8
        )

        let store = MemoryStore()
        var settings = AppSettings.default
        settings.projectRoots = []
        settings.envDirectory = "~/.config/aim"
        settings.anthropicProfiles = []
        settings.openaiOrgs = []
        settings.geminiPaidAPI.purchasedBalanceUSD = 5.0
        try store.saveSettings(settings)

        let expiry = now.addingTimeInterval(359 * 86_400)
        let gdev = CachedPlatformBilling(
            orgID: "google-cloud",
            organizationName: "Google Cloud Developer",
            accountEmail: "dev@example.org",
            capturedAt: now,
            source: AIMSource.codexbarGoogleDev,
            promotionalCredit: PromotionalCreditInfo(
                name: "Cloud credits",
                grantedUSD: 110,
                remainingUSD: 100,
                spentUSD: 10,
                dateGranted: now.addingTimeInterval(-6 * 86_400),
                expiresAt: expiry,
                appliesTo: "Google Cloud / Developer Program",
                isEstimated: false
            ),
            totalBalanceUSD: 100,
            monthlySpendUSD: 10
        )
        try store.savePlatformCache(["google-cloud": gdev])

        let engine = AIMEngine(store: store, secrets: MemorySecretStore(), home: home.path)
        let state = await engine.preview(now: now)

        // Only the live Google Cloud pool appears under promotional pools (no duplicate manual 100 $/mo pool).
        let geminiPromos = state.promotionalPools.filter { $0.providerFamily == "gemini" }
        XCTAssertEqual(geminiPromos.map(\.orgID), ["google-cloud"])
        XCTAssertEqual(geminiPromos.first?.promotionalRemainingUSD, 100)
        XCTAssertEqual(geminiPromos.first?.promotionalGrantedUSD, 110)
        XCTAssertEqual(geminiPromos.first?.keys.count, 1)
        XCTAssertEqual(geminiPromos.first?.consoleURL, "https://me.developers.google.com/benefits")
        XCTAssertEqual(state.totalPromotionalRemainingUSD, 100)

        // Paid AI Studio prepaid balance stays cleanly separated under paid pools.
        let paidGemini = try XCTUnwrap(state.paidPools.first { $0.orgID == "gemini-paid" })
        XCTAssertEqual(paidGemini.purchasedCredit?.remainingUSD, 5.0)

        // The gemini-api account card uses the live Google Cloud readout rather than a fake manual 100/100 $.
        let geminiAccount = try XCTUnwrap(state.activeAccounts.first { $0.accountID == ProviderKind.geminiAPI.accountID })
        XCTAssertEqual(geminiAccount.source, AIMSource.codexbarGoogleDev)
        XCTAssertEqual(geminiAccount.windows.first?.balanceText, "100 / 110 $")
    }

    func testManualGeminiPoolRemainsAvailableWithoutGoogleCloudDeveloper() async throws {
        let store = MemoryStore()
        var settings = AppSettings.default
        settings.projectRoots = []
        settings.anthropicProfiles = []
        settings.openaiOrgs = []
        try store.saveSettings(settings)

        let engine = AIMEngine(store: store, secrets: MemorySecretStore(), home: FileManager.default.temporaryDirectory.path)
        let state = await engine.preview(now: now)

        let geminiPromos = state.promotionalPools.filter { $0.providerFamily == "gemini" }
        XCTAssertEqual(geminiPromos.map(\.orgID), [ProviderKind.geminiAPI.accountID])
        XCTAssertEqual(geminiPromos.first?.promotionalRemainingUSD, 100)
    }

    // MARK: - Helpers

    private static func claudePlatformJSON(org: String, primary: String?, monthSpend: String) -> String {
        let primaryBlock = primary.map { "\"primary\":{\"resetDescription\":\"\($0)\",\"usedPercent\":10}," } ?? ""
        return """
        [{"provider":"claudeplatform","source":"web","rateWindowLabels":{"primary":"API credit","secondary":"Purchased credit"},"usage":{"accountOrganization":"\(org)",\(primaryBlock)"details":[{"title":"Billing","rows":[{"label":"This month (UTC)","value":"\(monthSpend)"}]}]}}]
        """
    }

    private func makeSafariBinaryCookies(_ entries: [(host: String, name: String, value: String)]) -> Data {
        func appendBE32(_ d: inout Data, _ v: UInt32) {
            var be = v.bigEndian
            d.append(Data(bytes: &be, count: 4))
        }
        func appendLE32(_ d: inout Data, _ v: UInt32) {
            var le = v.littleEndian
            d.append(Data(bytes: &le, count: 4))
        }

        var cookieBlobs: [Data] = []
        for entry in entries {
            var blob = Data(repeating: 0, count: 48)
            let urlOff = UInt32(blob.count)
            blob.append(contentsOf: entry.host.utf8); blob.append(0)
            let nameOff = UInt32(blob.count)
            blob.append(contentsOf: entry.name.utf8); blob.append(0)
            let pathOff = UInt32(blob.count)
            blob.append(contentsOf: "/".utf8); blob.append(0)
            let valOff = UInt32(blob.count)
            blob.append(contentsOf: entry.value.utf8); blob.append(0)

            var size = UInt32(blob.count).littleEndian
            blob.replaceSubrange(0..<4, with: Data(bytes: &size, count: 4))
            for (idx, val) in [(16, urlOff), (20, nameOff), (24, pathOff), (28, valOff)] {
                var le = val.littleEndian
                blob.replaceSubrange(idx..<(idx + 4), with: Data(bytes: &le, count: 4))
            }
            cookieBlobs.append(blob)
        }

        var page = Data([0x00, 0x00, 0x01, 0x00])
        appendLE32(&page, UInt32(cookieBlobs.count))
        var runningOffset = 8 + cookieBlobs.count * 4 + 4
        for blob in cookieBlobs {
            appendLE32(&page, UInt32(runningOffset))
            runningOffset += blob.count
        }
        appendLE32(&page, 0)
        for blob in cookieBlobs { page.append(blob) }

        var out = Data("cook".utf8)
        appendBE32(&out, 1)
        appendBE32(&out, UInt32(page.count))
        out.append(page)
        return out
    }
}

private final class CookieDispatchRunner: CommandRunning, @unchecked Sendable {
    private let responses: [String: String]
    private let lock = NSLock()
    private var configPaths: [String] = []

    var seenConfigPaths: [String] {
        lock.withLock { configPaths }
    }

    init(responsesBySessionKey: [String: String]) {
        self.responses = responsesBySessionKey
    }

    func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval,
        currentDirectory: String?,
        environment: [String: String]
    ) async -> CommandResult {
        guard let cfgPath = environment["CODEXBAR_CONFIG"] else {
            return CommandResult(exitCode: 0, stdout: "[]", stderr: "")
        }
        lock.withLock { configPaths.append(cfgPath) }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: cfgPath)),
              let json = JSON.parse(data),
              let header = json["providers"]?.array?.first?["cookieHeader"]?.string,
              let norm = BrowserCookieReader.normalizeCookieHeader(header),
              let body = responses[norm.sessionKey] else {
            return CommandResult(exitCode: 0, stdout: "[]", stderr: "")
        }
        return CommandResult(exitCode: 0, stdout: body, stderr: "")
    }

    func runShell(_ command: String, timeout: TimeInterval, currentDirectory: String?) async -> CommandResult {
        CommandResult(exitCode: 1, stdout: "", stderr: "")
    }
}
