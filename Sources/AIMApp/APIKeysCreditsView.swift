import SwiftUI
import AppKit
import AIMCore

private enum APIKeysSectionTab: String, CaseIterable, Identifiable {
    case promotional
    case paid
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .promotional: return "Crédits offerts"
        case .paid: return "Clés payées (prépayé)"
        case .all: return "Tout afficher"
        }
    }
}

struct APIKeysCreditsView: View {
    @Environment(\.colorScheme) private var colorScheme
    var model: AppModel
    var onOpenSettings: () -> Void

    @State private var activeSection: APIKeysSectionTab = .all
    @State private var searchText = ""
    @State private var addingKeyForPool: APICreditPoolReport?
    @State private var editingKey: APIKeyRecord?
    @State private var editingPoolCredits: APICreditPoolReport?
    @State private var pendingDeleteKey: APIKeyRecord?
    @FocusState private var isSearchFocused: Bool

    private var unlinkedChatGPTAccounts: [AccountReport] {
        let configuredLinked = Set(model.state.settings.effectiveOpenAIOrgs.compactMap(\.linkedAccountID))
        let configuredIDs = Set(model.state.settings.effectiveOpenAIOrgs.map(\.id))
        return model.state.activeAccounts.filter { acc in
            guard acc.provider == .chatgptCodex else { return false }
            let suggested = OpenAIOrgConfig.suggestedOrgID(forChatGPTAccountID: acc.accountID)
            return !configuredLinked.contains(acc.accountID) && !configuredIDs.contains(suggested)
        }
    }

    private var unassignedLocalKeys: [LocalEnvKeyCandidate] {
        model.state.localEnvKeys.filter { ($0.assignedOrgID ?? "").isEmpty }
    }

    private var totalPaidOnlyUSD: Double? {
        model.state.paidPools.contains { $0.purchasedCredit != nil } ? model.state.totalPaidBalanceUSD : nil
    }

    private var totalPurchasedOnPromoOrgsUSD: Double {
        model.state.promotionalPools.reduce(0) { $0 + ($1.purchasedCredit?.remainingUSD ?? 0) }
    }

    private var totalKeyCount: Int {
        model.state.apiPools.reduce(0) { $0 + $1.keys.count }
    }

    private func matchesSearch(_ pool: APICreditPoolReport) -> Bool {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        return pool.organizationName.lowercased().contains(q)
            || pool.displayName.lowercased().contains(q)
            || (pool.accountEmail?.lowercased().contains(q) ?? false)
            || (pool.statusSummary?.lowercased().contains(q) ?? false)
            || pool.keys.contains {
                $0.name.lowercased().contains(q)
                    || $0.keyHint.lowercased().contains(q)
                    || $0.scope.lowercased().contains(q)
                    || ($0.localEnvFile?.lowercased().contains(q) ?? false)
            }
    }

    private var filteredPromotionalPools: [APICreditPoolReport] {
        model.state.promotionalPools.filter(matchesSearch)
    }

    private var filteredPaidPools: [APICreditPoolReport] {
        model.state.paidPools.filter(matchesSearch)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    heroSummaryRow
                    if !unlinkedChatGPTAccounts.isEmpty {
                        unlinkedOpenAIBenefitBanner
                    }
                    if !unassignedLocalKeys.isEmpty {
                        unassignedLocalEnvBanner {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                proxy.scrollTo("local-env-directory", anchor: .top)
                            }
                        }
                    }
                    agentExportBanner
                    sectionAndSearchBar

                    if (activeSection == .promotional || activeSection == .all) && !filteredPromotionalPools.isEmpty {
                        SectionTitleRow(
                            title: "Crédits offerts · à consommer avant expiration",
                            trailing: "\(filteredPromotionalPools.count) pools"
                        )
                        ForEach(filteredPromotionalPools) { pool in
                            orgPoolCard(pool)
                        }
                    }

                    if (activeSection == .paid || activeSection == .all) && !filteredPaidPools.isEmpty {
                        SectionTitleRow(
                            title: "Clés API payées (xAI · OpenAI · Gemini) · crédit prépayé hors quotas à écouler",
                            trailing: "\(filteredPaidPools.count) fournisseurs"
                        )
                        ForEach(filteredPaidPools) { pool in
                            paidKeyPoolCard(pool)
                        }
                    }

                    if !model.state.localEnvKeys.isEmpty {
                        localEnvDirectoryCard
                            .id("local-env-directory")
                    }
                }
                .padding(20)
            }
        }
        .onChange(of: model.searchFocusTrigger) {
            isSearchFocused = true
        }
        .confirmationDialog(
            "Retirer la clé « \(pendingDeleteKey?.name ?? "") » de l'annuaire ?",
            isPresented: Binding(
                get: { pendingDeleteKey != nil },
                set: { if !$0 { pendingDeleteKey = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Retirer la clé", role: .destructive) {
                if let key = pendingDeleteKey {
                    model.deleteAPIKey(id: key.id)
                }
                pendingDeleteKey = nil
            }
            Button("Annuler", role: .cancel) {
                pendingDeleteKey = nil
            }
        } message: {
            Text("Cette action supprime uniquement l'entrée manuelle dans AIM (aucune clé distante ni fichier .env n'est modifié).")
        }
        .sheet(item: $addingKeyForPool) { pool in
            APIKeyEditorSheet(
                model: model,
                orgID: pool.orgID,
                orgName: pool.organizationName,
                orgEmail: pool.accountEmail,
                existing: nil
            )
        }
        .sheet(item: $editingKey) { record in
            let pool = model.state.apiPools.first(where: { $0.orgID == record.orgID })
            APIKeyEditorSheet(
                model: model,
                orgID: record.orgID,
                orgName: pool?.organizationName ?? record.linkedAccount ?? record.orgID,
                orgEmail: pool?.accountEmail ?? record.linkedEmail,
                existing: record
            )
        }
        .sheet(item: $editingPoolCredits) { pool in
            PoolCreditsEditorSheet(model: model, pool: pool)
        }
    }

    // MARK: - Hero Summary Row

    private var heroSummaryRow: some View {
        let count = model.state.promotionalPools.filter { $0.promotionalCredit != nil }.count
        let rem = model.state.totalPromotionalRemainingUSD
        let granted = model.state.totalPromotionalGrantedUSD
        let spent = model.state.totalPromotionalSpentUSD
        let frac = granted > 0 ? rem / granted : 0

        return HStack(spacing: 12) {
            SurfaceCard(accent: AIMPalette.consoleBlue, padding: 14) {
                HStack(spacing: 14) {
                    if granted > 0 {
                        CircularCreditRing(
                            remainingFraction: frac,
                            tint: frac > 0.25 ? AIMPalette.surplus : AIMPalette.warm,
                            size: 44,
                            lineWidth: 4.5
                        )
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("CRÉDITS OFFERTS RESTANTS")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .tracking(0.8)
                        if count > 0 {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(AIMFormat.amount(rem, unit: "USD"))
                                    .font(.system(size: 24, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                Text("/ \(AIMFormat.amount(granted, unit: "USD"))")
                                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Text("Dépensé \(AIMFormat.amount(spent, unit: "USD")) · \(count)/\(model.state.promotionalPools.count) soldes relevés")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        } else {
                            Text("Non relevé")
                                .font(.system(size: 19, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }

            Button {
                withAnimation(.easeOut(duration: 0.16)) { activeSection = .paid }
            } label: {
                SurfaceCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: "creditcard")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AIMPalette.healthy)
                            Text("CLÉS PAYÉES")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                                .tracking(0.8)
                        }
                        let configuredCount = model.state.paidPools.filter { $0.isLive || !$0.keys.isEmpty }.count
                        Text(AIMFormat.reportedUSD(totalPaidOnlyUSD))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        let extraNote: String = {
                            guard totalPurchasedOnPromoOrgsUSD >= 0.01 else { return "" }
                            let families = Set(model.state.promotionalPools.filter { ($0.purchasedCredit?.remainingUSD ?? 0) >= 0.01 }.map(\.providerFamily))
                            let suffix = families == ["anthropic"] ? "Anthropic" : (families == ["openai"] ? "OpenAI" : "pools offerts")
                            return " · +\(AIMFormat.amount(totalPurchasedOnPromoOrgsUSD, unit: "USD")) \(suffix)"
                        }()
                        Text("\(configuredCount) / \(model.state.paidPools.count) configurées\(extraNote)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .buttonStyle(.plain)
            .frame(minWidth: 155, maxWidth: 195)

            SurfaceCard(padding: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: "key.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AIMPalette.anthropic)
                        Text("CLÉS")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .tracking(0.8)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(totalKeyCount)")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("· \(model.state.localEnvKeys.count) locales")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    Text("Indices masqués")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 155, maxWidth: 195)
        }
    }

    // MARK: - Unlinked ChatGPT Subscription Benefit Callout

    private var unlinkedOpenAIBenefitBanner: some View {
        SurfaceCard(accent: AIMPalette.consoleBlue, padding: 12) {
            HStack(spacing: 12) {
                ProviderIconBadge(icon: .family(.openai), color: AIMPalette.consoleBlue, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Compte\(unlinkedChatGPTAccounts.count > 1 ? "s" : "") ChatGPT supplémentaire\(unlinkedChatGPTAccounts.count > 1 ? "s" : "") détecté\(unlinkedChatGPTAccounts.count > 1 ? "s" : "")")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Active l'organisation API liée pour suivre ses crédits mensuels d'abonnement séparément.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    ForEach(unlinkedChatGPTAccounts) { acc in
                        let suggestedID = OpenAIOrgConfig.suggestedOrgID(forChatGPTAccountID: acc.accountID)
                        Button("+ \(acc.displayName)") {
                            model.quickEditTarget = .openaiOrg(orgID: suggestedID, linkedAccountID: acc.accountID)
                        }
                        .buttonStyle(.aimTinted)
                        .tint(AIMPalette.consoleBlue)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    // MARK: - Unassigned Local Env Callout

    private func unassignedLocalEnvBanner(onScrollToSection: @escaping () -> Void) -> some View {
        let count = unassignedLocalKeys.count
        let families = Array(Set(unassignedLocalKeys.map { $0.providerFamily.capitalized })).sorted()
        return SurfaceCard(accent: AIMPalette.warm, padding: 12) {
            HStack(spacing: 12) {
                ProviderIconBadge(icon: .symbol("folder.badge.questionmark"), color: AIMPalette.warm, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("\(count) clé\(count > 1 ? "s" : "") locale\(count > 1 ? "s" : "") (.env) non rattachée\(count > 1 ? "s" : "")")
                            .font(.system(size: 12.5, weight: .semibold))
                        if !families.isEmpty {
                            PillBadge(text: families.joined(separator: " · "), color: AIMPalette.warm)
                        }
                    }
                    Text("Associe tes fichiers de \(model.state.settings.envDirectory) à leur organisation pour alimenter quotas.json.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Button("Rattacher maintenant ↓", action: onScrollToSection)
                    .buttonStyle(.aimTinted)
                    .tint(AIMPalette.warm)
                    .controlSize(.small)
            }
        }
    }

    // MARK: - Agent Export Strip

    private var agentExportBanner: some View {
        SurfaceCard(accent: AIMPalette.surplus, padding: 12) {
            HStack(spacing: 12) {
                ProviderIconBadge(icon: .symbol("cpu.fill"), color: AIMPalette.surplus, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Index live pour agents IA")
                            .font(.system(size: 12.5, weight: .semibold))
                        PillBadge(text: "Sans secret", color: AIMPalette.surplus)
                    }
                    Text(model.state.agentExportPath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    Button {
                        model.copyAgentSummary()
                    } label: {
                        Label("Copier résumé", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.aimProminent)
                    .tint(AIMPalette.surplus)
                    .controlSize(.small)

                    Button("Copier chemin") {
                        model.copyAgentExportPath()
                    }
                    .buttonStyle(.aimGhost)
                    .controlSize(.small)

                    Button {
                        model.revealAgentExportInFinder()
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.aimGhost)
                    .controlSize(.small)
                    .help("Afficher quotas.json dans le Finder")
                }
            }
        }
    }

    // MARK: - Section Tabs & Search Bar

    private var sectionAndSearchBar: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        return HStack(spacing: 12) {
            AIMSegmentedControl(
                options: APIKeysSectionTab.allCases,
                selection: $activeSection,
                title: \.title,
                compact: true
            )
            .frame(width: 390)

            Spacer(minLength: 8)

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("Rechercher org, clé, scope… (⌘F)", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($isSearchFocused)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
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
            .frame(minWidth: 180, maxWidth: 280)
        }
    }

    // MARK: - Paid / Prepaid API Key Card (OpenAI · xAI · Gemini)

    private func paidKeyPoolCard(_ pool: APICreditPoolReport) -> some View {
        let familyColor = AIMPalette.providerFamilyColor(pool.providerFamily)
        let t = AIMSurfaceTokens.resolve(colorScheme)
        return SurfaceCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 11) {
                    ProviderIconBadge(icon: .pool(pool.providerFamily), color: familyColor, size: 30)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            CopyableIdentity(pool.displayName, id: pool.orgID)
                                .font(.system(size: 14, weight: .semibold))
                            PillBadge(text: "Crédit payé", color: .secondary)
                            PillBadge(
                                text: pool.sourceLabel,
                                color: pool.isLive ? AIMPalette.surplus : (pool.keys.isEmpty ? .secondary : AIMPalette.healthy)
                            )
                        }
                        Text(pool.statusSummary ?? pool.organizationName)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    // Prepaid balance readout + optional monthly spend
                    HStack(spacing: 12) {
                        if let spend = pool.monthlySpendUSD, spend > 0 {
                            VStack(alignment: .trailing, spacing: 1) {
                                Text("CE MOIS")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(.tertiary)
                                    .tracking(0.6)
                                Text(AIMFormat.amount(spend, unit: "USD"))
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }

                        VStack(alignment: .trailing, spacing: 1) {
                            let isGeminiPostpaid = pool.providerFamily == "gemini" && pool.purchasedCredit == nil
                            Text(isGeminiPostpaid ? "FACTURATION" : "SOLDE PRÉPAYÉ")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.tertiary)
                                .tracking(0.6)
                            if pool.purchasedCredit == nil && !isGeminiPostpaid {
                                Text("Non relevé").font(.system(size: 11.5)).foregroundStyle(.secondary)
                            }
                            if let purch = pool.purchasedCredit {
                                Text(AIMFormat.amount(purch.remainingUSD, unit: "USD"))
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                            } else if isGeminiPostpaid {
                                Text("Post-payé · Cloud")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .help("Google AI Studio (palier payant) est facturé en post-payé sur Google Cloud Billing, sans portefeuille prépayé.")
                            } else if pool.providerFamily == "openai",
                                      let urlStr = pool.consoleURL, let url = URL(string: urlStr) {
                                Button {
                                    NSWorkspace.shared.open(url)
                                } label: {
                                    Text("Console OpenAI ↗")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(AIMPalette.healthy)
                                }
                                .buttonStyle(.plain)
                                .help("OpenAI ne propose plus d'API publique pour lire le solde prépayé — clique pour voir la console ou utilise le crayon pour noter le montant.")
                            } else {
                                Button("Saisir ✎") { editingPoolCredits = pool }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(AIMPalette.healthy)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.inset))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))

                    HStack(spacing: 5) {
                        Button { addingKeyForPool = pool } label: {
                            Label("Clé", systemImage: "plus")
                        }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)

                        Button { openPoolEditor(for: pool) } label: {
                            Image(systemName: "pencil")
                        }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                        .help(pool.providerFamily == "openai" ? "Configurer les crédits d'abonnement ChatGPT ou le solde prépayé" : "Modifier le solde prépayé")

                        Button { onOpenSettings() } label: {
                            Image(systemName: "key")
                        }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                        .help("Configurer la clé dans le Trousseau (Réglages)")

                        if let urlStr = pool.consoleURL, let url = URL(string: urlStr) {
                            Button { NSWorkspace.shared.open(url) } label: {
                                Image(systemName: "arrow.up.right.square")
                            }
                            .buttonStyle(.aimGhost)
                            .controlSize(.small)
                            .help("Ouvrir la console Billing")
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                if !pool.keys.isEmpty {
                    Divider().opacity(0.4)
                    VStack(spacing: 0) {
                        ForEach(Array(pool.keys.enumerated()), id: \.element.id) { idx, key in
                            if idx > 0 { Divider().opacity(0.3) }
                            HStack(spacing: 10) {
                                Text(key.name)
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(width: 130, alignment: .leading)
                                Text(key.keyHint)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .textSelection(.enabled)
                                Spacer()
                                if let envFile = key.localEnvFile {
                                    Button {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(envFile, forType: .string)
                                        model.statusMessage = "Chemin copié : \(envFile)"
                                    } label: {
                                        Text("\(envFile) · \(key.localEnvVar ?? "API_KEY")")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(AIMPalette.healthy)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2.5)
                                            .background(Capsule().fill(AIMPalette.healthy.opacity(0.12)))
                                    }
                                    .buttonStyle(.plain)
                                }
                                ScopeBadge(scope: key.scope)
                                    .frame(width: 110, alignment: .leading)
                                if key.source == "manual" {
                                    Button { pendingDeleteKey = key } label: {
                                        Image(systemName: "trash").font(.system(size: 10.5))
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(AIMPalette.critical.opacity(0.8))
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(t.inset.opacity(0.4))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Per-Organization Credit + Keys Panel (Screenshots 0 & 1)

    private func orgPoolCard(_ pool: APICreditPoolReport) -> some View {
        let familyColor = AIMPalette.providerFamilyColor(pool.providerFamily)
        let promo = pool.promotionalCredit
        let remFraction = promo.map { $0.grantedUSD > 0 ? $0.remainingUSD / $0.grantedUSD : 0 } ?? 0
        let hasRemaining = (promo?.remainingUSD ?? 0) > 0.5
        let ringColor: Color = {
            guard let promo else { return .secondary }
            return AIMPalette.creditColor(hasRemaining: hasRemaining, expiresAt: promo.expiresAt, normal: AIMPalette.consoleBlue)
        }()
        let t = AIMSurfaceTokens.resolve(colorScheme)

        return SurfaceCard(accent: pool.promotionalRemainingUSD >= 50 ? familyColor : nil, padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                // 1. Organization Header Bar
                HStack(alignment: .center, spacing: 11) {
                    ProviderIconBadge(
                        icon: .pool(pool.providerFamily),
                        color: familyColor,
                        size: 32
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            Text(pool.organizationName)
                                .font(.system(size: 14.5, weight: .semibold))
                            CopyableIdentity(pool.displayName, id: pool.orgID)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.06)))
                            PillBadge(
                                text: pool.sourceLabel,
                                color: pool.isLive ? AIMPalette.surplus : .secondary
                            )
                            if pool.hasAdminKey {
                                PillBadge(text: "Admin API", color: AIMPalette.consoleBlue)
                            }
                        }
                        HStack(spacing: 6) {
                            if let email = pool.accountEmail {
                                CopyableIdentity(email: email)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            if let synced = pool.syncedAt, pool.isLive {
                                Text("· Synchro \(AIMFormat.relativeAge(from: synced, now: Date()))")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }

                    Spacer(minLength: 8)

                    if let total = pool.totalBalanceUSD {
                        HStack(spacing: 5) {
                            Image(systemName: "banknote")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            Text(AIMFormat.amount(total, unit: "USD"))
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.inset))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
                        .help("Solde total affiché dans la Console (offerts + prépayé)")
                    }

                    HStack(spacing: 5) {
                        Button {
                            addingKeyForPool = pool
                        } label: {
                            Label("Clé", systemImage: "plus")
                        }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)

                        Button {
                            openPoolEditor(for: pool)
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                        .help("Modifier crédits offerts, solde prépayé et date de validité")

                        if let urlStr = pool.consoleURL, let url = URL(string: urlStr) {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Image(systemName: "arrow.up.right.square")
                            }
                            .buttonStyle(.aimGhost)
                            .controlSize(.small)
                            .help("Ouvrir la console Billing / API Keys")
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                // 2. Promotional Credits & Purchased Credit Strip (Matches Screenshot 0!)
                HStack(spacing: 12) {
                    if let promo {
                        InsetTile(accent: ringColor, padding: 12) {
                            HStack(spacing: 14) {
                                CircularCreditRing(
                                    remainingFraction: remFraction,
                                    tint: ringColor,
                                    size: 40,
                                    lineWidth: 4
                                )

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(promo.name)
                                            .font(.system(size: 12.5, weight: .semibold))
                                        if promo.isEstimated {
                                            Text("· date estimée")
                                                .font(.system(size: 10))
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                                        Text(AIMFormat.amount(promo.remainingUSD, unit: "USD"))
                                            .font(.system(size: 16, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(AIMPalette.creditAmountColor(hasRemaining: hasRemaining, expiresAt: promo.expiresAt))
                                        Text("restants sur \(AIMFormat.amount(promo.grantedUSD, unit: "USD"))")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                    if let applies = promo.appliesTo {
                                        Text(applies)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer(minLength: 10)

                                // Spent column
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text("DÉPENSÉ")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(.tertiary)
                                        .tracking(0.6)
                                    Text(AIMFormat.amount(promo.spentUSD, unit: "USD"))
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(.primary)
                                    Text(AIMFormat.percent(promo.usedPercent))
                                        .font(.system(size: 10.5))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }

                                Divider().frame(height: 36).opacity(0.45)

                                // Renewal / Expiry column
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text("RENOUVELLEMENT")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(.tertiary)
                                        .tracking(0.6)
                                    if let exp = promo.expiresAt {
                                        let expTint = AIMPalette.creditColor(hasRemaining: hasRemaining, expiresAt: exp, normal: AIMPalette.surplus)
                                        HStack(spacing: 5) {
                                            Text(AIMFormat.shortDate(exp))
                                                .font(.system(size: 12, weight: .semibold))
                                                .monospacedDigit()
                                                .lineLimit(1)
                                            LiveValidityCountdownText(targetDate: exp)
                                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                                .foregroundStyle(expTint)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2.5)
                                                .background(Capsule().fill(expTint.opacity(0.15)))
                                        }
                                    } else {
                                        Text("À préciser")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.tertiary)
                                    }
                                    if let granted = promo.dateGranted {
                                        Text("Accordé \(AIMFormat.shortDate(granted))")
                                            .font(.system(size: 10))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    } else {
                        InsetTile(padding: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("CRÉDITS OFFERTS").font(.caption.bold()).foregroundStyle(.secondary)
                                Text("Non relevé").font(.headline).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    InsetTile(padding: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("PRÉPAYÉ")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.tertiary)
                                .tracking(0.6)
                            if let purch = pool.purchasedCredit {
                                Text(AIMFormat.amount(purch.remainingUSD, unit: "USD"))
                                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .lineLimit(1)
                                if let exp = purch.expiresAt {
                                    Text("Exp. \(AIMFormat.shortDate(exp))")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                } else {
                                    Text("Solde acheté")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.tertiary)
                                }
                            } else {
                                Text("Non relevé")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(width: 124)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)

                Divider().opacity(0.45)

                // 3. API Keys Table (Matches Screenshot 1: Key | Linked account | Scope | Expires | Created | Cost | Pool balance)
                if pool.keys.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "key")
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                        Text("Aucune clé associée à \(pool.organizationName).")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if (pool.providerFamily == "anthropic" || pool.providerFamily == "openai") && !pool.hasAdminKey {
                            Button("Connecter Admin API…") { onOpenSettings() }
                                .buttonStyle(.link)
                                .font(.system(size: 11.5))
                        }
                        Button("+ Ajouter une clé") { addingKeyForPool = pool }
                            .buttonStyle(.aimGhost)
                            .controlSize(.mini)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(t.inset.opacity(0.5))
                } else {
                    VStack(spacing: 0) {
                        // Streamlined Column Header (no redundant per-row org name or pool balance)
                        HStack(spacing: 10) {
                            Text("CLÉ & FICHIER .ENV")
                                .frame(minWidth: 210, maxWidth: .infinity, alignment: .leading)
                            Text("INDICE MASQUÉ")
                                .frame(width: 175, alignment: .leading)
                            Text("SCOPE")
                                .frame(width: 108, alignment: .leading)
                            Text("CRÉÉE LE")
                                .frame(width: 82, alignment: .leading)
                            Text("EXP.")
                                .frame(width: 72, alignment: .leading)
                            Text("COÛT")
                                .frame(width: 64, alignment: .trailing)
                            Color.clear.frame(width: 44)
                        }
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.tertiary)
                        .tracking(0.6)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(t.inset.opacity(0.75))

                        ForEach(Array(pool.keys.enumerated()), id: \.element.id) { idx, key in
                            if idx > 0 { Divider().opacity(0.35) }
                            apiKeyRow(key, pool: pool)
                        }
                    }
                }
            }
        }
    }

    private func openPoolEditor(for pool: APICreditPoolReport) {
        if pool.providerFamily == "anthropic",
           model.state.settings.anthropicProfiles.contains(where: { $0.id == pool.orgID }) {
            model.quickEditTarget = .anthropicProfile(pool.orgID)
        } else if pool.providerFamily == "openai" {
            model.quickEditTarget = .openaiOrg(orgID: pool.orgID, linkedAccountID: pool.profileID)
        } else if pool.orgID == ProviderKind.geminiAPI.accountID {
            model.quickEditTarget = .geminiAPI
        } else {
            editingPoolCredits = pool
        }
    }

    private func apiKeyRow(_ key: APIKeyRecord, pool: APICreditPoolReport) -> some View {
        return HStack(spacing: 10) {
            // 1. Key name + optional local `.env` badge
            HStack(spacing: 7) {
                Text(key.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let envFile = key.localEnvFile {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(envFile, forType: .string)
                        model.statusMessage = "Chemin copié : \(envFile)"
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 8.5))
                            Text((envFile as NSString).lastPathComponent)
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                        }
                        .foregroundStyle(AIMPalette.healthy)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(AIMPalette.healthy.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .help("Cliquer pour copier \(envFile) (\(key.localEnvVar ?? "API_KEY"))")
                }
            }
            .frame(minWidth: 210, maxWidth: .infinity, alignment: .leading)

            // 2. Redacted key hint
            Text(key.keyHint.isEmpty ? "Indice non renseigné" : key.keyHint)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .frame(width: 175, alignment: .leading)

            // 3. Scope badge
            ScopeBadge(scope: key.scope)
                .frame(width: 108, alignment: .leading)

            // 4. Created
            Text(key.createdAt.map { AIMFormat.shortDate($0) } ?? "—")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 82, alignment: .leading)

            // 5. Expires
            Text(key.expiresAt.map { AIMFormat.shortDate($0) } ?? "—")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 72, alignment: .leading)

            // 6. Cost
            Text(key.costUSD.map { AIMFormat.amount($0, unit: "USD") } ?? "—")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(key.costUSD != nil ? AIMPalette.consoleBlue : Color.secondary.opacity(0.6))
                .frame(width: 64, alignment: .trailing)

            // 7. Row actions
            HStack(spacing: 6) {
                if key.source == "manual" {
                    Button { editingKey = key } label: {
                        Image(systemName: "pencil").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Modifier cette clé")

                    Button { pendingDeleteKey = key } label: {
                        Image(systemName: "trash").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(AIMPalette.critical.opacity(0.85))
                    .help("Retirer de l'annuaire")
                } else {
                    Button {
                        let ref = key.localEnvFile.map { "\($0) (\((key.localEnvVar ?? "API_KEY")))" } ?? "\(key.name) (\(key.keyHint))"
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(ref, forType: .string)
                        model.statusMessage = "Référence copiée : \(ref)"
                    } label: {
                        Image(systemName: "doc.on.doc").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Copier la référence pour un agent")
                }
            }
            .frame(width: 44, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9.5)
    }

    // MARK: - Auto-Detected Local Env Directory (`AppSettings.envDirectory`)

    private func compatiblePools(for candidate: LocalEnvKeyCandidate) -> [APICreditPoolReport] {
        let fam = candidate.providerFamily.lowercased()
        let matches = model.state.apiPools.filter { $0.providerFamily.lowercased() == fam }
        return matches.isEmpty ? model.state.apiPools : matches
    }

    private var localEnvDirectoryCard: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        let anthropicUnassigned = unassignedLocalKeys.filter { $0.providerFamily == "anthropic" }
        let anthropicPools = model.state.apiPools.filter { $0.providerFamily == "anthropic" }

        return SurfaceCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    ProviderIconBadge(icon: .symbol("folder.badge.gearshape"), color: AIMPalette.healthy, size: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Clés détectées localement dans \(model.state.settings.envDirectory)")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Lecture seule · Seul l'indice masqué est affiché. Les fichiers partageant la même clé sont rattachés ensemble.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    if !anthropicUnassigned.isEmpty && !anthropicPools.isEmpty {
                        Menu {
                            ForEach(anthropicPools) { pool in
                                Button("Rattacher les \(anthropicUnassigned.count) non-associées à « \(pool.displayName) »") {
                                    model.assignLocalEnvKeys(
                                        candidateIDs: anthropicUnassigned.map(\.id),
                                        toOrgID: pool.orgID
                                    )
                                }
                            }
                        } label: {
                            Label("Rattacher par lot (\(anthropicUnassigned.count))", systemImage: "link.badge.plus")
                        }
                        .controlSize(.small)
                    }

                    PillBadge(text: "\(model.state.localEnvKeys.count) clés", color: AIMPalette.healthy)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider().opacity(0.45)

                ForEach(Array(model.state.localEnvKeys.enumerated()), id: \.element.id) { idx, cand in
                    if idx > 0 { Divider().opacity(0.35) }
                    let matchingPools = compatiblePools(for: cand)
                    let sameHintSiblings = model.state.localEnvKeys.filter {
                        !cand.keyHint.isEmpty && $0.keyHint == cand.keyHint && $0.providerFamily == cand.providerFamily
                    }
                    let isUnassigned = (cand.assignedOrgID ?? "").isEmpty

                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            if isUnassigned {
                                Circle()
                                    .fill(AIMPalette.warm)
                                    .frame(width: 6, height: 6)
                            }
                            Text(cand.fileName)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .lineLimit(1)
                        }
                        .frame(width: 132, alignment: .leading)

                        PillBadge(
                            text: cand.providerFamily.capitalized,
                            color: AIMPalette.providerFamilyColor(cand.providerFamily)
                        )
                        .frame(width: 82, alignment: .leading)

                        Text(cand.envVar)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(width: 138, alignment: .leading)

                        HStack(spacing: 5) {
                            Text(cand.keyHint)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                            if sameHintSiblings.count > 1 {
                                Text("×\(sameHintSiblings.count)")
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(.tertiary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.primary.opacity(0.07)))
                                    .help("Même clé détectée dans \(sameHintSiblings.count) fichiers .env")
                            }
                        }

                        Spacer(minLength: 4)

                        Picker("Organisation", selection: Binding(
                            get: { cand.assignedOrgID ?? "" },
                            set: { newVal in
                                let target: String? = newVal.isEmpty ? nil : newVal
                                if sameHintSiblings.count > 1 {
                                    model.assignLocalEnvKeys(candidateIDs: sameHintSiblings.map(\.id), toOrgID: target)
                                } else {
                                    model.assignLocalEnvKey(candidateID: cand.id, toOrgID: target)
                                }
                            }
                        )) {
                            Text("Non associée").tag("")
                            ForEach(matchingPools) { pool in
                                Text("\(pool.displayName) · \(pool.organizationName)").tag(pool.orgID)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 210)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(idx % 2 == 1 ? t.inset.opacity(0.35) : Color.clear)
                }
            }
        }
    }
}

// MARK: - Add / Edit API Key Sheet

private struct APIKeyEditorSheet: View {
    var model: AppModel
    var orgID: String
    var orgName: String
    var orgEmail: String?
    var existing: APIKeyRecord?
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var keyHint = ""
    @State private var scope = "Default"
    @State private var localEnvFile = ""
    @State private var localEnvVar = "ANTHROPIC_API_KEY"
    @State private var costUSD: Double? = nil
    @State private var hasCreatedAt = true
    @State private var createdAt = Date()
    @State private var hasExpiresAt = false
    @State private var expiresAt = Date().addingTimeInterval(30 * 86_400)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(existing == nil ? "Ajouter une clé API · \(orgName)" : "Modifier la clé « \(existing?.name ?? "") »")
                    .font(.system(size: 16, weight: .semibold))
                Text("Seul l'indice masqué (ex. sk-ant-api03-Ab1…xY9Z) est enregistré — jamais la clé complète.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Nom de la clé").font(.system(size: 11)).foregroundStyle(.secondary)
                    TextField("ex. backend, batch-jobs, support-bot", text: $name)
                        .textFieldStyle(.roundedBorder)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Scope / Workspace").font(.system(size: 11)).foregroundStyle(.secondary)
                    TextField("Default, Production…", text: $scope)
                        .textFieldStyle(.roundedBorder)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Indice masqué (redacted hint)").font(.system(size: 11)).foregroundStyle(.secondary)
                TextField("sk-ant-api03-Ab1...xY9Z", text: $keyHint)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Fichier .env local (facultatif)").font(.system(size: 11)).foregroundStyle(.secondary)
                    TextField("~/.config/aim/env", text: $localEnvFile)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Variable").font(.system(size: 11)).foregroundStyle(.secondary)
                    TextField("ANTHROPIC_API_KEY", text: $localEnvVar)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }
                OptionalNumberField(title: "Coût ($)", value: $costUSD)
                    .frame(width: 90)
            }

            HStack(spacing: 16) {
                Toggle("Créée le", isOn: $hasCreatedAt)
                if hasCreatedAt {
                    DatePicker("", selection: $createdAt, displayedComponents: .date).labelsHidden()
                }
                Spacer()
                Toggle("Expire le", isOn: $hasExpiresAt)
                if hasExpiresAt {
                    DatePicker("", selection: $expiresAt, displayedComponents: .date).labelsHidden()
                }
            }
            .controlSize(.small)

            HStack {
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(existing == nil ? "Ajouter" : "Enregistrer") {
                    let record = APIKeyRecord(
                        id: existing?.id ?? UUID().uuidString,
                        orgID: orgID,
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        keyHint: APIKeyRecord.redactIfRaw(keyHint),
                        linkedAccount: orgName,
                        linkedEmail: orgEmail,
                        scope: scope.trimmingCharacters(in: .whitespacesAndNewlines),
                        status: "active",
                        expiresAt: hasExpiresAt ? expiresAt : nil,
                        createdAt: hasCreatedAt ? createdAt : nil,
                        costUSD: costUSD,
                        localEnvFile: localEnvFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : localEnvFile.trimmingCharacters(in: .whitespacesAndNewlines),
                        localEnvVar: localEnvFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : localEnvVar.trimmingCharacters(in: .whitespacesAndNewlines),
                        source: "manual"
                    )
                    model.upsertAPIKey(record)
                    dismiss()
                }
                .buttonStyle(.aimProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520)
        .preferredColorScheme(model.state.settings.appearance.colorScheme)
        .onAppear {
            if let e = existing {
                name = e.name
                keyHint = e.keyHint
                scope = e.scope
                localEnvFile = e.localEnvFile ?? ""
                localEnvVar = e.localEnvVar ?? defaultEnvVar(for: orgID)
                costUSD = e.costUSD
                if let c = e.createdAt { hasCreatedAt = true; createdAt = c } else { hasCreatedAt = false }
                if let x = e.expiresAt { hasExpiresAt = true; expiresAt = x } else { hasExpiresAt = false }
            } else {
                localEnvVar = defaultEnvVar(for: orgID)
            }
        }
    }

    private func defaultEnvVar(for orgID: String) -> String {
        let low = orgID.lowercased()
        if low.hasPrefix("openai") { return "OPENAI_API_KEY" }
        if low.hasPrefix("gemini") || low.hasPrefix("google") { return "GEMINI_API_KEY" }
        if low.hasPrefix("xai") { return "XAI_API_KEY" }
        return "ANTHROPIC_API_KEY"
    }
}

// MARK: - Edit Pool Promotional & Purchased Credits Sheet

private struct PoolCreditsEditorSheet: View {
    var model: AppModel
    var pool: APICreditPoolReport
    @Environment(\.dismiss) private var dismiss

    @State private var grantedUSD: Double? = 200
    @State private var remainingUSD: Double? = 200
    @State private var purchasedUSD: Double? = nil
    @State private var hasDateGranted = false
    @State private var dateGranted = Date()
    @State private var hasExpiresAt = true
    @State private var expiresAt = ResetCalendar.startOfNextMonth(after: Date())

    private var computedSpent: Double {
        guard let g = grantedUSD, let r = remainingUSD else { return 0 }
        return max(0, g - r)
    }

    private var isPaidOnly: Bool {
        pool.billingKind == .paidPrepaid
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isPaidOnly ? "Solde prépayé · \(pool.displayName)" : "Crédits API · \(pool.organizationName)")
                .font(.system(size: 16, weight: .semibold))

            if isPaidOnly {
                Text("Clé financée en crédit payé (pay-as-you-go). Elle n'est pas comptabilisée dans les crédits offerts à écouler.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                OptionalNumberField(title: "Solde prépayé restant ($)", value: $purchasedUSD)
            } else {
                HStack(spacing: 10) {
                    OptionalNumberField(title: "Crédits offerts ($)", value: $grantedUSD)
                    OptionalNumberField(title: "Restants ($)", value: $remainingUSD)
                    OptionalNumberField(title: "Prépayé acheté ($)", value: $purchasedUSD)
                }

                HStack {
                    Text("Dépensé calculé sur les crédits offerts :")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Text(AIMFormat.amount(computedSpent, unit: "USD"))
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }

                Toggle("Date d'attribution", isOn: $hasDateGranted)
                if hasDateGranted {
                    DatePicker("Accordé le", selection: $dateGranted, displayedComponents: .date)
                }
            }

            Toggle("Date d'expiration / renouvellement", isOn: $hasExpiresAt)
            if hasExpiresAt {
                DatePicker("Expire le", selection: $expiresAt, displayedComponents: .date)
            }

            HStack {
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Enregistrer") {
                    model.updatePoolCredits(
                        orgID: pool.orgID,
                        grantedUSD: isPaidOnly ? nil : grantedUSD,
                        remainingUSD: isPaidOnly ? nil : remainingUSD,
                        purchasedUSD: purchasedUSD,
                        dateGranted: (!isPaidOnly && hasDateGranted) ? dateGranted : nil,
                        expiresAt: hasExpiresAt ? expiresAt : nil
                    )
                    dismiss()
                }
                .buttonStyle(.aimProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 470)
        .preferredColorScheme(model.state.settings.appearance.colorScheme)
        .onAppear {
            if isPaidOnly {
                grantedUSD = nil
                remainingUSD = nil
                purchasedUSD = pool.purchasedCredit?.remainingUSD
                hasExpiresAt = pool.purchasedCredit?.expiresAt != nil
                if let ex = pool.purchasedCredit?.expiresAt { expiresAt = ex }
            } else {
                grantedUSD = pool.promotionalCredit?.grantedUSD ?? 200
                remainingUSD = pool.promotionalCredit?.remainingUSD ?? 200
                purchasedUSD = pool.purchasedCredit?.remainingUSD
                if let dg = pool.promotionalCredit?.dateGranted { hasDateGranted = true; dateGranted = dg }
                if let ex = pool.promotionalCredit?.expiresAt { hasExpiresAt = true; expiresAt = ex }
            }
        }
    }
}
