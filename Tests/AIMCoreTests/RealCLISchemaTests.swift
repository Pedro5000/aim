import XCTest
import SQLite3
@testable import AIMCore

final class RealCLISchemaTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_797_616_800) // 2026-12-18T18:00:00Z

    func testRealAgyUsageJSONSplitsGeminiAndClaudeGroups() {
        let json = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "description": "Models within this group: Gemini 4 Neon, Gemini 4 Carbon",
                  "buckets": [
                    { "id": "gemini-weekly", "window": "weekly", "remaining_fraction": 0.941, "reset_time": "2026-12-25T02:08:21Z" },
                    { "id": "gemini-5h", "window": "5h", "remaining_fraction": 0.895, "reset_time": "2026-12-18T20:12:57Z" }
                  ]
                },
                {
                  "name": "Claude and GPT models",
                  "description": "Models within this group: Claude Opus 5.5, Claude Sonnet 5.5",
                  "buckets": [
                    { "id": "3p-weekly", "window": "weekly", "remaining_fraction": 0.201, "reset_time": "2026-12-25T05:10:10Z" },
                    { "id": "3p-5h", "window": "5h", "remaining_fraction": 0, "reset_time": "2026-12-18T18:28:52Z" }
                  ]
                }
              ]
            }
          }
        }
        """

        let snapshots = AgyUsageParser.parse(data: Data(json.utf8), now: now)
        XCTAssertEqual(snapshots.count, 2)
        let byID = Dictionary(uniqueKeysWithValues: snapshots.map { ($0.accountID, $0) })
        XCTAssertEqual(byID["antigravity-gemini"]?.windows[0].remainingPercent ?? -1, 89.5, accuracy: 0.1)
        XCTAssertEqual(byID["antigravity-gemini"]?.note, "Modèles : Gemini 4 Neon, Gemini 4 Carbon")
        XCTAssertEqual(byID["antigravity-claude"]?.windows[0].usedPercent ?? -1, 100, accuracy: 0.1)
    }

    func testRealCodexBarClaudeWebExtractsFableRenewalAndResetCredits() {
        let json = """
        [{
          "provider": "claude",
          "source": "web",
          "usage": {
            "subscriptionRenewsAt": "2026-12-25T10:07:35Z",
            "details": [{"rows": [{"label": "Limit Reset Credits", "value": "2 available", "secondaryValue": "Expires Mar 9 at 3:59 PM"}]}],
            "loginMethod": "Claude Max 20x",
            "accountEmail": "alex@example.com",
            "secondary": {"usedPercent": 61, "windowMinutes": 10080, "resetsAt": "2026-12-22T22:00:00Z"},
            "extraRateWindows": [{"id": "claude-weekly-scoped-fable", "title": "Fable only", "window": {"usedPercent": 67, "windowMinutes": 10080, "resetsAt": "2026-12-22T22:00:00Z"}}],
            "providerCost": {"currencyCode": "USD", "period": "Extra usage", "balance": 10, "used": 0},
            "updatedAt": "2026-12-18T18:01:20Z"
          }
        }]
        """
        let profile = DemoData.sampleProfiles[0]
        let snap = CodexBarParser.parseClaudeProfile(data: Data(json.utf8), profile: profile, sourceTag: AIMSource.codexbarWeb, home: "/Users/test", now: now)
        XCTAssertNotNil(snap)
        XCTAssertEqual(snap?.accountID, "claude")
        XCTAssertEqual(snap?.planLabel, "Max 20×")
        XCTAssertEqual(snap?.windows.first(where: { $0.kind == .weekly })?.usedPercent ?? -1, 61, accuracy: 0.1)
        let fable = snap?.windows.first(where: { $0.kind == .scopedWeekly })
        XCTAssertEqual(fable?.label, "Fable")
        XCTAssertEqual(fable?.usedPercent ?? -1, 67, accuracy: 0.1)
        XCTAssertEqual(snap?.windows.first(where: { $0.kind == .balance })?.balance ?? -1, 10, accuracy: 0.1)
        XCTAssertTrue(snap?.validities.contains { $0.kind == .subscriptionRenewal } == true)
        XCTAssertTrue(snap?.validities.contains { $0.kind == .resetCreditExpiry } == true)
    }

    func testRealCodexBarExtraProfileSetClaudeConfigDirOverride() {
        let json = """
        [{
          "provider": "claude",
          "source": "claude",
          "usage": {
            "loginMethod": "Ultra",
            "accountEmail": "dev@northwind.example",
            "secondary": {"usedPercent": 100, "windowMinutes": 10080, "resetsAt": "2026-12-21T09:00:00Z"},
            "extraRateWindows": [{"id": "claude-weekly-scoped-fable", "title": "Fable only", "window": {"usedPercent": 0, "windowMinutes": 10080, "resetsAt": "2026-12-21T09:00:00Z"}}],
            "updatedAt": "2026-12-18T18:03:49Z"
          }
        }]
        """
        let profile = DemoData.sampleProfiles[2] // claude-client
        let snap = CodexBarParser.parseClaudeProfile(data: Data(json.utf8), profile: profile, sourceTag: AIMSource.codexbarCLI, home: "/Users/test", now: now)
        XCTAssertEqual(snap?.accountID, "claude-client")
        XCTAssertEqual(snap?.windows.first(where: { $0.kind == .weekly })?.usedPercent ?? -1, 100, accuracy: 0.1)
        XCTAssertEqual(snap?.windows.first(where: { $0.kind == .scopedWeekly })?.remainingPercent ?? -1, 100, accuracy: 0.1)
        XCTAssertTrue(snap?.launchEnvOverrides["CLAUDE_CONFIG_DIR"]?.hasSuffix(".claude-client") == true)
    }

    func testRealCodexBarClaudePlatformParsesMonthlySpendAndPrepaidExpiry() {
        let json = """
        [{
          "provider": "claudeplatform",
          "source": "web",
          "usage": {
            "secondary": {"usedPercent": 32.72, "resetDescription": "$3.70 of $5.50 left · Expires Dec 17, 2027 (UTC)"},
            "providerCost": {"balance": 3.71, "currencyCode": "USD"},
            "details": [{"title": "Billing", "rows": [{"label": "This month (UTC)", "value": "$199.91"}]}],
            "updatedAt": "2026-12-18T18:02:42Z"
          }
        }]
        """
        let profile = DemoData.sampleProfiles[0]
        let parsed = CodexBarParser.parseClaudePlatform(data: Data(json.utf8), profile: profile, now: now)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.windows.first?.usedAmount ?? -1, 199.91, accuracy: 0.01)
        XCTAssertEqual(parsed?.windows.first?.limitAmount ?? -1, 200.0, accuracy: 0.01)
        XCTAssertTrue(parsed?.validities.contains { $0.id == "claude|console-prepaid" } == true)
    }

    func testRealCodexBarCodexExtractsLiveWeeklyCreditsAndResetCreditExpiry() {
        let json = """
        [{
          "provider": "codex",
          "source": "oauth",
          "credits": {"remaining": 44218.5879},
          "usage": {
            "secondary": {"usedPercent": 64, "windowMinutes": 10080, "resetsAt": "2026-12-22T04:59:25Z"},
            "identity": {"accountEmail": "alex@example.com", "loginMethod": "prolite"},
            "codexResetCredits": {
              "availableCount": 1,
              "credits": [{"id": "c1", "status": "available", "title": "Réinitialisation complète", "expires_at": "2026-12-26T06:18:47Z"}]
            },
            "updatedAt": "2026-12-18T18:02:18Z"
          }
        }]
        """
        let snap = CodexBarParser.parseCodex(data: Data(json.utf8), now: now)
        XCTAssertEqual(snap?.planLabel, "Pro Lite")
        XCTAssertEqual(snap?.windows.first(where: { $0.kind == .weekly })?.usedPercent ?? -1, 64, accuracy: 0.1)
        XCTAssertEqual(snap?.windows.first(where: { $0.kind == .balance })?.balance ?? -1, 44218.59, accuracy: 0.05)
        XCTAssertEqual(snap?.validities.first?.kind, .resetCreditExpiry)
    }

    func testRealCodexBarGeminiWebParsesDualWindows() {
        let json = """
        [{
          "source": "Gemini app",
          "provider": "gemini",
          "usage": {
            "primary": {"resetsAt": "2026-12-18T22:57:03Z", "windowMinutes": 300, "usedPercent": 0},
            "secondary": {"resetsAt": "2026-12-21T19:57:03Z", "windowMinutes": 10080, "usedPercent": 0},
            "updatedAt": "2026-12-18T18:04:21Z"
          }
        }]
        """
        let snap = CodexBarParser.parseGeminiWeb(data: Data(json.utf8), now: now)
        XCTAssertEqual(snap?.provider, .geminiWeb)
        XCTAssertEqual(snap?.windows.count, 2)
        XCTAssertEqual(snap?.windows[0].kind, .session)
        XCTAssertEqual(snap?.windows[1].kind, .weekly)
    }

    func testRealGrokUsageJSONClassifiesWeeklyWindow() {
        let json = """
        Finishing session…
        {"status":"ok","plan":"Premium","period":"weekly","usedPercent":48.4,"resetsAt":"2026-12-20T00:44:39Z","payAsYouGo":{"mode":"unlimited","usedCents":0}}
        """
        let snaps = GrokUsageParser.parse(data: Data(json.utf8), now: now)
        XCTAssertEqual(snaps.first?.windows.first?.kind, .weekly)
        XCTAssertEqual(snaps.first?.planLabel, "Premium")
    }

    func testXAIManagementValidationAndTeamAPIKeysPopulatePool() async throws {
        let validationJSON = """
        {"apiKeyId":"mgmt-1","teamId":"team-alpha","scope":"SCOPE_TEAM","name":"aim-monitor","acls":["team-token:endpoint:BillingRead"],"redactedApiKey":"xai-...a1B2","createTime":"2026-12-19T07:53:49Z"}
        """
        let teamKeysJSON = """
        {"apiKeys":[
          {"apiKeyId":"k-1","name":"prod-worker","redactedApiKey":"xai-...99Zz","createTime":"2026-12-01T10:00:00Z","apiKeyDisabled":false,"apiKeyBlocked":false},
          {"apiKeyId":"k-2","name":"revoked","redactedApiKey":"xai-...00Xx","apiKeyDisabled":true}
        ]}
        """
        let val = try XCTUnwrap(XAIAPIParser.parseManagementValidation(Data(validationJSON.utf8)))
        XCTAssertEqual(val.teamID, "team-alpha")
        XCTAssertEqual(val.name, "aim-monitor")
        XCTAssertFalse(val.hasAPIKeyRead)

        let keys = XAIAPIParser.parseTeamAPIKeys(Data(teamKeysJSON.utf8))
        XCTAssertEqual(keys.count, 1)
        XCTAssertEqual(keys[0].name, "prod-worker")
        XCTAssertEqual(keys[0].keyHint, "xai-...99Zz")

        let http = MockHTTP { url, _ in
            let str = url.absoluteString
            if str.contains("/auth/management-keys/validation") {
                return HTTPResponse(status: 200, body: Data(validationJSON.utf8))
            }
            if str.contains("/prepaid/balance") {
                return HTTPResponse(status: 200, body: Data(#"{"total":{"val":"-1250"}}"#.utf8))
            }
            if str.contains("/auth/teams/team-alpha/api-keys") {
                return HTTPResponse(status: 200, body: Data(teamKeysJSON.utf8))
            }
            return HTTPResponse(status: 404, body: Data())
        }
        let secrets = MemorySecretStore(initial: [.xaiManagement: "xai-mgmt-demo"])
        let runner = StubRunner()
        let engine = AIMEngine(
            store: MemoryStore(),
            secrets: secrets,
            coordinator: QuotaCoordinator(runner: runner, http: http),
            scanner: ProjectScanner(runner: runner),
            home: FileManager.default.temporaryDirectory.path
        )
        _ = await engine.updateSettings {
            $0.projectRoots = []
            $0.includeStudioReviewTasks = false
        }
        let state = await engine.refresh(now: now)
        let xaiPool = try XCTUnwrap(state.paidPools.first(where: { $0.orgID == "xai-api" }))
        XCTAssertEqual(xaiPool.purchasedCredit?.remainingUSD ?? -1, 12.5, accuracy: 0.01)
        XCTAssertEqual(xaiPool.keys.map(\.name), ["prod-worker"])
    }

    func testXDeveloperConsoleLocalStorageCacheSurfacesFreeAndPurchasedCredits() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("aim-xdev-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }

        let lsDir = home.appendingPathComponent("Library/Application Support/Firefox/Profiles/abc.default/storage/default/https+++console.x.com/ls")
        try FileManager.default.createDirectory(at: lsDir, withIntermediateDirectories: true)
        let dbPath = lsDir.appendingPathComponent("data.sqlite").path

        let cacheJSON = """
        {
          "timestamp": 1798770892777,
          "state": {
            "queries": [
              {
                "queryKey": ["identity"],
                "state": {
                  "dataUpdatedAt": 1798770891280,
                  "data": { "user": { "id": "1001", "name": "Alex", "username": "alex_dev" } }
                }
              },
              {
                "queryKey": ["projects", "9000000000000000001"],
                "state": {
                  "dataUpdatedAt": 1798770892247,
                  "data": {
                    "projects": [
                      {
                        "id": "p-1",
                        "storedName": "Default Project",
                        "packageName": "Pay Per Use",
                        "clientAppsByEnvironmentType": [
                          { "environment": "development", "clientAppIds": ["33001122"] }
                        ]
                      }
                    ]
                  }
                }
              },
              {
                "queryKey": ["credits", "9000000000000000001"],
                "state": {
                  "dataUpdatedAt": 1798770891828,
                  "data": {
                    "freeCredits": {
                      "balance": 18.3,
                      "expiresAtMs": "1804382437221",
                      "pools": [{ "balance": 18.3, "expiresAtMs": "1804382437221" }]
                    },
                    "credits": { "balance": 20 }
                  }
                }
              }
            ]
          }
        }
        """

        func writeFirefoxLS(_ json: String) throws {
            var db: OpaquePointer?
            XCTAssertEqual(sqlite3_open(dbPath, &db), SQLITE_OK)
            defer { if let db { sqlite3_close(db) } }
            XCTAssertEqual(sqlite3_exec(db, "CREATE TABLE IF NOT EXISTS data (key TEXT PRIMARY KEY, value BLOB, compression_type INTEGER, conversion_type INTEGER);", nil, nil, nil), SQLITE_OK)
            var stmt: OpaquePointer?
            XCTAssertEqual(sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO data (key, value, compression_type, conversion_type) VALUES ('console-query-cache-v1', ?, 0, 1);", -1, &stmt, nil), SQLITE_OK)
            defer { sqlite3_finalize(stmt) }
            let utf8 = Data(json.utf8)
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            _ = utf8.withUnsafeBytes { buf in
                sqlite3_bind_blob(stmt, 1, buf.baseAddress, Int32(utf8.count), transient)
            }
            XCTAssertEqual(sqlite3_step(stmt), SQLITE_DONE)
        }

        try writeFirefoxLS(cacheJSON)

        let runner = StubRunner()
        let http = MockHTTP { _, _ in HTTPResponse(status: 404, body: Data()) }
        let engine = AIMEngine(
            store: MemoryStore(),
            secrets: MemorySecretStore(),
            coordinator: QuotaCoordinator(runner: runner, http: http),
            scanner: ProjectScanner(runner: runner),
            home: home.path
        )
        _ = await engine.updateSettings {
            $0.projectRoots = []
            $0.includeStudioReviewTasks = false
        }

        let firstState = await engine.refresh(now: now)
        let pool = try XCTUnwrap(firstState.promotionalPools.first(where: { $0.orgID == "x-console-9000000000000000001" }))
        XCTAssertEqual(pool.providerFamily, "xai")
        XCTAssertEqual(pool.displayName, "API X · @alex_dev")
        XCTAssertEqual(pool.promotionalCredit?.remainingUSD ?? -1, 18.3, accuracy: 0.01)
        XCTAssertEqual(pool.purchasedCredit?.remainingUSD ?? -1, 20.0, accuracy: 0.01)
        XCTAssertEqual(pool.totalBalanceUSD ?? -1, 38.3, accuracy: 0.01)
        XCTAssertEqual(pool.keys.first?.keyHint, "App 33001122")
        XCTAssertTrue(firstState.validities.contains { $0.accountID == "x-console-9000000000000000001" })

        // Spend $6.30 of free credits -> peak granted ($18.30) is preserved.
        let spentJSON = cacheJSON.replacingOccurrences(of: "18.3", with: "12.0")
        try writeFirefoxLS(spentJSON)
        let secondState = await engine.refresh(now: now.addingTimeInterval(600))
        let updatedPool = try XCTUnwrap(secondState.promotionalPools.first(where: { $0.orgID == "x-console-9000000000000000001" }))
        XCTAssertEqual(updatedPool.promotionalCredit?.grantedUSD ?? -1, 18.3, accuracy: 0.01)
        XCTAssertEqual(updatedPool.promotionalCredit?.remainingUSD ?? -1, 12.0, accuracy: 0.01)
        XCTAssertEqual(updatedPool.promotionalCredit?.spentUSD ?? -1, 6.3, accuracy: 0.01)
    }

    func testRealCodexSessionJSONLPreservesWeeklyAndCredits() {
        let jsonl = """
        {"timestamp":"2026-12-15T08:18:04.170Z","type":"event_msg","payload":{"rate_limits":{"primary":{"used_percent":8.0,"window_minutes":10080,"resets_at":1797915565},"credits":{"balance":"44218.58"},"plan_type":"prolite"}}}
        """
        let snap = CodexSessionParser.latestSnapshot(inJSONL: jsonl, fallbackDate: now)
        XCTAssertEqual(snap?.windows[0].kind, .weekly)
        XCTAssertEqual(snap?.windows[1].kind, .balance)
    }

    func testOpenClawGatewayUsageStatusParsesGoogleAllowanceAndSummary() {
        let raw = """
        openclaw: SECURITY WARNING: sample diagnostic line before JSON
        {
          "updatedAt": 1797676838782,
          "providers": [
            {
              "provider": "openai",
              "displayName": "OpenAI",
              "windows": [{"label": "168h", "usedPercent": 38, "resetAt": 1798189699000}],
              "accountEmail": "user@example.com"
            },
            {
              "provider": "google",
              "displayName": "Google AI Studio",
              "windows": [
                {
                  "label": "Monthly allowance",
                  "usedPercent": 8.5,
                  "resetAt": 1798790400000
                }
              ],
              "summary": "Share of usage so far: gemini-4-carbon 78%, gemini-4-neon 22%."
            }
          ]
        }
        """
        let pilotEnd = Date(timeIntervalSince1970: 1799366400) // 2027-01-08 UTC
        let snap = CustomProbeParser.parse(
            data: Data(raw.utf8),
            accountID: ProviderKind.geminiOpenClaw.accountID,
            provider: .geminiOpenClaw,
            displayName: ProviderKind.geminiOpenClaw.displayName,
            now: now,
            defaultKind: .monthly,
            validUntil: pilotEnd
        )
        XCTAssertNotNil(snap)
        XCTAssertEqual(snap?.source, AIMSource.openClaw)
        XCTAssertEqual(snap?.windows.count, 1)
        XCTAssertEqual(snap?.windows.first?.kind, .monthly)
        XCTAssertEqual(snap?.windows.first?.label, "Mensuel")
        XCTAssertEqual(snap?.windows.first?.usedPercent ?? -1, 8.5, accuracy: 0.01)
        XCTAssertEqual(snap?.windows.first?.remainingPercent ?? -1, 91.5, accuracy: 0.01)
        XCTAssertEqual(snap?.windows.first?.resetsAt?.timeIntervalSince1970 ?? 0, 1798790400, accuracy: 1)
        XCTAssertTrue(snap?.note?.contains("Répartition : gemini-4-carbon 78%") == true)
        XCTAssertEqual(snap?.validities.count, 2)
        XCTAssertTrue(snap?.validities.contains { $0.kind == .trialExpiry } == true)
    }

    func testOpenClawStatusUsageNestedPayloadParsesGoogleProvider() {
        let json = """
        {
          "usage": {
            "updatedAt": 1797676791663,
            "providers": [
              {
                "provider": "google",
                "displayName": "Google AI Studio",
                "windows": [{"label": "Monthly allowance", "usedPercent": 12.0, "resetAt": 1798790400000}]
              },
              {
                "provider": "openai",
                "displayName": "OpenAI",
                "windows": [{"label": "168h", "usedPercent": 38, "resetAt": 1798189699000}],
                "plan": "prolite",
                "billing": [{"type": "balance", "amount": 46614.47, "unit": "credits"}],
                "accountEmail": "second@example.com"
              }
            ]
          }
        }
        """
        let snap = OpenClawUsageParser.parse(data: Data(json.utf8), now: now)
        XCTAssertEqual(snap?.source, AIMSource.openClaw)
        XCTAssertEqual(snap?.windows.first?.remainingPercent ?? -1, 88.0, accuracy: 0.01)

        let all = OpenClawUsageParser.parseAll(data: Data(json.utf8), now: now)
        XCTAssertEqual(all.count, 2)
        let openAI = all.first { $0.provider == .chatgptCodex }
        XCTAssertEqual(openAI?.accountID, "chatgpt-openclaw")
        XCTAssertEqual(openAI?.planLabel, "Pro Lite")
        XCTAssertEqual(openAI?.accountEmail, "second@example.com")
        XCTAssertEqual(openAI?.windows.first?.kind, .weekly)
        XCTAssertEqual(openAI?.windows.first?.remainingPercent ?? -1, 62.0, accuracy: 0.01)
        XCTAssertEqual(openAI?.windows.last?.kind, .balance)
        XCTAssertEqual(openAI?.windows.last?.balance ?? 0, 46614.47, accuracy: 0.01)
    }
}
