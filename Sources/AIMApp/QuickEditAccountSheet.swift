import SwiftUI
import AIMCore

enum QuickEditTarget: Identifiable {
    case anthropicProfile(String)
    case openClaw
    case geminiAPI
    case mammouth

    var id: String {
        switch self {
        case .anthropicProfile(let id): return "anthropic:\(id)"
        case .openClaw: return "openclaw"
        case .geminiAPI: return "gemini-api"
        case .mammouth: return "mammouth"
        }
    }
}

/// Fast inline editor sheet opened straight from any account card (pencil button) to update
/// validity dates, API credit balances, Claude Duet trials, or OpenClaw status without digging into Settings.
struct QuickEditAccountSheet: View {
    var model: AppModel
    var target: QuickEditTarget
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch target {
            case .anthropicProfile(let profileID):
                AnthropicProfileQuickEditor(model: model, profileID: profileID, onClose: { dismiss() })
            case .openClaw:
                OpenClawQuickEditor(model: model, onClose: { dismiss() })
            case .geminiAPI:
                GeminiAPIQuickEditor(model: model, onClose: { dismiss() })
            case .mammouth:
                MammouthQuickEditor(model: model, onClose: { dismiss() })
            }
        }
        .padding(20)
        .frame(width: 480)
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
    @State private var hasAPIValidUntil = false
    @State private var apiValidUntil = ResetCalendar.startOfNextMonth(after: Date())

    @State private var duetEnabled = true
    @State private var duetUsed: Double?
    @State private var hasDuetValidUntil = false
    @State private var duetValidUntil = Date().addingTimeInterval(14 * 86_400)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Profil Anthropic · \(profileID)")
                .font(.system(size: 16, weight: .semibold))

            GroupBox("Crédits API mensuels (200 $/mois)") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Mode", selection: $apiMode) {
                        ForEach(ManualBudgetMode.allCases, id: \.self) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 10) {
                        OptionalNumberField(title: "Plafond ($)", value: $apiLimit)
                        if apiMode == .balance {
                            OptionalNumberField(title: "Solde restant ($)", value: $apiBalance)
                        } else {
                            OptionalNumberField(title: "Dépensé ($)", value: $apiSpend)
                        }
                    }

                    Toggle("Date de validité / renouvellement personnalisée", isOn: $hasAPIValidUntil)
                    if hasAPIValidUntil {
                        DatePicker("Valable jusqu'au", selection: $apiValidUntil, displayedComponents: .date)
                    }
                }
                .padding(6)
            }

            GroupBox("Essai Claude Duet") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Afficher l'essai Claude Duet", isOn: $duetEnabled)
                    if duetEnabled {
                        OptionalNumberField(title: "Consommé (%)", value: $duetUsed)
                        Toggle("Date de fin d'essai", isOn: $hasDuetValidUntil)
                        if hasDuetValidUntil {
                            DatePicker("Expire le", selection: $duetValidUntil, displayedComponents: .date)
                        }
                    }
                }
                .padding(6)
            }

            HStack {
                Button("Annuler") { onClose() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Enregistrer") {
                    save()
                    onClose()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear { load() }
    }

    private func load() {
        guard let p = model.state.settings.anthropicProfiles.first(where: { $0.id == profileID }) else { return }
        apiLimit = p.apiBudget.monthlyLimit
        apiMode = p.apiBudget.mode
        apiBalance = p.apiBudget.manualBalance
        apiSpend = p.apiBudget.manualSpend
        if let d = p.apiBudget.validUntil {
            hasAPIValidUntil = true; apiValidUntil = d
        }
        duetEnabled = p.duetTrial.enabled
        duetUsed = p.duetTrial.usedPercent
        if let d = p.duetTrial.validUntil {
            hasDuetValidUntil = true; duetValidUntil = d
        }
    }

    private func save() {
        let limit = apiLimit, mode = apiMode, bal = apiBalance, sp = apiSpend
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
            settings.anthropicProfiles[idx].apiBudget.validUntil = apiDate
            settings.anthropicProfiles[idx].duetTrial.enabled = dEnabled
            settings.anthropicProfiles[idx].duetTrial.usedPercent = dUsed
            settings.anthropicProfiles[idx].duetTrial.validUntil = duetDate
        }
        if let resolvedRem, let limit {
            model.updatePoolCredits(
                orgID: profileID,
                grantedUSD: limit,
                remainingUSD: resolvedRem,
                purchasedUSD: nil,
                dateGranted: nil,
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

            HStack(spacing: 8) {
                Button("0 % (dispo)") { usedPercent = 0 }
                Button("50 %") { usedPercent = 50 }
                Button("100 % (épuisé)") { usedPercent = 100 }
            }
            .buttonStyle(.bordered)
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
            if hasReset {
                DatePicker("Reset", selection: $resetsAt, displayedComponents: [.date, .hourAndMinute])
            }

            Toggle("Date de validité du quota", isOn: $hasValidUntil)
            if hasValidUntil {
                DatePicker("Valable jusqu'au", selection: $validUntil, displayedComponents: .date)
            }

            TextField("Sonde shell facultative (JSON { usedPercent, resetsAt })", text: $probeCommand)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))

            HStack {
                Button("Annuler") { onClose() }.keyboardShortcut(.cancelAction)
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
                .buttonStyle(.borderedProminent)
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
    @State private var hasValidUntil = false
    @State private var validUntil = ResetCalendar.startOfNextMonth(after: Date())

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("API Gemini · 100 $/mois")
                .font(.system(size: 16, weight: .semibold))

            Picker("Mode", selection: $mode) {
                ForEach(ManualBudgetMode.allCases, id: \.self) { m in
                    Text(m.title).tag(m)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 10) {
                OptionalNumberField(title: "Plafond ($)", value: $limit)
                if mode == .balance {
                    OptionalNumberField(title: "Solde restant ($)", value: $balance)
                } else {
                    OptionalNumberField(title: "Dépensé ($)", value: $spend)
                }
            }

            Toggle("Date de validité / renouvellement personnalisée", isOn: $hasValidUntil)
            if hasValidUntil {
                DatePicker("Valable jusqu'au", selection: $validUntil, displayedComponents: .date)
            }

            HStack {
                Button("Annuler") { onClose() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Enregistrer") {
                    let l = limit, m = mode, b = balance, s = spend
                    let v: Date? = hasValidUntil ? validUntil : nil
                    model.mutate { settings in
                        settings.geminiAPI.monthlyLimit = l
                        settings.geminiAPI.mode = m
                        settings.geminiAPI.manualBalance = b
                        settings.geminiAPI.manualSpend = s
                        settings.geminiAPI.validUntil = v
                    }
                    onClose()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear {
            let c = model.state.settings.geminiAPI
            limit = c.monthlyLimit
            mode = c.mode
            balance = c.manualBalance
            spend = c.manualSpend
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
            .buttonStyle(.bordered)
            .controlSize(.small)

            Toggle("Date de renouvellement / reset", isOn: $hasReset)
            if hasReset {
                DatePicker("Renouvellement", selection: $resetsAt, displayedComponents: .date)
            }

            HStack(spacing: 10) {
                OptionalNumberField(title: "Crédits API inclus ($)", value: $apiLimit)
                OptionalNumberField(title: "API restant ($)", value: $apiRemaining)
            }

            TextField("Sonde shell facultative (JSON { usedPercent, resetsAt })", text: $probeCommand)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))

            HStack {
                Button("Annuler") { onClose() }.keyboardShortcut(.cancelAction)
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
                .buttonStyle(.borderedProminent)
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
