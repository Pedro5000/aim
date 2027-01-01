import SwiftUI
import AppKit
import AIMCore

struct MenuBarLabelView: View {
    var model: AppModel

    private var urgentOpportunity: PassiveOpportunity? {
        model.state.opportunities.first(where: { $0.urgency == .high })
    }

    private var pinnedAccount: AccountReport? {
        let targetID = model.state.settings.pinnedMenuBarAccountID ?? "claude"
        return model.state.activeAccounts.first(where: { $0.accountID == targetID })
            ?? model.state.activeAccounts.first(where: { $0.launchCLI != nil && $0.launchCLI != "zsh" })
            ?? model.state.activeAccounts.first
    }

    private var needleRemainingPercent: Double? {
        guard let acc = pinnedAccount else { return nil }
        if acc.provider == .claudeProfile { return acc.currentWeekly?.remainingPercent }
        let win = acc.windows.first(where: { $0.kind == .weekly && $0.hasSignal })
            ?? acc.headline
            ?? acc.windows.first(where: \.hasSignal)
        return win?.remainingPercent
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(nsImage: MenuBarIconRenderer.image(
                remainingPercent: needleRemainingPercent,
                urgent: urgentOpportunity != nil
            ))
            if let badge = shortBadge {
                Text(badge)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
        .accessibilityLabel("AIM, \(shortBadge ?? "moniteur de quotas IA")")
    }

    private var shortBadge: String? {
        switch model.state.settings.menuBarBadgeMode {
        case .iconOnly:
            return nil

        case .alertsOnly:
            guard let opp = urgentOpportunity, let dl = opp.deadline else { return nil }
            return compactBadgeCountdown(to: dl)

        case .pinnedAccount:
            if let pct = needleRemainingPercent {
                return "\(Int(pct.rounded()))%"
            }
            return nil

        case .cliSurplus:
            let cliRank = model.state.ranking.first { rank in
                guard rank.isUnderUsed else { return false }
                guard let id = rank.accountIDs.first,
                      let acc = model.state.activeAccounts.first(where: { $0.accountID == id }),
                      let cli = acc.launchCLI else { return false }
                return cli != "zsh"
            }
            if let cliRank {
                return "+\(Int(cliRank.surplusPercent.rounded()))%"
            }
            return nil
        }
    }

    private func compactBadgeCountdown(to date: Date) -> String {
        let secs = date.timeIntervalSinceNow
        if secs <= 0 { return "0m" }
        let hours = Int(secs / 3600)
        if hours >= 24 { return "\(Int(ceil(secs / 86_400)))j" }
        if hours >= 1 { return "\(hours)h" }
        return "\(max(1, Int(secs / 60)))m"
    }
}

enum PopoverTab: String, CaseIterable, Identifiable {
    case quotas
    case credits
    case passive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quotas: return "Quotas"
        case .credits: return "Crédits"
        case .passive: return "Passif"
        }
    }
}

struct MenuBarPopoverView: View {
    @Environment(\.colorScheme) private var colorScheme
    var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: PopoverTab
    @State private var quickNote = ""
    @State private var savedFlash = false
    @State private var copiedFlash = false

    init(model: AppModel, initialTab: PopoverTab = .quotas) {
        self.model = model
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        VStack(spacing: 0) {
            popoverHeader(tokens: t)

            AIMSegmentedControl(
                options: PopoverTab.allCases,
                selection: $selectedTab,
                title: \.title,
                badge: { tab in
                    tab == .passive ? model.state.opportunities.count : 0
                },
                compact: true
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            Rectangle().fill(t.hairline).frame(height: 1)

            Group {
                switch selectedTab {
                case .quotas:
                    quotasTabContent(tokens: t)
                case .credits:
                    creditsTabContent(tokens: t)
                case .passive:
                    passiveTabContent(tokens: t)
                }
            }
            .frame(height: 484)

            Rectangle().fill(t.hairline).frame(height: 1)

            popoverFooter(tokens: t)
        }
        .frame(width: 420)
        .background(
            ZStack(alignment: .top) {
                t.canvas
                LinearGradient(
                    colors: [t.canvasTopGlow.opacity(colorScheme == .dark ? 0.16 : 0.22), Color.clear],
                    startPoint: .top,
                    endPoint: .init(x: 0.5, y: 0.26)
                )
            }
        )
        .preferredColorScheme(model.state.settings.appearance.colorScheme)
    }

    // MARK: - Minimalist HUD Header

    private func popoverHeader(tokens t: AIMSurfaceTokens) -> some View {
        let promoRem = model.state.totalPromotionalRemainingUSD
        return HStack(spacing: 8) {
            Circle()
                .fill(model.isRefreshing ? AIMPalette.warm : AIMPalette.surplus)
                .frame(width: 7, height: 7)
                .shadow(color: (model.isRefreshing ? AIMPalette.warm : AIMPalette.surplus).opacity(0.6), radius: 3)

            Text("AIM")
                .font(.system(size: 13, weight: .bold, design: .rounded))

            if model.state.usingDemoData {
                PillBadge(text: "Démo", color: AIMPalette.warm)
            } else {
                RefreshAge(model: model, compact: true)
                    .font(.system(size: 10.5))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 6)

            if promoRem >= 0.01 {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { selectedTab = .credits }
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(AIMPalette.consoleBlue)
                            .frame(width: 5.5, height: 5.5)
                        Text(AIMFormat.amount(promoRem, unit: "USD"))
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("offerts")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Capsule(style: .continuous).fill(t.card))
                    .overlay(Capsule(style: .continuous).strokeBorder(AIMPalette.consoleBlue.opacity(0.32), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Voir les crédits API offerts et clés payées")
            }

            Button {
                model.refresh()
            } label: {
                Group {
                    if model.isRefreshing {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(model.isRefreshing)
            .help("Actualiser tous les quotas")
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 7)
    }

    // MARK: - Tab 1: Synthetic Quotas Telemetry

    private func quotasTabContent(tokens t: AIMSurfaceTokens) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6.5) {
                if let top = UsageActionEngine.actions(in: model.state, now: Date()).first(where: { $0.risk.isUrgent }) {
                    let color = AIMPalette.color(for: top.risk)
                    Button {
                        openDashboard(selecting: .tab(.overview))
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "hourglass")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(color)
                            Text("\(top.title) · \(top.resource)")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text("\(top.amount)\(top.deadline.map { " avant \(AIMFormat.shortDeadline($0, now: Date()))" } ?? "")")
                                .font(.system(size: 10.5))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(color.opacity(0.85))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5.5)
                        .background(RoundedRectangle(cornerRadius: 7.5, style: .continuous).fill(color.opacity(0.11)))
                        .overlay(RoundedRectangle(cornerRadius: 7.5, style: .continuous).strokeBorder(color.opacity(0.24), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("À utiliser en priorité : voir la liste dans la vue d'ensemble")
                }

                ForEach(model.state.activeSections) { section in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(section.title)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.tertiary)
                            .textCase(.uppercase)
                            .tracking(0.9)
                            .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            ForEach(Array(section.accounts.enumerated()), id: \.element.id) { idx, account in
                                if idx > 0 {
                                    Rectangle()
                                        .fill(t.hairline)
                                        .frame(height: 1)
                                        .padding(.leading, 22)
                                }
                                HoverRow { hovered in
                                    syntheticQuotaRow(account, isHovered: hovered)
                                }
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.card))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
    }

    private func syntheticQuotaRow(_ account: AccountReport, isHovered: Bool) -> some View {
        let primary = primaryWindow(for: account)
        let risk = account.lossRisk(now: Date())
        let tint = AIMPalette.color(for: risk)
        let hasBurnWarning = account.rolling?.exhaustionLabel != nil
        let subtitle = compactSubtitle(for: account, primary: primary)
        let isPinned = model.state.settings.menuBarBadgeMode == .pinnedAccount
            && model.state.settings.pinnedMenuBarAccountID == account.accountID

        return HStack(spacing: 8) {
            // 1. Status dot + Name (+ subtle micro-detail)
            HStack(spacing: 7) {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                    .help(risk.label)

                VStack(alignment: .leading, spacing: 0.5) {
                    HStack(spacing: 4) {
                        Text(shortDisplayName(for: account))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(AIMPalette.consoleBlue)
                        }
                    }
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 9.5, weight: hasBurnWarning ? .medium : .regular))
                            .foregroundStyle(hasBurnWarning ? AIMPalette.warm : .secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
            }
            .frame(width: 158, alignment: .leading)

            // 2. Vertically aligned precision gauge
            if let remaining = primary?.remainingPercent {
                PrecisionQuotaBar(
                    remainingFraction: remaining / 100.0,
                    expectedRemainingFraction: primary?.expectedRemainingPercent.map { $0 / 100.0 },
                    tint: tint.opacity(risk.isInactive ? 0.55 : 1),
                    barHeight: 4.5
                )
            } else {
                Spacer(minLength: 10)
            }

            // Reserve the button width so gauges stay aligned during scrolling.
            HStack(spacing: 5) {
                Button {
                    closePopover()
                    model.launchDirectly(accountID: account.accountID)
                } label: {
                    Image(systemName: account.launchURL != nil ? "arrow.up.right" : "play.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .fill(AIMPalette.providerColor(for: account.provider))
                        )
                }
                .buttonStyle(.plain)
                .help(account.launchURL != nil ? "Ouvrir \(account.displayName)" : "Lancer \(account.displayName) dans le terminal")
                .opacity(isHovered ? 1 : 0)
                .allowsHitTesting(isHovered)
                .disabled(!isHovered)

                VStack(alignment: .trailing, spacing: 0.5) {
                    if let rem = primary?.remainingPercent {
                        Text(primary?.isExhausted == true ? "Épuisé" : AIMFormat.percent(rem))
                            .font(.system(size: primary?.isExhausted == true ? 10.5 : 11.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(
                                risk.isInactive ? Color.secondary : (risk == .imminent ? AIMPalette.critical : Color.primary)
                            )
                    } else if let bal = primary?.balanceText {
                        Text(bal)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    } else {
                        Text("—")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }

                    if let resetsAt = primary?.resetsAt {
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            Text(ultraCompactCountdown(to: resetsAt, now: context.date))
                                .font(.system(size: 9))
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .frame(width: 78, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5.5)
        .background(isHovered ? Color.primary.opacity(0.055) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture {
            openDashboard(selecting: .provider(account.provider.family))
        }
        .contextMenu {
            Button {
                closePopover()
                model.launchDirectly(accountID: account.accountID)
            } label: {
                Label(
                    account.launchURL != nil ? "Ouvrir \(account.displayName)" : "Lancer \(account.displayName)",
                    systemImage: account.launchURL != nil ? "safari" : "terminal"
                )
            }

            if account.provider == .claudeProfile {
                Button {
                    closePopover()
                    model.openClaudeDuet(for: account)
                } label: {
                    Label("Ouvrir Claude Duet", systemImage: "sparkles")
                }
            }

            Button {
                openDashboard(selecting: .provider(account.provider.family))
            } label: {
                Label("Focus \(account.provider.family.displayName)", systemImage: "scope")
            }

            if let target = model.editTarget(for: account) {
                Button {
                    model.quickEditTarget = target
                    openDashboard(selecting: .provider(account.provider.family))
                } label: {
                    Label("Modifier crédits & validité…", systemImage: "pencil")
                }
            }

            Divider()

            if isPinned {
                Button {
                    model.mutate { $0.menuBarBadgeMode = .iconOnly }
                } label: {
                    Label("Désépingler de la barre des menus", systemImage: "pin.slash")
                }
            } else {
                Button {
                    let id = account.accountID
                    model.mutate {
                        $0.menuBarBadgeMode = .pinnedAccount
                        $0.pinnedMenuBarAccountID = id
                    }
                } label: {
                    Label("Afficher ce % dans la barre des menus", systemImage: "pin")
                }
            }
        }
    }

    private func primaryWindow(for account: AccountReport) -> WindowMetrics? {
        if account.provider == .claudeProfile { return account.currentWeekly }
        return account.windows.first(where: { $0.kind == .weekly && $0.hasSignal })
            ?? account.windows.first(where: { $0.kind == .monthly && $0.hasSignal })
            ?? account.headline
            ?? account.windows.first(where: \.hasSignal)
    }

    private func shortDisplayName(for account: AccountReport) -> String {
        switch account.provider {
        case .antigravityGemini: return "Antigravity · Gemini"
        case .antigravityClaude: return "Antigravity · Claude"
        case .geminiAPI: return account.source == AIMSource.codexbarGoogleDev ? "Google Cloud · API" : "API Gemini · 100 $"
        case .grok: return "Grok Build"
        default: return account.displayName
        }
    }

    private func compactSubtitle(for account: AccountReport, primary: WindowMetrics?) -> String? {
        var parts: [String] = []
        if account.isClaudeWeeklyUnknown {
            parts.append("Hebdo inconnu")
        } else if account.source == AIMSource.localClaude, let capturedAt = account.capturedAt {
            parts.append("Cache \(AIMFormat.relativeAge(from: capturedAt, now: Date()))")
        }
        if let burn = account.rolling?.exhaustionLabel {
            parts.append("🔥 \(burn)")
        }
        if account.provider == .claudeProfile {
            if let fable = account.windows.first(where: { $0.kind == .scopedWeekly && $0.hasSignal && !$0.isBlockedByParent }),
               let rem = fable.remainingPercent {
                parts.append("Fable \(Int(rem.rounded())) %")
            }
            if let duet = account.windows.first(where: { $0.kind == .trial && $0.balanceText != nil }),
               let shortDuet = compactDuetAmount(from: duet.balanceText) {
                parts.append("Duet \(shortDuet)")
            }
        } else if account.provider == .elevenLabs, let bal = primary?.balanceText {
            parts.append(bal.replacingOccurrences(of: " crédits", with: " cr."))
        } else if account.provider == .chatgptCodex,
                  let credits = account.windows.first(where: { $0.kind == .balance })?.balanceText {
            parts.append(credits.replacingOccurrences(of: " crédits", with: " cr."))
        }

        if parts.isEmpty, account.isUnderUsed, let surplus = account.surplusPercent, surplus >= 15 {
            parts.append("+\(Int(surplus.rounded())) % d'avance")
        }

        if account.isStale, account.source != AIMSource.localClaude, let capturedAt = account.capturedAt {
            parts.append(AIMFormat.relativeAge(from: capturedAt, now: Date()))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func compactDuetAmount(from balanceText: String?) -> String? {
        guard let raw = balanceText?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        // Convert "345,88 / 500 $" -> "346 $" so all 3 Duet balances fit cleanly without truncation
        let left = raw.split(separator: "/").first.map(String.init) ?? raw
        let cleaned = left
            .replacingOccurrences(of: "\u{202f}", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: ".")
        if let val = Double(cleaned), val.isFinite {
            return "\(Int(val.rounded())) $"
        }
        return raw
    }

    private func ultraCompactCountdown(to date: Date, now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds <= 0 { return "imminent" }
        let totalHours = Int(seconds / 3600)
        if totalHours >= 24 * 10 {
            return "J-\(Int(ceil(seconds / 86_400)))"
        }
        let days = totalHours / 24
        let hours = totalHours % 24
        if days >= 1 {
            return hours > 0 ? "\(days)j \(hours)h" : "\(days)j"
        }
        if totalHours >= 1 {
            let mins = Int((seconds.truncatingRemainder(dividingBy: 3600)) / 60)
            return mins > 0 ? "\(totalHours)h \(String(format: "%02d", mins))" : "\(totalHours)h"
        }
        return "\(max(1, Int(seconds / 60))) min"
    }

    // MARK: - Tab 2: Synthetic Credits & Keys

    private func creditsTabContent(tokens t: AIMSurfaceTokens) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: copiedFlash ? "checkmark.circle.fill" : "cpu.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(AIMPalette.surplus)
                    Text(copiedFlash ? "Copié !" : "Exporter pour un agent")
                        .font(.system(size: 11, weight: .semibold))
                    Spacer()
                    Button("Résumé") {
                        model.copyAgentSummary()
                        triggerCopiedFlash()
                    }
                    .buttonStyle(.aimProminent)
                    .tint(AIMPalette.surplus)
                    .controlSize(.mini)

                    Button("JSON") {
                        model.copyAgentExportPath()
                        triggerCopiedFlash()
                    }
                    .buttonStyle(.aimGhost)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(AIMPalette.surplus.opacity(0.09)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(AIMPalette.surplus.opacity(0.24), lineWidth: 1))

                let unassignedCount = model.state.localEnvKeys.filter { ($0.assignedOrgID ?? "").isEmpty }.count
                if unassignedCount > 0 {
                    Button {
                        openDashboard(selecting: .tab(.apiKeys))
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "folder.badge.questionmark")
                                .font(.system(size: 10.5))
                                .foregroundStyle(AIMPalette.warm)
                            Text("\(unassignedCount) clé\(unassignedCount > 1 ? "s" : "") .env locale\(unassignedCount > 1 ? "s" : "") à rattacher")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("Associer →")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(AIMPalette.warm)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(AIMPalette.warm.opacity(0.10)))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(AIMPalette.warm.opacity(0.24), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                if !model.state.promotionalPools.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("CRÉDITS OFFERTS")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.tertiary)
                                .tracking(0.9)
                            Spacer()
                            Text(model.state.promotionalPools.contains { $0.promotionalCredit != nil }
                                ? "\(AIMFormat.amount(model.state.totalPromotionalRemainingUSD, unit: "USD")) / \(Int(model.state.totalPromotionalGrantedUSD.rounded())) $"
                                : "Non relevé")
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            ForEach(Array(model.state.promotionalPools.enumerated()), id: \.element.id) { idx, pool in
                                if idx > 0 {
                                    Rectangle().fill(t.hairline).frame(height: 1).padding(.leading, 38)
                                }
                                compactPromoPoolRow(pool, tokens: t)
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.card))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
                    }
                }

                if !model.state.paidPools.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("CLÉS PAYÉES (PRÉPAYÉ)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.tertiary)
                            .tracking(0.9)
                            .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            ForEach(Array(model.state.paidPools.enumerated()), id: \.element.id) { idx, pool in
                                if idx > 0 {
                                    Rectangle().fill(t.hairline).frame(height: 1).padding(.leading, 22)
                                }
                                compactPaidPoolRow(pool, tokens: t)
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.card))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
    }

    private func compactPromoPoolRow(_ pool: APICreditPoolReport, tokens t: AIMSurfaceTokens) -> some View {
        let promo = pool.promotionalCredit
        let rem = promo?.remainingUSD ?? 0
        let grant = promo?.grantedUSD ?? 0
        let frac = grant > 0 ? rem / grant : 0
        let hasRemaining = rem > 0.5
        let exp = promo?.expiresAt
        let ringColor = AIMPalette.creditColor(hasRemaining: hasRemaining, expiresAt: exp, normal: AIMPalette.consoleBlue)

        return HStack(spacing: 9) {
            if grant > 0 {
                CircularCreditRing(remainingFraction: frac, tint: ringColor, size: 22, lineWidth: 2.5)
            } else {
                ProviderIconBadge(icon: .pool(pool.providerFamily), color: .secondary, size: 22)
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(pool.organizationName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                    if !pool.keys.isEmpty {
                        Text("\(pool.keys.count) clé\(pool.keys.count > 1 ? "s" : "")")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                }
                HStack(spacing: 5) {
                    Text(pool.displayName)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    if let purch = pool.purchasedCredit, purch.remainingUSD >= 0.01 {
                        Text("· +\(AIMFormat.amount(purch.remainingUSD, unit: "USD")) prép.")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                            .monospacedDigit()
                    }
                }
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 2.5) {
                    Text(AIMFormat.reportedUSD(promo?.remainingUSD))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(promo == nil ? Color.secondary : AIMPalette.creditAmountColor(hasRemaining: hasRemaining, expiresAt: exp))
                    if promo != nil {
                        Text("/ \(Int(grant.rounded())) $")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                if let exp {
                    LiveValidityCountdownText(targetDate: exp)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(AIMPalette.creditColor(hasRemaining: hasRemaining, expiresAt: exp, normal: .secondary))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7.5)
        .contentShape(Rectangle())
        .onTapGesture { openDashboard(selecting: .tab(.apiKeys)) }
    }

    private func compactPaidPoolRow(_ pool: APICreditPoolReport, tokens t: AIMSurfaceTokens) -> some View {
        let color = AIMPalette.providerFamilyColor(pool.providerFamily)
        return HStack(spacing: 8) {
            Circle()
                .fill(pool.isLive ? color : Color.secondary.opacity(0.35))
                .frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(pool.displayName)
                        .font(.system(size: 11.5, weight: .semibold))
                    if !pool.keys.isEmpty {
                        Text("\(pool.keys.count) clé\(pool.keys.count > 1 ? "s" : "")")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                }
                Text(pool.statusSummary ?? pool.sourceLabel)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let purch = pool.purchasedCredit {
                Text(AIMFormat.amount(purch.remainingUSD, unit: "USD"))
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
            } else {
                Text(pool.providerFamily == "gemini" ? "Post-payé" : "Non relevé")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture { openDashboard(selecting: .tab(.apiKeys)) }
    }

    // MARK: - Tab 3: Mode Passif

    private func passiveTabContent(tokens t: AIMSurfaceTokens) -> some View {
        let manualTasks = model.state.suggestions.filter { $0.origin == "manual" }
        let studioTasks = model.state.suggestions.filter { $0.origin == "studio-review" }
        return VStack(spacing: 0) {
            if model.state.settings.autopilot.enabled {
                let armed = manualTasks.filter(\.autoLaunch).count
                HStack(spacing: 6) {
                    Image(systemName: "bolt.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(armed > 0 ? AIMPalette.surplus : AIMPalette.warm)
                    Text("Auto-pilote actif · ≤ \(Int(model.state.settings.autopilot.triggerHoursBeforeReset)) h · \(armed) tâche\(armed > 1 ? "s" : "") Auto")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background((armed > 0 ? AIMPalette.surplus : AIMPalette.warm).opacity(0.08))
                Rectangle().fill(t.hairline).frame(height: 1)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if model.state.opportunities.isEmpty && manualTasks.isEmpty && studioTasks.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "bolt.badge.clock")
                                .font(.system(size: 22))
                                .foregroundStyle(.tertiary)
                            Text("Aucun créneau ni tâche en file")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Note ci-dessous un projet à faire avancer : il apparaîtra ici et sera proposé dès qu'un quota approche son reset.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                        .padding(.horizontal, 18)
                    } else {
                        if !model.state.opportunities.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("CRÉNEAUX À EXPLOITER")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(.tertiary)
                                    .tracking(0.9)
                                    .padding(.horizontal, 4)

                                VStack(spacing: 0) {
                                    ForEach(Array(model.state.opportunities.prefix(5).enumerated()), id: \.element.id) { idx, opp in
                                        if idx > 0 {
                                            Rectangle().fill(t.hairline).frame(height: 1)
                                        }
                                        let color: Color = opp.urgency == .high ? AIMPalette.warm : AIMPalette.surplus
                                        HStack(spacing: 9) {
                                            Circle()
                                                .fill(color)
                                                .frame(width: 6, height: 6)

                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 5) {
                                                    Text(opp.accountName)
                                                        .font(.system(size: 11.5, weight: .semibold))
                                                        .lineLimit(1)
                                                    if let dl = opp.deadline {
                                                        TimelineView(.periodic(from: .now, by: 60)) { context in
                                                            Text(ultraCompactCountdown(to: dl, now: context.date))
                                                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                                                .monospacedDigit()
                                                                .foregroundStyle(color)
                                                        }
                                                    }
                                                }
                                                Text(opp.suggestion?.title ?? opp.headline)
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }

                                            Spacer(minLength: 4)

                                            Button("Lancer") {
                                                if opp.suggestion != nil {
                                                    model.prepareLaunch(suggestion: opp.suggestion, accountID: opp.accountID)
                                                    openDashboard(selecting: .tab(.projects))
                                                } else {
                                                    let isDuetOpp = opp.windowLabel.localizedCaseInsensitiveContains("duet")
                                                        || opp.accountName.localizedCaseInsensitiveContains("duet")
                                                    closePopover()
                                                    if isDuetOpp, let acc = model.state.allAccounts.first(where: { $0.accountID == opp.accountID }) {
                                                        model.openClaudeDuet(for: acc)
                                                    } else {
                                                        model.launchDirectly(accountID: opp.accountID)
                                                    }
                                                }
                                            }
                                            .buttonStyle(.aimProminent)
                                            .tint(color)
                                            .controlSize(.mini)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                    }
                                }
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.card))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
                            }
                        }

                        if !manualTasks.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("FILE MODE PASSIF (\(manualTasks.count))")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.tertiary)
                                        .tracking(0.9)
                                    Spacer()
                                    Button("Tout gérer →") {
                                        openDashboard(selecting: .tab(.projects))
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(AIMPalette.consoleBlue)
                                }
                                .padding(.horizontal, 4)

                                VStack(spacing: 0) {
                                    ForEach(Array(manualTasks.prefix(8).enumerated()), id: \.element.id) { idx, item in
                                        if idx > 0 {
                                            Rectangle().fill(t.hairline).frame(height: 1)
                                        }
                                        HStack(spacing: 8) {
                                            Button {
                                                model.toggleTaskAutoLaunch(id: item.id, enabled: !item.autoLaunch)
                                            } label: {
                                                Image(systemName: item.autoLaunch ? "bolt.circle.fill" : "bolt.circle")
                                                    .font(.system(size: 13))
                                                    .foregroundStyle(item.autoLaunch ? AIMPalette.surplus : .secondary)
                                            }
                                            .buttonStyle(.plain)
                                            .help(item.autoLaunch ? "Auto-pilote activé sur cette tâche" : "Activer l'auto-pilote sur cette tâche")

                                            VStack(alignment: .leading, spacing: 1.5) {
                                                HStack(spacing: 5) {
                                                    Text(item.title)
                                                        .font(.system(size: 11.5, weight: .medium))
                                                        .lineLimit(1)
                                                    if item.autoLaunch {
                                                        Text("Auto")
                                                            .font(.system(size: 8.5, weight: .bold))
                                                            .foregroundStyle(AIMPalette.surplus)
                                                            .padding(.horizontal, 4.5)
                                                            .padding(.vertical, 1)
                                                            .background(Capsule().fill(AIMPalette.surplus.opacity(0.15)))
                                                    }
                                                }
                                                Text(item.rationale)
                                                    .font(.system(size: 9.5))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }

                                            Spacer(minLength: 4)

                                            Button {
                                                model.prepareLaunch(suggestion: item, accountID: item.recommendedAccountID)
                                                openDashboard(selecting: .tab(.projects))
                                            } label: {
                                                Image(systemName: "play.fill")
                                                    .font(.system(size: 9.5))
                                                    .frame(width: 22, height: 22)
                                            }
                                            .buttonStyle(.aimGhost)
                                            .controlSize(.mini)
                                            .help("Préparer et lancer cette tâche")

                                            Button {
                                                model.markDone(item.id)
                                            } label: {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 9.5, weight: .semibold))
                                                    .foregroundStyle(.secondary)
                                                    .frame(width: 20, height: 22)
                                            }
                                            .buttonStyle(.plain)
                                            .help("Marquer comme fait")
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .contextMenu {
                                            Button {
                                                model.toggleTaskAutoLaunch(id: item.id, enabled: !item.autoLaunch)
                                            } label: {
                                                Label(item.autoLaunch ? "Désactiver Auto-pilote" : "Armer pour Auto-pilote", systemImage: "bolt")
                                            }
                                            Button {
                                                model.markDone(item.id)
                                            } label: {
                                                Label("Marquer comme terminée", systemImage: "checkmark.circle")
                                            }
                                            Divider()
                                            Button(role: .destructive) {
                                                model.deleteTask(item.id)
                                            } label: {
                                                Label("Supprimer", systemImage: "trash")
                                            }
                                        }
                                    }
                                }
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.card))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
                            }
                        }

                        if !studioTasks.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("STUDIO REVIEW (\(studioTasks.count))")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(.tertiary)
                                        .tracking(0.9)
                                    Spacer()
                                    Button("Tout voir →") {
                                        openDashboard(selecting: .tab(.projects))
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(AIMPalette.consoleBlue)
                                }
                                .padding(.horizontal, 4)

                                VStack(spacing: 0) {
                                    ForEach(Array(studioTasks.prefix(6).enumerated()), id: \.element.id) { idx, item in
                                        if idx > 0 {
                                            Rectangle().fill(t.hairline).frame(height: 1)
                                        }
                                        let stateColor: Color = item.studioReviewState == .paused ? AIMPalette.warm : AIMPalette.surplus
                                        HStack(spacing: 8) {
                                            Circle()
                                                .fill(stateColor)
                                                .frame(width: 6, height: 6)
                                                .help(item.studioReviewState?.label ?? "Studio Review")

                                            VStack(alignment: .leading, spacing: 1.5) {
                                                Text(item.title)
                                                    .font(.system(size: 11.5, weight: .medium))
                                                    .lineLimit(1)
                                                Text([item.projectName, item.rationale].compactMap { $0 }.joined(separator: " · "))
                                                    .font(.system(size: 9.5))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }

                                            Spacer(minLength: 4)

                                            Button {
                                                model.promoteSuggestionToPassive(item)
                                            } label: {
                                                Image(systemName: "pin")
                                                    .font(.system(size: 9.5))
                                                    .frame(width: 20, height: 22)
                                            }
                                            .buttonStyle(.plain)
                                            .foregroundStyle(.secondary)
                                            .help("Épingler en file mode passif")

                                            Button {
                                                model.prepareLaunch(suggestion: item, accountID: item.recommendedAccountID)
                                                openDashboard(selecting: .tab(.projects))
                                            } label: {
                                                Image(systemName: "play.fill")
                                                    .font(.system(size: 9.5))
                                                    .frame(width: 22, height: 22)
                                            }
                                            .buttonStyle(.aimGhost)
                                            .controlSize(.mini)
                                            .help("Préparer et lancer ce chantier")
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                    }
                                }
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.card))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }

            Rectangle().fill(t.hairline).frame(height: 1)

            HStack(spacing: 7) {
                Image(systemName: savedFlash ? "checkmark.circle.fill" : "plus.circle.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(savedFlash ? AIMPalette.surplus : AIMPalette.consoleBlue)
                TextField("Noter une tâche mode passif (Entrée)…", text: $quickNote)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .onSubmit {
                        let text = quickNote.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        quickNote = ""
                        model.quickAddPassiveIdea(text)
                        savedFlash = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            savedFlash = false
                        }
                    }
                if !quickNote.isEmpty {
                    Text("↵")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 4).fill(t.cardElevated))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(t.inset)
        }
    }

    // MARK: - Refined Minimal Footer

    private func popoverFooter(tokens t: AIMSurfaceTokens) -> some View {
        HStack(spacing: 7) {
            Button {
                openDashboard()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "macwindow")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("Ouvrir le cockpit")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(t.cardElevated))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(t.topRim, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                model.copyAgentExportPath()
                triggerCopiedFlash()
            } label: {
                Image(systemName: copiedFlash ? "checkmark" : "curlybraces")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(copiedFlash ? AIMPalette.surplus : .secondary)
                    .frame(width: 26, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(t.card))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("Copier le chemin quotas.json pour agents")

            Spacer()
            UpdateButton(compact: true)
                .buttonStyle(.plain)

            Button {
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11.5))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Réglages")

            Button("Quitter") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(t.sidebar.opacity(0.85))
    }

    private func triggerCopiedFlash() {
        copiedFlash = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            copiedFlash = false
        }
    }

    private func closePopover() {
        dismiss()
        for window in NSApp.windows where window.isVisible {
            let className = NSStringFromClass(type(of: window))
            if className.contains("MenuBarExtra") || className.contains("Popover") {
                window.orderOut(nil)
                window.close()
            }
        }
    }

    private func openDashboard(selecting target: SidebarSelection? = nil) {
        if let target {
            model.selectSidebar(target)
        }
        closePopover()
        DispatchQueue.main.async {
            NSApp.unhide(nil)
            openWindow(id: "dashboard")
            DockVisibilityCoordinator.shared.evaluate()
            if let win = NSApp.windows.first(where: { $0.title == "AIM" }) {
                win.deminiaturize(nil)
                win.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func openSettings() {
        closePopover()
        DispatchQueue.main.async {
            NSApp.unhide(nil)
            openWindow(id: "settings")
            DockVisibilityCoordinator.shared.evaluate()
            if let win = NSApp.windows.first(where: { $0.title == "Réglages AIM" }) {
                win.deminiaturize(nil)
                win.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
