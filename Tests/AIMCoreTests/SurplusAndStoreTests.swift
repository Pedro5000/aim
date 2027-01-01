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
        let duetWindow = WindowMetrics(
            kind: .trial, label: "Claude Duet", hasSignal: true,
            usedPercent: 0, remainingPercent: 100, elapsedPercent: 65, surplusPercent: 65,
            paceRatio: 0, isUnderUsed: true, isExpired: false,
            resetsAt: now.addingTimeInterval(36 * 3600), validUntil: now.addingTimeInterval(36 * 3600),
            windowSeconds: 7 * 86_400, balanceText: "500 $", detail: nil,
            summaryLine: nil, health: .surplus
        )
        let report = AccountReport(
            accountID: "claude-client", profileID: "claude-client", provider: .claudeProfile,
            displayName: "claude-client", subtitle: "", sectionTitle: "Anthropic",
            hasSignal: true, isStale: false, capturedAt: now, source: AIMSource.codexbarCLI,
            sourceLabel: "CodexBar CLI", planLabel: "Max 20×", accountEmail: nil, note: nil,
            sharesPoolID: nil, windows: [fableWindow, duetWindow], validities: [], headline: fableWindow,
            worstHealth: .surplus, rolling: nil, history: [], isUnderUsed: true, surplusPercent: 65,
            launchCLI: "claude", launchURL: nil
        )
        let duetValidity = ValidityNotice(
            id: "claude-client|duet-credit", accountID: "claude-client", accountName: "claude-client · Duet",
            title: "Reset crédits Claude Duet", kind: .creditRenewal,
            date: now.addingTimeInterval(36 * 3600), remainingSummary: "500 $ / 500 $"
        )
        let cliResetCredit = ValidityNotice(
            id: "claude-client|reset-credit", accountID: "claude-client", accountName: "claude-client",
            title: "Crédit bonus CLI", kind: .resetCreditExpiry,
            date: now.addingTimeInterval(36 * 3600), remainingSummary: "50 $ restants"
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
            validities: [duetValidity, cliResetCredit],
            suggestions: [passiveTask],
            expiryWarningDays: 5,
            now: now
        )
        XCTAssertEqual(opps.count, 2)
        XCTAssertFalse(opps.contains(where: { $0.windowLabel.localizedCaseInsensitiveContains("duet") }))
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

    func testRollingStatsBurnRateETASurfacesOnlyWhenExhaustingBeforeReset() {
        let engine = SurplusEngine()
        let samples = [
            UsageSample(accountID: "gemini-openclaw", windowKind: .monthly, label: "Mensuel", capturedAt: now.addingTimeInterval(-4 * 3600), usedPercent: 10),
            UsageSample(accountID: "gemini-openclaw", windowKind: .monthly, label: "Mensuel", capturedAt: now.addingTimeInterval(-2 * 3600), usedPercent: 20),
            UsageSample(accountID: "gemini-openclaw", windowKind: .monthly, label: "Mensuel", capturedAt: now, usedPercent: 30)
        ]
        // 20% in 4h = 5%/h; 70% remaining => ~14h to exhaustion; reset in 10 days => warns!
        let fastBurn = engine.rollingStats(
            samples: samples,
            now: now,
            paceUsed: 30,
            paceElapsed: 50,
            remainingPercent: 70,
            resetsAt: now.addingTimeInterval(10 * 86_400)
        )
        XCTAssertNotNil(fastBurn?.estimatedHoursToExhaustion)
        XCTAssertEqual(fastBurn?.estimatedHoursToExhaustion ?? 0, 14.0, accuracy: 0.2)
        XCTAssertEqual(fastBurn?.exhaustionLabel, "~14 h à ce rythme")

        // Same rate, but reset is in 6 hours (< 14h) => no false alarm!
        let safeBeforeReset = engine.rollingStats(
            samples: samples,
            now: now,
            paceUsed: 30,
            paceElapsed: 50,
            remainingPercent: 70,
            resetsAt: now.addingTimeInterval(6 * 3600)
        )
        XCTAssertNil(safeBeforeReset?.estimatedHoursToExhaustion)
    }

    func testEngineRetainsRecentSnapshotAcrossTransientCollectorFailure() async {
        final class ToggleRunner: CommandRunning, @unchecked Sendable {
            var failGrok = false
            func run(executable: String, arguments: [String], timeout: TimeInterval, currentDirectory: String?, environment: [String: String]) async -> CommandResult {
                if executable == "grok" && arguments.contains("usage") && !failGrok {
                    return CommandResult(exitCode: 0, stdout: #"{"status":"ok","plan":"Premium","period":"weekly","usedPercent":40,"resetsAt":"2026-12-22T00:00:00Z"}"#, stderr: "")
                }
                return CommandResult(exitCode: 1, stdout: "", stderr: "transient error")
            }
            func runShell(_ command: String, timeout: TimeInterval, currentDirectory: String?) async -> CommandResult {
                CommandResult(exitCode: 1, stdout: "", stderr: "")
            }
        }

        let runner = ToggleRunner()
        let engine = AIMEngine(
            store: MemoryStore(),
            secrets: MemorySecretStore(),
            coordinator: QuotaCoordinator(runner: runner, http: MockHTTP { _, _ in HTTPResponse(status: 0, body: Data(), error: "offline") }),
            scanner: ProjectScanner(runner: runner),
            home: FileManager.default.temporaryDirectory.path
        )
        _ = await engine.updateSettings { $0.projectRoots = [] }

        let first = await engine.refresh(now: now)
        XCTAssertTrue(first.activeAccounts.contains(where: { $0.accountID == "grok" }))

        runner.failGrok = true
        let second = await engine.refresh(now: now.addingTimeInterval(10 * 60))
        XCTAssertTrue(second.activeAccounts.contains(where: { $0.accountID == "grok" }), "Transient collector failure must retain recent live snapshot")
    }

    func testQuotaHealthDistinguishesExhaustedFromEndOfCycleOnPace() {
        let engine = SurplusEngine()

        // 90% used with 1h left in a 7-day cycle (~99.4% elapsed) -> on pace (.warm, isEndOfCycleOnPace), NOT critical!
        let endOfCycle = engine.metrics(
            for: QuotaWindow(
                kind: .weekly,
                label: "Hebdo",
                usedPercent: 90,
                resetsAt: now.addingTimeInterval(3600),
                windowSeconds: 7 * 86_400
            ),
            now: now
        )
        XCTAssertFalse(endOfCycle.isExhausted)
        XCTAssertTrue(endOfCycle.isEndOfCycleOnPace)
        XCTAssertEqual(endOfCycle.health, .warm)

        // 92% used early in the week (~30% elapsed) -> genuinely critical!
        let earlyBurn = engine.metrics(
            for: QuotaWindow(
                kind: .weekly,
                label: "Hebdo",
                usedPercent: 92,
                resetsAt: now.addingTimeInterval(5 * 86_400),
                windowSeconds: 7 * 86_400
            ),
            now: now
        )
        XCTAssertFalse(earlyBurn.isExhausted)
        XCTAssertFalse(earlyBurn.isEndOfCycleOnPace)
        XCTAssertEqual(earlyBurn.health, .critical)

        // 100% used -> exhausted!
        let exhausted = engine.metrics(
            for: QuotaWindow(
                kind: .weekly,
                label: "Hebdo",
                usedPercent: 100,
                resetsAt: now.addingTimeInterval(24 * 3600),
                windowSeconds: 7 * 86_400
            ),
            now: now
        )
        XCTAssertTrue(exhausted.isExhausted)
        XCTAssertEqual(exhausted.health, .critical)
        XCTAssertEqual(AIMFormat.amount(-0.001, unit: "USD"), "0 $")
    }

    func testTaskEditingDismissedSuggestionsAndBatchLocalKeyAssignment() async throws {
        let engine = AIMEngine(
            store: MemoryStore(),
            secrets: MemorySecretStore(),
            home: FileManager.default.temporaryDirectory.path
        )
        var state = await engine.addTask(
            title: "Nettoyer tests",
            details: "V1",
            category: .improvements,
            projectPath: nil,
            effort: .small,
            isPassive: true,
            autoLaunch: false,
            priority: .normal,
            affinity: .auto,
            now: now
        )
        let manual = try XCTUnwrap(state.suggestions.first(where: { $0.origin == "manual" }))
        state = await engine.updateTask(
            id: manual.id,
            title: "Nettoyer tests unitaires",
            details: "V2 détaillé",
            category: .bugs,
            projectPath: "/tmp/aim",
            effort: .large,
            isPassive: true,
            autoLaunch: true,
            priority: .high,
            affinity: .claude,
            now: now
        )
        let updated = try XCTUnwrap(state.suggestions.first(where: { $0.id == manual.id }))
        XCTAssertEqual(updated.title, "Nettoyer tests unitaires")
        XCTAssertEqual(updated.detail, "V2 détaillé")
        XCTAssertEqual(updated.category, .bugs)
        XCTAssertEqual(updated.effort, .large)
        XCTAssertTrue(updated.autoLaunch)
        XCTAssertEqual(updated.priority, .high)
        XCTAssertEqual(updated.affinity, .claude)

        // Batch local key assignment
        state = await engine.assignLocalEnvKeys(candidateIDs: ["env|ANTHROPIC_API_KEY", "voxcut.env|ANTHROPIC_API_KEY"], toOrgID: "claude-team", now: now)
        XCTAssertEqual(state.settings.localKeyAssignments["env|ANTHROPIC_API_KEY"], "claude-team")
        XCTAssertEqual(state.settings.localKeyAssignments["voxcut.env|ANTHROPIC_API_KEY"], "claude-team")

        // SuggestionEngine dismissed IDs
        let scan = ProjectScanResult(
            projects: [
                ProjectInsight(path: "/tmp/alpha", name: "alpha", branch: nil, dirtyFiles: [], lastCommitAt: now.addingTimeInterval(-20 * 86_400), markers: [], taskItems: [], issues: []),
                ProjectInsight(path: "/tmp/beta", name: "beta", branch: nil, dirtyFiles: [], lastCommitAt: now.addingTimeInterval(-20 * 86_400), markers: [], taskItems: [], issues: [])
            ],
            notes: []
        )
        let filtered = SuggestionEngine.make(
            scan: scan,
            manuals: [],
            reports: [],
            ranking: [],
            dismissedIDs: ["stalled:/tmp/alpha"],
            now: now
        )
        XCTAssertFalse(filtered.contains(where: { $0.id == "stalled:/tmp/alpha" }))
        XCTAssertTrue(filtered.contains(where: { $0.id == "stalled:/tmp/beta" }))

        // Legacy AppSettings JSON decoding defaults new UI/GUI settings cleanly
        let legacyJSON = Data(#"{"appearance":"dark","demoMode":false}"#.utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        XCTAssertTrue(decoded.showInDockWhenOpen)
        XCTAssertEqual(decoded.menuBarBadgeMode, .iconOnly)
        XCTAssertEqual(decoded.pinnedMenuBarAccountID, "claude")
        XCTAssertTrue(decoded.dismissedSuggestionIDs.isEmpty)
    }
}
