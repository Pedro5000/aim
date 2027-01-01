import SwiftUI
import AIMCore

struct ProjectsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow

    @State private var searchQuery = ""
    @State private var selectedRepoFilter: String = ""
    @State private var editingTask: Suggestion?
    @State private var pendingDeleteTask: Suggestion?
    @State private var collapsedCategories: Set<SuggestionCategory> = []
    @FocusState private var isSearchFocused: Bool

    private var manualItems: [Suggestion] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return model.state.suggestions.filter { item in
            guard item.origin == "manual" else { return false }
            if !selectedRepoFilter.isEmpty && item.projectPath != selectedRepoFilter { return false }
            guard !q.isEmpty else { return true }
            return item.title.lowercased().contains(q)
                || item.detail.lowercased().contains(q)
                || (item.projectName?.lowercased().contains(q) ?? false)
        }
    }

    private var studioReviewItems: [Suggestion] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return model.state.suggestions.filter { item in
            guard item.origin == "studio-review" else { return false }
            if !selectedRepoFilter.isEmpty && item.projectPath != selectedRepoFilter { return false }
            guard !q.isEmpty else { return true }
            return item.title.lowercased().contains(q)
                || item.detail.lowercased().contains(q)
                || (item.projectName?.lowercased().contains(q) ?? false)
        }
    }

    private var scannedItems: [Suggestion] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return model.state.suggestions.filter { item in
            guard item.origin != "manual" && item.origin != "studio-review" else { return false }
            if !selectedRepoFilter.isEmpty && item.projectPath != selectedRepoFilter { return false }
            guard !q.isEmpty else { return true }
            return item.title.lowercased().contains(q)
                || item.detail.lowercased().contains(q)
                || (item.projectName?.lowercased().contains(q) ?? false)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                autopilotStatusCard

                if !model.state.opportunities.isEmpty {
                    OpportunityBannerStrip(opportunities: model.state.opportunities) { opp in
                        model.launchOpportunity(opp)
                    }
                }

                composerCard

                filterBar

                // Manual passive queue first
                if !manualItems.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitleRow(title: "File mode passif (tes notes)", trailing: "\(manualItems.count)")
                        LazyVStack(spacing: 10) {
                            ForEach(manualItems) { item in
                                suggestionRow(item, isManual: true)
                            }
                        }
                    }
                }

                // Read-only Studio Review tasks (`a_faire` and `a_l_arret`)
                if !studioReviewItems.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitleRow(
                            title: "Chantiers Studio Review (à faire & à l'arrêt)",
                            trailing: "\(studioReviewItems.count)"
                        )
                        LazyVStack(spacing: 10) {
                            ForEach(studioReviewItems) { item in
                                suggestionRow(item, isManual: false)
                            }
                        }
                    }
                }

                if !model.state.autopilotRuns.isEmpty {
                    autopilotHistorySection
                }

                // Scanned project suggestions grouped by collapsible category
                let allEmpty = model.state.suggestions.isEmpty
                if allEmpty {
                    SurfaceCard(padding: 24) {
                        VStack(spacing: 8) {
                            Image(systemName: "bolt.badge.clock")
                                .font(.system(size: 24))
                                .foregroundStyle(.secondary)
                            Text("Aucune tâche passive en attente")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Note ici (ou depuis la barre des menus) les projets à améliorer ou développer en mode passif. AIM les associera automatiquement aux quotas sur le point d'expirer ou de se réinitialiser.")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else if !scannedItems.isEmpty {
                    ForEach(SuggestionCategory.allCases, id: \.self) { category in
                        let items = scannedItems.filter { $0.category == category }
                        if !items.isEmpty {
                            let isExpanded = !collapsedCategories.contains(category)
                            VStack(alignment: .leading, spacing: 10) {
                                Button {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        if isExpanded {
                                            collapsedCategories.insert(category)
                                        } else {
                                            collapsedCategories.remove(category)
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 12)
                                        SectionTitleRow(
                                            title: "\(category.title) (détectés dans tes dépôts)",
                                            trailing: "\(items.count)"
                                        )
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if isExpanded {
                                    LazyVStack(spacing: 10) {
                                        ForEach(items) { item in
                                            suggestionRow(item, isManual: false)
                                        }
                                    }
                                }
                            }
                        }
                    }
                } else if manualItems.isEmpty && studioReviewItems.isEmpty && (!searchQuery.isEmpty || !selectedRepoFilter.isEmpty) {
                    SurfaceCard(padding: 20) {
                        HStack {
                            Text("Aucune tâche ne correspond à ce filtre.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Réinitialiser le filtre") {
                                searchQuery = ""
                                selectedRepoFilter = ""
                            }
                            .buttonStyle(.aimGhost)
                            .controlSize(.small)
                        }
                    }
                }
            }
            .padding(20)
        }
        .onChange(of: model.searchFocusTrigger) {
            isSearchFocused = true
        }
        .sheet(item: $editingTask) { item in
            TaskEditorSheet(model: model, suggestion: item)
        }
        .confirmationDialog(
            "Supprimer la tâche « \(pendingDeleteTask?.title ?? "") » ?",
            isPresented: Binding(
                get: { pendingDeleteTask != nil },
                set: { if !$0 { pendingDeleteTask = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Supprimer", role: .destructive) {
                if let item = pendingDeleteTask {
                    model.deleteTask(item.id)
                }
                pendingDeleteTask = nil
            }
            Button("Annuler", role: .cancel) {
                pendingDeleteTask = nil
            }
        }
    }

    private var filterBar: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        let dismissedCount = model.state.settings.dismissedSuggestionIDs.count
        return HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("Filtrer notes, Studio Review & dépôts… (⌘F)", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($isSearchFocused)
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(t.inset))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
            .frame(maxWidth: 320)

            if !model.state.discoveredProjects.isEmpty {
                Picker("Dépôt", selection: $selectedRepoFilter) {
                    Text("Tous les dépôts (\(model.state.discoveredProjects.count))").tag("")
                    ForEach(model.state.discoveredProjects) { proj in
                        Text(proj.name).tag(proj.path)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(maxWidth: 210)
            }

            Spacer()

            if dismissedCount > 0 {
                Button("\(dismissedCount) ignorée\(dismissedCount > 1 ? "s" : "") · Réafficher") {
                    model.restoreDismissedSuggestions()
                }
                .buttonStyle(.aimGhost)
                .controlSize(.small)
            }
        }
    }

    private var autopilotStatusCard: some View {
        let cfg = model.state.settings.autopilot
        let armedCount = model.state.suggestions.filter { $0.origin == "manual" && $0.autoLaunch }.count
        let accent: Color? = cfg.enabled ? (armedCount > 0 ? AIMPalette.surplus : AIMPalette.warm) : nil

        return SurfaceCard(accent: accent, padding: 14) {
            HStack(spacing: 12) {
                Image(systemName: cfg.enabled ? "bolt.circle.fill" : "bolt.slash.circle")
                    .font(.system(size: 22))
                    .foregroundStyle(cfg.enabled ? (armedCount > 0 ? AIMPalette.surplus : AIMPalette.warm) : .secondary)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text("Auto-pilote anti-gâchis")
                            .font(.system(size: 13.5, weight: .semibold))
                        PillBadge(
                            text: cfg.enabled ? "Actif" : "En pause",
                            color: cfg.enabled ? AIMPalette.surplus : .secondary,
                            filled: cfg.enabled
                        )
                        PillBadge(
                            text: armedCount == 0 ? "Aucune tâche Auto" : "\(armedCount) tâche\(armedCount > 1 ? "s" : "") Auto",
                            color: armedCount > 0 ? AIMPalette.surplus : AIMPalette.warm
                        )
                    }
                    Text("Lance automatiquement les tâches cochées « Auto » dans un onglet iTerm2 Hotkey à ≤ \(Int(cfg.triggerHoursBeforeReset)) h du reset hebdo si ≥ \(Int(cfg.minimumRemainingPercent)) % restent inutilisés (max \(cfg.maxLaunchesPerCycle) / cycle).")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                Button {
                    NSApp.unhide(nil)
                    openWindow(id: "settings")
                    DispatchQueue.main.async {
                        DockVisibilityCoordinator.shared.evaluate()
                        NSApp.activate(ignoringOtherApps: true)
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(.aimGhost)
                .controlSize(.small)
                .help("Régler les seuils de l'auto-pilote")

                Toggle("", isOn: Binding(
                    get: { model.state.settings.autopilot.enabled },
                    set: { v in
                        model.mutate { $0.autopilot.enabled = v }
                        if v { NotificationManager.requestAuthorizationIfNeeded() }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
    }

    private var autopilotHistorySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitleRow(title: "Historique Auto-pilote", trailing: "\(model.state.autopilotRuns.count)")
            SurfaceCard(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(model.state.autopilotRuns.prefix(6).enumerated()), id: \.element.id) { idx, run in
                        if idx > 0 { Divider().opacity(0.4) }
                        HStack(spacing: 10) {
                            Image(systemName: run.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(run.succeeded ? AIMPalette.surplus : AIMPalette.critical)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(run.taskTitle)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                    PillBadge(text: run.accountName, color: AIMPalette.healthy)
                                    Text("\(AIMFormat.percent(run.remainingPercent)) avant reset")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                Text(run.summary)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(AIMFormat.relativeAge(from: run.launchedAt, now: Date()))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }

    private var composerCard: some View {
        SurfaceCard(padding: 15) {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitleRow(title: "Noter un projet ou une tâche pour le mode passif")

                HStack(spacing: 8) {
                    TextField("Ex. Refactorer les tests, améliorer le SEO du site…", text: $model.draftTitle)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { model.addDraftTask() }

                    Button("Ajouter en file") { model.addDraftTask() }
                        .buttonStyle(.aimProminent)
                        .disabled(model.draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button("Session libre…") { model.prepareFreeformLaunch() }
                        .buttonStyle(.aimGhost)
                }

                TextField("Précision ou consigne pour l'agent (facultatif)", text: $model.draftDetail)
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 12) {
                    Picker("Projet", selection: $model.draftProjectPath) {
                        Text("Projet libre").tag(String?.none)
                        ForEach(model.state.discoveredProjects) { proj in
                            Text(proj.name).tag(Optional(proj.path))
                        }
                    }
                    .frame(maxWidth: 195)

                    Picker("Affinité", selection: $model.draftAffinity) {
                        ForEach(AccountAffinity.allCases, id: \.self) { a in
                            Text(a.label).tag(a)
                        }
                    }
                    .frame(maxWidth: 165)

                    Picker("Priorité", selection: $model.draftPriority) {
                        ForEach(TaskPriority.allCases, id: \.self) { p in
                            Text(p.label).tag(p)
                        }
                    }
                    .frame(maxWidth: 125)

                    Picker("Effort", selection: $model.draftEffort) {
                        ForEach(Effort.allCases, id: \.self) { e in
                            Text(e.label).tag(e)
                        }
                    }
                    .frame(maxWidth: 145)

                    Spacer(minLength: 4)

                    Toggle("Passif", isOn: $model.draftIsPassive)
                        .toggleStyle(.checkbox)

                    Toggle("Auto", isOn: Binding(
                        get: { model.draftAutoLaunch },
                        set: { v in
                            model.draftAutoLaunch = v
                            if v { model.draftIsPassive = true }
                        }
                    ))
                    .toggleStyle(.checkbox)
                    .help("Autorise l'auto-pilote à lancer cette tâche automatiquement dans un onglet iTerm2 Hotkey quand un quota approche son reset.")
                }
                .controlSize(.small)
            }
        }
    }

    private func suggestionRow(_ item: Suggestion, isManual: Bool) -> some View {
        SurfaceCard(accent: item.priority == .high ? AIMPalette.warm : nil, padding: 13) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: item.isPassive ? "bolt.badge.clock" : item.category.symbolName)
                    .font(.system(size: 13))
                    .foregroundStyle(item.isPassive ? AIMPalette.surplus : AIMPalette.healthy)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill((item.isPassive ? AIMPalette.surplus : AIMPalette.healthy).opacity(0.12))
                    )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(item.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                        if let projName = item.projectName, (isManual || item.origin == "studio-review") {
                            PillBadge(text: projName, color: AIMPalette.consoleBlue)
                        }
                        if let srState = item.studioReviewState {
                            PillBadge(
                                text: srState.label,
                                color: srState == .todo ? AIMPalette.surplus : AIMPalette.warm
                            )
                        }
                        if item.priority == .high {
                            PillBadge(
                                text: item.origin == "studio-review" ? "Quota / prioritaire" : "Prioritaire",
                                color: AIMPalette.warm
                            )
                        }
                        if item.autoLaunch {
                            PillBadge(text: "Auto", color: AIMPalette.surplus, filled: true)
                        }
                        if item.isPassive && !isManual && item.origin != "studio-review" {
                            PillBadge(text: "Mode passif", color: AIMPalette.surplus)
                        }
                        if item.affinity != .auto {
                            PillBadge(text: item.affinity.label, color: AIMPalette.healthy)
                        }
                        if let lastAuto = item.lastAutoLaunchedAt {
                            PillBadge(text: "Auto-lancé \(AIMFormat.relativeAge(from: lastAuto, now: Date()))", color: AIMPalette.consoleBlue)
                        }
                    }
                    Text(item.detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        PillBadge(text: item.effort.label, color: .secondary)
                        Text(item.rationale)
                            .font(.system(size: 11))
                            .foregroundStyle(item.surplusPercent ?? 0 >= 15 ? AIMPalette.surplus : .secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 5) {
                    if isManual {
                        Button {
                            model.toggleTaskAutoLaunch(id: item.id, enabled: !item.autoLaunch)
                        } label: {
                            Label("Auto", systemImage: item.autoLaunch ? "bolt.fill" : "bolt")
                        }
                        .buttonStyle(.aimTinted)
                        .tint(item.autoLaunch ? AIMPalette.surplus : .secondary)
                        .controlSize(.small)
                        .help(item.autoLaunch ? "Désactiver l'auto-lancement" : "Autoriser l'auto-pilote sur cette tâche")

                        if item.autoLaunch {
                            Button {
                                model.testAutopilotTask(item)
                            } label: {
                                Image(systemName: "play.fill")
                            }
                            .buttonStyle(.aimTinted)
                            .tint(AIMPalette.surplus)
                            .controlSize(.small)
                            .help("Tester l'auto-pilote maintenant (ouvre l'onglet iTerm2 Hotkey et envoie le prompt)")
                        }

                        Button {
                            editingTask = item
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                        .help("Modifier cette tâche")

                        Button("Fait") { model.markDone(item.id) }
                            .buttonStyle(.aimGhost)
                            .controlSize(.small)

                        Button {
                            pendingDeleteTask = item
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                        .help("Supprimer cette tâche")
                    } else {
                        Button {
                            model.promoteSuggestionToPassive(item)
                        } label: {
                            Image(systemName: "pin")
                        }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                        .help("Épingler en file mode passif prioritaire")

                        Button {
                            model.dismissSuggestion(item.id)
                        } label: {
                            Image(systemName: "eye.slash")
                        }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                        .help("Ignorer cette suggestion scannée")
                    }

                    Button("Lancer…") {
                        model.prepareLaunch(suggestion: item, accountID: item.recommendedAccountID)
                    }
                    .buttonStyle(.aimProminent)
                    .controlSize(.small)
                }
            }
        }
    }
}

private struct TaskEditorSheet: View {
    var model: AppModel
    var suggestion: Suggestion
    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var detail: String = ""
    @State private var category: SuggestionCategory = .improvements
    @State private var projectPath: String? = nil
    @State private var effort: Effort = .medium
    @State private var priority: TaskPriority = .normal
    @State private var affinity: AccountAffinity = .auto
    @State private var isPassive: Bool = true
    @State private var autoLaunch: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Modifier la tâche passive")
                .font(.system(size: 16, weight: .semibold))

            VStack(alignment: .leading, spacing: 4) {
                Text("Titre").font(.system(size: 11)).foregroundStyle(.secondary)
                TextField("Titre de la tâche", text: $title)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Consignes / détails pour l'agent").font(.system(size: 11)).foregroundStyle(.secondary)
                TextEditor(text: $detail)
                    .font(.system(size: 12))
                    .frame(height: 90)
                    .padding(5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1))
            }

            HStack(spacing: 12) {
                Picker("Projet", selection: $projectPath) {
                    Text("Projet libre").tag(String?.none)
                    ForEach(model.state.discoveredProjects) { proj in
                        Text(proj.name).tag(Optional(proj.path))
                    }
                }
                Picker("Catégorie", selection: $category) {
                    ForEach(SuggestionCategory.allCases, id: \.self) { c in
                        Text(c.title).tag(c)
                    }
                }
            }
            .controlSize(.small)

            HStack(spacing: 12) {
                Picker("Affinité", selection: $affinity) {
                    ForEach(AccountAffinity.allCases, id: \.self) { a in
                        Text(a.label).tag(a)
                    }
                }
                Picker("Priorité", selection: $priority) {
                    ForEach(TaskPriority.allCases, id: \.self) { p in
                        Text(p.label).tag(p)
                    }
                }
                Picker("Effort", selection: $effort) {
                    ForEach(Effort.allCases, id: \.self) { e in
                        Text(e.label).tag(e)
                    }
                }
            }
            .controlSize(.small)

            HStack(spacing: 16) {
                Toggle("Mode passif", isOn: $isPassive)
                Toggle("Autoriser l'auto-pilote (onglet iTerm2 Hotkey)", isOn: Binding(
                    get: { autoLaunch },
                    set: { v in
                        autoLaunch = v
                        if v { isPassive = true }
                    }
                ))
            }
            .controlSize(.small)

            HStack {
                Button("Annuler") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Enregistrer") {
                    model.updateTask(
                        id: suggestion.id,
                        title: title,
                        details: detail,
                        category: category,
                        projectPath: projectPath,
                        effort: effort,
                        isPassive: isPassive,
                        autoLaunch: autoLaunch,
                        priority: priority,
                        affinity: affinity
                    )
                    dismiss()
                }
                .buttonStyle(.aimProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520)
        .preferredColorScheme(model.state.settings.appearance.colorScheme)
        .onAppear {
            title = suggestion.title
            detail = suggestion.detail == "Notée pour le mode passif." ? "" : suggestion.detail
            category = suggestion.category
            projectPath = suggestion.projectPath
            effort = suggestion.effort
            priority = suggestion.priority
            affinity = suggestion.affinity
            isPassive = suggestion.isPassive
            autoLaunch = suggestion.autoLaunch
        }
    }
}

struct LaunchSheetView: View {
    @Environment(\.colorScheme) private var colorScheme
    var model: AppModel
    @State var draft: LaunchDraft

    init(model: AppModel, draft: LaunchDraft) {
        self.model = model
        _draft = State(initialValue: draft)
    }

    var body: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        let selectedAccount = model.state.allAccounts.first(where: { $0.accountID == draft.accountID })
        let targetHint = selectedAccount?.launchCLI != nil
            ? "Le brief est copié dans le presse-papiers et le terminal s'ouvre avec le bon profil."
            : "Le brief est copié dans le presse-papiers et la page web s'ouvre dans ton navigateur."
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Préparer la session")
                        .font(.system(size: 16, weight: .semibold))
                    Text(targetHint)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Picker("Compte cible", selection: $draft.accountID) {
                ForEach(model.state.allAccounts) { account in
                    Text(account.hasSignal ? account.displayName : "\(account.displayName) (sans signal)")
                        .tag(account.accountID)
                }
            }
            .onChange(of: draft.accountID) {
                Task {
                    draft = await model.recraft(draft)
                }
            }

            if let path = draft.projectPath {
                HStack(spacing: 6) {
                    Image(systemName: "folder")
                        .foregroundStyle(.secondary)
                    Text(path)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            TextEditor(text: $draft.prompt)
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .frame(minHeight: 190)
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(t.inset)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(t.hairline, lineWidth: 1)
                )

            if !draft.summary.isEmpty {
                Text(draft.summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Annuler") { model.launchDraft = nil }
                    .buttonStyle(.aimGhost)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Copier & Lancer") {
                    model.launch(draft)
                }
                .buttonStyle(.aimProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 436)
        .background(t.canvas)
        .preferredColorScheme(model.state.settings.appearance.colorScheme)
    }
}
