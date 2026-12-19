import SwiftUI
import AIMCore

struct ProjectsView: View {
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !model.state.opportunities.isEmpty {
                    OpportunityBannerStrip(opportunities: model.state.opportunities) { opp in
                        model.prepareLaunch(suggestion: opp.suggestion, accountID: opp.accountID)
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
                        if item.isPassive {
                            PillBadge(text: "Mode passif", color: AIMPalette.surplus)
                        }
                        if item.affinity != .auto {
                            PillBadge(text: item.affinity.label, color: AIMPalette.healthy)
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
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Préparer la session")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Le brief est copié dans le presse-papiers. Le terminal s'ouvre avec le bon profil.")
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
