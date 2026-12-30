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
    private(set) var lastRefreshAt: Date?
    var statusMessage: String?
    var launchDraft: LaunchDraft?
    var quickEditTarget: QuickEditTarget?
    var dashboardSelection: SidebarSelection = .tab(.overview)
    var overviewFilter: OverviewFilter = .all
    var searchFocusTrigger = 0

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
            DockVisibilityCoordinator.shared.setAllowed(self.state.settings.showInDockWhenOpen)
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
            self.lastRefreshAt = Date()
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
            DockVisibilityCoordinator.shared.setAllowed(self.state.settings.showInDockWhenOpen)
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

    func upsertOpenAIOrg(_ org: OpenAIOrgConfig) {
        Task {
            self.state = await engine.upsertOpenAIOrg(org)
            self.secretOrigins = await engine.secretOrigins()
            self.statusMessage = "Organisation OpenAI « \(org.displayName) » enregistrée."
        }
    }

    func deleteOpenAIOrg(id: String) {
        Task {
            self.state = await engine.deleteOpenAIOrg(id: id)
            self.secretOrigins = await engine.secretOrigins()
            self.statusMessage = "Organisation OpenAI « \(id) » retirée."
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

    func assignLocalEnvKeys(candidateIDs: [String], toOrgID: String?) {
        guard !candidateIDs.isEmpty else { return }
        Task {
            self.state = await engine.assignLocalEnvKeys(candidateIDs: candidateIDs, toOrgID: toOrgID)
            if let toOrgID, !toOrgID.isEmpty {
                self.statusMessage = "\(candidateIDs.count) clé\(candidateIDs.count > 1 ? "s" : "") locale\(candidateIDs.count > 1 ? "s" : "") rattachée\(candidateIDs.count > 1 ? "s" : "") à « \(toOrgID) »."
            }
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

    func deleteTask(_ id: String) {
        Task {
            self.state = await engine.deleteTask(id: id)
            self.statusMessage = "Tâche retirée de la file mode passif."
        }
    }

    func updateTask(
        id: String,
        title: String,
        details: String,
        category: SuggestionCategory,
        projectPath: String?,
        effort: Effort,
        isPassive: Bool,
        autoLaunch: Bool,
        priority: TaskPriority,
        affinity: AccountAffinity
    ) {
        Task {
            self.state = await engine.updateTask(
                id: id,
                title: title,
                details: details,
                category: category,
                projectPath: projectPath,
                effort: effort,
                isPassive: isPassive,
                autoLaunch: autoLaunch,
                priority: priority,
                affinity: affinity
            )
            self.statusMessage = "Tâche « \(title) » mise à jour."
        }
    }

    func dismissSuggestion(_ id: String) {
        mutate { settings in
            if !settings.dismissedSuggestionIDs.contains(id) {
                settings.dismissedSuggestionIDs.append(id)
            }
        }
    }

    func restoreDismissedSuggestions() {
        mutate { settings in
            settings.dismissedSuggestionIDs.removeAll()
        }
        statusMessage = "Suggestions ignorées réaffichées."
    }

    func editTarget(for account: AccountReport) -> QuickEditTarget? {
        switch account.provider {
        case .claudeProfile: return .anthropicProfile(account.accountID)
        case .chatgptCodex:
            let matched = state.settings.effectiveOpenAIOrgs.first(where: {
                $0.linkedAccountID == account.accountID || $0.id == account.accountID
            })
            let orgID = matched?.id ?? OpenAIOrgConfig.suggestedOrgID(forChatGPTAccountID: account.accountID)
            return .openaiOrg(orgID: orgID, linkedAccountID: account.accountID)
        case .geminiOpenClaw: return .openClaw
        case .geminiAPI: return .geminiAPI
        case .mammouth: return .mammouth
        default: return nil
        }
    }

    func selectSidebar(_ next: SidebarSelection) {
        overviewFilter = .all
        dashboardSelection = next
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
        let isDuetOpp = opp.windowLabel.localizedCaseInsensitiveContains("duet")
            || opp.accountName.localizedCaseInsensitiveContains("duet")
        if isDuetOpp, let acc = state.allAccounts.first(where: { $0.accountID == opp.accountID }) {
            openClaudeDuet(for: acc)
            return
        }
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

@MainActor
final class DockVisibilityCoordinator {
    static let shared = DockVisibilityCoordinator()

    private var allowRegularPolicy = true
    private var observersInstalled = false

    private init() {}

    func installObserversIfNeeded() {
        guard !observersInstalled else { return }
        observersInstalled = true
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didBecomeKeyNotification,
            NSWindow.didBecomeMainNotification,
            NSWindow.willCloseNotification,
            NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification
        ]
        for name in names {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let closingWindow = (name == NSWindow.willCloseNotification) ? (note.object as? NSWindow) : nil
                Task { @MainActor in
                    self?.evaluate(excluding: closingWindow)
                }
            }
        }
    }

    func setAllowed(_ allowed: Bool) {
        allowRegularPolicy = allowed
        evaluate(excluding: nil)
    }

    func evaluate(excluding closingWindow: NSWindow? = nil) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let hasOpenPrimaryWindow = allowRegularPolicy && NSApp.windows.contains { win in
            guard win !== closingWindow, win.isVisible else { return false }
            let cls = NSStringFromClass(type(of: win))
            if cls.contains("MenuBar") || cls.contains("StatusBar") || cls.contains("Popover") {
                return false
            }
            return win.title == "AIM" || win.title == "Réglages AIM"
        }
        let target: NSApplication.ActivationPolicy = hasOpenPrimaryWindow ? .regular : .accessory
        if NSApp.activationPolicy() != target {
            NSApp.setActivationPolicy(target)
        }
    }
}

final class AIMAppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var onOpenDashboard: (() -> Void)?
    private var hasOpenedInitialWindow = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.bundleURL.pathExtension == "app" {
            UNUserNotificationCenter.current().delegate = self
            Task { @MainActor in
                DockVisibilityCoordinator.shared.installObserversIfNeeded()
                await AppUpdater.shared.run(install: false)
            }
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
                    win.isReleasedWhenClosed = false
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
                let selections: [(String, SidebarSelection)] = [
                    ("overview", .tab(.overview)),
                    ("anthropic", .provider(.anthropic)),
                    ("history", .tab(.history))
                ]
                for (name, selection) in selections {
                    for (schemeName, scheme, appearance) in [
                        ("dark", ColorScheme.dark, NSAppearance.Name.darkAqua),
                        ("light", ColorScheme.light, NSAppearance.Name.aqua)
                    ] {
                        demoModel.dashboardSelection = selection
                        let view = DashboardView(model: demoModel).environment(\.colorScheme, scheme)
                        let hosting = NSHostingView(rootView: view)
                        let size = NSSize(width: 1280, height: 900)
                        hosting.frame = NSRect(origin: .zero, size: size)
                        let win = NSWindow(
                            contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size),
                            styleMask: [.borderless],
                            backing: .buffered,
                            defer: false
                        )
                        win.isReleasedWhenClosed = false
                        win.appearance = NSAppearance(named: appearance)
                        win.contentView = hosting
                        win.layoutIfNeeded()
                        hosting.layoutSubtreeIfNeeded()
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
                            hosting.cacheDisplay(in: hosting.bounds, to: rep)
                            if let png = rep.representation(using: .png, properties: [:]) {
                                let path = (outDir as NSString).appendingPathComponent("dashboard_\(name)_\(schemeName).png")
                                try? png.write(to: URL(fileURLWithPath: path))
                            }
                        }
                        win.close()
                    }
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

    @MainActor
    func toggleDashboard() {
        let primaryWindow = NSApp.windows.first { win in
            let cls = NSStringFromClass(type(of: win))
            guard !cls.contains("MenuBar"), !cls.contains("StatusBar") else { return false }
            return win.title == "AIM"
        }
        if NSApp.isActive, let win = primaryWindow, win.isVisible, !win.isMiniaturized {
            win.orderOut(nil)
            DockVisibilityCoordinator.shared.evaluate(excluding: win)
        } else {
            NSApp.unhide(nil)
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
                        activateAndOpenDashboard()
                    }
                    GlobalHotkeyManager.shared.configure(enabled: model.state.settings.globalHotkeyEnabled) {
                        delegate.toggleDashboard()
                    }
                }
        }
        .menuBarExtraStyle(.window)

        Window("AIM", id: "dashboard") {
            DashboardView(model: model)
                .onAppear {
                    DockVisibilityCoordinator.shared.evaluate()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Réglages…") {
                    activateAndOpenSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("Navigation") {
                Button("Vue d'ensemble") {
                    model.selectSidebar(.tab(.overview))
                    activateAndOpenDashboard()
                }
                .keyboardShortcut("1", modifiers: .command)

                Button("Clés & Crédits API") {
                    model.selectSidebar(.tab(.apiKeys))
                    activateAndOpenDashboard()
                }
                .keyboardShortcut("2", modifiers: .command)

                Button("Échéances") {
                    model.selectSidebar(.tab(.validities))
                    activateAndOpenDashboard()
                }
                .keyboardShortcut("3", modifiers: .command)

                Button("Mode passif") {
                    model.selectSidebar(.tab(.projects))
                    activateAndOpenDashboard()
                }
                .keyboardShortcut("4", modifiers: .command)

                Button("Historique") {
                    model.selectSidebar(.tab(.history))
                    activateAndOpenDashboard()
                }
                .keyboardShortcut("5", modifiers: .command)

                Button("Diagnostic") {
                    model.selectSidebar(.tab(.diagnostics))
                    activateAndOpenDashboard()
                }
                .keyboardShortcut("6", modifiers: .command)

                Divider()

                Button("Rechercher / Filtrer") {
                    if model.dashboardSelection != .tab(.apiKeys) && model.dashboardSelection != .tab(.projects) {
                        model.selectSidebar(.tab(.apiKeys))
                    }
                    model.searchFocusTrigger &+= 1
                    activateAndOpenDashboard()
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("Actualiser tous les quotas") {
                    model.refresh()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.isRefreshing)
            }
        }

        Window("Réglages AIM", id: "settings") {
            SettingsView(model: model)
                .onAppear {
                    DockVisibilityCoordinator.shared.evaluate()
                }
        }
        .defaultSize(width: 780, height: 660)
    }

    private func activateAndOpenDashboard() {
        NSApp.unhide(nil)
        openWindow(id: "dashboard")
        DispatchQueue.main.async {
            DockVisibilityCoordinator.shared.evaluate()
            if let win = NSApp.windows.first(where: { $0.title == "AIM" }) {
                win.deminiaturize(nil)
                win.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func activateAndOpenSettings() {
        NSApp.unhide(nil)
        openWindow(id: "settings")
        DispatchQueue.main.async {
            DockVisibilityCoordinator.shared.evaluate()
            if let win = NSApp.windows.first(where: { $0.title == "Réglages AIM" }) {
                win.deminiaturize(nil)
                win.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
