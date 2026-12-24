import XCTest
@testable import AIMCore

final class ClaudeRefreshTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_616_800)
    private let home = "/Users/test"
    private let primary = AnthropicProfileConfig(
        id: "claude", displayName: "Primary", configDir: "~/.claude",
        emailHint: "alex@example.org", codexBarSource: "web"
    )
    private let work = AnthropicProfileConfig(
        id: "claude-work", displayName: "Work", configDir: "~/.claude-work",
        emailHint: "work@example.org"
    )
    private let expired = #"{"source":"web","account":"claude","error":{"message":"Sign in to claude.ai (or refresh Claude cookies) to load usage data."}}"#
    private let workWeb = #"{"source":"web","usage":{"accountEmail":"work@example.org","secondary":{"usedPercent":26}}}"#
    private let cli = """
    [{"provider":"claude","source":"claude","usage":{
        "identity":{"accountEmail":"Alex@example.org"},"updatedAt":"2026-12-18T18:01:20Z",
        "secondary":{"usedPercent":71,"windowMinutes":10080,"resetsAt":"2026-12-22T22:00:00Z"},
        "extraRateWindows":[{"title":"Fable only","window":{"usedPercent":43,"windowMinutes":10080}}]
    }}]
    """

    private func collect(_ profiles: [AnthropicProfileConfig], runner: ClaudeRunner) async -> CollectorReport {
        var settings = AppSettings.default
        settings.anthropicProfiles = profiles
        return await QuotaCoordinator(
            runner: runner, http: MockHTTP { _, _ in HTTPResponse(status: 0, body: Data()) }
        ).collect(settings: settings, secrets: ResolvedSecrets(), home: home, now: now)
    }

    func testExpiredWebSessionOnlyRetriesMissingAccountViaIsolatedCLI() async throws {
        let runner = ClaudeRunner(batch: "[\(expired),\(workWeb)]", web: "[\(expired)]", cli: cli)
        let report = await collect([primary, work], runner: runner)
        let main = try XCTUnwrap(report.snapshots.first { $0.accountID == primary.id })
        XCTAssertEqual(main.source, AIMSource.codexbarCLI)
        XCTAssertEqual(main.capturedAt, AIMDateParser.parseISO("2026-12-18T18:01:20Z"))
        XCTAssertEqual(main.windows.first { $0.kind == .weekly }?.remainingPercent, 29)
        XCTAssertEqual(main.windows.first { $0.label == "Fable" }?.remainingPercent, 57)
        let other = try XCTUnwrap(report.snapshots.first { $0.accountID == work.id })
        XCTAssertEqual(other.source, AIMSource.codexbarWeb)
        XCTAssertEqual(other.windows.first?.usedPercent, 26)
        let diagnostics = report.diagnostics.filter { $0.id == primary.id }
        XCTAssertEqual(diagnostics.map(\.status), [.ok])
        XCTAssertTrue(diagnostics.first?.message.contains("Claude Code") == true)
        let calls = await runner.cliEnvironments
        XCTAssertEqual(calls.count, 1)
        XCTAssertNil(calls.first?["CLAUDE_CONFIG_DIR"])
        XCTAssertNotNil(calls.first?["CODEXBAR_CONFIG"])
    }

    func testPartialWebReadingKeepsBalanceAndFetchesWeeklyQuota() async throws {
        let web = #"[{"usage":{"accountEmail":"alex@example.org","providerCost":{"balance":12}}}]"#
        let report = await collect([primary], runner: ClaudeRunner(web: web, cli: cli))
        let snapshot = try XCTUnwrap(report.snapshots.first { $0.accountID == primary.id })
        XCTAssertEqual(snapshot.source, AIMSource.codexbarCLI)
        XCTAssertEqual(snapshot.windows.first { $0.kind == .weekly }?.usedPercent, 71)
        XCTAssertEqual(snapshot.windows.first { $0.kind == .balance }?.balance, 12)
    }

    func testRejectsCLIForDifferentOrUnidentifiedAccount() async {
        for response in [cli, #"[{"usage":{"secondary":{"usedPercent":90}}}]"#] {
            let runner = ClaudeRunner(cli: response)
            let report = await collect([work], runner: runner)
            XCTAssertFalse(report.snapshots.contains { $0.accountID == work.id })
            let calls = await runner.cliEnvironments
            XCTAssertEqual(calls.first?["CLAUDE_CONFIG_DIR"], home + "/.claude-work")
            XCTAssertNotNil(calls.first?["CODEXBAR_CONFIG"])
        }
    }

    func testHealthyWebReadingNeverLaunchesCLI() async {
        let runner = ClaudeRunner(web: "[\(workWeb)]", cli: cli)
        var profile = work
        profile.codexBarSource = "web"
        let report = await collect([profile], runner: runner)
        XCTAssertEqual(report.snapshots.first { $0.accountID == work.id }?.source, AIMSource.codexbarWeb)
        let calls = await runner.cliEnvironments
        XCTAssertTrue(calls.isEmpty)
    }
}

private actor ClaudeRunner: CommandRunning {
    let batch: String
    let web: String
    let cli: String
    private(set) var cliEnvironments: [[String: String]] = []

    init(batch: String = "", web: String = "", cli: String) {
        self.batch = batch
        self.web = web
        self.cli = cli
    }

    func run(executable: String, arguments: [String], timeout: TimeInterval, currentDirectory: String?, environment: [String: String]) async -> CommandResult {
        guard executable == "codexbar", arguments.contains("claude") else {
            return CommandResult(exitCode: 127, stdout: "", stderr: "", launchError: "absent")
        }
        if arguments.contains("cli") {
            cliEnvironments.append(environment)
            // With configured web accounts CodexBar ignores --source cli.
            if environment["CODEXBAR_CONFIG"] != nil {
                return CommandResult(exitCode: 0, stdout: cli, stderr: "")
            }
        }
        XCTAssertNil(environment["CODEXBAR_CONFIG"])
        return CommandResult(exitCode: 0, stdout: arguments.contains("--all-accounts") ? batch : web, stderr: "")
    }

    func runShell(_ command: String, timeout: TimeInterval, currentDirectory: String?) async -> CommandResult {
        CommandResult(exitCode: 127, stdout: "", stderr: "")
    }
}
