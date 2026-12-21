import SwiftUI
import AIMCore

enum QuickEditTarget: Identifiable {
    case anthropicProfile(String)
    case openaiOrg(orgID: String, linkedAccountID: String?)
    case openClaw
    case geminiAPI
    case mammouth

    var id: String {
        switch self {
        case .anthropicProfile(let id): return "anthropic:\(id)"
        case .openaiOrg(let orgID, _): return "openai:\(orgID)"
        case .openClaw: return "openclaw"
        case .geminiAPI: return "gemini-api"
        case .mammouth: return "mammouth"
        }
    }
}

/// Unified inline editor sheet opened from account cards or API credit pools (pencil button)
/// so promotional credits, prepaid balances, grant/expiry dates, and trials share a single form.
struct QuickEditAccountSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var model: AppModel
    var target: QuickEditTarget
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            switch target {
            case .anthropicProfile(let profileID):
                AnthropicProfileQuickEditor(model: model, profileID: profileID, onClose: { dismiss() })
            case .openaiOrg(let orgID, let linkedAccountID):
                OpenAIOrgQuickEditor(model: model, orgID: orgID, linkedAccountID: linkedAccountID, onClose: { dismiss() })
            case .openClaw:
                OpenClawQuickEditor(model: model, onClose: { dismiss() })
            case .geminiAPI:
                GeminiAPIQuickEditor(model: model, onClose: { dismiss() })
            case .mammouth:
                MammouthQuickEditor(model: model, onClose: { dismiss() })
            }
        }
        .padding(20)
        .frame(width: 515)
        .background(t.canvas)
        .preferredColorScheme(model.state.settings.appearance.colorScheme)
    }
}

private struct AnthropicProfileQuickEditor: View {
    var model: AppModel
    var profileID: String
    var onClose: () -> Void

    @State private var apiLimit: Double?
    @State private var apiMode: ManualBudgetMode = .balance
    @State private var apiBalance: Double?
    @State private var apiSpend: Double?
    @State private var purchasedUSD: Double?
    @State private var hasDateGranted = false
    @State private var dateGranted = Date()
    @State private var hasAPIValidUntil = false
    @State private var apiValidUntil = ResetCalendar.startOfNextMonth(after: Date())

    @State private var duetEnabled = true
    @State private var duetUsed: Double?
    @State private var hasDuetValidUntil = false
    @State private var duetValidUntil = Date().addingTimeInterval(14 * 86_400)

    private var orgTitle: String {
        if let pool = model.state.apiPools.first(where: { $0.orgID == profileID }),
           pool.organizationName != profileID {
            return "\(profileID) · \(pool.organizationName)"
        }
        return profileID
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Profil & Crédits Anthropic")
                    .font(.system(size: 16, weight: .semibold))
                Text(orgTitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            SurfaceCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitleRow(title: "Crédits API offerts & prépayé")

                    Picker("Mode", selection: $apiMode) {
                        ForEach(ManualBudgetMode.allCases, id: \.self) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 10) {
                        OptionalNumberField(title: "Offerts ($)", value: $apiLimit)
                        if apiMode == .balance {
                            OptionalNumberField(title: "Restants ($)", value: $apiBalance)
                        } else {
                            OptionalNumberField(title: "Dépensé ($)", value: $apiSpend)
                        }
                        OptionalNumberField(title: "Prépayé acheté ($)", value: $purchasedUSD)
                    }

                    HStack(spacing: 16) {
                        Toggle("Accordé le", isOn: $hasDateGranted)
                        if hasDateGranted {
                            DatePicker("", selection: $dateGranted, displayedComponents: .date)
                                .labelsHidden()
                        }
                        Spacer()
                        Toggle("Expire le", isOn: $hasAPIValidUntil)
                        if hasAPIValidUntil {
                            DatePicker("", selection: $apiValidUntil, displayedComponents: .date)
                                .labelsHidden()
                        }
                    }
                    .controlSize(.small)
                }
            }

            SurfaceCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitleRow(title: "Essai & Crédits Claude Duet")
                    Toggle("Afficher le suivi Claude Duet", isOn: $duetEnabled)
                        .controlSize(.small)
                    if duetEnabled {
                        HStack(spacing: 12) {
                            OptionalNumberField(title: "Consommé manuel (%)", value: $duetUsed)
                                .frame(maxWidth: 165)
                            Spacer()
                            Toggle("Fin d'essai :", isOn: $hasDuetValidUntil)
                                .controlSize(.small)
                            if hasDuetValidUntil {
                                DatePicker("", selection: $duetValidUntil, displayedComponents: .date)
                                    .labelsHidden()
                            }
                        }
                    }
                }
            }

            HStack {
                Button("Annuler") { onClose() }
                    .buttonStyle(.aimGhost)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Enregistrer") {
                    save()
                    onClose()
                }
                .buttonStyle(.aimProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear { load() }
    }

    private func load() {
        let pool = model.state.apiPools.first(where: { $0.orgID == profileID })
        let p = model.state.settings.anthropicProfiles.first(where: { $0.id == profileID })

        if let promo = pool?.promotionalCredit {
            apiLimit = promo.grantedUSD
            apiMode = .balance
            apiBalance = promo.remainingUSD
            apiSpend = promo.spentUSD
            if let dg = promo.dateGranted {
                hasDateGranted = true
                dateGranted = dg
            }
            if let exp = promo.expiresAt, !promo.isEstimated {
                hasAPIValidUntil = true
                apiValidUntil = exp
            } else if let d = p?.apiBudget.validUntil {
                hasAPIValidUntil = true
                apiValidUntil = d
            }
        } else if let p {
            apiLimit = p.apiBudget.monthlyLimit
            apiMode = p.apiBudget.mode
            apiBalance = p.apiBudget.manualBalance
            apiSpend = p.apiBudget.manualSpend
            if let dg = p.apiBudget.dateGranted {
                hasDateGranted = true
                dateGranted = dg
            }
            if let d = p.apiBudget.validUntil {
                hasAPIValidUntil = true
                apiValidUntil = d
            }
        }

        purchasedUSD = pool?.purchasedCredit?.remainingUSD ?? p?.apiBudget.purchasedBalanceUSD

        if let p {
            duetEnabled = p.duetTrial.enabled
            duetUsed = p.duetTrial.usedPercent
            if let d = p.duetTrial.validUntil {
                hasDuetValidUntil = true
                duetValidUntil = d
            }
        }
    }

    private func save() {
        let limit = apiLimit, mode = apiMode, bal = apiBalance, sp = apiSpend, purch = purchasedUSD
        let grantDate: Date? = hasDateGranted ? dateGranted : nil
        let apiDate: Date? = hasAPIValidUntil ? apiValidUntil : nil
        let dEnabled = duetEnabled, dUsed = duetUsed
        let duetDate: Date? = hasDuetValidUntil ? duetValidUntil : nil
        let resolvedRem: Double? = {
            if mode == .balance { return bal }
            if let l = limit, let s = sp { return max(0, l - s) }
            return nil
        }()
        model.mutate { settings in
            guard let idx = settings.anthropicProfiles.firstIndex(where: { $0.id == profileID }) else { return }
            settings.anthropicProfiles[idx].apiBudget.monthlyLimit = limit
            settings.anthropicProfiles[idx].apiBudget.mode = mode
            settings.anthropicProfiles[idx].apiBudget.manualBalance = bal
            settings.anthropicProfiles[idx].apiBudget.manualSpend = sp
            settings.anthropicProfiles[idx].apiBudget.purchasedBalanceUSD = purch
            settings.anthropicProfiles[idx].apiBudget.dateGranted = grantDate
            settings.anthropicProfiles[idx].apiBudget.validUntil = apiDate
            settings.anthropicProfiles[idx].duetTrial.enabled = dEnabled
            settings.anthropicProfiles[idx].duetTrial.usedPercent = dUsed
            settings.anthropicProfiles[idx].duetTrial.validUntil = duetDate
        }
        if resolvedRem != nil || purch != nil {
            model.updatePoolCredits(
                orgID: profileID,
                grantedUSD: limit,
                remainingUSD: resolvedRem,
                purchasedUSD: purch,
                dateGranted: grantDate,
                expiresAt: apiDate
            )
        }
    }
}

private struct OpenClawQuickEditor: View {
    var model: AppModel
    var onClose: () -> Void

    @State private var usedPercent: Double?
    @State private var windowKind: WindowKind = .daily
    @State private var hasReset = false
    @State private var resetsAt = Date().addingTimeInterval(24 * 3600)
    @State private var hasValidUntil = false
    @State private var validUntil = Date().addingTimeInterval(30 * 86_400)
    @State private var probeCommand = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Gemini · OpenClaw")
                .font(.system(size: 16, weight: .semibold))

            SurfaceCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Button("0 % (dispo)") { usedPercent = 0 }
                        Button("50 %") { usedPercent = 50 }
                        Button("100 % (épuisé)") { usedPercent = 100 }
                    }
                    .buttonStyle(.aimGhost)
                    .controlSize(.small)

                    HStack(spacing: 10) {
                        OptionalNumberField(title: "Utilisé (%)", value: $usedPercent)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Cycle")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Picker("Cycle", selection: $windowKind) {
                                Text("5 h").tag(WindowKind.session)
                                Text("24 h").tag(WindowKind.daily)
                                Text("Hebdo").tag(WindowKind.weekly)
                                Text("Mensuel").tag(WindowKind.monthly)
                            }
                            .labelsHidden()
                        }
                    }

                    Toggle("Date/heure du prochain reset", isOn: $hasReset)
                        .controlSize(.small)
                    if hasReset {
                        DatePicker("Reset", selection: $resetsAt, displayedComponents: [.date, .hourAndMinute])
                            .controlSize(.small)
                    }

                    Toggle("Date de validité du quota", isOn: $hasValidUntil)
                        .controlSize(.small)
                    if hasValidUntil {
                        DatePicker("Valable jusqu'au", selection: $validUntil, displayedComponents: .date)
                            .controlSize(.small)
                    }

                    TextField("Sonde shell facultative (JSON { usedPercent, resetsAt })", text: $probeCommand)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }
            }

            HStack {
                Button("Annuler") { onClose() }
                    .buttonStyle(.aimGhost)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Enregistrer") {
                    let u = usedPercent, wk = windowKind
                    let r: Date? = hasReset ? resetsAt : nil
                    let v: Date? = hasValidUntil ? validUntil : nil
                    let p = probeCommand.trimmingCharacters(in: .whitespacesAndNewlines)
                    model.mutate { settings in
                        settings.geminiOpenClaw.usedPercent = u
                        settings.geminiOpenClaw.windowKind = wk
                        settings.geminiOpenClaw.resetsAt = r
                        settings.geminiOpenClaw.validUntil = v
                        settings.geminiOpenClaw.probeCommand = p.isEmpty ? nil : p
                    }
                    onClose()
                }
                .buttonStyle(.aimProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            let c = model.state.settings.geminiOpenClaw
            usedPercent = c.usedPercent
            windowKind = c.windowKind
            if let r = c.resetsAt { hasReset = true; resetsAt = r }
            if let v = c.validUntil { hasValidUntil = true; validUntil = v }
            probeCommand = c.probeCommand ?? ""
        }
    }
}

private struct GeminiAPIQuickEditor: View {
    var model: AppModel
    var onClose: () -> Void

    @State private var limit: Double? = 100
    @State private var mode: ManualBudgetMode = .balance
    @State private var balance: Double?
    @State private var spend: Double?
    @State private var purchasedUSD: Double?
    @State private var hasValidUntil = false
    @State private var validUntil = ResetCalendar.startOfNextMonth(after: Date())

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("API Gemini · 100 $/mois")
                .font(.system(size: 16, weight: .semibold))

            SurfaceCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Mode", selection: $mode) {
                        ForEach(ManualBudgetMode.allCases, id: \.self) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 10) {
                        OptionalNumberField(title: "Plafond ($)", value: $limit)
                        if mode == .balance {
                            OptionalNumberField(title: "Restants ($)", value: $balance)
                        } else {
                            OptionalNumberField(title: "Dépensé ($)", value: $spend)
                        }
                        OptionalNumberField(title: "Prépayé ($)", value: $purchasedUSD)
                    }

                    Toggle("Date de validité / renouvellement personnalisée", isOn: $hasValidUntil)
                        .controlSize(.small)
                    if hasValidUntil {
                        DatePicker("Valable jusqu'au", selection: $validUntil, displayedComponents: .date)
                            .controlSize(.small)
                    }
                }
            }

            HStack {
                Button("Annuler") { onClose() }
                    .buttonStyle(.aimGhost)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Enregistrer") {
                    let l = limit, m = mode, b = balance, s = spend, p = purchasedUSD
                    let v: Date? = hasValidUntil ? validUntil : nil
                    let rem: Double? = m == .balance ? b : ((l != nil && s != nil) ? max(0, l! - s!) : nil)
                    model.mutate { settings in
                        settings.geminiAPI.monthlyLimit = l
                        settings.geminiAPI.mode = m
                        settings.geminiAPI.manualBalance = b
                        settings.geminiAPI.manualSpend = s
                        settings.geminiAPI.purchasedBalanceUSD = p
                        settings.geminiAPI.validUntil = v
                    }
                    if rem != nil || p != nil {
                        model.updatePoolCredits(
                            orgID: ProviderKind.geminiAPI.accountID,
                            grantedUSD: l,
                            remainingUSD: rem,
                            purchasedUSD: p,
                            dateGranted: nil,
                            expiresAt: v
                        )
                    }
                    onClose()
                }
                .buttonStyle(.aimProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            let c = model.state.settings.geminiAPI
            limit = c.monthlyLimit
            mode = c.mode
            balance = c.manualBalance
            spend = c.manualSpend
            purchasedUSD = c.purchasedBalanceUSD
            if let v = c.validUntil { hasValidUntil = true; validUntil = v }
        }
    }
}

private struct MammouthQuickEditor: View {
    var model: AppModel
    var onClose: () -> Void

    @State private var planName = "Standard"
    @State private var usedPercent: Double?
    @State private var hasReset = false
    @State private var resetsAt = ResetCalendar.startOfNextMonth(after: Date())
    @State private var apiLimit: Double?
    @State private var apiRemaining: Double?
    @State private var probeCommand = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Mammouth AI")
                .font(.system(size: 16, weight: .semibold))

            SurfaceCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Formule")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Picker("Formule", selection: $planName) {
                                Text("Starter").tag("Starter")
                                Text("Standard").tag("Standard")
                                Text("Expert").tag("Expert")
                                Text("API seul").tag("API")
                            }
                            .labelsHidden()
                        }
                        OptionalNumberField(title: "Quota utilisé (%)", value: $usedPercent)
                    }

                    HStack(spacing: 8) {
                        Button("0 %") { usedPercent = 0 }
                        Button("25 %") { usedPercent = 25 }
                        Button("50 %") { usedPercent = 50 }
                        Button("100 %") { usedPercent = 100 }
                    }
                    .buttonStyle(.aimGhost)
                    .controlSize(.small)

                    Toggle("Date de renouvellement / reset", isOn: $hasReset)
                        .controlSize(.small)
                    if hasReset {
                        DatePicker("Renouvellement", selection: $resetsAt, displayedComponents: .date)
                            .controlSize(.small)
                    }

                    HStack(spacing: 10) {
                        OptionalNumberField(title: "Crédits API inclus ($)", value: $apiLimit)
                        OptionalNumberField(title: "API restant ($)", value: $apiRemaining)
                    }

                    TextField("Sonde shell facultative (JSON { usedPercent, resetsAt })", text: $probeCommand)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }
            }

            HStack {
                Button("Annuler") { onClose() }
                    .buttonStyle(.aimGhost)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Enregistrer") {
                    let plan = planName
                    let u = usedPercent
                    let r: Date? = hasReset ? resetsAt : nil
                    let al = apiLimit, ar = apiRemaining
                    let p = probeCommand.trimmingCharacters(in: .whitespacesAndNewlines)
                    model.mutate { settings in
                        settings.mammouth.enabled = true
                        settings.mammouth.planName = plan
                        settings.mammouth.usedPercent = u
                        settings.mammouth.resetsAt = r
                        settings.mammouth.validUntil = r
                        settings.mammouth.apiCredits.monthlyLimit = al
                        settings.mammouth.apiCredits.mode = .balance
                        settings.mammouth.apiCredits.manualBalance = ar
                        settings.mammouth.probeCommand = p.isEmpty ? nil : p
                    }
                    onClose()
                }
                .buttonStyle(.aimProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            let m = model.state.settings.mammouth
            planName = m.planName
            usedPercent = m.usedPercent
            if let r = m.resetsAt ?? m.validUntil { hasReset = true; resetsAt = r }
            apiLimit = m.apiCredits.monthlyLimit
            apiRemaining = m.apiCredits.manualBalance
            probeCommand = m.probeCommand ?? ""
        }
    }
}

private struct OpenAIOrgQuickEditor: View {
    var model: AppModel
    var orgID: String
    var linkedAccountID: String?
    var onClose: () -> Void

    @State private var displayName = ""
    @State private var organizationName = ""
    @State private var emailHint = ""
    @State private var benefitEnabled = true
    @State private var recurringMonthlyUSD: Double? = 100
    @State private var cycleLimitUSD: Double? = 100
    @State private var mode: ManualBudgetMode = .balance
    @State private var balanceUSD: Double? = 100
    @State private var spendUSD: Double? = 0
    @State private var purchasedUSD: Double?
    @State private var hasDateGranted = false
    @State private var dateGranted = Date()
    @State private var hasValidUntil = true
    @State private var validUntil = ResetCalendar.startOfNextMonth(after: Date())
    @State private var hasPurchasedExpiry = false
    @State private var purchasedExpiresAt = Date().addingTimeInterval(365 * 86_400)

    private var linkedAccount: AccountReport? {
        guard let id = resolvedLinkedAccountID else { return nil }
        return model.state.activeAccounts.first(where: { $0.accountID == id })
    }

    private var resolvedLinkedAccountID: String? {
        if let linkedAccountID, !linkedAccountID.isEmpty { return linkedAccountID }
        if let existing = model.state.settings.effectiveOpenAIOrgs.first(where: { $0.id == orgID })?.linkedAccountID {
            return existing
        }
        return orgID == ProviderKind.openaiAPI.accountID ? ProviderKind.chatgptCodex.accountID : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Organisation & Crédits API OpenAI")
                    .font(.system(size: 16, weight: .semibold))
                HStack(spacing: 6) {
                    Text(orgID)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if let acc = linkedAccount {
                        Text("· lié à \(acc.displayName)\(acc.planLabel.map { " (\($0))" } ?? "")")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            SurfaceCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Nom affiché").font(.system(size: 11)).foregroundStyle(.secondary)
                            TextField("API OpenAI", text: $displayName)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Organisation Platform").font(.system(size: 11)).foregroundStyle(.secondary)
                            TextField("Personal, Studio…", text: $organizationName)
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("E-mail du compte (facultatif)").font(.system(size: 11)).foregroundStyle(.secondary)
                        TextField("compte@exemple.com", text: $emailHint)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }

            SurfaceCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Avantage abonnement ChatGPT lié (crédits API mensuels)", isOn: $benefitEnabled)
                        .font(.system(size: 12.5, weight: .semibold))

                    if benefitEnabled {
                        Text("Les crédits non utilisés expirent à chaque renouvellement mensuel sans report (consommés avant le prépayé, hors Codex via clé API).")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            Text("Palier :")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            ForEach([100.0, 200.0, 500.0], id: \.self) { tier in
                                Button("\(Int(tier)) $/mois") {
                                    let oldTier = recurringMonthlyUSD
                                    recurringMonthlyUSD = tier
                                    if cycleLimitUSD == nil || cycleLimitUSD == oldTier {
                                        cycleLimitUSD = tier
                                    }
                                    if balanceUSD == nil || balanceUSD == oldTier {
                                        balanceUSD = tier
                                    }
                                }
                                .buttonStyle(.aimGhost)
                                .controlSize(.small)
                            }
                            Spacer()
                            OptionalNumberField(title: "Mensuel plein ($)", value: $recurringMonthlyUSD)
                                .frame(width: 115)
                        }

                        Picker("Mode", selection: $mode) {
                            ForEach(ManualBudgetMode.allCases, id: \.self) { m in
                                Text(m.title).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)

                        HStack(spacing: 10) {
                            OptionalNumberField(title: "Offerts ce cycle ($)", value: $cycleLimitUSD)
                            if mode == .balance {
                                OptionalNumberField(title: "Restants ($)", value: $balanceUSD)
                            } else {
                                OptionalNumberField(title: "Dépensé ($)", value: $spendUSD)
                            }
                            OptionalNumberField(title: "Prépayé acheté ($)", value: $purchasedUSD)
                        }

                        HStack(spacing: 14) {
                            Toggle("Accordé le", isOn: $hasDateGranted)
                            if hasDateGranted {
                                DatePicker("", selection: $dateGranted, displayedComponents: .date)
                                    .labelsHidden()
                            }
                            Spacer()
                            Toggle("Expire / renouvelle le", isOn: $hasValidUntil)
                            if hasValidUntil {
                                DatePicker("", selection: $validUntil, displayedComponents: .date)
                                    .labelsHidden()
                            }
                        }
                        .controlSize(.small)

                        if (purchasedUSD ?? 0) > 0 {
                            HStack(spacing: 10) {
                                Toggle("Expiration du prépayé :", isOn: $hasPurchasedExpiry)
                                if hasPurchasedExpiry {
                                    DatePicker("", selection: $purchasedExpiresAt, displayedComponents: .date)
                                        .labelsHidden()
                                }
                                Spacer()
                            }
                            .controlSize(.small)
                        }
                    } else {
                        Text("Organisation suivie uniquement en crédit prépayé (pay-as-you-go), hors crédits offerts à écouler.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        OptionalNumberField(title: "Solde prépayé acheté ($)", value: $purchasedUSD)
                    }
                }
            }

            HStack {
                Button("Annuler") { onClose() }
                    .buttonStyle(.aimGhost)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Enregistrer") {
                    save()
                    onClose()
                }
                .buttonStyle(.aimProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear { load() }
    }

    private func load() {
        let existing = model.state.settings.effectiveOpenAIOrgs.first(where: { $0.id == orgID })
        let pool = model.state.apiPools.first(where: { $0.orgID == orgID })
        let inferredTier = OpenAIOrgConfig.inferredMonthlyTierUSD(fromPlanLabel: linkedAccount?.planLabel)

        if let existing {
            displayName = existing.displayName
            organizationName = existing.organizationName ?? ""
            emailHint = existing.emailHint ?? linkedAccount?.accountEmail ?? ""
            benefitEnabled = existing.hasPromotionalCredits
            recurringMonthlyUSD = existing.recurringMonthlyUSD ?? existing.apiBudget.monthlyLimit ?? inferredTier
            cycleLimitUSD = existing.apiBudget.monthlyLimit ?? recurringMonthlyUSD
            mode = existing.apiBudget.mode
            if existing.hasPromotionalCredits {
                balanceUSD = pool?.promotionalCredit?.remainingUSD ?? existing.apiBudget.manualBalance ?? cycleLimitUSD
                spendUSD = pool?.promotionalCredit?.spentUSD ?? existing.apiBudget.manualSpend ?? 0
                purchasedUSD = existing.apiBudget.purchasedBalanceUSD ?? pool?.purchasedCredit?.remainingUSD
            } else {
                balanceUSD = inferredTier
                spendUSD = 0
                purchasedUSD = existing.apiBudget.purchasedBalanceUSD ?? existing.apiBudget.manualBalance ?? pool?.purchasedCredit?.remainingUSD
            }
            if let dg = existing.apiBudget.dateGranted {
                hasDateGranted = true
                dateGranted = dg
            }
            if let exp = pool?.promotionalCredit?.expiresAt, pool?.promotionalCredit?.isEstimated == false {
                hasValidUntil = true
                validUntil = exp
            } else if let v = existing.apiBudget.validUntil {
                hasValidUntil = true
                validUntil = v
            } else {
                hasValidUntil = false
            }
            if let pExp = existing.apiBudget.purchasedExpiresAt ?? pool?.purchasedCredit?.expiresAt {
                hasPurchasedExpiry = true
                purchasedExpiresAt = pExp
            }
        } else {
            displayName = orgID == ProviderKind.openaiAPI.accountID ? "API OpenAI" : orgID
            organizationName = linkedAccount.map { "OpenAI · \($0.displayName)" } ?? "OpenAI Platform"
            emailHint = linkedAccount?.accountEmail ?? ""
            benefitEnabled = true
            recurringMonthlyUSD = inferredTier
            cycleLimitUSD = inferredTier
            mode = .balance
            balanceUSD = inferredTier
            spendUSD = 0
            purchasedUSD = nil
            hasDateGranted = true
            dateGranted = Date()
            hasValidUntil = false
        }
    }

    private func save() {
        let trimmedDisplay = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalDisplay = trimmedDisplay.isEmpty ? (orgID == ProviderKind.openaiAPI.accountID ? "API OpenAI" : orgID) : trimmedDisplay
        let trimmedOrg = organizationName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEmail = emailHint.trimmingCharacters(in: .whitespacesAndNewlines)

        let grantDate: Date? = (benefitEnabled && hasDateGranted) ? dateGranted : nil
        let expDate: Date? = (benefitEnabled && hasValidUntil) ? validUntil : nil
        let purchExpDate: Date? = ((purchasedUSD ?? 0) > 0 && hasPurchasedExpiry) ? purchasedExpiresAt : nil
        let tier = benefitEnabled ? (recurringMonthlyUSD ?? cycleLimitUSD ?? 100) : nil
        let cycleCap = benefitEnabled ? (cycleLimitUSD ?? tier ?? 100) : nil

        let budget: ManualBudgetConfig
        if benefitEnabled {
            budget = ManualBudgetConfig(
                monthlyLimit: cycleCap,
                mode: mode,
                manualBalance: mode == .balance ? (balanceUSD ?? cycleCap) : nil,
                manualSpend: mode == .spend ? (spendUSD ?? 0) : nil,
                unit: "USD",
                resetsAt: expDate,
                dateGranted: grantDate,
                validUntil: expDate,
                purchasedBalanceUSD: purchasedUSD,
                purchasedExpiresAt: purchExpDate
            )
        } else {
            budget = ManualBudgetConfig(
                monthlyLimit: nil,
                mode: .balance,
                manualBalance: purchasedUSD,
                manualSpend: nil,
                unit: "USD",
                purchasedBalanceUSD: purchasedUSD,
                purchasedExpiresAt: purchExpDate
            )
        }

        let updated = OpenAIOrgConfig(
            id: orgID,
            displayName: finalDisplay,
            organizationName: trimmedOrg.isEmpty ? nil : trimmedOrg,
            emailHint: trimmedEmail.isEmpty ? nil : trimmedEmail,
            linkedAccountID: resolvedLinkedAccountID,
            subscriptionBenefitEnabled: benefitEnabled,
            recurringMonthlyUSD: tier,
            apiBudget: budget
        )
        model.upsertOpenAIOrg(updated)
    }
}
