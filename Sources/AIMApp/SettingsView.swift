import SwiftUI
import UniformTypeIdentifiers
import AIMCore

private enum SettingsPane: String, CaseIterable, Identifiable {
    case general
    case anthropic
    case apiKeys
    case budgets
    case projects

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "Général"
        case .anthropic: return "Anthropic"
        case .apiKeys: return "Clés API"
        case .budgets: return "Budgets & Outils"
        case .projects: return "Projets & Passif"
        }
    }

    var subtitle: String {
        switch self {
        case .general: return "Apparence, barre des menus, fenêtre, alertes et auto-pilote"
        case .anthropic: return "Profils Claude Code, organisations Console et suivi Duet"
        case .apiKeys: return "Trousseau macOS pour Admin API, OpenAI, xAI, Gemini et ElevenLabs"
        case .budgets: return "Budgets mensuels, OpenClaw, Mammouth AI et offres personnalisées"
        case .projects: return "Dossier .env local, dépôts scannés et détection des tâches"
        }
    }

    var icon: ProviderIcon {
        switch self {
        case .general: return .symbol("gearshape.fill")
        case .anthropic: return .family(.anthropic)
        case .apiKeys: return .symbol("key.horizontal.fill")
        case .budgets: return .symbol("sparkles")
        case .projects: return .symbol("folder.fill")
        }
    }
}

struct SettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var model: AppModel
    @State private var selectedPane: SettingsPane = .general
    @State private var importingFolder = false
    @State private var newRoot = ""
    @State private var newOfferName = ""

    @State private var anthropicDrafts: [String: String] = [:]
    @State private var openaiDrafts: [String: String] = [:]
    @State private var newProfileID = ""
    @State private var newProfileOrg = ""
    @State private var newProfileDir = ""
    @State private var newOpenAIOrgID = ""
    @State private var newOpenAIOrgName = ""
    @State private var newOpenAIBenefit = true
    @State private var xaiDraft = ""
    @State private var xaiMgmtDraft = ""
    @State private var geminiDraft = ""
    @State private var elevenLabsDraft = ""
    @State private var mammouthDraft = ""

    @State private var settingsFeedback: String?
    @State private var testingKey: String?
    @State private var pendingRemoveProfile: AnthropicProfileConfig?
    @State private var pendingRemoveOpenAIOrg: OpenAIOrgConfig?
    @State private var pendingClearSecret: SecretAccount?

    var body: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        HStack(spacing: 0) {
            settingsSidebar(tokens: t)
            Rectangle().fill(t.hairline).frame(width: 1)
            VStack(spacing: 0) {
                paneHeader(tokens: t)
                Rectangle().fill(t.hairline).frame(height: 1)
                if let feedback = settingsFeedback {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(AIMPalette.healthy)
                        Text(feedback)
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(2)
                        Spacer()
                        Button { settingsFeedback = nil } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(AIMPalette.healthy.opacity(0.12))
                    Rectangle().fill(t.hairline).frame(height: 1)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch selectedPane {
                        case .general:
                            generalTab
                        case .anthropic:
                            anthropicTab
                        case .apiKeys:
                            apiKeysTab
                        case .budgets:
                            budgetsTab
                        case .projects:
                            projectsTab
                        }
                    }
                    .padding(18)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(t.canvas)
        .frame(minWidth: 740, minHeight: 600)
        .preferredColorScheme(model.state.settings.appearance.colorScheme)
        .fileImporter(isPresented: $importingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                model.addRoot(url.path)
            }
        }
        .confirmationDialog(
            "Retirer le profil Anthropic « \(pendingRemoveProfile?.displayName ?? "") » ?",
            isPresented: Binding(
                get: { pendingRemoveProfile != nil },
                set: { if !$0 { pendingRemoveProfile = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Retirer le profil", role: .destructive) {
                if let id = pendingRemoveProfile?.id {
                    model.mutate { $0.anthropicProfiles.removeAll { $0.id == id } }
                }
                pendingRemoveProfile = nil
            }
            Button("Annuler", role: .cancel) {
                pendingRemoveProfile = nil
            }
        } message: {
            Text("Le dossier de configuration Claude Code sur le disque (\(pendingRemoveProfile?.configDir ?? "")) ne sera pas touché.")
        }
        .confirmationDialog(
            "Retirer l'organisation OpenAI « \(pendingRemoveOpenAIOrg?.displayName ?? "") » ?",
            isPresented: Binding(
                get: { pendingRemoveOpenAIOrg != nil },
                set: { if !$0 { pendingRemoveOpenAIOrg = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Retirer l'organisation", role: .destructive) {
                if let id = pendingRemoveOpenAIOrg?.id {
                    model.deleteOpenAIOrg(id: id)
                }
                pendingRemoveOpenAIOrg = nil
            }
            Button("Annuler", role: .cancel) {
                pendingRemoveOpenAIOrg = nil
            }
        } message: {
            Text("Aucune clé distante ni fichier .env local n'est modifié.")
        }
        .confirmationDialog(
            "Effacer « \(pendingClearSecret?.title ?? "") » du Trousseau macOS ?",
            isPresented: Binding(
                get: { pendingClearSecret != nil },
                set: { if !$0 { pendingClearSecret = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Effacer du Trousseau", role: .destructive) {
                if let secret = pendingClearSecret {
                    Task { settingsFeedback = await model.clearSecret(secret) }
                }
                pendingClearSecret = nil
            }
            Button("Annuler", role: .cancel) {
                pendingClearSecret = nil
            }
        }
    }

    // MARK: - Obsidian Settings Sidebar & Header

    private func settingsSidebar(tokens t: AIMSurfaceTokens) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("RÉGLAGES")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.tertiary)
                .tracking(0.9)
                .padding(.horizontal, 12)
                .padding(.top, 14)
                .padding(.bottom, 4)

            ForEach(SettingsPane.allCases) { pane in
                let isSelected = selectedPane == pane
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        selectedPane = pane
                    }
                } label: {
                    HStack(spacing: 9) {
                        pane.icon.image(size: 16)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? AIMPalette.consoleBlue : .secondary)
                            .frame(width: 18)
                        Text(pane.title)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7.5)
                    .background(
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .fill(isSelected ? t.cardElevated : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .strokeBorder(isSelected ? t.topRim : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            VStack(alignment: .leading, spacing: 3) {
                Text("AIM v\(AIMVersion.current)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text("macOS 14+ · Stockage local")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 10)
        .frame(width: 192)
        .background(t.sidebar)
    }

    private func paneHeader(tokens t: AIMSurfaceTokens) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(selectedPane.title)
                    .font(.system(size: 15, weight: .bold))
                Text(selectedPane.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(t.sidebar.opacity(0.55))
    }

    // MARK: - General Tab

    @ViewBuilder
    private var generalTab: some View {
        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 11) {
                SectionTitleRow(title: "Apparence & Affichage")

                HStack {
                    Text("Thème")
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Picker("Thème", selection: Binding(
                        get: { model.state.settings.appearance },
                        set: { v in model.mutate { $0.appearance = v } }
                    )) {
                        ForEach(AppearanceMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }

                Divider().opacity(0.35)

                Toggle("Afficher l'e-mail des comptes sur les cartes", isOn: Binding(
                    get: { model.state.settings.showIdentity },
                    set: { v in model.mutate { $0.showIdentity = v } }
                ))

                Toggle("Afficher les quotas courts 5 h (sessions)", isOn: Binding(
                    get: { model.state.settings.showSessionWindows },
                    set: { v in model.mutate { $0.showSessionWindows = v } }
                ))
                Text("Désactivé par défaut pour concentrer les cartes, la barre des menus et le mode passif sur les quotas hebdomadaires et mensuels.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Divider().opacity(0.35)

                Stepper(
                    "Actualisation automatique toutes les \(model.state.settings.refreshMinutes) min",
                    value: Binding(
                        get: { model.state.settings.refreshMinutes },
                        set: { v in model.mutate { $0.refreshMinutes = v }; model.restartTimer() }
                    ),
                    in: 2...180,
                    step: 5
                )
            }
        }

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 11) {
                SectionTitleRow(title: "Barre des menus & Fenêtre macOS")

                HStack {
                    Text("Badge à côté de la jauge")
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Picker("Badge", selection: Binding(
                        get: { model.state.settings.menuBarBadgeMode },
                        set: { v in model.mutate { $0.menuBarBadgeMode = v } }
                    )) {
                        ForEach(MenuBarBadgeMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                }

                if model.state.settings.menuBarBadgeMode == .pinnedAccount && !model.state.activeAccounts.isEmpty {
                    HStack {
                        Text("Compte épinglé (aiguille & %)")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("Compte épinglé", selection: Binding(
                            get: { model.state.settings.pinnedMenuBarAccountID ?? model.state.activeAccounts.first?.accountID ?? "claude" },
                            set: { v in model.mutate { $0.pinnedMenuBarAccountID = v } }
                        )) {
                            ForEach(model.state.activeAccounts) { acc in
                                Text(acc.displayName).tag(acc.accountID)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 220)
                    }
                }

                Text("Astuce : fais un clic droit sur n'importe quel compte dans le menu de la barre des menus pour l'épingler en un clic.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Divider().opacity(0.35)

                Toggle("Afficher AIM dans le Dock et ⌘Tab quand une fenêtre est ouverte", isOn: Binding(
                    get: { model.state.settings.showInDockWhenOpen },
                    set: { v in model.mutate { $0.showInDockWhenOpen = v } }
                ))
                Text("Quand tu fermes le cockpit, AIM redevient discret dans la barre des menus uniquement.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Toggle("Raccourci global ⌘ ; (ouvrir / masquer le cockpit)", isOn: Binding(
                    get: { model.state.settings.globalHotkeyEnabled },
                    set: { v in
                        model.mutate { $0.globalHotkeyEnabled = v }
                        GlobalHotkeyManager.shared.setEnabled(v)
                    }
                ))

                Toggle("Lancer AIM au démarrage de macOS", isOn: Binding(
                    get: { LaunchAtLoginManager.isEnabled },
                    set: { v in
                        if let err = LaunchAtLoginManager.setEnabled(v) {
                            settingsFeedback = err
                        } else {
                            settingsFeedback = v ? "AIM s'ouvrira automatiquement au démarrage." : "Lancement au démarrage désactivé."
                        }
                    }
                ))
                .disabled(!LaunchAtLoginManager.isBundledApp)
                Text(LaunchAtLoginManager.statusDescription)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 11) {
                SectionTitleRow(title: "Alertes & Seuils")

                Toggle("Notifications macOS quand un quota approche son reset / expiration", isOn: Binding(
                    get: { model.state.settings.enableOpportunityNotifications },
                    set: { v in
                        model.mutate { $0.enableOpportunityNotifications = v }
                        if v { NotificationManager.requestAuthorizationIfNeeded() }
                    }
                ))

                Stepper(
                    "Prévenir dès J-\(model.state.settings.expiryWarningDays) avant expiration",
                    value: Binding(
                        get: { model.state.settings.expiryWarningDays },
                        set: { v in model.mutate { $0.expiryWarningDays = v } }
                    ),
                    in: 1...30
                )

                Stepper(
                    "Sous-utilisé dès \(Int(model.state.settings.underUsedMinSurplus)) pts de marge",
                    value: Binding(
                        get: { model.state.settings.underUsedMinSurplus },
                        set: { v in model.mutate { $0.underUsedMinSurplus = v } }
                    ),
                    in: 5...50,
                    step: 5
                )
            }
        }

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 11) {
                SectionTitleRow(title: "Auto-pilote anti-gâchis")

                Toggle("Activer l'auto-pilote anti-gâchis", isOn: Binding(
                    get: { model.state.settings.autopilot.enabled },
                    set: { v in
                        model.mutate { $0.autopilot.enabled = v }
                        if v { NotificationManager.requestAuthorizationIfNeeded() }
                    }
                ))

                Stepper(
                    "Déclencher à ≤ \(Int(model.state.settings.autopilot.triggerHoursBeforeReset)) h avant reset hebdo",
                    value: Binding(
                        get: { model.state.settings.autopilot.triggerHoursBeforeReset },
                        set: { v in model.mutate { $0.autopilot.triggerHoursBeforeReset = v } }
                    ),
                    in: 2...48,
                    step: 2
                )

                Stepper(
                    "Si au moins \(Int(model.state.settings.autopilot.minimumRemainingPercent)) % du quota reste inutilisé",
                    value: Binding(
                        get: { model.state.settings.autopilot.minimumRemainingPercent },
                        set: { v in model.mutate { $0.autopilot.minimumRemainingPercent = v } }
                    ),
                    in: 5...60,
                    step: 5
                )

                Toggle("Révéler la fenêtre Hotkey iTerm2 au lancement automatique", isOn: Binding(
                    get: { model.state.settings.autopilot.revealHotkeyWindow },
                    set: { v in model.mutate { $0.autopilot.revealHotkeyWindow = v } }
                ))

                Text("Seules les tâches cochées « Auto » dans Mode passif peuvent être lancées (max \(model.state.settings.autopilot.maxLaunchesPerCycle) lancement par compte et par cycle). Le prompt est envoyé dans l'onglet sans écraser le presse-papiers.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 11) {
                SectionTitleRow(title: "Terminal & Sessions")

                HStack {
                    Text("Terminal cible")
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Picker("Terminal", selection: Binding(
                        get: { model.state.settings.terminal },
                        set: { v in model.mutate { $0.terminal = v } }
                    )) {
                        ForEach(TerminalApp.allCases, id: \.self) { term in
                            Text(term.title).tag(term)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 180)
                }

                if model.state.settings.terminal == .iterm2 {
                    Toggle("Ouvrir dans un onglet de la fenêtre Hotkey iTerm2", isOn: Binding(
                        get: { model.state.settings.itermOpenInHotkeyWindow },
                        set: { v in model.mutate { $0.itermOpenInHotkeyWindow = v } }
                    ))
                }

                Toggle("Injecter la clé API depuis le trousseau au lancement", isOn: Binding(
                    get: { model.state.settings.passAPIKeyToSession },
                    set: { v in model.mutate { $0.passAPIKeyToSession = v } }
                ))
            }
        }

        SurfaceCard(padding: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mode démonstration")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Affiche des données fictives sans modifier ni écraser ton historique SQLite.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { model.state.settings.demoMode },
                    set: { v in model.mutate { $0.demoMode = v } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
            }
        }
    }

    // MARK: - Anthropic Multi-Profile Tab

    @ViewBuilder
    private var anthropicTab: some View {
        Text("Chaque profil Anthropic regroupe son abonnement Claude Code (via CodexBar), son suivi Claude Duet et ses crédits API. AIM interroge automatiquement Firefox, Safari et Chrome en parallèle pour lire les crédits de chaque org ; le champ Cookie Console (sessionKey) reste disponible en secours pour tout autre navigateur.")
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)

        ForEach(model.state.settings.anthropicProfiles) { profile in
            anthropicProfileCard(profile)
        }

        addProfileCard
    }

    private var addProfileCard: some View {
        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ajouter un profil")
                    .font(.system(size: 13, weight: .semibold))
                HStack(spacing: 8) {
                    TextField("Identifiant (ex. claude-work)", text: $newProfileID)
                        .textFieldStyle(.roundedBorder)
                    TextField("Organisation Console (facultatif)", text: $newProfileOrg)
                        .textFieldStyle(.roundedBorder)
                }
                HStack(spacing: 8) {
                    TextField("Dossier de config (défaut ~/.<identifiant>)", text: $newProfileDir)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                    Button("Ajouter") { addProfile() }
                        .buttonStyle(.aimProminent)
                        .controlSize(.small)
                        .disabled(AnthropicProfileConfig.makeProfile(id: newProfileID, organizationName: nil, configDir: nil) == nil)
                }
            }
        }
    }

    private func addProfile() {
        guard let profile = AnthropicProfileConfig.makeProfile(
            id: newProfileID,
            organizationName: newProfileOrg,
            configDir: newProfileDir
        ) else { return }
        if model.state.settings.anthropicProfiles.contains(where: { $0.id == profile.id }) {
            settingsFeedback = "Le profil « \(profile.id) » existe déjà."
            return
        }
        model.mutate { $0.anthropicProfiles.append(profile) }
        newProfileID = ""
        newProfileOrg = ""
        newProfileDir = ""
    }

    private func anthropicProfileCard(_ profile: AnthropicProfileConfig) -> some View {
        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CopyableIdentity(profile.displayName, id: profile.id)
                        .font(.system(size: 14, weight: .semibold))
                    Text(profile.configDir)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if model.state.settings.anthropicProfiles.count > 1 {
                        Button("Retirer…") {
                            pendingRemoveProfile = profile
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(AIMPalette.critical)
                        .controlSize(.small)
                    }
                    Picker("Source", selection: Binding(
                        get: { profile.codexBarSource },
                        set: { v in updateProfile(profile.id) { $0.codexBarSource = v } }
                    )) {
                        Text("Web").tag("web")
                        Text("CLI").tag("cli")
                    }
                    .labelsHidden()
                    .frame(width: 90)
                }

                HStack(spacing: 10) {
                    OptionalNumberField(
                        title: "API mensuel ($)",
                        value: Binding(
                            get: { profile.apiBudget.monthlyLimit },
                            set: { v in updateProfile(profile.id) { $0.apiBudget.monthlyLimit = v } }
                        )
                    )
                    OptionalNumberField(
                        title: profile.apiBudget.mode == .balance ? "Solde restant ($)" : "Dépense ($)",
                        value: Binding(
                            get: { profile.apiBudget.mode == .balance ? profile.apiBudget.manualBalance : profile.apiBudget.manualSpend },
                            set: { v in
                                updateProfile(profile.id) {
                                    if $0.apiBudget.mode == .balance { $0.apiBudget.manualBalance = v } else { $0.apiBudget.manualSpend = v }
                                }
                            }
                        )
                    )
                    OptionalNumberField(
                        title: "Duet utilisé (%)",
                        value: Binding(
                            get: { profile.duetTrial.usedPercent },
                            set: { v in updateProfile(profile.id) { $0.duetTrial.usedPercent = v } }
                        )
                    )
                }

                Toggle("Essai Claude Duet actif", isOn: Binding(
                    get: { profile.duetTrial.enabled },
                    set: { v in updateProfile(profile.id) { $0.duetTrial.enabled = v } }
                ))
                .controlSize(.small)

                if profile.duetTrial.enabled {
                    HStack {
                        Toggle("Fin d'essai Duet :", isOn: Binding(
                            get: { profile.duetTrial.validUntil != nil },
                            set: { on in
                                updateProfile(profile.id) {
                                    $0.duetTrial.validUntil = on ? Date().addingTimeInterval(14 * 86_400) : nil
                                }
                            }
                        ))
                        if let current = profile.duetTrial.validUntil {
                            DatePicker("", selection: Binding(
                                get: { current },
                                set: { d in updateProfile(profile.id) { $0.duetTrial.validUntil = d } }
                            ), displayedComponents: .date)
                            .labelsHidden()
                        }
                        Spacer()
                    }
                }

                Divider().opacity(0.45)

                HStack {
                    Text("Navigateur Console (crédits API)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Navigateur Console", selection: Binding(
                        get: { profile.consoleBrowser ?? "" },
                        set: { v in
                            updateProfile(profile.id) {
                                $0.consoleBrowser = v.isEmpty ? nil : v
                            }
                        }
                    )) {
                        Text("Auto (nom d'org)").tag("")
                        Text("Firefox").tag("firefox")
                        Text("Safari").tag("safari")
                        Text("Chrome").tag("chrome")
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Cookie Console platform.claude.com (optionnel · Trousseau)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    secretControls(
                        account: profile.consoleCookieSecretAccount,
                        placeholder: "sessionKey=sk-ant-sid01-… (ou valeur sessionKey brute)",
                        draft: anthropicDraftBinding(profile.consoleCookieSecretAccount)
                    )
                }
            }
        }
    }

    private func updateProfile(_ id: String, _ body: @escaping @Sendable (inout AnthropicProfileConfig) -> Void) {
        model.mutate { settings in
            guard let idx = settings.anthropicProfiles.firstIndex(where: { $0.id == id }) else { return }
            body(&settings.anthropicProfiles[idx])
        }
    }

    // MARK: - API Keys Tab

    @ViewBuilder
    private var apiKeysTab: some View {
        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Anthropic Admin API · par organisation (optionnel)")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("Les crédits offerts sont déjà lus depuis la Console Web via CodexBar (`claudeplatform`) et mis en cache par org. Ajouter une clé Admin (`sk-ant-admin…`) par org permet de lister automatiquement toutes les clés API, scopes et coûts en direct sans changer d'org dans le navigateur.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                ForEach(Array(model.state.settings.anthropicProfiles.enumerated()), id: \.element.id) { index, profile in
                    if index > 0 { Divider().opacity(0.45) }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(profileLabel(profile))
                            .font(.system(size: 11.5, weight: .semibold))
                        secretControls(
                            account: profile.adminSecretAccount,
                            placeholder: "sk-ant-admin… (\(profile.resolvedOrganizationName))",
                            draft: anthropicDraftBinding(profile.adminSecretAccount)
                        )
                    }
                }
            }
        }

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Organisations API OpenAI · crédits abonnement ChatGPT & prépayé")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("Chaque compte ChatGPT Pro / Business peut lier une organisation API pour recevoir ses crédits mensuels expirants (sans report, consommés avant le prépayé, hors Codex via clé API). Une clé Admin (`sk-admin-…`) par organisation lit automatiquement les dépenses du cycle et les clés projets.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                ForEach(Array(model.state.settings.effectiveOpenAIOrgs.enumerated()), id: \.element.id) { index, org in
                    if index > 0 { Divider().opacity(0.45) }
                    openaiOrgSettingsSection(org)
                }

                Divider().opacity(0.45)
                addOpenAIOrgControls
            }
        }

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("API xAI & Management (crédit payé)")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    PillBadge(text: "Pay-as-you-go", color: .secondary)
                }
                secretControls(account: .xai, placeholder: "XAI_API_KEY", draft: $xaiDraft)
                Divider().opacity(0.5)
                secretControls(account: .xaiManagement, placeholder: "XAI_MANAGEMENT_KEY (optionnelle, solde prépayé auto)", draft: $xaiMgmtDraft)
                HStack {
                    Text("Team ID xAI")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField("détecté auto ou saisi ici", text: Binding(
                        get: { model.state.settings.xaiTeamID ?? "" },
                        set: { v in model.mutate { $0.xaiTeamID = v.trimmingCharacters(in: .whitespaces).isEmpty ? nil : v } }
                    ))
                    .textFieldStyle(.roundedBorder)
                }
            }
        }

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("API Gemini (Google AI Studio)")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Picker("Palier", selection: Binding(
                        get: { model.state.settings.geminiAPITier },
                        set: { v in model.mutate { $0.geminiAPITier = v } }
                    )) {
                        Text("Auto").tag("auto")
                        Text("Gratuit").tag("free")
                        Text("Payant").tag("paid")
                    }
                    .labelsHidden()
                    .frame(width: 110)
                }
                secretControls(account: .gemini, placeholder: "GEMINI_API_KEY", draft: $geminiDraft)
            }
        }

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("API ElevenLabs (crédits mensuels en direct)")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    PillBadge(text: "Live", color: AIMPalette.surplus)
                }
                Text("Lit automatiquement le plan, les crédits restants et la date de renouvellement via `/v1/user/subscription` (`ELEVENLABS_API_KEY` ou `XI_API_KEY`).")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                secretControls(account: .elevenLabs, placeholder: "ELEVENLABS_API_KEY", draft: $elevenLabsDraft)
            }
        }

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("API Mammouth AI (optionnel)")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("Vérifie ta clé auprès de `api.mammouth.ai/v1/models` et active la carte Mammouth AI.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                secretControls(account: .mammouth, placeholder: "MAMMOUTH_API_KEY", draft: $mammouthDraft)
            }
        }
    }

    private func profileLabel(_ profile: AnthropicProfileConfig) -> String {
        let org = profile.resolvedOrganizationName
        return org == profile.displayName ? profile.displayName : "\(profile.displayName) · \(org)"
    }

    private func anthropicDraftBinding(_ account: SecretAccount) -> Binding<String> {
        Binding(
            get: { anthropicDrafts[account.rawValue] ?? "" },
            set: { anthropicDrafts[account.rawValue] = $0 }
        )
    }

    private func openaiDraftBinding(_ account: SecretAccount) -> Binding<String> {
        Binding(
            get: { openaiDrafts[account.rawValue] ?? "" },
            set: { openaiDrafts[account.rawValue] = $0 }
        )
    }

    private var unlinkedChatGPTAccountsForSettings: [AccountReport] {
        let orgs = model.state.settings.effectiveOpenAIOrgs
        let linked = Set(orgs.compactMap(\.linkedAccountID))
        let ids = Set(orgs.map(\.id))
        return model.state.activeAccounts.filter { acc in
            guard acc.provider == .chatgptCodex else { return false }
            let suggested = OpenAIOrgConfig.suggestedOrgID(forChatGPTAccountID: acc.accountID)
            return !linked.contains(acc.accountID) && !ids.contains(suggested)
        }
    }

    private func openaiOrgSettingsSection(_ org: OpenAIOrgConfig) -> some View {
        let apiSlot = org.apiKeySecretAccount
        let adminSlot = org.adminSecretAccount
        let apiEnvName = apiSlot.environmentNames.first ?? "OPENAI_API_KEY"
        let adminEnvName = adminSlot.environmentNames.first ?? "OPENAI_ADMIN_KEY"

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                CopyableIdentity(org.displayName, id: org.id)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(org.resolvedOrganizationName)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                PillBadge(
                    text: org.hasPromotionalCredits ? "Crédits abonnement" : "Pay-as-you-go",
                    color: org.hasPromotionalCredits ? AIMPalette.consoleBlue : .secondary
                )
                Spacer()
                Toggle("Avantage ChatGPT", isOn: Binding(
                    get: { org.hasPromotionalCredits },
                    set: { enabled in
                        updateOpenAIOrg(org.id) { item in
                            item.subscriptionBenefitEnabled = enabled
                            if enabled {
                                let tier = item.recurringMonthlyUSD ?? 100
                                item.recurringMonthlyUSD = tier
                                if (item.apiBudget.monthlyLimit ?? 0) <= 0 {
                                    item.apiBudget.monthlyLimit = tier
                                    if item.apiBudget.manualBalance == nil {
                                        item.apiBudget.manualBalance = tier
                                    }
                                }
                            } else {
                                item.apiBudget.monthlyLimit = nil
                            }
                        }
                    }
                ))
                .controlSize(.small)

                if org.id != ProviderKind.openaiAPI.accountID {
                    Button("Retirer…") {
                        pendingRemoveOpenAIOrg = org
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(AIMPalette.critical)
                    .controlSize(.small)
                }
            }

            if org.hasPromotionalCredits {
                HStack(spacing: 10) {
                    OptionalNumberField(
                        title: "Mensuel plein ($)",
                        value: Binding(
                            get: { org.recurringMonthlyUSD ?? org.apiBudget.monthlyLimit },
                            set: { v in updateOpenAIOrg(org.id) { $0.recurringMonthlyUSD = v } }
                        )
                    )
                    OptionalNumberField(
                        title: "Offerts ce cycle ($)",
                        value: Binding(
                            get: { org.apiBudget.monthlyLimit },
                            set: { v in updateOpenAIOrg(org.id) { $0.apiBudget.monthlyLimit = v } }
                        )
                    )
                    OptionalNumberField(
                        title: org.apiBudget.mode == .balance ? "Restants ($)" : "Dépensé ($)",
                        value: Binding(
                            get: { org.apiBudget.mode == .balance ? org.apiBudget.manualBalance : org.apiBudget.manualSpend },
                            set: { v in
                                updateOpenAIOrg(org.id) {
                                    if $0.apiBudget.mode == .balance { $0.apiBudget.manualBalance = v } else { $0.apiBudget.manualSpend = v }
                                }
                            }
                        )
                    )
                    OptionalNumberField(
                        title: "Prépayé ($)",
                        value: Binding(
                            get: { org.apiBudget.purchasedBalanceUSD },
                            set: { v in updateOpenAIOrg(org.id) { $0.apiBudget.purchasedBalanceUSD = v } }
                        )
                    )
                }

                HStack(spacing: 12) {
                    Toggle("Expire / renouvelle le :", isOn: Binding(
                        get: { org.apiBudget.validUntil != nil },
                        set: { on in
                            updateOpenAIOrg(org.id) {
                                $0.apiBudget.validUntil = on ? ResetCalendar.startOfNextMonth(after: Date()) : nil
                            }
                        }
                    ))
                    .controlSize(.small)
                    if let exp = org.apiBudget.validUntil {
                        DatePicker("", selection: Binding(
                            get: { exp },
                            set: { d in updateOpenAIOrg(org.id) { $0.apiBudget.validUntil = d } }
                        ), displayedComponents: .date)
                        .labelsHidden()
                        .controlSize(.small)
                    }
                    Spacer()
                }
            } else {
                HStack(spacing: 10) {
                    OptionalNumberField(
                        title: "Solde prépayé acheté ($)",
                        value: Binding(
                            get: { org.apiBudget.purchasedBalanceUSD ?? org.apiBudget.manualBalance },
                            set: { v in
                                updateOpenAIOrg(org.id) {
                                    $0.apiBudget.purchasedBalanceUSD = v
                                    $0.apiBudget.manualBalance = v
                                }
                            }
                        )
                    )
                    .frame(maxWidth: 200)
                    Spacer()
                }
            }

            secretControls(
                account: apiSlot,
                placeholder: "\(apiEnvName) (\(org.resolvedOrganizationName))",
                draft: openaiDraftBinding(apiSlot)
            )
            secretControls(
                account: adminSlot,
                placeholder: "\(adminEnvName) (optionnelle, coûts du cycle & clés projets)",
                draft: openaiDraftBinding(adminSlot)
            )
        }
    }

    private var addOpenAIOrgControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !unlinkedChatGPTAccountsForSettings.isEmpty {
                HStack(spacing: 8) {
                    Text("Comptes ChatGPT détectés :")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    ForEach(unlinkedChatGPTAccountsForSettings) { acc in
                        let suggestedID = OpenAIOrgConfig.suggestedOrgID(forChatGPTAccountID: acc.accountID)
                        let tier = OpenAIOrgConfig.inferredMonthlyTierUSD(fromPlanLabel: acc.planLabel)
                        Button("+ Ajouter pour \(acc.displayName) (\(Int(tier)) $/mois)") {
                            if let created = OpenAIOrgConfig.makeOrg(
                                id: suggestedID,
                                organizationName: "OpenAI · \(acc.displayName)",
                                emailHint: acc.accountEmail,
                                linkedAccountID: acc.accountID,
                                subscriptionBenefitEnabled: true,
                                monthlyUSD: tier
                            ) {
                                model.upsertOpenAIOrg(created)
                            }
                        }
                        .buttonStyle(.aimTinted)
                        .tint(AIMPalette.consoleBlue)
                        .controlSize(.small)
                    }
                }
            }

            Text("Ajouter une organisation OpenAI")
                .font(.system(size: 12, weight: .semibold))
            HStack(spacing: 8) {
                TextField("Identifiant (ex. openai-openclaw)", text: $newOpenAIOrgID)
                    .textFieldStyle(.roundedBorder)
                TextField("Nom de l'organisation (facultatif)", text: $newOpenAIOrgName)
                    .textFieldStyle(.roundedBorder)
                Toggle("100 $/mois inclus", isOn: $newOpenAIBenefit)
                    .controlSize(.small)
                Button("Ajouter") { addOpenAIOrg() }
                    .buttonStyle(.aimProminent)
                    .controlSize(.small)
                    .disabled(OpenAIOrgConfig.makeOrg(id: newOpenAIOrgID, organizationName: nil) == nil)
            }
        }
    }

    private func addOpenAIOrg() {
        guard let created = OpenAIOrgConfig.makeOrg(
            id: newOpenAIOrgID,
            organizationName: newOpenAIOrgName,
            subscriptionBenefitEnabled: newOpenAIBenefit,
            monthlyUSD: 100
        ) else { return }
        if model.state.settings.effectiveOpenAIOrgs.contains(where: { $0.id == created.id }) {
            settingsFeedback = "L'organisation « \(created.id) » existe déjà."
            return
        }
        model.upsertOpenAIOrg(created)
        newOpenAIOrgID = ""
        newOpenAIOrgName = ""
    }

    private func updateOpenAIOrg(_ id: String, _ body: @escaping @Sendable (inout OpenAIOrgConfig) -> Void) {
        model.mutate { settings in
            var list = settings.effectiveOpenAIOrgs
            guard let idx = list.firstIndex(where: { $0.id == id }) else { return }
            body(&list[idx])
            settings.openaiOrgs = list
            if id == ProviderKind.openaiAPI.accountID {
                settings.openaiAPI = list[idx].apiBudget
            }
        }
    }

    private func secretControls(account: SecretAccount, placeholder: String, draft: Binding<String>) -> some View {
        let origin = model.secretOrigins[account] ?? .absent
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SecureField(placeholder, text: draft)
                    .textFieldStyle(.roundedBorder)
                Button("Enregistrer") {
                    let val = draft.wrappedValue
                    draft.wrappedValue = ""
                    Task { settingsFeedback = await model.saveSecret(account, value: val) }
                }
                .buttonStyle(.aimProminent)
                .controlSize(.small)
                .disabled(draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            HStack(spacing: 8) {
                PillBadge(text: origin.label, color: origin.isConfigured ? AIMPalette.surplus : .secondary)
                Spacer()
                Button {
                    testingKey = account.rawValue
                    Task {
                        settingsFeedback = await model.testSecret(account)
                        testingKey = nil
                    }
                } label: {
                    if testingKey == account.rawValue { ProgressView().controlSize(.small) } else { Text("Tester") }
                }
                .buttonStyle(.aimGhost)
                .controlSize(.small)
                .disabled(!origin.isConfigured || testingKey != nil)

                if origin == .keychain {
                    Button("Effacer…") {
                        pendingClearSecret = account
                    }
                    .buttonStyle(.aimGhost)
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Gemini & Budgets Tab

    @ViewBuilder
    private var budgetsTab: some View {
        budgetCard(
            title: "API Gemini · 100 $/mois",
            config: model.state.settings.geminiAPI,
            onChange: { next in model.mutate { $0.geminiAPI = next } },
            onStep: { delta in model.adjustBudget(accountID: ProviderKind.geminiAPI.accountID, provider: .geminiAPI, delta: delta) }
        )

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Gemini · OpenClaw")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Toggle("Afficher", isOn: Binding(
                        get: { model.state.settings.geminiOpenClaw.enabled },
                        set: { v in model.mutate { $0.geminiOpenClaw.enabled = v } }
                    ))
                    .controlSize(.small)
                }
                HStack(spacing: 10) {
                    OptionalNumberField(
                        title: "Utilisé (%)",
                        value: Binding(
                            get: { model.state.settings.geminiOpenClaw.usedPercent },
                            set: { v in model.mutate { $0.geminiOpenClaw.usedPercent = v } }
                        )
                    )
                    TextField("Sonde shell OpenClaw (JSON facultatif)", text: Binding(
                        get: { model.state.settings.geminiOpenClaw.probeCommand ?? "" },
                        set: { v in
                            let trimmed = v.trimmingCharacters(in: .whitespacesAndNewlines)
                            model.mutate { $0.geminiOpenClaw.probeCommand = trimmed.isEmpty ? nil : trimmed }
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
                }
            }
        }

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Mammouth AI")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Toggle("Afficher", isOn: Binding(
                        get: { model.state.settings.mammouth.enabled },
                        set: { v in model.mutate { $0.mammouth.enabled = v } }
                    ))
                    .controlSize(.small)
                }
                HStack(spacing: 10) {
                    Picker("Formule", selection: Binding(
                        get: { model.state.settings.mammouth.planName },
                        set: { v in model.mutate { $0.mammouth.planName = v } }
                    )) {
                        Text("Starter").tag("Starter")
                        Text("Standard").tag("Standard")
                        Text("Expert").tag("Expert")
                        Text("API").tag("API")
                    }
                    .labelsHidden()
                    .frame(width: 110)
                    OptionalNumberField(
                        title: "Utilisé (%)",
                        value: Binding(
                            get: { model.state.settings.mammouth.usedPercent },
                            set: { v in model.mutate { $0.mammouth.usedPercent = v } }
                        )
                    )
                    TextField("Sonde shell Mammouth (facultatif)", text: Binding(
                        get: { model.state.settings.mammouth.probeCommand ?? "" },
                        set: { v in
                            let trimmed = v.trimmingCharacters(in: .whitespacesAndNewlines)
                            model.mutate { $0.mammouth.probeCommand = trimmed.isEmpty ? nil : trimmed }
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
                }
            }
        }

        budgetCard(
            title: "Crédits mensuels Gemini (AI Pro / Ultra)",
            config: model.state.settings.geminiMonthly,
            onChange: { next in model.mutate { $0.geminiMonthly = next } },
            onStep: { delta in model.adjustBudget(accountID: ProviderKind.geminiMonthlyCredits.accountID, provider: .geminiMonthlyCredits, delta: delta) }
        )

        budgetCard(
            title: "Budget API xAI (USD)",
            config: model.state.settings.xaiAPI,
            onChange: { next in model.mutate { $0.xaiAPI = next } },
            onStep: { delta in model.adjustBudget(accountID: ProviderKind.xaiAPI.accountID, provider: .xaiAPI, delta: delta) }
        )

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Offres personnalisées")
                    .font(.system(size: 13.5, weight: .semibold))
                HStack(spacing: 8) {
                    TextField("Nom de l'offre", text: $newOfferName)
                        .textFieldStyle(.roundedBorder)
                    Button("Ajouter") {
                        model.addOffer(named: newOfferName)
                        newOfferName = ""
                    }
                    .buttonStyle(.aimProminent)
                    .controlSize(.small)
                    .disabled(newOfferName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(model.state.settings.customOffers) { offer in
                    HStack {
                        Text(offer.name).font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Button("Retirer") { model.removeOffer(offer.id) }
                            .buttonStyle(.borderless)
                            .foregroundStyle(AIMPalette.critical)
                    }
                }
            }
        }
    }

    private func budgetCard(
        title: String,
        config: ManualBudgetConfig,
        onChange: @escaping (ManualBudgetConfig) -> Void,
        onStep: @escaping (Double) -> Void
    ) -> some View {
        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(title).font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Picker("Mode", selection: Binding(
                        get: { config.mode },
                        set: { m in var c = config; c.mode = m; onChange(c) }
                    )) {
                        ForEach(ManualBudgetMode.allCases, id: \.self) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 170)
                }

                HStack(spacing: 12) {
                    OptionalNumberField(
                        title: "Plafond (\(config.unit))",
                        value: Binding(get: { config.monthlyLimit }, set: { v in var c = config; c.monthlyLimit = v; onChange(c) })
                    )
                    if config.mode == .balance {
                        OptionalNumberField(
                            title: "Solde restant (\(config.unit))",
                            value: Binding(get: { config.manualBalance }, set: { v in var c = config; c.manualBalance = v; onChange(c) })
                        )
                    } else {
                        OptionalNumberField(
                            title: "Dépense cumulée (\(config.unit))",
                            value: Binding(get: { config.manualSpend }, set: { v in var c = config; c.manualSpend = v; onChange(c) })
                        )
                    }
                }

                HStack(spacing: 8) {
                    Button("−10") { onStep(-10) }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                    Button("+10") { onStep(10) }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                    Spacer()
                    Toggle("Validité :", isOn: Binding(
                        get: { config.validUntil != nil },
                        set: { on in var c = config; c.validUntil = on ? ResetCalendar.startOfNextMonth(after: Date()) : nil; onChange(c) }
                    ))
                    .controlSize(.small)
                    if let d = config.validUntil {
                        DatePicker("", selection: Binding(get: { d }, set: { v in var c = config; c.validUntil = v; onChange(c) }), displayedComponents: .date)
                            .labelsHidden()
                    }
                }

                HStack(spacing: 8) {
                    TextField("Sonde shell facultative (JSON)", text: Binding(
                        get: { config.probeCommand ?? "" },
                        set: { v in
                            var c = config
                            let trimmed = v.trimmingCharacters(in: .whitespacesAndNewlines)
                            c.probeCommand = trimmed.isEmpty ? nil : trimmed
                            onChange(c)
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))

                    Button("Tester") {
                        let cmd = config.probeCommand ?? ""
                        Task { settingsFeedback = await model.testProbe(cmd) }
                    }
                    .buttonStyle(.aimGhost)
                    .controlSize(.small)
                    .disabled((config.probeCommand ?? "").isEmpty)
                }
            }
        }
    }

    // MARK: - Projects Tab

    @ViewBuilder
    private var projectsTab: some View {
        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 9) {
                SectionTitleRow(title: "Fichiers .env locaux (lecture seule)")
                TextField("Dossier", text: Binding(
                    get: { model.state.settings.envDirectory },
                    set: { v in model.mutate { $0.envDirectory = v } }
                ))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                Text("AIM y lit les fichiers `env` et `*.env` pour afficher l'indice masqué des clés ; le fichier `env` sert aussi de source de repli pour les clés API.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitleRow(title: "Dossiers projets scannés (lecture seule)")
                if model.state.settings.projectRoots.isEmpty {
                    Text("Aucun dossier configuré.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.state.settings.projectRoots, id: \.self) { root in
                        HStack {
                            Image(systemName: "folder")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text(root)
                                .font(.system(size: 12, design: .monospaced))
                            Spacer()
                            Button("Retirer") { model.removeRoot(root) }
                                .buttonStyle(.borderless)
                                .foregroundStyle(AIMPalette.critical)
                                .controlSize(.small)
                        }
                    }
                }
                HStack(spacing: 8) {
                    TextField("~/Coding ou ~/Projects", text: $newRoot)
                        .textFieldStyle(.roundedBorder)
                    Button("Ajouter") {
                        model.addRoot(newRoot)
                        newRoot = ""
                    }
                    .buttonStyle(.aimProminent)
                    .controlSize(.small)
                    .disabled(newRoot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button("Parcourir…") { importingFolder = true }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                }
            }
        }

        SurfaceCard(padding: 14) {
            VStack(alignment: .leading, spacing: 9) {
                SectionTitleRow(title: "Scanner de backlog")
                Toggle("Lire les tâches « à faire » et « à l'arrêt » de Studio Review", isOn: Binding(
                    get: { model.state.settings.includeStudioReviewTasks },
                    set: { v in
                        model.mutate { $0.includeStudioReviewTasks = v }
                        model.refresh()
                    }
                ))
                Toggle("Lire les issues GitHub ouvertes via `gh`", isOn: Binding(
                    get: { model.state.settings.includeGitHubIssues },
                    set: { v in
                        model.mutate { $0.includeGitHubIssues = v }
                        model.refresh()
                    }
                ))
                Text("Lit directement en lecture seule les tâches `a_faire` et `a_l_arret` de `~/.local/share/studio-review/` (hors vidéos publiées), ainsi que les projets dormants (≥ 10 j), branches en cours, marqueurs TODO/FIXME/BUG et fichiers TACHES.md / ROADMAP.md / REPRISE.md / IDEES.md. Ignore `_worktrees`, `_archives`, `_backups`, `_travail` et `.fcpbundle`.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct OptionalNumberField: View {
    var title: String
    @Binding var value: Double?
    @State private var text: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField("—", text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .onAppear { syncFromValue() }
                .onChange(of: value) { syncFromValue() }
                .onSubmit { commit() }
                .onChange(of: text) { commitIfValid() }
        }
    }

    private func syncFromValue() {
        let formatted = value.map { v in
            abs(v - v.rounded()) < 0.005 ? String(Int(v.rounded())) : String(format: "%.2f", v)
        } ?? ""
        if text != formatted { text = formatted }
    }

    private func commitIfValid() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        if trimmed.isEmpty {
            if value != nil { value = nil }
            return
        }
        if let parsed = Double(trimmed), parsed >= 0, parsed != value {
            value = parsed
        }
    }

    private func commit() {
        commitIfValid()
        syncFromValue()
    }
}
