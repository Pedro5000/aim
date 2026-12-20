import SwiftUI
import AppKit
import AIMCore

enum SidebarTab: String, CaseIterable, Identifiable {
    case overview
    case apiKeys
    case validities
    case projects
    case history
    case diagnostics

    var id: String { rawValue }

    var sidebarTitle: String {
        switch self {
        case .apiKeys: return "Clés & Crédits"
        default: return title
        }
    }

    var title: String {
        switch self {
        case .overview: return "Vue d'ensemble"
        case .apiKeys: return "Clés & Crédits API"
        case .validities: return "Échéances"
        case .projects: return "Mode passif"
        case .history: return "Historique"
        case .diagnostics: return "Diagnostic"
        }
    }

    var subtitle: String {
        switch self {
        case .overview: return "Quotas temps réel, marges et cadence"
        case .apiKeys: return "Crédits offerts, prépayés, clés API et export agent"
        case .validities: return "Expirations, renouvellements et prochains resets"
        case .projects: return "Projets à exploiter dès qu'un quota expire"
        case .history: return "Courbes de consommation enregistrées localement"
        case .diagnostics: return "Collecteurs, latences et fichiers locaux"
        }
    }

    var symbolName: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.67percent"
        case .apiKeys: return "key.horizontal.fill"
        case .validities: return "calendar.badge.clock"
        case .projects: return "bolt.badge.clock"
        case .history: return "chart.xyaxis.line"
        case .diagnostics: return "stethoscope"
        }
    }
}

enum SidebarSelection: Hashable {
    case tab(SidebarTab)
    case provider(ProviderFamily)
}

enum OverviewFilter: String, CaseIterable, Identifiable {
    case all = "Tous"
    case underUsed = "Sous-utilisés"
    case alerts = "Alertes"

    var id: String { rawValue }
}

struct DashboardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var selection: SidebarSelection = .tab(.overview)
    @State private var filter: OverviewFilter = .all
    @State private var showSilentAccounts = false
    @State private var quickEditTarget: QuickEditTarget?

    private var errorDiagnosticCount: Int {
        model.state.diagnostics.filter { $0.status == .error }.count
    }

    private var soonValiditiesCount: Int {
        let horizon = Double(model.state.settings.expiryWarningDays) * 86_400
        let now = Date()
        return model.state.validities.filter {
            let d = $0.date.timeIntervalSince(now)
            return d > 0 && d <= horizon
        }.count
    }

    var body: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        HStack(spacing: 0) {
            obsidianSidebar(tokens: t)
            Rectangle().fill(t.hairline).frame(width: 1)
            mainColumn(tokens: t)
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        }
        .background(
            ZStack {
                t.canvas
                RadialGradient(
                    colors: [t.canvasTopGlow.opacity(colorScheme == .dark ? 0.26 : 0.30), Color.clear],
                    center: UnitPoint(x: 0.62, y: -0.08),
                    startRadius: 0,
                    endRadius: 720
                )
                RadialGradient(
                    colors: [AIMPalette.anthropic.opacity(colorScheme == .dark ? 0.07 : 0.05), Color.clear],
                    center: UnitPoint(x: 1.02, y: 1.02),
                    startRadius: 0,
                    endRadius: 560
                )
            }
            .ignoresSafeArea()
        )
        .frame(minWidth: 1080, minHeight: 700)
        .preferredColorScheme(model.state.settings.appearance.colorScheme)
        .sheet(item: $model.launchDraft) { draft in
            LaunchSheetView(model: model, draft: draft)
        }
        .sheet(item: $quickEditTarget) { target in
            QuickEditAccountSheet(model: model, target: target)
        }
    }

    // MARK: - Bespoke Obsidian Sidebar

    private func obsidianSidebar(tokens t: AIMSurfaceTokens) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top Window Safe Drag Area + Brand Lockup
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [AIMPalette.consoleBlue, AIMPalette.surplus],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 28, height: 28)
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text("AIM")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                        Text("v\(AIMVersion.current)")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                    }
                    HStack(spacing: 4) {
                        Circle()
                            .fill(model.isRefreshing ? AIMPalette.warm : AIMPalette.surplus)
                            .frame(width: 6, height: 6)
                        Text(model.isRefreshing ? "Synchronisation…" : "Live · \(model.state.generatedAt.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.top, 36)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)

            // Scrollable Navigation & Live Widgets
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // Navigation Items
                    VStack(alignment: .leading, spacing: 3) {
                        Text("COCKPIT")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.tertiary)
                            .tracking(0.9)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 4)

                        ForEach(SidebarTab.allCases) { tab in
                            sidebarRow(tab, tokens: t)
                        }
                    }
                    .padding(.horizontal, 10)

                    // Provider Focus Section
                    let families = model.state.availableProviderFamilies
                    if !families.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("FOURNISSEURS")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.tertiary)
                                .tracking(0.9)
                                .padding(.horizontal, 12)
                                .padding(.bottom, 4)

                            ForEach(families) { family in
                                providerSidebarRow(family, tokens: t)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 16)
                    }

                    // Live Promotional Credits Mini-Widget
                    let promoRem = model.state.totalPromotionalRemainingUSD
                    let promoGrant = model.state.totalPromotionalGrantedUSD
                    if promoGrant > 0 {
                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                selection = .tab(.apiKeys)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack {
                                    Text("CRÉDITS OFFERTS")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.secondary)
                                        .tracking(0.8)
                                    Spacer()
                                    Text(AIMFormat.amount(promoRem, unit: "USD"))
                                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(AIMPalette.consoleBlue)
                                }
                                PrecisionQuotaBar(
                                    usedFraction: promoGrant > 0 ? (promoGrant - promoRem) / promoGrant : 0,
                                    elapsedFraction: nil,
                                    tint: AIMPalette.consoleBlue,
                                    barHeight: 4.5
                                )
                                HStack {
                                    Text("sur \(AIMFormat.amount(promoGrant, unit: "USD"))")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.tertiary)
                                    Spacer()
                                    Text("Voir clés →")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(AIMPalette.consoleBlue)
                                }
                            }
                            .padding(11)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(t.inset))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 12)
                        .padding(.top, 16)
                    }

                    // Top Surplus Leaderboard
                    if !model.state.ranking.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            Text("TOP MARGES")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.tertiary)
                                .tracking(0.9)
                                .padding(.horizontal, 4)

                            ForEach(model.state.ranking.prefix(5)) { rank in
                                HStack(spacing: 7) {
                                    Circle()
                                        .fill(rank.isUnderUsed ? AIMPalette.surplus : AIMPalette.healthy)
                                        .frame(width: 6, height: 6)
                                    Text(rank.title)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(.primary.opacity(0.88))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Spacer(minLength: 4)
                                    Text("+\(Int(rank.surplusPercent.rounded()))%")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(rank.isUnderUsed ? AIMPalette.surplus : .secondary)
                                }
                                .padding(.horizontal, 4)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 18)
                    }
                }
                .padding(.bottom, 14)
            }

            Rectangle().fill(t.hairline).frame(height: 1)

            // Bottom Utility Footer
            VStack(spacing: 8) {
                HStack {
                    Toggle(isOn: Binding(
                        get: { model.state.settings.demoMode },
                        set: { value in model.mutate { $0.demoMode = value } }
                    )) {
                        Text("Mode démo")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    Spacer()
                }

                HStack(spacing: 6) {
                    Button {
                        model.copyAgentExportPath()
                    } label: {
                        Label("quotas.json", systemImage: "curlybraces")
                            .font(.system(size: 10.5, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.aimGhost)
                    .controlSize(.small)
                    .help("Copier le chemin de l'export JSON pour agents IA")

                    Button {
                        openWindow(id: "settings")
                        NSApp.activate(ignoringOtherApps: true)
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .buttonStyle(.aimGhost)
                    .controlSize(.small)
                    .keyboardShortcut(",", modifiers: .command)
                    .help("Réglages (Cmd+,)")
                }
            }
            .padding(12)
        }
        .frame(width: 242)
        .background(t.sidebar)
        .clipped()
    }

    private func sidebarRow(_ tab: SidebarTab, tokens t: AIMSurfaceTokens) -> some View {
        let isSelected = selection == .tab(tab)
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                selection = .tab(tab)
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: tab.symbolName)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? AIMPalette.consoleBlue : .secondary)
                    .frame(width: 18)
                Text(tab.sidebarTitle)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                sidebarBadge(for: tab)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7.5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? t.cardElevated : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isSelected ? t.topRim : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func providerSidebarRow(_ family: ProviderFamily, tokens t: AIMSurfaceTokens) -> some View {
        let isSelected = selection == .provider(family)
        let color = AIMPalette.providerFamilyColor(family)
        let focus = model.state.providerFocus(for: family)
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                filter = .all
                selection = .provider(family)
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: family.symbolName)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? color : color.opacity(0.8))
                    .frame(width: 18)
                Text(family.displayName)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    if focus.worstHealth != .silent {
                        Circle()
                            .fill(AIMPalette.color(for: focus.worstHealth))
                            .frame(width: 6, height: 6)
                    }
                    let count = focus.accounts.count
                    if count > 0 {
                        Text("\(count)")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? color.opacity(colorScheme == .dark ? 0.16 : 0.12) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isSelected ? color.opacity(0.35) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func sidebarBadge(for tab: SidebarTab) -> some View {
        switch tab {
        case .overview:
            if !model.state.activeAccounts.isEmpty {
                Text("\(model.state.activeAccounts.count)")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        case .apiKeys:
            let rem = model.state.totalPromotionalRemainingUSD
            if rem >= 1 {
                PillBadge(text: "\(Int(rem.rounded())) $", color: AIMPalette.consoleBlue)
            }
        case .validities:
            if soonValiditiesCount > 0 {
                PillBadge(text: "\(soonValiditiesCount)", color: AIMPalette.warm)
            } else if !model.state.validities.isEmpty {
                Text("\(model.state.validities.count)")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        case .projects:
            if !model.state.opportunities.isEmpty {
                PillBadge(text: "\(model.state.opportunities.count)", color: AIMPalette.surplus)
            }
        case .history:
            EmptyView()
        case .diagnostics:
            if errorDiagnosticCount > 0 {
                PillBadge(text: "\(errorDiagnosticCount)", color: AIMPalette.critical, filled: true)
            }
        }
    }

    // MARK: - Main Column & Integrated Top Header

    private func mainColumn(tokens t: AIMSurfaceTokens) -> some View {
        VStack(spacing: 0) {
            topHeaderBar(tokens: t)
            Rectangle().fill(t.hairline).frame(height: 1)
            banners
            ZStack(alignment: .top) {
                let topGlowColor: Color = {
                    if case .provider(let fam) = selection {
                        return AIMPalette.providerFamilyColor(fam)
                    }
                    return t.canvasTopGlow
                }()
                LinearGradient(
                    colors: [topGlowColor.opacity(colorScheme == .dark ? 0.14 : 0.20), Color.clear],
                    startPoint: .top,
                    endPoint: .init(x: 0.5, y: 0.28)
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                switch selection {
                case .tab(.overview):
                    overviewCanvas
                case .tab(.apiKeys):
                    APIKeysCreditsView(model: model) {
                        openWindow(id: "settings")
                        NSApp.activate(ignoringOtherApps: true)
                    }
                case .tab(.validities):
                    ValiditiesView(model: model) { account in
                        quickEditTarget = editTarget(for: account)
                    }
                case .tab(.projects):
                    ProjectsView(model: model)
                case .tab(.history):
                    HistoryView(model: model)
                case .tab(.diagnostics):
                    DiagnosticsView(model: model)
                case .provider(let family):
                    ProviderFocusView(
                        model: model,
                        family: family,
                        filter: $filter,
                        onOpenAPIKeys: { selection = .tab(.apiKeys) },
                        onOpenValidities: { selection = .tab(.validities) },
                        onOpenSettings: {
                            openWindow(id: "settings")
                            NSApp.activate(ignoringOtherApps: true)
                        },
                        editAction: { account in
                            editTarget(for: account).map { target in
                                { quickEditTarget = target }
                            }
                        },
                        supportsManualStep: supportsManualStep
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func topHeaderBar(tokens t: AIMSurfaceTokens) -> some View {
        HStack(spacing: 14) {
            switch selection {
            case .tab(let tab):
                VStack(alignment: .leading, spacing: 2) {
                    Text(tab.title)
                        .font(.system(size: 16, weight: .bold))
                    Text(tab.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            case .provider(let family):
                HStack(spacing: 10) {
                    ProviderIconBadge(
                        symbol: family.symbolName,
                        color: AIMPalette.providerFamilyColor(family),
                        size: 30
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(family.displayName)
                            .font(.system(size: 16, weight: .bold))
                        Text(family.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 10)

            switch selection {
            case .tab(.overview):
                AIMSegmentedControl(
                    options: OverviewFilter.allCases,
                    selection: $filter,
                    title: \.rawValue,
                    compact: true
                )
                .frame(width: 312)
            case .provider(let currentFamily):
                let families = model.state.availableProviderFamilies
                if families.count > 1 {
                    HStack(spacing: 3) {
                        ForEach(families) { fam in
                            let active = fam == currentFamily
                            let color = AIMPalette.providerFamilyColor(fam)
                            Button {
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                                    filter = .all
                                    selection = .provider(fam)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(color)
                                        .frame(width: 6, height: 6)
                                    Text(fam.shortName)
                                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(active ? .primary : .secondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(active ? t.cardElevated : Color.clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(active ? color.opacity(0.4) : Color.clear, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(RoundedRectangle(cornerRadius: 9.5, style: .continuous).fill(t.inset))
                    .overlay(RoundedRectangle(cornerRadius: 9.5, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
                }
            default:
                EmptyView()
            }

            Button {
                model.refresh()
            } label: {
                HStack(spacing: 5) {
                    if model.isRefreshing {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    Text(model.isRefreshing ? "MàJ…" : "Actualiser")
                        .font(.system(size: 11.5, weight: .medium))
                }
            }
            .buttonStyle(.aimGhost)
            .controlSize(.small)
            .keyboardShortcut("r", modifiers: .command)
            .disabled(model.isRefreshing)
            .help("Actualiser tous les collecteurs (Cmd+R)")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(t.sidebar.opacity(0.6))
    }

    @ViewBuilder
    private var banners: some View {
        if let warning = model.state.startupWarning {
            bannerBar(text: warning, color: AIMPalette.warm, dismissible: false)
        }
        if model.state.usingDemoData {
            bannerBar(
                text: model.state.demoIsFallback
                    ? "Aperçu de démonstration affiché automatiquement (aucun collecteur actif)."
                    : "Mode démonstration actif — les données affichées sont fictives et ne sont pas enregistrées.",
                color: AIMPalette.warm,
                dismissible: false
            )
        }
        if let status = model.statusMessage {
            bannerBar(text: status, color: AIMPalette.surplus, dismissible: true)
        }
    }

    private func bannerBar(text: String, color: Color, dismissible: Bool) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer()
            if dismissible {
                Button { model.statusMessage = nil } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 8)
        .background(color.opacity(0.12))
    }

    // MARK: - Overview Canvas

    private var filteredSections: [AccountSection] {
        model.state.activeSections.compactMap { section in
            let matches: [AccountReport]
            switch filter {
            case .all:
                matches = section.accounts
            case .underUsed:
                matches = section.accounts.filter(\.isUnderUsed)
            case .alerts:
                matches = section.accounts.filter { $0.worstHealth >= .warm }
            }
            return matches.isEmpty ? nil : AccountSection(title: section.title, accounts: matches)
        }
    }

    private var overviewCanvas: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                KPISummaryStrip(
                    state: model.state,
                    onJumpToAPICredits: { selection = .tab(.apiKeys) },
                    onJumpToValidities: { selection = .tab(.validities) },
                    onJumpToProjects: { selection = .tab(.projects) }
                )

                if !model.state.opportunities.isEmpty && filter == .all {
                    OpportunityBannerStrip(opportunities: model.state.opportunities) { opp in
                        model.launchOpportunity(opp)
                    }
                }

                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.primary.opacity(0.85))
                        .frame(width: 2, height: 10)
                    Text("Repère vertical = temps écoulé sur la période (barre à gauche = marge exploitable) · Clique « API offerts » pour voir clés & crédits")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                    Spacer()
                }

                if filteredSections.isEmpty {
                    SurfaceCard(padding: 28) {
                        VStack(spacing: 8) {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                                .font(.system(size: 24))
                                .foregroundStyle(.secondary)
                            Text("Aucun compte dans ce filtre")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    ForEach(filteredSections) { section in
                        let sectionFamily = ProviderFamily.from(sectionTitle: section.title)
                        VStack(alignment: .leading, spacing: 11) {
                            SectionTitleRow(
                                title: section.title,
                                trailing: "\(section.accounts.count) compte\(section.accounts.count > 1 ? "s" : "")",
                                actionTitle: sectionFamily != nil ? "Focus →" : nil,
                                actionColor: sectionFamily.map(AIMPalette.providerFamilyColor) ?? AIMPalette.consoleBlue,
                                onAction: sectionFamily.map { fam in
                                    {
                                        withAnimation(.easeOut(duration: 0.14)) {
                                            filter = .all
                                            selection = .provider(fam)
                                        }
                                    }
                                }
                            )
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 350, maximum: 540), spacing: 14, alignment: .top)],
                                alignment: .leading,
                                spacing: 14
                            ) {
                                ForEach(section.accounts) { account in
                                    let matchingPool = model.state.apiPools.first(where: { $0.orgID == account.accountID })
                                    AccountCardView(
                                        account: account,
                                        apiPool: matchingPool,
                                        onLaunch: {
                                            model.launchDirectly(accountID: account.accountID)
                                        },
                                        onOpenDuet: account.provider == .claudeProfile ? {
                                            model.openClaudeDuet(for: account)
                                        } : nil,
                                        onOpenAPIKeys: matchingPool != nil ? {
                                            selection = .tab(.apiKeys)
                                        } : nil,
                                        onEdit: editTarget(for: account).map { target in
                                            { quickEditTarget = target }
                                        },
                                        onAdjust: supportsManualStep(account) ? { delta in
                                            model.adjustBudget(accountID: account.accountID, provider: account.provider, delta: delta)
                                        } : nil
                                    )
                                }
                            }
                        }
                    }
                }

                if !model.state.silentAccounts.isEmpty && filter == .all {
                    SurfaceCard(padding: 13) {
                        DisclosureGroup(isExpanded: $showSilentAccounts) {
                            VStack(spacing: 0) {
                                ForEach(Array(model.state.silentAccounts.enumerated()), id: \.element.id) { index, account in
                                    if index > 0 { Divider().opacity(0.4) }
                                    SilentAccountRow(account: account) {
                                        openWindow(id: "settings")
                                        NSApp.activate(ignoringOtherApps: true)
                                    }
                                }
                            }
                            .padding(.top, 8)
                        } label: {
                            HStack(spacing: 8) {
                                Text("Autres comptes optionnels")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                PillBadge(text: "\(model.state.silentAccounts.count)", color: .secondary)
                            }
                        }
                    }
                }
            }
            .padding(22)
        }
    }

    private func editTarget(for account: AccountReport) -> QuickEditTarget? {
        switch account.provider {
        case .claudeProfile: return .anthropicProfile(account.accountID)
        case .geminiOpenClaw: return .openClaw
        case .geminiAPI: return .geminiAPI
        case .mammouth: return .mammouth
        default: return nil
        }
    }

    private func supportsManualStep(_ account: AccountReport) -> Bool {
        if account.provider == .geminiOpenClaw,
           account.source == AIMSource.openClaw || account.source == AIMSource.probe {
            return false
        }
        switch account.provider {
        case .claudeProfile, .geminiMonthlyCredits, .geminiAPI, .geminiOpenClaw, .mammouth, .xaiAPI:
            return true
        default:
            return false
        }
    }
}
