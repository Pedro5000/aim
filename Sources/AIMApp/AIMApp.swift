import SwiftUI
import AppKit
import Observation
import UserNotifications
import AIMCore

struct LaunchDraft: Identifiable {
    var id = UUID()
    var suggestion: Suggestion?
    var accountID: String
    var title: String
    var detail: String
    var projectPath: String?
    var prompt: String
    var summary: String
}

enum NotificationManager {
    private static var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    static func requestAuthorizationIfNeeded() {
        guard isBundledApp else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func send(opportunities: [PassiveOpportunity]) {
        guard isBundledApp, !opportunities.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        for opp in opportunities {
            let content = UNMutableNotificationContent()
            content.title = "AIM · \(opp.accountName)"
            if let sug = opp.suggestion {
                content.subtitle = opp.headline
                content.body = "Mode passif suggéré : \(sug.title)"
            } else {
                content.body = opp.headline
            }
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: "aim.\(opp.notificationKey)",
                content: content,
                trigger: nil
            )
            center.add(request)
        }
    }

    static func sendAutopilotLaunched(candidate: AutopilotCandidate, succeeded: Bool, summary: String) {
        guard isBundledApp else { return }
        let content = UNMutableNotificationContent()
        content.title = succeeded
            ? "AIM Auto-pilote · \(candidate.account.displayName)"
            : "AIM Auto-pilote · Échec (\(candidate.account.displayName))"
        content.subtitle = "\(candidate.task.title)"
        content.body = succeeded
            ? "\(AIMFormat.percent(candidate.remainingPercent)) avant reset · lancé dans un onglet iTerm2 Hotkey."
            : summary
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "aim.autopilot.\(candidate.cycleKey)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}

@MainActor
@Observable
final class AppModel {
    var state: DashboardState
    var isRefreshing = false
    var statusMessage: String?
    var launchDraft: LaunchDraft?

    // Passive task composer state
    var draftTitle = ""
    var draftDetail = ""
    var draftCategory: SuggestionCategory = .improvements
    var draftProjectPath: String? = nil
    var draftEffort: Effort = .medium
    var draftPriority: TaskPriority = .normal
    var draftAffinity: AccountAffinity = .auto
    var draftIsPassive = true
    var draftAutoLaunch = false

    var secretOrigins: [SecretAccount: SecretOrigin] = [:]

    let engine: AIMEngine
    private var refreshTimer: Timer?

    init(engine: AIMEngine = AIMEngine()) {
        self.engine = engine
        self.state = DashboardState(
            generatedAt: Date(),
            usingDemoData: false,
            demoIsFallback: false,
            settings: .default,
            activeAccounts: [],
            silentAccounts: [],
            activeSections: [],
            ranking: [],
            validities: [],
            opportunities: [],
            discoveredProjects: [],
            suggestions: [],
            diagnostics: [],
            startupWarning: nil
        )
        Task {
            self.state = await engine.preview()
            self.secretOrigins = await engine.secretOrigins()
            if self.state.settings.enableOpportunityNotifications {
                NotificationManager.requestAuthorizationIfNeeded()
            }
            GlobalHotkeyManager.shared.setEnabled(self.state.settings.globalHotkeyEnabled)
            self.restartTimer()
            self.refresh()
        }
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task {
            let next = await engine.refresh()
            self.state = next
            self.secretOrigins = await engine.secretOrigins()
            self.isRefreshing = false
            let toNotify = await engine.drainNewNotifiableOpportunities(from: next)
            NotificationManager.send(opportunities: toNotify)
            await self.runAutopilotIfNeeded(state: next)
        }
    }

    private func runAutopilotIfNeeded(state: DashboardState) async {
        let candidates = await engine.pendingAutopilotCandidates(from: state)
        guard !candidates.isEmpty else { return }
        for candidate in candidates {
            let runID = UUID().uuidString
            guard let plan = await engine.autopilotLaunchPlan(for: candidate, runID: runID) else { continue }
            let execResult = await SessionExecutor.executeWithResult(plan)
            let record = AutopilotRunRecord(
                id: runID,
                cycleKey: candidate.cycleKey,
                launchedAt: Date(),
                accountID: candidate.account.accountID,
                accountName: candidate.account.displayName,
                windowLabel: candidate.window.label,
                remainingPercent: candidate.remainingPercent,
                hoursUntilReset: candidate.hoursUntilReset,
                taskID: candidate.task.id,
                taskTitle: candidate.task.title,
                projectPath: candidate.task.projectPath,
                promptFilePath: plan.promptFilePath,
                succeeded: execResult.succeeded,
                summary: execResult.message
            )
            self.state = await engine.recordAutopilotRun(record)
            self.statusMessage = execResult.succeeded
                ? "Auto-pilote : « \(candidate.task.title) » lancé sur \(candidate.account.displayName)."
                : execResult.message
            NotificationManager.sendAutopilotLaunched(candidate: candidate, succeeded: execResult.succeeded, summary: execResult.message)
        }
    }

    func mutate(_ body: @escaping @Sendable (inout AppSettings) -> Void) {
        Task {
            self.state = await engine.updateSettings(body)
            self.secretOrigins = await engine.secretOrigins()
        }
    }

    func restartTimer() {
        refreshTimer?.invalidate()
        let minutes = max(2, state.settings.refreshMinutes)
        refreshTimer = Timer.scheduledTimer(withTimeInterval: Double(minutes) * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    func adjustBudget(accountID: String, provider: ProviderKind, delta: Double) {
        Task {
            self.state = await engine.adjustBudget(accountID: accountID, provider: provider, delta: delta)
        }
    }

    func updatePoolCredits(
        orgID: String,
        grantedUSD: Double?,
        remainingUSD: Double?,
        purchasedUSD: Double?,
        dateGranted: Date?,
        expiresAt: Date?
    ) {
        Task {
            self.state = await engine.updatePoolCredits(
                orgID: orgID,
                grantedUSD: grantedUSD,
                remainingUSD: remainingUSD,
                purchasedUSD: purchasedUSD,
                dateGranted: dateGranted,
                expiresAt: expiresAt
            )
            self.statusMessage = "Crédits API enregistrés et export agent mis à jour."
        }
    }

    func upsertAPIKey(_ record: APIKeyRecord) {
        Task {
            self.state = await engine.upsertAPIKey(record)
            self.statusMessage = "Clé « \(record.name) » enregistrée (seul l'indice masqué est conservé)."
        }
    }

    func deleteAPIKey(id: String) {
        Task {
            self.state = await engine.deleteAPIKey(id: id)
        }
    }

    func assignLocalEnvKey(candidateID: String, toOrgID: String?) {
        Task {
            self.state = await engine.assignLocalEnvKey(candidateID: candidateID, toOrgID: toOrgID)
        }
    }

    func copyAgentExportPath() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(state.agentExportPath, forType: .string)
        statusMessage = "Chemin JSON agent copié : \(state.agentExportPath)"
    }

    func copyAgentSummary() {
        let md = AgentSnapshotExporter.markdownSummary(from: state)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(md, forType: .string)
        statusMessage = "Résumé des clés & crédits copié pour un agent."
    }

    func revealAgentExportInFinder() {
        let url = URL(fileURLWithPath: state.agentExportPath)
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            let dir = url.deletingLastPathComponent()
            NSWorkspace.shared.open(dir)
        }
    }

    func saveSecret(_ account: SecretAccount, value: String) async -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Clé vide." }
        do {
            try await engine.saveSecret(account, value: trimmed)
            self.secretOrigins = await engine.secretOrigins()
            refresh()
            return "\(account.title) enregistrée dans le trousseau macOS."
        } catch {
            return error.localizedDescription
        }
    }

    func clearSecret(_ account: SecretAccount) async -> String {
        do {
            try await engine.saveSecret(account, value: nil)
            self.secretOrigins = await engine.secretOrigins()
            refresh()
            return "\(account.title) supprimée du trousseau."
        } catch {
            return error.localizedDescription
        }
    }

    func testSecret(_ account: SecretAccount) async -> String {
        await engine.testSecret(account)
    }

    func testProbe(_ command: String) async -> String {
        await engine.testProbe(command)
    }

    func addRoot(_ path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutate { settings in
            if !settings.projectRoots.contains(trimmed) {
                settings.projectRoots.append(trimmed)
            }
        }
        refresh()
    }

    func removeRoot(_ path: String) {
        mutate { settings in
            settings.projectRoots.removeAll { $0 == path }
        }
        refresh()
    }

    func addOffer(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutate { settings in
            settings.customOffers.append(CustomOffer(name: trimmed))
        }
    }

    func removeOffer(_ id: String) {
        mutate { settings in
            settings.customOffers.removeAll { $0.id == id }
        }
    }

    func addDraftTask() {
        let title = draftTitle
        let detail = draftDetail
        let cat = draftCategory
        let path = draftProjectPath
        let eff = draftEffort
        let passive = draftIsPassive || draftAutoLaunch
        let auto = draftAutoLaunch
        let prio = draftPriority
        let aff = draftAffinity
        draftTitle = ""
        draftDetail = ""
        Task {
            self.state = await engine.addTask(
                title: title,
                details: detail,
                category: cat,
                projectPath: path,
                effort: eff,
                isPassive: passive,
                autoLaunch: auto,
                priority: prio,
                affinity: aff
            )
            self.statusMessage = auto
                ? "Ajouté en file Auto-pilote : « \(title) »."
                : "Ajouté à la file mode passif : « \(title) »."
        }
    }

    func toggleTaskAutoLaunch(id: String, enabled: Bool) {
        Task {
            self.state = await engine.toggleTaskAutoLaunch(id: id, enabled: enabled)
            self.statusMessage = enabled
                ? "Tâche armée pour l'auto-pilote anti-gâchis."
                : "Auto-lancement désactivé pour cette tâche."
        }
    }

    func testAutopilotTask(_ suggestion: Suggestion) {
        Task {
            guard let built = await engine.testAutopilotPlan(
                taskID: suggestion.id,
                preferredAccountID: suggestion.recommendedAccountID
            ) else {
                self.statusMessage = "Aucun compte CLI actif compatible pour lancer cette tâche."
                return
            }
            let result = await SessionExecutor.executeWithResult(built.plan)
            let record = AutopilotRunRecord(
                cycleKey: built.candidate.cycleKey,
                launchedAt: Date(),
                accountID: built.candidate.account.accountID,
                accountName: built.candidate.account.displayName,
                windowLabel: built.candidate.window.label,
                remainingPercent: built.candidate.remainingPercent,
                hoursUntilReset: built.candidate.hoursUntilReset,
                taskID: built.candidate.task.id,
                taskTitle: built.candidate.task.title,
                projectPath: built.candidate.task.projectPath,
                promptFilePath: built.plan.promptFilePath,
                succeeded: result.succeeded,
                summary: result.message
            )
            self.state = await engine.recordAutopilotRun(record)
            self.statusMessage = result.message
        }
    }

    func quickAddPassiveIdea(_ title: String) {
        Task {
            self.state = await engine.addTask(
                title: title,
                details: "Capturée rapidement depuis la barre des menus.",
                category: .improvements,
                projectPath: nil,
                effort: .medium,
                isPassive: true,
                priority: .high,
                affinity: .auto
            )
        }
    }

    func promoteSuggestionToPassive(_ suggestion: Suggestion) {
        Task {
            self.state = await engine.addTask(
                title: suggestion.title,
                details: suggestion.detail,
                category: suggestion.category,
                projectPath: suggestion.projectPath,
                effort: suggestion.effort,
                isPassive: true,
                priority: .high,
                affinity: suggestion.affinity
            )
            self.statusMessage = "Épinglé en file mode passif prioritaire : « \(suggestion.title) »."
        }
    }

    func markDone(_ id: String) {
        Task {
            self.state = await engine.setTaskDone(id: id)
        }
    }

    func openClaudeDuet(for account: AccountReport) {
        let appPath = "/Applications/Claude Duet.app"
        if FileManager.default.fileExists(atPath: appPath) {
            NSWorkspace.shared.open(URL(fileURLWithPath: appPath))
            statusMessage = "Claude Duet ouvert (compte \(account.displayName))."
        } else if let url = URL(string: "https://claude.ai/new") {
            NSWorkspace.shared.open(url)
            statusMessage = "claude.ai ouvert pour Claude Duet (\(account.displayName))."
        }
    }

    /// Launches the account's CLI (in an iTerm2 Hotkey tab / Terminal) or web URL in one click
    /// without opening the prompt-crafting sheet or touching the clipboard.
    func launchDirectly(accountID: String) {
        Task {
            guard var plan = await engine.launchPlan(
                suggestion: nil,
                accountID: accountID,
                freeformTitle: "",
                freeformDetail: "",
                projectPath: nil
            ) else { return }
            plan.copiesPrompt = false
            self.statusMessage = await SessionExecutor.execute(plan)
        }
    }

    func launchOpportunity(_ opp: PassiveOpportunity) {
        if let suggestion = opp.suggestion {
            prepareLaunch(suggestion: suggestion, accountID: opp.accountID)
        } else {
            launchDirectly(accountID: opp.accountID)
        }
    }

    func prepareLaunch(suggestion: Suggestion?, accountID: String?) {
        let chosen = accountID
            ?? suggestion?.recommendedAccountID
            ?? state.activeAccounts.first?.accountID
            ?? state.allAccounts.first?.accountID
        guard let chosen else { return }
        let title = suggestion?.title ?? (draftTitle.isEmpty ? "Session libre" : draftTitle)
        let detail = suggestion?.detail ?? draftDetail
        let path = suggestion?.projectPath ?? draftProjectPath

        Task {
            guard let plan = await engine.launchPlan(
                suggestion: suggestion,
                accountID: chosen,
                freeformTitle: title,
                freeformDetail: detail,
                projectPath: path
            ) else { return }
            self.launchDraft = LaunchDraft(
                suggestion: suggestion,
                accountID: chosen,
                title: title,
                detail: detail,
                projectPath: path,
                prompt: plan.prompt,
                summary: plan.summary
            )
        }
    }

    func prepareFreeformLaunch() {
        let preferred = state.ranking.first?.accountIDs.first ?? state.activeAccounts.first?.accountID
        prepareLaunch(suggestion: nil, accountID: preferred)
    }

    func recraft(_ draft: LaunchDraft) async -> LaunchDraft {
        var next = draft
        if let plan = await engine.launchPlan(
            suggestion: draft.suggestion,
            accountID: draft.accountID,
            freeformTitle: draft.title,
            freeformDetail: draft.detail,
            projectPath: draft.projectPath
        ) {
            next.prompt = plan.prompt
            next.summary = plan.summary
        }
        return next
    }

    func launch(_ draft: LaunchDraft) {
        launchDraft = nil
        Task {
            guard let plan = await engine.launchPlan(
                suggestion: draft.suggestion,
                accountID: draft.accountID,
                freeformTitle: draft.title,
                freeformDetail: draft.detail,
                projectPath: draft.projectPath,
                promptOverride: draft.prompt
            ) else { return }
            self.statusMessage = await SessionExecutor.execute(plan)
        }
    }
}

enum SessionExecutor {
    @MainActor
    static func execute(_ plan: LaunchPlan) async -> String {
        await executeWithResult(plan).message
    }

    @MainActor
    static func executeWithResult(_ plan: LaunchPlan) async -> (succeeded: Bool, message: String) {
        if plan.copiesPrompt {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(plan.prompt, forType: .string)
        }

        if let appPath = plan.openAppPath, FileManager.default.fileExists(atPath: appPath) {
            NSWorkspace.shared.open(URL(fileURLWithPath: appPath))
            return (true, "Brief copié et \((appPath as NSString).lastPathComponent) ouvert.")
        }

        if let urlString = plan.openURL, let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
            return (true, "Brief copié et \(url.host ?? "page") ouvert dans le navigateur.")
        }

        guard let shell = plan.shellCommand else {
            return (true, "Brief copié dans le presse-papiers.")
        }

        let isAutopilot = plan.promptFilePath != nil
        let runner = ProcessCommandRunner()
        switch plan.terminal {
        case .terminal, .iterm2:
            guard let script = plan.appleScript else { return (false, "Script de lancement indisponible.") }
            let result = await runner.run(executable: "/usr/bin/osascript", arguments: ["-e", script], timeout: 10, currentDirectory: nil)
            if result.succeeded {
                let msg = isAutopilot
                    ? "Auto-pilote : onglet \(plan.terminal.title) ouvert avec le brief envoyé automatiquement."
                    : "Session ouverte dans \(plan.terminal.title). Brief prêt dans le presse-papiers (Cmd+V)."
                return (true, msg)
            }
            let detail = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if detail.contains("-1743") || detail.lowercased().contains("not authorized") {
                return (false, "Autorisation Automation requise pour \(plan.terminal.title) (Réglages Système → Confidentialité → Automatisation).")
            }
            return (false, "Lancement \(plan.terminal.title) échoué : \(detail.isEmpty ? "code \(result.exitCode)" : detail)")

        case .ghostty:
            let result = await runner.run(executable: "/usr/bin/open", arguments: SessionLauncher.ghosttyArguments(shell: shell), timeout: 10, currentDirectory: nil)
            let msg = isAutopilot
                ? "Auto-pilote : session Ghostty lancée avec le brief envoyé automatiquement."
                : "Session ouverte dans Ghostty. Brief prêt dans le presse-papiers (Cmd+V)."
            return result.succeeded
                ? (true, msg)
                : (false, "Lancement Ghostty impossible (code \(result.exitCode)).")
        }
    }
}

final class AIMAppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var onOpenDashboard: (() -> Void)?
    private var hasOpenedInitialWindow = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().delegate = self
        }
        #if DEBUG
        if let idx = CommandLine.arguments.firstIndex(of: "--snapshot-popover"),
           CommandLine.arguments.indices.contains(idx + 1) {
            let outDir = CommandLine.arguments[idx + 1]
            Task { @MainActor in
                let engine = AIMEngine(store: MemoryStore(), secrets: MemorySecretStore())
                let demoModel = AppModel(engine: engine)
                var settings = AppSettings.default
                settings.demoMode = true
                demoModel.state = await engine.updateSettings { $0.demoMode = true }
                for tab in PopoverTab.allCases {
                    let view = MenuBarPopoverView(model: demoModel, initialTab: tab)
                        .environment(\.colorScheme, .dark)
                    let hosting = NSHostingView(rootView: view)
                    let size = NSSize(width: 432, height: 560)
                    hosting.frame = NSRect(origin: .zero, size: size)
                    let win = NSWindow(
                        contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size),
                        styleMask: [.borderless],
                        backing: .buffered,
                        defer: false
                    )
                    win.appearance = NSAppearance(named: .darkAqua)
                    win.contentView = hosting
                    win.layoutIfNeeded()
                    hosting.layoutSubtreeIfNeeded()
                    if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
                        hosting.cacheDisplay(in: hosting.bounds, to: rep)
                        if let png = rep.representation(using: .png, properties: [:]) {
                            let path = (outDir as NSString).appendingPathComponent("popover_\(tab.rawValue).png")
                            try? png.write(to: URL(fileURLWithPath: path))
                        }
                    }
                    win.close()
                }
                NSApp.terminate(nil)
            }
        }
        #endif
    }

    func registerOpenDashboard(_ action: @escaping () -> Void) {
        onOpenDashboard = action
        if !hasOpenedInitialWindow && !CommandLine.arguments.contains("--background") {
            hasOpenedInitialWindow = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                action()
            }
        }
    }

    func toggleDashboard() {
        let dashboardVisible = NSApp.isActive && NSApp.windows.contains { win in
            win.isVisible && !win.isMiniaturized && win.title == "AIM"
        }
        if dashboardVisible {
            NSApp.hide(nil)
        } else {
            onOpenDashboard?()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { onOpenDashboard?() }
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async { [weak self] in
            self?.onOpenDashboard?()
        }
        completionHandler()
    }
}

@main
struct AIMApp: App {
    @NSApplicationDelegateAdaptor(AIMAppDelegate.self) private var delegate
    @State private var model = AppModel()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(model: model)
        } label: {
            MenuBarLabelView(model: model)
                .onAppear {
                    delegate.registerOpenDashboard {
                        openWindow(id: "dashboard")
                        NSApp.activate(ignoringOtherApps: true)
                    }
                    GlobalHotkeyManager.shared.configure(enabled: model.state.settings.globalHotkeyEnabled) {
                        delegate.toggleDashboard()
                    }
                }
        }
        .menuBarExtraStyle(.window)

        Window("AIM", id: "dashboard") {
            DashboardView(model: model)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1220, height: 820)

        Window("Réglages AIM", id: "settings") {
            SettingsView(model: model)
        }
        .defaultSize(width: 720, height: 680)
        .windowResizability(.contentSize)
    }
}
