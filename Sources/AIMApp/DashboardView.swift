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
    @State private var showSilentAccounts = false
    @State private var hoveredRankID: String?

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
        .frame(minWidth: 1040, minHeight: 680)
        .preferredColorScheme(model.state.settings.appearance.colorScheme)
        .sheet(item: $model.launchDraft) { draft in
            LaunchSheetView(model: model, draft: draft)
        }
        .sheet(item: $model.quickEditTarget) { target in
            QuickEditAccountSheet(model: model, target: target)
        }
    }

    private func openSettingsWindow() {
        NSApp.unhide(nil)
        openWindow(id: "settings")
        DispatchQueue.main.async {
            DockVisibilityCoordinator.shared.evaluate()
            if let win = NSApp.windows.first(where: { $0.title == "Réglages AIM" }) {
                win.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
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
            .padding(.top, 30)
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
            .frame(height: 76, alignment: .bottom)

            Rectangle().fill(t.hairline).frame(height: 1)

            // Scrollable Navigation & Live Widgets
            ScrollView(.vertical) {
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
                    .padding(.top, 12)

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
                        .padding(.top, 15)
                    }

                    // Live Promotional Credits Mini-Widget (consistent remaining-credit fill)
                    let promoRem = model.state.totalPromotionalRemainingUSD
                    let promoGrant = model.state.totalPromotionalGrantedUSD
                    if promoGrant > 0 {
                        let remFrac = min(1, max(0, promoRem / promoGrant))
                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                model.dashboardSelection = .tab(.apiKeys)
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
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule(style: .continuous)
                                            .fill(t.trackBg)
                                        Capsule(style: .continuous)
                                            .fill(
                                                LinearGradient(
                                                    colors: [AIMPalette.consoleBlue.opacity(0.72), AIMPalette.consoleBlue],
                                                    startPoint: .leading,
                                                    endPoint: .trailing
                                                )
                                            )
                                            .frame(width: max(remFrac > 0.005 ? 5 : 0, geo.size.width * remFrac))
                                    }
                                }
                                .frame(height: 5)
                                HStack {
                                    Text("restants sur \(AIMFormat.amount(promoGrant, unit: "USD"))")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.tertiary)
                                    Spacer()
                                    Text("Clés →")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(AIMPalette.consoleBlue)
                                }
                            }
                            .padding(10.5)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(t.inset))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 11)
                        .padding(.top, 15)
                    }

                    // Interactive Top Surplus Leaderboard
                    if !model.state.ranking.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("TOP MARGES")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.tertiary)
                                .tracking(0.9)
                                .padding(.horizontal, 8)
                                .padding(.bottom, 2)

                            ForEach(model.state.ranking.prefix(5)) { rank in
                                let targetAccount = rank.accountIDs.first.flatMap { id in
                                    model.state.activeAccounts.first(where: { $0.accountID == id })
                                }
                                let isHovered = hoveredRankID == rank.id
                                Button {
                                    if let fam = targetAccount?.provider.family {
                                        withAnimation(.easeOut(duration: 0.14)) {
                                            model.selectSidebar(.provider(fam))
                                        }
                                    } else {
                                        withAnimation(.easeOut(duration: 0.14)) {
                                            model.dashboardSelection = .tab(.overview)
                                            model.overviewFilter = .underUsed
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 7) {
                                        Circle()
                                            .fill(rank.isUnderUsed ? AIMPalette.surplus : AIMPalette.healthy)
                                            .frame(width: 6, height: 6)
                                        Text(rank.title)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(.primary.opacity(isHovered ? 1.0 : 0.88))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        Spacer(minLength: 4)
                                        Text("+\(Int(rank.surplusPercent.rounded()))%")
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(rank.isUnderUsed ? AIMPalette.surplus : .secondary)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(isHovered ? Color.primary.opacity(0.06) : Color.clear)
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .onHover { hovering in
                                    hoveredRankID = hovering ? rank.id : (hoveredRankID == rank.id ? nil : hoveredRankID)
                                }
                                .help(rank.summaryLine.isEmpty ? "Ouvrir le focus de ce compte" : "\(rank.summaryLine) — cliquer pour voir le focus")
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 15)
                    }
                }
                .padding(.bottom, 14)
            }
            .scrollIndicators(.automatic)

            Rectangle().fill(t.hairline).frame(height: 1)

            // Bottom Utility Footer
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
                    openSettingsWindow()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.aimGhost)
                .controlSize(.small)
                .help("Réglages (⌘,)")
            }
            .padding(11)
        }
        .frame(width: 224)
        .background(t.sidebar)
        .clipped()
    }

    private func sidebarRow(_ tab: SidebarTab, tokens t: AIMSurfaceTokens) -> some View {
        let isSelected = model.dashboardSelection == .tab(tab)
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                model.dashboardSelection = .tab(tab)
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
        let isSelected = model.dashboardSelection == .provider(family)
        let color = AIMPalette.providerFamilyColor(family)
        let focus = model.state.providerFocus(for: family)
        return Button {
            withAnimation(.easeOut(duration: 0.14)) {
                model.overviewFilter = .all
                model.dashboardSelection = .provider(family)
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
                    if case .provider(let fam) = model.dashboardSelection {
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

                switch model.dashboardSelection {
                case .tab(.overview):
                    overviewCanvas
                case .tab(.apiKeys):
                    APIKeysCreditsView(model: model) {
                        openSettingsWindow()
                    }
                case .tab(.validities):
                    ValiditiesView(model: model) { account in
                        model.quickEditTarget = model.editTarget(for: account)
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
                        filter: $model.overviewFilter,
                        onOpenAPIKeys: { model.dashboardSelection = .tab(.apiKeys) },
                        onOpenValidities: { model.dashboardSelection = .tab(.validities) },
                        onOpenSettings: {
                            openSettingsWindow()
                        },
                        editAction: { account in
                            model.editTarget(for: account).map { target in
                                { model.quickEditTarget = target }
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
            switch model.dashboardSelection {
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

            switch model.dashboardSelection {
            case .tab(.overview):
                AIMSegmentedControl(
                    options: OverviewFilter.allCases,
                    selection: $model.overviewFilter,
                    title: \.rawValue,
                    compact: true
                )
                .frame(width: 304)
            case .provider(let currentFamily):
                let families = model.state.availableProviderFamilies
                if families.count > 1 {
                    HStack(spacing: 3) {
                        ForEach(families) { fam in
                            let active = fam == currentFamily
                            let color = AIMPalette.providerFamilyColor(fam)
                            Button {
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                                    model.overviewFilter = .all
                                    model.dashboardSelection = .provider(fam)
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
            .disabled(model.isRefreshing)
            .help("Actualiser tous les collecteurs (⌘R)")
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .frame(height: 76, alignment: .bottom)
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
                dismissible: false,
                actionTitle: model.state.demoIsFallback ? nil : "Revenir aux données live",
                onAction: model.state.demoIsFallback ? nil : {
                    model.mutate { $0.demoMode = false }
                }
            )
        }
        if let status = model.statusMessage {
            bannerBar(text: status, color: AIMPalette.surplus, dismissible: true)
        }
    }

    private func bannerBar(
        text: String,
        color: Color,
        dismissible: Bool,
        actionTitle: String? = nil,
        onAction: (() -> Void)? = nil
    ) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer()
            if let actionTitle, let onAction {
                Button(actionTitle, action: onAction)
                    .buttonStyle(.aimGhost)
                    .controlSize(.mini)
            }
            if dismissible {
                Button { model.statusMessage = nil } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(color.opacity(0.12))
    }

    // MARK: - Overview Canvas

    private var filteredSections: [AccountSection] {
        model.state.activeSections.compactMap { section in
            let matches: [AccountReport]
            switch model.overviewFilter {
            case .all:
                matches = section.accounts
            case .underUsed:
                matches = section.accounts.filter(\.isUnderUsed)
            case .alerts:
                matches = section.accounts.filter { $0.isExhausted || $0.worstHealth >= .warm }
            }
            return matches.isEmpty ? nil : AccountSection(title: section.title, accounts: matches)
        }
    }

    private var overviewCanvas: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                KPISummaryStrip(
                    state: model.state,
                    onJumpToAPICredits: { model.dashboardSelection = .tab(.apiKeys) },
                    onJumpToValidities: { model.dashboardSelection = .tab(.validities) },
                    onJumpToProjects: { model.dashboardSelection = .tab(.projects) }
                )

                if !model.state.opportunities.isEmpty && model.overviewFilter == .all {
                    OpportunityBannerStrip(opportunities: model.state.opportunities) { opp in
                        model.launchOpportunity(opp)
                    }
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
                    ForEach(Array(filteredSections.enumerated()), id: \.element.id) { idx, section in
                        let sectionFamily = ProviderFamily.from(sectionTitle: section.title)
                        VStack(alignment: .leading, spacing: 11) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                SectionTitleRow(
                                    title: section.title,
                                    trailing: "\(section.accounts.count) compte\(section.accounts.count > 1 ? "s" : "")",
                                    actionTitle: sectionFamily != nil ? "Focus →" : nil,
                                    actionColor: sectionFamily.map(AIMPalette.providerFamilyColor) ?? AIMPalette.consoleBlue,
                                    onAction: sectionFamily.map { fam in
                                        {
                                            withAnimation(.easeOut(duration: 0.14)) {
                                                model.overviewFilter = .all
                                                model.dashboardSelection = .provider(fam)
                                            }
                                        }
                                    }
                                )
                                if idx == 0 {
                                    HStack(spacing: 10) {
                                        HStack(spacing: 4) {
                                            RoundedRectangle(cornerRadius: 1)
                                                .fill(Color.primary.opacity(0.85))
                                                .frame(width: 2, height: 9)
                                            Text("Temps écoulé")
                                        }
                                        HStack(spacing: 4) {
                                            RoundedRectangle(cornerRadius: 2)
                                                .fill(AIMPalette.surplus.opacity(0.45))
                                                .frame(width: 10, height: 6)
                                            Text("Marge dispo")
                                        }
                                    }
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.tertiary)
                                    .fixedSize()
                                }
                            }
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 310, maximum: 520), spacing: 14, alignment: .top)],
                                alignment: .leading,
                                spacing: 14
                            ) {
                                ForEach(section.accounts) { account in
                                    let matchingPool = model.state.apiPools.first(where: {
                                        $0.orgID == account.accountID || $0.profileID == account.accountID
                                    })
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
                                            model.dashboardSelection = .tab(.apiKeys)
                                        } : nil,
                                        onEdit: model.editTarget(for: account).map { target in
                                            { model.quickEditTarget = target }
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

                if !model.state.silentAccounts.isEmpty && model.overviewFilter == .all {
                    SurfaceCard(padding: 13) {
                        DisclosureGroup(isExpanded: $showSilentAccounts) {
                            VStack(spacing: 0) {
                                ForEach(Array(model.state.silentAccounts.enumerated()), id: \.element.id) { index, account in
                                    if index > 0 { Divider().opacity(0.4) }
                                    SilentAccountRow(account: account) {
                                        openSettingsWindow()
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
            .padding(20)
        }
    }

    private func supportsManualStep(_ account: AccountReport) -> Bool {
        if account.provider == .claudeProfile {
            let isLiveSynced = model.state.apiPools.first(where: { $0.orgID == account.accountID })?.isLive == true
            return !isLiveSynced
        }
        if account.provider == .geminiOpenClaw,
           account.source == AIMSource.openClaw || account.source == AIMSource.probe {
            return false
        }
        switch account.provider {
        case .geminiMonthlyCredits, .geminiAPI, .geminiOpenClaw, .mammouth, .xaiAPI:
            return true
        default:
            return false
        }
    }
}
