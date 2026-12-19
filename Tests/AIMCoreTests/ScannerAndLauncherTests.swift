import XCTest
@testable import AIMCore

final class ScannerAndLauncherTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_797_616_800)

    func testGitPorcelainPreservesDottedBranchNames() {
        let parsed = GitPorcelain.parse("## release/2.5.0...origin/release/2.5.0\n M Sources/App.swift\n")
        XCTAssertEqual(parsed.branch, "release/2.5.0")
        XCTAssertEqual(parsed.dirty, ["Sources/App.swift"])
    }

    func testScannerReadsRepriseFileAndSkipsWorktrees() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("aim-scan-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Atlas"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("_worktrees/tmp"), withIntermediateDirectories: true)
        try "- [ ] Optimiser la recherche offline\n".write(to: root.appendingPathComponent("Atlas/REPRISE.md"), atomically: true, encoding: .utf8)
        try "- [ ] Ignored\n".write(to: root.appendingPathComponent("_worktrees/tmp/TODO.md"), atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: root) }

        let result = await ProjectScanner(runner: StubRunner()).scan(roots: [root.path], includeGitHub: false, now: now)
        XCTAssertEqual(result.projects.map(\.name), ["Atlas"])
        XCTAssertEqual(result.projects.first?.taskItems.first?.text, "Optimiser la recherche offline")
    }

    func testSourceMarkersIgnoreStringLiteralsAndMatchComments() {
        let code = """
        switch raw {
        case "BUG": kind = .bug
        case "FIXME": kind = .fixme
        }
        // FIXME: vrai correctif à faire
        # TODO: ajouter des tests
        """
        let markers = SourceMarkers.scan(text: code, file: "Parser.swift")
        XCTAssertEqual(markers.count, 2)
        XCTAssertEqual(markers[0].kind, .fixme)
        XCTAssertEqual(markers[0].text, "vrai correctif à faire")
        XCTAssertEqual(markers[1].kind, .todo)
    }

    func testLauncherExportsClaudeConfigDirForMultiAccountProfiles() {
        let account = AccountReport(
            accountID: "claude-work", profileID: "claude-work", provider: .claudeProfile,
            displayName: "claude-work", subtitle: "", sectionTitle: "Anthropic",
            hasSignal: true, isStale: false, capturedAt: now, source: AIMSource.codexbarCLI,
            sourceLabel: "CodexBar CLI", planLabel: "Max 20×", accountEmail: nil, note: nil,
            sharesPoolID: nil, windows: [], validities: [], headline: nil, worstHealth: .healthy,
            rolling: nil, history: [], isUnderUsed: false, surplusPercent: nil,
            launchCLI: "claude", launchURL: nil,
            launchEnvOverrides: ["CLAUDE_CONFIG_DIR": "/Users/alex/.claude-work"]
        )
        let plan = SessionLauncher.plan(
            taskTitle: "Passif refacto",
            detail: "Tests",
            projectPath: "/Users/alex/Coding/Atlas",
            account: account,
            terminal: .iterm2,
            isPassive: true
        )
        let cmd = try! XCTUnwrap(plan.shellCommand)
        XCTAssertFalse(cmd.contains("\n"))
        XCTAssertTrue(cmd.contains("export CLAUDE_CONFIG_DIR='/Users/alex/.claude-work'"))
        XCTAssertTrue(cmd.contains("exec claude"))
        XCTAssertFalse(cmd.contains("--dangerously-skip-permissions"))
    }
}
