import SwiftUI
import AIMCore

struct ProjectsView: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                autopilotStatusCard

                if !model.state.opportunities.isEmpty {
                    OpportunityBannerStrip(opportunities: model.state.opportunities) { opp in
                        model.launchOpportunity(opp)
                    }
                }

                composerCard

                // Manual passive queue first
                let manualItems = model.state.suggestions.filter { $0.origin == "manual" }
                if !manualItems.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitleRow(title: "File mode passif (tes notes)", trailing: "\(manualItems.count)")
                        ForEach(manualItems) { item in
                            suggestionRow(item, isManual: true)
                        }
                    }
                }

                if !model.state.autopilotRuns.isEmpty {
                    autopilotHistorySection
                }

                // Scanned project suggestions grouped by category
                let scannedItems = model.state.suggestions.filter { $0.origin != "manual" }
                if scannedItems.isEmpty && manualItems.isEmpty {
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
                            VStack(alignment: .leading, spacing: 10) {
                                SectionTitleRow(title: "\(category.title) (détectés dans tes dépôts)", trailing: "\(items.count)")
                                ForEach(items) { item in
                                    suggestionRow(item, isManual: false)
                                }
                            }
                        }
                    }
                }
            }
            .padding(20)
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
                    openWindow(id: "settings")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(.bordered)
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
                        .buttonStyle(.borderedProminent)
                        .disabled(model.draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button("Lancer…") { model.prepareFreeformLaunch() }
                        .buttonStyle(.bordered)
                }

                TextField("Précision ou consigne pour l'agent (facultatif)", text: $model.draftDetail)
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 10) {
                    Picker("Projet", selection: $model.draftProjectPath) {
                        Text("Projet libre").tag(String?.none)
                        ForEach(model.state.discoveredProjects) { proj in
                            Text(proj.name).tag(Optional(proj.path))
                        }
                    }
                    .frame(maxWidth: 185)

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
                    .frame(maxWidth: 120)

                    Picker("Effort", selection: $model.draftEffort) {
                        ForEach(Effort.allCases, id: \.self) { e in
                            Text(e.label).tag(e)
                        }
                    }
                    .frame(maxWidth: 145)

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
                        if item.priority == .high {
                            PillBadge(text: "Prioritaire", color: AIMPalette.warm)
                        }
                        if item.autoLaunch {
                            PillBadge(text: "Auto", color: AIMPalette.surplus, filled: true)
                        }
                        if item.isPassive {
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

                HStack(spacing: 6) {
                    if isManual {
                        Button {
                            model.toggleTaskAutoLaunch(id: item.id, enabled: !item.autoLaunch)
                        } label: {
                            Label("Auto", systemImage: item.autoLaunch ? "bolt.fill" : "bolt")
                        }
                        .buttonStyle(.bordered)
                        .tint(item.autoLaunch ? AIMPalette.surplus : .secondary)
                        .controlSize(.small)
                        .help(item.autoLaunch ? "Désactiver l'auto-lancement" : "Autoriser l'auto-pilote sur cette tâche")

                        if item.autoLaunch {
                            Button {
                                model.testAutopilotTask(item)
                            } label: {
                                Image(systemName: "play.fill")
                            }
                            .buttonStyle(.bordered)
                            .tint(AIMPalette.surplus)
                            .controlSize(.small)
                            .help("Tester l'auto-pilote maintenant (ouvre l'onglet iTerm2 Hotkey et envoie le prompt)")
                        }

                        Button("Fait") { model.markDone(item.id) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    } else {
                        Button {
                            model.promoteSuggestionToPassive(item)
                        } label: {
                            Image(systemName: "pin")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Épingler en file mode passif prioritaire")
                    }

                    Button("Lancer…") {
                        model.prepareLaunch(suggestion: item, accountID: item.recommendedAccountID)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
    }
}

struct LaunchSheetView: View {
    var model: AppModel
    @State var draft: LaunchDraft

    init(model: AppModel, draft: LaunchDraft) {
        self.model = model
        _draft = State(initialValue: draft)
    }

    var body: some View {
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
                .frame(minHeight: 190)
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                )

            if !draft.summary.isEmpty {
                Text(draft.summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Annuler") { model.launchDraft = nil }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Copier & Lancer") {
                    model.launch(draft)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 430)
    }
}
