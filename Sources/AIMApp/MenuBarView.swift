import SwiftUI
import AppKit
import AIMCore

struct MenuBarLabelView: View {
    var model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            Image(nsImage: MenuBarIconRenderer.templateImage)
            if let badge = shortBadge {
                Text(badge)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
        .accessibilityLabel("AIM, \(shortBadge ?? "moniteur de quotas IA")")
    }

    private var shortBadge: String? {
        if let opp = model.state.opportunities.first, opp.urgency == .high {
            return "★"
        }
        if let top = model.state.ranking.first, top.isUnderUsed {
            return "+\(Int(top.surplusPercent.rounded()))%"
        }
        return nil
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
        case .credits: return "Clés & Crédits"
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
            .padding(.bottom, 10)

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
            .frame(height: 392)

            Rectangle().fill(t.hairline).frame(height: 1)

            popoverFooter(tokens: t)
        }
        .frame(width: 432)
        .background(
            ZStack(alignment: .top) {
                t.canvas
                LinearGradient(
                    colors: [t.canvasTopGlow.opacity(colorScheme == .dark ? 0.22 : 0.28), Color.clear],
                    startPoint: .top,
                    endPoint: .init(x: 0.5, y: 0.32)
                )
            }
        )
        .preferredColorScheme(model.state.settings.appearance.colorScheme)
    }

    // MARK: - Executive HUD Header

    private func popoverHeader(tokens t: AIMSurfaceTokens) -> some View {
        let promoRem = model.state.totalPromotionalRemainingUSD
        return HStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [AIMPalette.consoleBlue, AIMPalette.surplus],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 26, height: 26)
                Image(systemName: "gauge.with.dots.needle.67percent")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text("AIM")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    if model.state.usingDemoData {
                        PillBadge(text: "Démo", color: AIMPalette.warm)
                    }
                }
                HStack(spacing: 4) {
                    Circle()
                        .fill(model.isRefreshing ? AIMPalette.warm : AIMPalette.surplus)
                        .frame(width: 5.5, height: 5.5)
                    Text(model.isRefreshing ? "Synchro…" : "\(model.state.activeAccounts.count) comptes · \(model.state.generatedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 6)

            if promoRem >= 0.01 {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) { selectedTab = .credits }
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(AIMPalette.consoleBlue)
                            .frame(width: 6, height: 6)
                        Text(AIMFormat.amount(promoRem, unit: "USD"))
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("offerts")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(Capsule(style: .continuous).fill(t.cardElevated))
                    .overlay(Capsule(style: .continuous).strokeBorder(AIMPalette.consoleBlue.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Voir le détail des crédits offerts & clés API")
            }

            Button {
                model.refresh()
            } label: {
                Group {
                    if model.isRefreshing {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(t.cardElevated))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(model.isRefreshing)
            .help("Actualiser tous les quotas")
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 9)
    }

    // MARK: - Tab 1: Quotas

    private func quotasTabContent(tokens t: AIMSurfaceTokens) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // Optional crisp urgent opportunity pill
                if let topOpp = model.state.opportunities.first, topOpp.urgency == .high {
                    Button {
                        withAnimation(.easeOut(duration: 0.16)) { selectedTab = .passive }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(AIMPalette.warm)
                            Text("\(topOpp.accountName) · \(topOpp.headline)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(AIMPalette.warm)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(AIMPalette.warm.opacity(0.14)))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(AIMPalette.warm.opacity(0.32), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                ForEach(model.state.activeSections) { section in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(section.title)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.tertiary)
                            .textCase(.uppercase)
                            .tracking(0.85)
                            .padding(.horizontal, 2)

                        ForEach(section.accounts) { account in
                            compactHUDCard(account, tokens: t)
                        }
                    }
                }
            }
            .padding(12)
        }
    }

    private func compactHUDCard(_ account: AccountReport, tokens t: AIMSurfaceTokens) -> some View {
        let providerColor = AIMPalette.providerColor(for: account.provider)
        let matchingPool = model.state.apiPools.first(where: { $0.orgID == account.accountID })
        let displayWindows: [WindowMetrics] = account.provider == .claudeProfile
            ? account.windows.filter { $0.kind != .monthly && $0.kind != .trial }
            : Array(account.windows.prefix(2))

        let accentBorder: Color? = {
            if account.worstHealth == .critical { return AIMPalette.critical.opacity(0.45) }
            if account.isUnderUsed { return AIMPalette.surplus.opacity(0.35) }
            return nil
        }()

        return VStack(alignment: .leading, spacing: 6) {
            // Card top row
            HStack(spacing: 7) {
                Circle()
                    .fill(AIMPalette.color(for: account.worstHealth))
                    .frame(width: 7, height: 7)
                    .shadow(color: AIMPalette.color(for: account.worstHealth).opacity(0.6), radius: 3)

                Text(account.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if let plan = account.planLabel {
                    Text(plan)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.primary.opacity(0.06)))
                }

                Spacer(minLength: 4)

                if account.worstHealth == .critical {
                    PillBadge(text: "Saturé", color: AIMPalette.critical, filled: true)
                } else if account.isUnderUsed, let surplus = account.surplusPercent {
                    PillBadge(text: "+\(Int(surplus.rounded())) %", color: AIMPalette.surplus)
                } else if let rem = account.headline?.remainingPercent {
                    Text("\(AIMFormat.percent(rem))")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
            }

            // Ultra-tight quota telemetry strips
            if !displayWindows.isEmpty {
                VStack(spacing: 5) {
                    ForEach(displayWindows.prefix(2)) { win in
                        hudWindowStrip(win)
                    }
                }
            }

            // For Anthropic profiles, show sleek 1-line Promotional Credit chip right inside the HUD row!
            if account.provider == .claudeProfile, let promo = matchingPool?.promotionalCredit {
                HStack(spacing: 6) {
                    CircularCreditRing(
                        remainingFraction: promo.grantedUSD > 0 ? promo.remainingUSD / promo.grantedUSD : 0,
                        tint: promo.remainingUSD <= 1 ? AIMPalette.critical : AIMPalette.consoleBlue,
                        size: 14,
                        lineWidth: 2
                    )
                    Text("API offerts")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("\(AIMFormat.amount(promo.remainingUSD, unit: "USD")) / \(Int(promo.grantedUSD.rounded())) $")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(promo.remainingUSD <= 1 ? AIMPalette.critical : .primary)
                    Spacer()
                    if let exp = promo.expiresAt {
                        Text(AIMFormat.validityCountdown(to: exp, now: Date()))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 2)
            }

            if account.provider == .claudeProfile,
               let duet = account.windows.first(where: { $0.kind == .trial && $0.balanceText != nil }),
               let bal = duet.balanceText {
                let frac = (duet.remainingPercent ?? 0) / 100.0
                HStack(spacing: 6) {
                    CircularCreditRing(
                        remainingFraction: frac,
                        tint: frac <= 0.02 ? AIMPalette.critical : AIMPalette.anthropic,
                        size: 14,
                        lineWidth: 2
                    )
                    Text("Claude Duet")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(bal)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(frac <= 0.02 ? AIMPalette.critical : .primary)
                    Spacer()
                    if let exp = duet.validUntil ?? duet.resetsAt {
                        Text(AIMFormat.validityCountdown(to: exp, now: Date()))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8.5)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.card)
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(
                    LinearGradient(
                        colors: [providerColor.opacity(colorScheme == .dark ? 0.05 : 0.03), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(accentBorder ?? t.hairline, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { openDashboard() }
    }

    private func hudWindowStrip(_ win: WindowMetrics) -> some View {
        let tint = win.isBlockedByParent ? Color.secondary.opacity(0.4) : AIMPalette.color(for: win.health)
        return VStack(spacing: 2.5) {
            HStack(spacing: 6) {
                Text(win.label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(win.isBlockedByParent ? .tertiary : .secondary)
                    .lineLimit(1)
                if win.isBlockedByParent {
                    Text("bloqué")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }
                Spacer(minLength: 4)
                if let resetsAt = win.resetsAt {
                    LiveCountdownText(resetsAt: resetsAt)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
                if let rem = win.remainingPercent {
                    Text(AIMFormat.percent(rem))
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(win.isBlockedByParent ? Color.secondary.opacity(0.65) : (win.health == .critical ? AIMPalette.critical : Color.primary))
                        .strikethrough(win.isBlockedByParent)
                        .frame(minWidth: 36, alignment: .trailing)
                } else if let bal = win.balanceText {
                    Text(bal)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
            }
            if let used = win.usedPercent {
                PrecisionQuotaBar(
                    usedFraction: used / 100.0,
                    elapsedFraction: (win.isExpired || win.isBlockedByParent || win.kind == .trial) ? nil : win.elapsedPercent.map { $0 / 100.0 },
                    tint: tint,
                    barHeight: 4
                )
                .opacity(win.isBlockedByParent ? 0.45 : 1)
            }
        }
    }

    // MARK: - Tab 2: Clés & Crédits API

    private func creditsTabContent(tokens t: AIMSurfaceTokens) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // Quick copy bar for agents
                HStack(spacing: 8) {
                    Image(systemName: copiedFlash ? "checkmark.circle.fill" : "cpu.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AIMPalette.surplus)
                    Text(copiedFlash ? "Copié dans le presse-papiers !" : "Partager aux agents IA")
                        .font(.system(size: 11, weight: .semibold))
                    Spacer()
                    Button("Résumé") {
                        model.copyAgentSummary()
                        triggerCopiedFlash()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AIMPalette.surplus)
                    .controlSize(.mini)

                    Button("JSON") {
                        model.copyAgentExportPath()
                        triggerCopiedFlash()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(AIMPalette.surplus.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(AIMPalette.surplus.opacity(0.28), lineWidth: 1))

                ForEach(model.state.promotionalPools) { pool in
                    popoverPoolCard(pool, tokens: t)
                }

                if !model.state.paidPools.isEmpty {
                    Text("CLÉS PAYÉES (PRÉPAYÉ)")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.tertiary)
                        .tracking(0.85)
                        .padding(.top, 4)
                        .padding(.horizontal, 2)

                    ForEach(model.state.paidPools) { pool in
                        popoverPaidPoolRow(pool, tokens: t)
                    }
                }
            }
            .padding(12)
        }
    }

    private func popoverPaidPoolRow(_ pool: APICreditPoolReport, tokens t: AIMSurfaceTokens) -> some View {
        let color = AIMPalette.providerFamilyColor(pool.providerFamily)
        return HStack(spacing: 9) {
            Circle()
                .fill(pool.isLive ? color : (pool.keys.isEmpty ? Color.secondary.opacity(0.35) : AIMPalette.healthy))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    Text(pool.displayName)
                        .font(.system(size: 11.5, weight: .semibold))
                    if !pool.keys.isEmpty {
                        Text("\(pool.keys.count) clé\(pool.keys.count > 1 ? "s" : "")")
                            .font(.system(size: 9.5))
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
                Text(pool.isLive ? "Active" : "—")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(pool.isLive ? AIMPalette.surplus : Color.secondary.opacity(0.6))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(t.card))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { openDashboard() }
    }

    private func popoverPoolCard(_ pool: APICreditPoolReport, tokens t: AIMSurfaceTokens) -> some View {
        let promo = pool.promotionalCredit
        let rem = promo?.remainingUSD ?? 0
        let grant = promo?.grantedUSD ?? 0
        let spent = promo?.spentUSD ?? 0
        let frac = grant > 0 ? rem / grant : 0
        let ringColor: Color = rem <= 1 ? AIMPalette.critical : (frac < 0.25 ? AIMPalette.warm : AIMPalette.consoleBlue)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                CircularCreditRing(remainingFraction: frac, tint: ringColor, size: 30, lineWidth: 3.2)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 5) {
                        Text(pool.organizationName)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        Text(pool.displayName)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(AIMFormat.amount(rem, unit: "USD"))
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(rem <= 1 ? AIMPalette.critical : .primary)
                        Text("sur \(AIMFormat.amount(grant, unit: "USD"))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 2) {
                    if let exp = promo?.expiresAt {
                        PillBadge(
                            text: AIMFormat.validityCountdown(to: exp, now: Date()),
                            color: exp.timeIntervalSinceNow <= 7 * 86_400 ? AIMPalette.warm : AIMPalette.surplus
                        )
                    }
                    Text("Dép. \(AIMFormat.amount(spent, unit: "USD"))")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if let purch = pool.purchasedCredit, purch.remainingUSD >= 0.01 {
                HStack(spacing: 5) {
                    Image(systemName: "creditcard")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                    Text("Prépayé acheté : \(AIMFormat.amount(purch.remainingUSD, unit: "USD"))")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if let exp = promo?.expiresAt {
                        Spacer()
                        Text("Expire \(AIMFormat.shortDate(exp))")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            if !pool.keys.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(pool.keys) { key in
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(AIMPalette.scopeColor(key.scope))
                                    .frame(width: 5.5, height: 5.5)
                                Text(key.name)
                                    .font(.system(size: 10, weight: .semibold))
                                if !key.keyHint.isEmpty {
                                    Text(String(key.keyHint.suffix(4)))
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(t.inset))
                            .overlay(Capsule().strokeBorder(t.hairline, lineWidth: 1))
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.card))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { openDashboard() }
    }

    // MARK: - Tab 3: Mode Passif

    private func passiveTabContent(tokens t: AIMSurfaceTokens) -> some View {
        VStack(spacing: 0) {
            if model.state.settings.autopilot.enabled {
                let armed = model.state.suggestions.filter { $0.origin == "manual" && $0.autoLaunch }.count
                HStack(spacing: 6) {
                    Image(systemName: "bolt.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(armed > 0 ? AIMPalette.surplus : AIMPalette.warm)
                    Text("Auto-pilote actif · ≤ \(Int(model.state.settings.autopilot.triggerHoursBeforeReset)) h · \(armed) tâche\(armed > 1 ? "s" : "") Auto")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background((armed > 0 ? AIMPalette.surplus : AIMPalette.warm).opacity(0.08))
                Rectangle().fill(t.hairline).frame(height: 1)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if model.state.opportunities.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "bolt.badge.clock")
                                .font(.system(size: 24))
                                .foregroundStyle(.tertiary)
                            Text("Aucun créneau urgent pour l'instant")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("Note ci-dessous un projet à faire avancer en mode passif — AIM t'alertera dès qu'un quota approche de son expiration.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                        .padding(.horizontal, 18)
                    } else {
                        ForEach(model.state.opportunities.prefix(5)) { opp in
                            let color: Color = opp.urgency == .high ? AIMPalette.warm : AIMPalette.surplus
                            HStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(color)
                                    .frame(width: 3)

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        Text(opp.accountName)
                                            .font(.system(size: 11.5, weight: .semibold))
                                        PillBadge(text: opp.urgency.label, color: color, filled: opp.urgency == .high)
                                        Spacer()
                                        if let dl = opp.deadline {
                                            Text(AIMFormat.validityCountdown(to: dl, now: Date()))
                                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                                .monospacedDigit()
                                                .foregroundStyle(color)
                                        }
                                    }
                                    Text(opp.headline)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    if let sug = opp.suggestion {
                                        Text("→ \(sug.title)")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                    }
                                }

                                Button("Lancer") {
                                    model.prepareLaunch(suggestion: opp.suggestion, accountID: opp.accountID)
                                    openDashboard()
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(color)
                                .controlSize(.mini)
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.card))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(color.opacity(0.28), lineWidth: 1))
                        }
                    }
                }
                .padding(12)
            }

            Rectangle().fill(t.hairline).frame(height: 1)

            // Sleek 1-line quick passive idea capture
            HStack(spacing: 8) {
                Image(systemName: savedFlash ? "checkmark.circle.fill" : "plus.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(savedFlash ? AIMPalette.surplus : AIMPalette.consoleBlue)
                TextField("Noter une tâche mode passif (Entrée)…", text: $quickNote)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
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
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(t.cardElevated))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(t.inset)
        }
    }

    // MARK: - Footer

    private func popoverFooter(tokens t: AIMSurfaceTokens) -> some View {
        HStack(spacing: 8) {
            Button {
                openDashboard()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "macwindow")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Ouvrir le cockpit")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [AIMPalette.consoleBlue, AIMPalette.moderate],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .shadow(color: AIMPalette.consoleBlue.opacity(0.32), radius: 5, y: 2)
            }
            .buttonStyle(.plain)

            Button {
                model.copyAgentExportPath()
                triggerCopiedFlash()
            } label: {
                Image(systemName: copiedFlash ? "checkmark" : "curlybraces")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(copiedFlash ? AIMPalette.surplus : .secondary)
                    .frame(width: 28, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(t.cardElevated))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("Copier le chemin quotas.json pour agents")

            Spacer()

            Button {
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Réglages")

            Button("Quitter") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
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

    private func openDashboard() {
        closePopover()
        DispatchQueue.main.async {
            openWindow(id: "dashboard")
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func openSettings() {
        closePopover()
        DispatchQueue.main.async {
            openWindow(id: "settings")
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
