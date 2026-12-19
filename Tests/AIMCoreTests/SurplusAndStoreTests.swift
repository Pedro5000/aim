import XCTest
@testable import AIMCore

final class SurplusAndStoreTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_797_616_800)

    func testSurplusMathAndOpportunityDetectionPairsExpiringTrialAndFableSurplus() {
        let fableWindow = WindowMetrics(
            kind: .scopedWeekly, label: "Fable", hasSignal: true,
            usedPercent: 0, remainingPercent: 100, elapsedPercent: 65, surplusPercent: 65,
            paceRatio: 0, isUnderUsed: true, isExpired: false,
            resetsAt: now.addingTimeInterval(36 * 3600), validUntil: nil,
            windowSeconds: 7 * 86_400, balanceText: nil, detail: nil,
            summaryLine: "0 % utilisé à 65 % de la période", health: .surplus
        )
        let report = AccountReport(
            accountID: "claude-client", profileID: "claude-client", provider: .claudeProfile,
            displayName: "claude-client", subtitle: "", sectionTitle: "Anthropic",
            hasSignal: true, isStale: false, capturedAt: now, source: AIMSource.codexbarCLI,
            sourceLabel: "CodexBar CLI", planLabel: "Max 20×", accountEmail: nil, note: nil,
            sharesPoolID: nil, windows: [fableWindow], validities: [], headline: fableWindow,
            worstHealth: .surplus, rolling: nil, history: [], isUnderUsed: true, surplusPercent: 65,
            launchCLI: "claude", launchURL: nil
        )
        let duetValidity = ValidityNotice(
            id: "claude-client|duet", accountID: "claude-client", accountName: "claude-client · Duet",
            title: "Fin d'essai Claude Duet", kind: .trialExpiry,
            date: now.addingTimeInterval(36 * 3600), remainingSummary: "100 % restant"
        )
        let passiveTask = Suggestion(
            id: "manual:1", title: "Audit performance Atlas", detail: "Tests et profilage",
            category: .improvements, effort: .large, isPassive: true, priority: .high,
            affinity: .claude, projectPath: "/tmp/Atlas", projectName: "Atlas",
            recommendedAccountID: "claude-client", recommendedAccountName: "claude-client",
            surplusPercent: 65, rationale: "", origin: "manual"
        )

        let opps = OpportunityEngine.detect(
            reports: [report],
            validities: [duetValidity],
            suggestions: [passiveTask],
            expiryWarningDays: 5,
            now: now
        )
        XCTAssertEqual(opps.count, 2)
        XCTAssertEqual(opps[0].urgency, .high)
        XCTAssertEqual(opps[0].suggestion?.title, "Audit performance Atlas")
    }

    func testOpportunitiesIgnoreWebOnlyAccountsAndGitAutoScanSuggestions() {
        let surplusWin = WindowMetrics(
            kind: .weekly, label: "Hebdo", hasSignal: true,
            usedPercent: 10, remainingPercent: 90, elapsedPercent: 75, surplusPercent: 65,
            paceRatio: 0.13, isUnderUsed: true, isExpired: false,
            resetsAt: now.addingTimeInterval(24 * 3600), validUntil: nil,
            windowSeconds: 7 * 86_400, balanceText: nil, detail: nil,
            summaryLine: "10 % utilisé", health: .surplus
        )
        let webOnly = AccountReport(
            accountID: "gemini-web", profileID: nil, provider: .geminiWeb,
            displayName: "Gemini Web", subtitle: "", sectionTitle: "Google & Gemini",
            hasSignal: true, isStale: false, capturedAt: now, source: AIMSource.codexbarWeb,
            sourceLabel: "CodexBar Web", planLabel: nil, accountEmail: nil, note: nil,
            sharesPoolID: nil, windows: [surplusWin], validities: [], headline: surplusWin,
            worstHealth: .surplus, rolling: nil, history: [], isUnderUsed: true, surplusPercent: 65,
            launchCLI: nil, launchURL: "https://gemini.google.com/app"
        )
        let cliAccount = AccountReport(
            accountID: "grok", profileID: nil, provider: .grok,
            displayName: "Grok", subtitle: "", sectionTitle: "xAI & Grok",
            hasSignal: true, isStale: false, capturedAt: now, source: AIMSource.grok,
            sourceLabel: "grok CLI", planLabel: nil, accountEmail: nil, note: nil,
            sharesPoolID: nil, windows: [surplusWin], validities: [], headline: surplusWin,
            worstHealth: .surplus, rolling: nil, history: [], isUnderUsed: true, surplusPercent: 65,
            launchCLI: "grok", launchURL: nil
        )
        let gitAutoSuggestion = Suggestion(
            id: "git:sample", title: "Finaliser sample-repo", detail: "12 fichiers modifiés",
            category: .improvements, effort: .medium, isPassive: true, priority: .normal,
            affinity: .auto, projectPath: "/tmp/sample-repo", projectName: "sample-repo",
            recommendedAccountID: "grok", recommendedAccountName: "Grok",
            surplusPercent: 65, rationale: "", origin: "git"
        )

        let opps = OpportunityEngine.detect(
            reports: [webOnly, cliAccount],
            validities: [],
            suggestions: [gitAutoSuggestion],
            expiryWarningDays: 5,
            now: now
        )
        XCTAssertEqual(opps.count, 1)
        XCTAssertEqual(opps[0].accountID, "grok")
        XCTAssertNil(opps[0].suggestion, "Auto-scanned git repos must not be paired into passive opportunities")
    }

    func testSQLiteStoreV3DeduplicatesAndPersistsValidUntil() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aim-sqlite3-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try SQLiteStore(path: dir.appendingPathComponent("aim.sqlite").path)
        let expiry = now.addingTimeInterval(10 * 86_400)
        let snap = AccountSnapshot(
            accountID: "claude", provider: .claudeProfile, displayName: "claude",
            capturedAt: now, source: AIMSource.codexbarWeb,
            windows: [QuotaWindow(kind: .monthly, label: "API 200 $/mois", usedAmount: 50, limitAmount: 200, unit: "USD", resetsAt: expiry, validUntil: expiry)]
        )
        try store.insertSnapshots([snap])
        try store.insertSnapshots([snap])

        let samples = try store.samples(since: now.addingTimeInterval(-60))
        XCTAssertEqual(samples.count, 1)
        let latest = try store.latestSnapshots(since: now.addingTimeInterval(-60))
        XCTAssertEqual(latest.first?.windows.first?.validUntil?.timeIntervalSince1970 ?? 0, expiry.timeIntervalSince1970, accuracy: 1.0)
    }

    func testEngineActorConcurrentRefreshesAndNotificationDedup() async {
        let runner = StubRunner(responses: [
            "grok usage --json": CommandResult(
                exitCode: 0,
                stdout: #"{"status":"ok","plan":"Premium","period":"weekly","usedPercent":25,"resetsAt":"2026-12-20T00:00:00Z"}"#,
                stderr: ""
            )
        ])
        let engine = AIMEngine(
            store: MemoryStore(),
            secrets: MemorySecretStore(),
            coordinator: QuotaCoordinator(runner: runner, http: MockHTTP { _, _ in HTTPResponse(status: 0, body: Data(), error: "offline") }),
            scanner: ProjectScanner(runner: runner),
            home: FileManager.default.temporaryDirectory.path
        )
        _ = await engine.updateSettings { $0.projectRoots = [] }
        let state = await engine.refresh(now: now)
        let firstBatch = await engine.drainNewNotifiableOpportunities(from: state)
        let secondBatch = await engine.drainNewNotifiableOpportunities(from: state)
        XCTAssertFalse(firstBatch.isEmpty)
        XCTAssertTrue(secondBatch.isEmpty, "Same cycle opportunity must not notify twice")
    }
}
