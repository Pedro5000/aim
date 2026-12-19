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
    @State private var hoveredRowID: String?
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
            .frame(height: 482)

            Rectangle().fill(t.hairline).frame(height: 1)

            popoverFooter(tokens: t)
        }
        .frame(width: 396)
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
                Text(model.isRefreshing ? "Synchro…" : model.state.generatedAt.formatted(date: .omitted, time: .shortened))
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
                if let topOpp = model.state.opportunities.first, topOpp.urgency == .high {
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { selectedTab = .passive }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(AIMPalette.warm)
                            Text(topOpp.accountName)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text("· \(topOpp.headline)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(AIMPalette.warm.opacity(0.85))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5.5)
                        .background(RoundedRectangle(cornerRadius: 7.5, style: .continuous).fill(AIMPalette.warm.opacity(0.11)))
                        .overlay(RoundedRectangle(cornerRadius: 7.5, style: .continuous).strokeBorder(AIMPalette.warm.opacity(0.24), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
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
                                syntheticQuotaRow(account, tokens: t)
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

    private func syntheticQuotaRow(_ account: AccountReport, tokens t: AIMSurfaceTokens) -> some View {
        let primary = primaryWindow(for: account)
        let tint: Color = {
            if let primary { return AIMPalette.color(for: primary.health) }
            return AIMPalette.color(for: account.worstHealth)
        }()
        let subtitle = compactSubtitle(for: account, primary: primary)
        let isHovered = hoveredRowID == account.id

        return HStack(spacing: 9) {
            // 1. Status dot + Name (+ subtle micro-detail)
            HStack(spacing: 7) {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                    .shadow(color: tint.opacity(0.55), radius: 2.5)

                VStack(alignment: .leading, spacing: 0.5) {
                    Text(shortDisplayName(for: account))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
            }
            .frame(width: 136, alignment: .leading)

            // 2. Vertically aligned precision gauge
            if let used = primary?.usedPercent {
                PrecisionQuotaBar(
                    usedFraction: used / 100.0,
                    elapsedFraction: (primary?.isExpired == true || primary?.kind == .trial)
                        ? nil
                        : primary?.elapsedPercent.map { $0 / 100.0 },
                    tint: tint,
                    barHeight: 4.5
                )
            } else {
                Spacer(minLength: 10)
            }

            // 3. Crisp right-aligned % + compact countdown
            VStack(alignment: .trailing, spacing: 0.5) {
                if let rem = primary?.remainingPercent {
                    Text(AIMFormat.percent(rem))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(
                            primary?.health == .critical
                                ? AIMPalette.critical
                                : (primary?.isUnderUsed == true ? AIMPalette.surplus : Color.primary)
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
                    Text(ultraCompactCountdown(to: resetsAt, now: Date()))
                        .font(.system(size: 9))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .frame(width: 58, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5.5)
        .background(isHovered ? Color.primary.opacity(0.045) : Color.clear)
        .contentShape(Rectangle())
        .onHover { hovering in
            hoveredRowID = hovering ? account.id : (hoveredRowID == account.id ? nil : hoveredRowID)
        }
        .onTapGesture { openDashboard() }
    }

    private func primaryWindow(for account: AccountReport) -> WindowMetrics? {
        if account.provider == .claudeProfile {
            return account.windows.first(where: { $0.kind == .weekly && $0.hasSignal })
                ?? account.windows.first(where: { $0.kind != .monthly && $0.kind != .trial && !$0.isBlockedByParent && $0.hasSignal })
                ?? account.headline
        }
        return account.windows.first(where: { $0.kind == .weekly && $0.hasSignal })
            ?? account.windows.first(where: { $0.kind == .monthly && $0.hasSignal })
            ?? account.headline
            ?? account.windows.first(where: \.hasSignal)
    }

    private func shortDisplayName(for account: AccountReport) -> String {
        switch account.provider {
        case .antigravityGemini: return "Antigravity · Gemini"
        case .antigravityClaude: return "Antigravity · Claude"
        case .geminiAPI: return "API Gemini · 100 $"
        case .grok: return "Grok Build"
        default: return account.displayName
        }
    }

    private func compactSubtitle(for account: AccountReport, primary: WindowMetrics?) -> String? {
        var parts: [String] = []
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

        if let burn = account.rolling?.exhaustionLabel {
            parts.append(burn)
        } else if parts.isEmpty, account.isUnderUsed, let surplus = account.surplusPercent, surplus >= 15 {
            parts.append("+\(Int(surplus.rounded())) % marge")
        }

        if account.isStale, let capturedAt = account.capturedAt {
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
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(AIMPalette.surplus.opacity(0.09)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(AIMPalette.surplus.opacity(0.24), lineWidth: 1))

                if !model.state.promotionalPools.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("CRÉDITS OFFERTS")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.tertiary)
                                .tracking(0.9)
                            Spacer()
                            Text("\(AIMFormat.amount(model.state.totalPromotionalRemainingUSD, unit: "USD")) / \(Int(model.state.totalPromotionalGrantedUSD.rounded())) $")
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
        let ringColor: Color = rem <= 1 ? AIMPalette.critical : (frac < 0.25 ? AIMPalette.warm : AIMPalette.consoleBlue)

        return HStack(spacing: 9) {
            CircularCreditRing(remainingFraction: frac, tint: ringColor, size: 22, lineWidth: 2.5)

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
                    Text(AIMFormat.amount(rem, unit: "USD"))
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(rem <= 1 ? AIMPalette.critical : .primary)
                    Text("/ \(Int(grant.rounded())) $")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
                if let exp = promo?.expiresAt {
                    Text(AIMFormat.validityCountdown(to: exp, now: Date()))
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(exp.timeIntervalSinceNow <= 7 * 86_400 ? AIMPalette.warm : .secondary)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7.5)
        .contentShape(Rectangle())
        .onTapGesture { openDashboard() }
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
                Text(pool.isLive ? "Active" : "—")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(pool.isLive ? AIMPalette.surplus : Color.secondary.opacity(0.6))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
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
                VStack(alignment: .leading, spacing: 6.5) {
                    if model.state.opportunities.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "bolt.badge.clock")
                                .font(.system(size: 22))
                                .foregroundStyle(.tertiary)
                            Text("Aucun créneau urgent")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Note ci-dessous un projet à faire avancer en mode passif.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                        .padding(.horizontal, 18)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(model.state.opportunities.prefix(6).enumerated()), id: \.element.id) { idx, opp in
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
                                                Text(ultraCompactCountdown(to: dl, now: Date()))
                                                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                                    .monospacedDigit()
                                                    .foregroundStyle(color)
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
                                            openDashboard()
                                        } else {
                                            dismiss()
                                            model.launchDirectly(accountID: opp.accountID)
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(color)
                                    .controlSize(.mini)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8.5)
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(t.card))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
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
