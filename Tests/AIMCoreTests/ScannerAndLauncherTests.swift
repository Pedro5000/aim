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

    func testStudioReviewScannerReadsLatestRevisionsAndSkipsPublishedVideos() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("aim-sr-\(UUID().uuidString)")
        let fm = FileManager.default
        defer { try? fm.removeItem(at: home) }

        let configDir = home.appendingPathComponent(".config/studio-review")
        let dataRoot = home.appendingPathComponent(".local/share/studio-review")
        let cleanupData = home.appendingPathComponent(".local/share/nettoyage/studio-review/nettoyages/episode-cleaned")
        let toolRepo = home.appendingPathComponent("Coding/montage-lab")
        let activeVideoDir = home.appendingPathComponent("Coding/videos/episode-active")
        let releasedVideoDir = home.appendingPathComponent("Coding/videos/episode-released")

        for dir in [configDir, dataRoot, cleanupData, toolRepo, activeVideoDir, releasedVideoDir] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        let toml = """
        [relais]
        hote = "127.0.0.1"
        port = 8790
        etat = "~/.local/share/studio-review"

        [[projets]]
        id = "montage-lab"
        studio = "assembly"
        categorie = "outil"
        titre = "Montage Lab"
        racine = "~/Downloads/Plans/MontageLab"
        donnees = "~/.local/share/studio-review/montage-lab"
        dossiers = ["~/Coding/montage-lab"]

        [[projets]]
        id = "episode-active"
        studio = "3d"
        categorie = "projet"
        titre = "Episode Active"
        racine = "~/Coding/videos/episode-active"
        donnees = "~/.local/share/studio-review/episode-active"

        [[projets]]
        id = "episode-released"
        studio = "assembly"
        categorie = "projet"
        titre = "Episode Released"
        racine = "~/Coding/videos/episode-released"
        donnees = "~/.local/share/studio-review/episode-released"

        [[projets]]
        id = "episode-cleaned"
        studio = "3d"
        titre = "Episode Cleaned"
        racine = "~/Coding/videos/episode-cleaned"
        donnees = "~/.local/share/studio-review/episode-cleaned"

        [[projets]]
        id = "nettoyage"
        studio = "machines"
        categorie = "outil"
        titre = "Nettoyage"
        racine = "~/.local/share/nettoyage"
        nettoyage = ["~/Coding/videos"]
        """
        try toml.write(to: configDir.appendingPathComponent("studio-review.toml"), atomically: true, encoding: .utf8)
        try "Publiée le 2026-12-20\nTitre : Episode Released\n".write(
            to: releasedVideoDir.appendingPathComponent("PUBLIEE.txt"),
            atomically: true,
            encoding: .utf8
        )
        try #"{"revision":2,"type":"compte_rendu","publication":{"le":"2026-11-10"}}"#.write(
            to: cleanupData.appendingPathComponent("r0002.json"),
            atomically: true,
            encoding: .utf8
        )

        func writeRev(_ entry: String, _ task: String, _ file: String, _ json: String) throws {
            let dir = dataRoot.appendingPathComponent("\(entry)/taches/\(task)")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try json.write(to: dir.appendingPathComponent(file), atomically: true, encoding: .utf8)
        }

        // Latest revision r0003 transitions task from en_cours to quota-paused a_l_arret.
        try writeRev("montage-lab", "T01", "r0001.json", #"{"id":"T01","titre":"Pipeline v1","etat":"a_faire","revision":1,"maj_le":"2026-12-21T10:00:00+01:00"}"#)
        try writeRev("montage-lab", "T01", "r0002.json", #"{"id":"T01","titre":"Pipeline v1","etat":"en_cours","revision":2,"maj_le":"2026-12-22T10:00:00+01:00"}"#)
        try writeRev("montage-lab", "T01", "r0003.json", #"{"id":"T01","titre":"Pipeline audio v2","etat":"a_l_arret","agent":"Claude Opus, effort max ; oreille Codex","machine":"MacBook","resume":"Arrêtée par la limite du compte ; reprise au prochain cycle.","dossier":"work/audio/","revision":3,"maj_le":"2026-12-26T10:00:00+01:00"}"#)

        // Ready a_faire task targeting Codex.
        try writeRev("montage-lab", "T02", "r0001.json", #"{"id":"T02","titre":"Mesurer la latence des exports","etat":"a_faire","agent":"Codex, effort ultra","resume":"Benchmarks prêts à lancer.","revision":1,"maj_le":"2026-12-25T09:00:00+01:00"}"#)

        // Closed, attend_pierre, and en_cours tasks must be ignored.
        try writeRev("montage-lab", "T03", "r0001.json", #"{"id":"T03","titre":"Ancien chantier","etat":"a_faire","revision":1,"maj_le":"2026-12-10T09:00:00+01:00"}"#)
        try writeRev("montage-lab", "T03", "r0002.json", #"{"id":"T03","titre":"Ancien chantier","etat":"close","revision":2,"maj_le":"2026-12-11T09:00:00+01:00"}"#)
        try writeRev("montage-lab", "T04", "r0001.json", #"{"id":"T04","titre":"Choix palette","etat":"attend_pierre","revision":1,"maj_le":"2026-12-24T09:00:00+01:00"}"#)
        try writeRev("montage-lab", "T05", "r0001.json", #"{"id":"T05","titre":"Calcul en cours","etat":"en_cours","revision":1,"maj_le":"2026-12-26T11:00:00+01:00"}"#)

        // Stale task attached to an already-published video (via PUBLIEE.txt) must be skipped.
        try writeRev("montage-lab", "T06", "r0001.json", #"{"id":"T06","titre":"Rendu oublié","etat":"a_faire","video":"episode-released","revision":1,"maj_le":"2026-12-15T09:00:00+01:00"}"#)

        // Stale task in a cleaned-up published video (via nettoyages revision) must be skipped.
        try writeRev("episode-cleaned", "C01", "r0001.json", #"{"id":"C01","titre":"Préproduction archivée","etat":"a_l_arret","revision":1,"maj_le":"2026-11-04T09:00:00+01:00"}"#)

        // Active video paused task (non-quota).
        try writeRev("episode-active", "A01", "r0001.json", #"{"id":"A01","titre":"Habillage des transitions","etat":"a_l_arret","agent":"Gemini","resume":"En attente du découpage final.","revision":1,"maj_le":"2026-12-27T09:00:00+01:00"}"#)

        let scan = await ProjectScanner(runner: StubRunner()).scan(
            roots: [],
            includeGitHub: false,
            includeStudioReview: true,
            home: home.path,
            now: now
        )

        XCTAssertEqual(scan.studioReviewTasks.map(\.id), [
            "montage-lab:T01",
            "montage-lab:T02",
            "episode-active:A01"
        ])

        let quotaPaused = try XCTUnwrap(scan.studioReviewTasks.first)
        XCTAssertEqual(quotaPaused.title, "Pipeline audio v2")
        XCTAssertEqual(quotaPaused.state, .paused)
        XCTAssertTrue(quotaPaused.isQuotaPaused)
        XCTAssertEqual(quotaPaused.projectPath, toolRepo.resolvingSymlinksInPath().path)
        XCTAssertEqual(StudioReviewScanner.inferAffinity(agent: quotaPaused.agent), .claude)
        XCTAssertEqual(StudioReviewScanner.inferEffort(agent: quotaPaused.agent, summary: quotaPaused.summary), .large)

        let codexTodo = scan.studioReviewTasks[1]
        XCTAssertEqual(codexTodo.state, .todo)
        XCTAssertEqual(StudioReviewScanner.inferAffinity(agent: codexTodo.agent), .codex)

        let activeVideoTask = scan.studioReviewTasks[2]
        XCTAssertEqual(activeVideoTask.projectPath, activeVideoDir.resolvingSymlinksInPath().path)
        XCTAssertEqual(StudioReviewScanner.inferAffinity(agent: activeVideoTask.agent), .gemini)
    }

    func testStudioReviewSuggestionsPairWithExpiringQuotasAndRespectDismissals() {
        let weekly = WindowMetrics(
            kind: .weekly, label: "Hebdo", hasSignal: true,
            usedPercent: 30, remainingPercent: 70, elapsedPercent: 85, surplusPercent: 55,
            paceRatio: 0.35, isUnderUsed: true, isExpired: false,
            resetsAt: now.addingTimeInterval(16 * 3600), validUntil: nil,
            windowSeconds: 7 * 86_400, balanceText: nil, detail: nil,
            summaryLine: "30 % utilisé", health: .surplus
        )
        let codexReport = AccountReport(
            accountID: "chatgpt-codex", profileID: nil, provider: .chatgptCodex,
            displayName: "ChatGPT / Codex", subtitle: "", sectionTitle: "OpenAI",
            hasSignal: true, isStale: false, capturedAt: now, source: AIMSource.codexbarCLI,
            sourceLabel: "CodexBar", planLabel: "Pro", accountEmail: nil, note: nil,
            sharesPoolID: nil, windows: [weekly], validities: [], headline: weekly,
            worstHealth: .surplus, rolling: nil, history: [], isUnderUsed: true, surplusPercent: 55,
            launchCLI: "codex", launchURL: nil
        )

        let scan = ProjectScanResult(
            projects: [],
            notes: [],
            studioReviewTasks: [
                StudioReviewTask(
                    entryID: "montage-lab",
                    entryTitle: "Montage Lab",
                    taskID: "T02",
                    title: "Mesurer la latence des exports",
                    state: .todo,
                    summary: "Benchmarks prêts à lancer.",
                    agent: "Codex, effort ultra",
                    projectPath: "/tmp/montage-lab"
                ),
                StudioReviewTask(
                    entryID: "episode-active",
                    entryTitle: "Episode Active",
                    taskID: "A01",
                    title: "Habillage des transitions",
                    state: .paused,
                    summary: "En pause.",
                    agent: "Claude",
                    projectPath: "/tmp/episode-active"
                )
            ]
        )

        let suggestions = SuggestionEngine.make(
            scan: scan,
            manuals: [],
            reports: [codexReport],
            ranking: [],
            now: now
        )
        XCTAssertEqual(suggestions.count, 2)
        XCTAssertEqual(suggestions[0].origin, "studio-review")
        XCTAssertEqual(suggestions[0].projectName, "Montage Lab · T02")
        XCTAssertEqual(suggestions[0].studioReviewState, .todo)
        XCTAssertEqual(suggestions[0].recommendedAccountID, "chatgpt-codex")

        let opportunities = OpportunityEngine.detect(
            reports: [codexReport],
            validities: [],
            suggestions: suggestions,
            expiryWarningDays: 5,
            now: now
        )
        XCTAssertEqual(opportunities.count, 1)
        XCTAssertEqual(opportunities[0].suggestion?.id, "studio-review:montage-lab:T02")

        let actions = UsageActionEngine.actions(
            accounts: [codexReport],
            pools: [],
            opportunities: opportunities,
            expiryWarningDays: 5,
            now: now
        )
        XCTAssertEqual(actions.first?.taskTitle, "Mesurer la latence des exports")

        let afterDismiss = SuggestionEngine.make(
            scan: scan,
            manuals: [],
            reports: [codexReport],
            ranking: [],
            dismissedIDs: ["studio-review:montage-lab:T02"],
            now: now
        )
        XCTAssertEqual(afterDismiss.map(\.id), ["studio-review:episode-active:A01"])
    }
}
