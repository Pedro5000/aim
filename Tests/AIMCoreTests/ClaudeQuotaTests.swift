import XCTest
@testable import AIMCore

final class ClaudeQuotaTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
    private let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let store = MemoryStore()
    private var reset: Date { now.addingTimeInterval(6 * 3600) }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        var settings = AppSettings.default
        settings.projectRoots = []
        settings.anthropicProfiles[0].emailHint = "alex@example.org"
        settings.anthropicProfiles[0].apiBudget = ManualBudgetConfig(monthlyLimit: 200, mode: .balance, manualBalance: 0, unit: "USD")
        settings.anthropicProfiles[0].duetTrial.usedPercent = 46
        try store.saveSettings(settings)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: home)
    }

    private func engine(windows: [QuotaWindow] = []) throws -> AIMEngine {
        if !windows.isEmpty {
            try store.insertSnapshots([AccountSnapshot(
                accountID: "claude", provider: .claudeProfile, displayName: "claude",
                capturedAt: now, source: AIMSource.codexbarWeb, windows: windows
            )])
        }
        return AIMEngine(store: store, secrets: MemorySecretStore(), home: home.path)
    }

    private func writeCache(used: Int = 93, age: TimeInterval = 3600, account: String = "a") throws {
        let date = AIMDateParser.iso(reset)
        let json = """
        {
          "oauthAccount": {"accountUuid":"a","emailAddress":"alex@example.org","planDisplayName":"Ultra"},
          "cachedUsageUtilization": {
            "accountUuid":"\(account)", "fetchedAtMs":\(Int(now.addingTimeInterval(-age).timeIntervalSince1970 * 1000)),
            "utilization":{"limits":[
              {"kind":"weekly_all","percent":\(used),"resets_at":"\(date)"},
              {"kind":"weekly_scoped","percent":100,"resets_at":"\(date)","scope":{"model":{"display_name":"Fable"}}}
            ]}
          }
        }
        """
        try Data(json.utf8).write(to: home.appendingPathComponent(".claude.json"))
    }

    func testFableExhaustionLeavesWeeklyQuotaAvailableForPassiveWork() async throws {
        try writeCache(used: 100)
        let state = try await engine(windows: [
            QuotaWindow(kind: .weekly, usedPercent: 60, resetsAt: reset),
            QuotaWindow(kind: .scopedWeekly, usedPercent: 100, resetsAt: reset)
        ]).preview(now: now)
        let account = try XCTUnwrap(state.activeAccounts.first { $0.accountID == "claude" })
        XCTAssertEqual(account.source, AIMSource.codexbarWeb)
        XCTAssertEqual(account.headline?.remainingPercent, 40)
        XCTAssertFalse(account.isExhausted)
        XCTAssertEqual(account.worstHealth, .surplus)
        XCTAssertTrue(account.windows.contains { $0.kind == .scopedWeekly && $0.isExhausted })
        XCTAssertEqual(state.providerFocus(for: .anthropic, now: now).bestRemainingPercent, 40)
        XCTAssertTrue(state.ranking.contains { $0.accountIDs.contains("claude") && $0.windowLabel == "Hebdo" })
        XCTAssertTrue(state.opportunities.contains { $0.accountID == "claude" && $0.windowLabel == "Hebdo" })
        XCTAssertEqual(autopilot(account).first?.window.label, "Hebdo")
    }

    func testMissingWeeklyNeverFallsBackToBillingOrScopedQuota() async throws {
        for windows in [[], [QuotaWindow(kind: .scopedWeekly, usedPercent: 100, resetsAt: reset)]] {
            let state = try await engine(windows: windows).preview(now: now)
            let account = try XCTUnwrap(state.activeAccounts.first { $0.accountID == "claude" })
            XCTAssertTrue(account.windows.contains { $0.kind == .monthly && $0.isExhausted })
            XCTAssertTrue(account.windows.contains { $0.kind == .trial && $0.remainingPercent == 54 })
            XCTAssertTrue(account.isClaudeWeeklyUnknown)
            XCTAssertFalse(account.isExhausted)
            XCTAssertNil(account.headline)
            XCTAssertEqual(account.worstHealth, .silent)
            XCTAssertNil(state.providerFocus(for: .anthropic, now: now).bestRemainingPercent)
            XCTAssertNil(SuggestionEngine.recommend(category: .bugs, affinity: .claude, reports: [account], ranking: []))
        }
    }

    func testWeeklyExhaustionStillBlocksFableUntilReset() async throws {
        let engine = try engine(windows: [
            QuotaWindow(kind: .weekly, usedPercent: 100, resetsAt: reset),
            QuotaWindow(kind: .scopedWeekly, usedPercent: 10, resetsAt: reset)
        ])
        let state = await engine.preview(now: now)
        let account = try XCTUnwrap(state.activeAccounts.first { $0.accountID == "claude" })
        XCTAssertTrue(account.isExhausted)
        XCTAssertTrue(account.windows.contains { $0.kind == .scopedWeekly && $0.isBlockedByParent })
        let next = await engine.preview(now: reset)
        XCTAssertTrue(next.activeAccounts.contains { $0.accountID == "claude" && $0.isClaudeWeeklyUnknown && !$0.isExhausted })
    }

    func testLocalReadingKeepsItsTimestampDespiteNewerConsoleCredits() async throws {
        try writeCache()
        let engine = try engine(windows: [QuotaWindow(kind: .monthly, usedPercent: 100)])
        let state = await engine.preview(now: now)
        let account = try XCTUnwrap(state.activeAccounts.first { $0.accountID == "claude" })
        XCTAssertEqual(account.source, AIMSource.localClaude)
        XCTAssertEqual(account.capturedAt, now.addingTimeInterval(-3600))
        XCTAssertTrue(account.isStale)
        XCTAssertEqual(account.headline?.remainingPercent, 7)
        let fable = try XCTUnwrap(account.windows.first { $0.label == "Fable" })
        XCTAssertTrue(fable.isExhausted)
        XCTAssertEqual(fable.summaryLine, "Il reste 7 % hors Fable")
        XCTAssertFalse(account.isExhausted)
        XCTAssertTrue(account.isEndOfCycleOnPace)
        XCTAssertEqual(account.worstHealth, .warm)
        let exported = AgentSnapshotExporter.buildPayload(from: state, now: now)
        let sub = try XCTUnwrap(exported.subscription_quotas.first { $0.account_id == "claude" })
        XCTAssertEqual(sub.health, "warm")
        XCTAssertEqual(sub.captured_at, account.capturedAt)
        XCTAssertEqual(sub.is_stale, true)

        try writeCache(used: 60)
        let refreshed = await engine.preview(now: now)
        let cached = try XCTUnwrap(refreshed.activeAccounts.first { $0.accountID == "claude" })
        XCTAssertTrue(autopilot(cached).isEmpty)
        let next = await engine.preview(now: reset)
        XCTAssertTrue(next.activeAccounts.contains { $0.accountID == "claude" && $0.isClaudeWeeklyUnknown })
    }

    func testFailedWebAndCLIPreserveCacheAgeAndReportFailure() async throws {
        try writeCache()
        let runner = StubRunner(responses: [
            "codexbar usage --provider claude --source web --json-only --web-timeout 6": CommandResult(
                exitCode: 1, stdout: #"[{"error":{"message":"Sign in to claude.ai"}}]"#, stderr: ""
            ),
            "codexbar usage --provider claude --source cli --json-only --web-timeout 6": CommandResult(
                exitCode: -1, stdout: "", stderr: "", timedOut: true
            )
        ])
        let offline = MockHTTP { _, _ in HTTPResponse(status: 0, body: Data()) }
        let engine = AIMEngine(
            store: store, secrets: MemorySecretStore(),
            coordinator: QuotaCoordinator(runner: runner, http: offline), home: home.path
        )
        let state = await engine.refresh(now: now)
        let account = try XCTUnwrap(state.activeAccounts.first { $0.accountID == "claude" })
        XCTAssertEqual(account.source, AIMSource.localClaude)
        XCTAssertEqual(account.capturedAt, now.addingTimeInterval(-3600))
        XCTAssertTrue(account.isStale)
        let diagnostic = try XCTUnwrap(state.diagnostics.first { $0.id == "claude" })
        XCTAssertEqual(diagnostic.status, .error)
        XCTAssertTrue(diagnostic.message.contains("Session web expirée"))
        XCTAssertEqual(diagnostic.snapshotCount, 0)
        XCTAssertFalse(try store.samples(since: .distantPast).contains { $0.accountID == "claude" && $0.windowKind == .weekly })
    }

    func testRejectsUnrelatedOrOutdatedLocalReadings() throws {
        var profile = try store.loadSettings().anthropicProfiles[0]
        func read() -> AccountSnapshot? { ClaudeUsageCache.read(profile: profile, home: home.path, now: now) }
        try writeCache(account: "other")
        XCTAssertNil(read())
        try writeCache(age: 86_401)
        XCTAssertNil(read())
        try writeCache(age: -60)
        XCTAssertNil(read())
        try writeCache()
        profile.emailHint = "other@example.org"
        XCTAssertNil(read())
        profile.configDir = "~/.claude-work"
        profile.emailHint = nil
        XCTAssertNil(read())
    }

    private func autopilot(_ account: AccountReport) -> [AutopilotCandidate] {
        AutopilotEngine.evaluate(
            reports: [account], tasks: [ManualTask(title: "Tests", autoLaunch: true, affinity: .claude)],
            existingRuns: [], config: AutopilotConfig(enabled: true), now: now
        )
    }
}
