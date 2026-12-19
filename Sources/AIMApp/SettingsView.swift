import SwiftUI
import UniformTypeIdentifiers
import AIMCore

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var importingFolder = false
    @State private var newRoot = ""
    @State private var newOfferName = ""

    @State private var anthropicDrafts: [String: String] = [:]
    @State private var newProfileID = ""
    @State private var newProfileOrg = ""
    @State private var newProfileDir = ""
    @State private var openaiDraft = ""
    @State private var openaiAdminDraft = ""
    @State private var xaiDraft = ""
    @State private var xaiMgmtDraft = ""
    @State private var geminiDraft = ""
    @State private var elevenLabsDraft = ""
    @State private var mammouthDraft = ""

    @State private var settingsFeedback: String?
    @State private var testingKey: String?

    var body: some View {
        VStack(spacing: 0) {
            if let feedback = settingsFeedback {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(AIMPalette.healthy)
                    Text(feedback)
                        .font(.system(size: 12))
                        .lineLimit(2)
                    Spacer()
                    Button { settingsFeedback = nil } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(AIMPalette.healthy.opacity(0.12))
                Divider()
            }

            TabView {
                generalTab
                    .tabItem { Label("Général", systemImage: "gearshape") }
                anthropicTab
                    .tabItem { Label("Anthropic", systemImage: "cpu") }
                apiKeysTab
                    .tabItem { Label("Clés API", systemImage: "key") }
                budgetsTab
                    .tabItem { Label("Budgets & Outils", systemImage: "sparkles") }
                projectsTab
                    .tabItem { Label("Projets & Passif", systemImage: "folder") }
            }
            .padding(16)
        }
        .frame(width: 700, height: 660)
        .preferredColorScheme(model.state.settings.appearance.colorScheme)
        .fileImporter(isPresented: $importingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                model.addRoot(url.path)
            }
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        Form {
            Section("Apparence & données") {
                Picker("Thème", selection: Binding(
                    get: { model.state.settings.appearance },
                    set: { v in model.mutate { $0.appearance = v } }
                )) {
                    ForEach(AppearanceMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Toggle("Mode démonstration", isOn: Binding(
                    get: { model.state.settings.demoMode },
                    set: { v in model.mutate { $0.demoMode = v } }
                ))

                Toggle("Afficher l'e-mail des comptes", isOn: Binding(
                    get: { model.state.settings.showIdentity },
                    set: { v in model.mutate { $0.showIdentity = v } }
                ))

                Toggle("Afficher les quotas 5 h (sessions courtes)", isOn: Binding(
                    get: { model.state.settings.showSessionWindows },
                    set: { v in model.mutate { $0.showSessionWindows = v } }
                ))
                Text("Désactivé par défaut pour privilégier les quotas hebdomadaires et mensuels (cartes, barre des menus, Top marges et mode passif).")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Stepper(
                    "Actualisation toutes les \(model.state.settings.refreshMinutes) min",
                    value: Binding(
                        get: { model.state.settings.refreshMinutes },
                        set: { v in model.mutate { $0.refreshMinutes = v }; model.restartTimer() }
                    ),
                    in: 2...180,
                    step: 5
                )
            }

            Section("Système & Raccourci") {
                Toggle("Lancer AIM au démarrage de macOS", isOn: Binding(
                    get: { LaunchAtLoginManager.isEnabled },
                    set: { v in
                        if let err = LaunchAtLoginManager.setEnabled(v) {
                            model.statusMessage = err
                        } else {
                            model.statusMessage = v ? "AIM s'ouvrira automatiquement au démarrage." : "Lancement au démarrage désactivé."
                        }
                    }
                ))
                .disabled(!LaunchAtLoginManager.isBundledApp)

                Text(LaunchAtLoginManager.statusDescription)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Toggle("Raccourci global ⌘ ; (ouvrir / masquer le cockpit)", isOn: Binding(
                    get: { model.state.settings.globalHotkeyEnabled },
                    set: { v in
                        model.mutate { $0.globalHotkeyEnabled = v }
                        GlobalHotkeyManager.shared.setEnabled(v)
                    }
                ))
                Text("Fonctionne depuis n'importe quelle application macOS (AZERTY & QWERTY) sans autorisation Accessibilité.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Section("Alertes & mode passif") {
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

            Section("Auto-pilote anti-gâchis") {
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

                Text("Seules les tâches cochées « Auto » dans Mode passif peuvent être lancées (max \(model.state.settings.autopilot.maxLaunchesPerCycle) lancement par compte et par cycle de reset). Le prompt est envoyé automatiquement dans l'onglet sans écraser le presse-papiers.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Section("Sessions") {
                Picker("Terminal", selection: Binding(
                    get: { model.state.settings.terminal },
                    set: { v in model.mutate { $0.terminal = v } }
                )) {
                    ForEach(TerminalApp.allCases, id: \.self) { t in
                        Text(t.title).tag(t)
                    }
                }

                if model.state.settings.terminal == .iterm2 {
                    Toggle("Ouvrir dans un onglet de la fenêtre Hotkey iTerm2", isOn: Binding(
                        get: { model.state.settings.itermOpenInHotkeyWindow },
                        set: { v in model.mutate { $0.itermOpenInHotkeyWindow = v } }
                    ))
                    Text("Si une fenêtre Hotkey iTerm2 est active, ouvre un nouvel onglet dedans et la révèle (sinon un onglet dans la fenêtre courante).")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Toggle("Injecter la clé API depuis le trousseau au lancement", isOn: Binding(
                    get: { model.state.settings.passAPIKeyToSession },
                    set: { v in model.mutate { $0.passAPIKeyToSession = v } }
                ))
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Anthropic Multi-Profile Tab

    private var anthropicTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Chaque profil Anthropic regroupe son abonnement Claude Code (via CodexBar), son essai Claude Duet et ses crédits API. Un profil supplémentaire correspond à un autre dossier de configuration Claude Code (CLAUDE_CONFIG_DIR).")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                ForEach(model.state.settings.anthropicProfiles) { profile in
                    anthropicProfileCard(profile)
                }

                addProfileCard
            }
            .padding(4)
        }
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
                        .buttonStyle(.borderedProminent)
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
                    Text(profile.displayName)
                        .font(.system(size: 14, weight: .semibold))
                    Text(profile.configDir)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if model.state.settings.anthropicProfiles.count > 1 {
                        Button("Retirer") {
                            let id = profile.id
                            model.mutate { $0.anthropicProfiles.removeAll { $0.id == id } }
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

    private var apiKeysTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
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
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("API OpenAI (crédit payé)")
                                .font(.system(size: 13.5, weight: .semibold))
                            Spacer()
                            PillBadge(text: "Pay-as-you-go", color: .secondary)
                        }
                        secretControls(account: .openai, placeholder: "OPENAI_API_KEY", draft: $openaiDraft)
                        Divider().opacity(0.5)
                        secretControls(account: .openaiAdmin, placeholder: "OPENAI_ADMIN_KEY (optionnelle, lecture des coûts mensuels)", draft: $openaiAdminDraft)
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
            .padding(4)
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
                .buttonStyle(.borderedProminent)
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
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!origin.isConfigured || testingKey != nil)

                if origin == .keychain {
                    Button("Effacer") {
                        Task { settingsFeedback = await model.clearSecret(account) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - Gemini & Budgets Tab

    private var budgetsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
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
                                    let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
                                    model.mutate { $0.geminiOpenClaw.probeCommand = t.isEmpty ? nil : t }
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
                                    let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
                                    model.mutate { $0.mammouth.probeCommand = t.isEmpty ? nil : t }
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
                            .buttonStyle(.borderedProminent)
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
            .padding(4)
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
                    Button("+10") { onStep(10) }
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
                .buttonStyle(.bordered)
                .controlSize(.small)

                HStack(spacing: 8) {
                    TextField("Sonde shell facultative (JSON)", text: Binding(
                        get: { config.probeCommand ?? "" },
                        set: { v in
                            var c = config
                            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
                            c.probeCommand = t.isEmpty ? nil : t
                            onChange(c)
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))

                    Button("Tester") {
                        let cmd = config.probeCommand ?? ""
                        Task { settingsFeedback = await model.testProbe(cmd) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled((config.probeCommand ?? "").isEmpty)
                }
            }
        }
    }

    // MARK: - Projects Tab

    private var projectsTab: some View {
        Form {
            Section("Fichiers .env (lecture seule)") {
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

            Section("Dossiers projets scannés (lecture seule)") {
                if model.state.settings.projectRoots.isEmpty {
                    Text("Aucun dossier configuré.").foregroundStyle(.secondary)
                } else {
                    ForEach(model.state.settings.projectRoots, id: \.self) { root in
                        HStack {
                            Text(root).font(.system(size: 12, design: .monospaced))
                            Spacer()
                            Button("Retirer") { model.removeRoot(root) }
                                .buttonStyle(.borderless)
                                .foregroundStyle(AIMPalette.critical)
                        }
                    }
                }
                HStack {
                    TextField("~/Coding ou ~/Projects", text: $newRoot).textFieldStyle(.roundedBorder)
                    Button("Ajouter") { model.addRoot(newRoot); newRoot = "" }
                        .disabled(newRoot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Parcourir…") { importingFolder = true }
                }
            }

            Section("Scanner") {
                Toggle("Lire les issues GitHub ouvertes via `gh`", isOn: Binding(
                    get: { model.state.settings.includeGitHubIssues },
                    set: { v in model.mutate { $0.includeGitHubIssues = v } }
                ))
                Text("Repère les projets dormants (≥ 10 j), branches en cours, marqueurs TODO/FIXME/BUG et fichiers TACHES.md / ROADMAP.md / REPRISE.md / IDEES.md. Ignore `_worktrees`, `_archives`, `_backups`, `_travail` et `.fcpbundle`.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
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
