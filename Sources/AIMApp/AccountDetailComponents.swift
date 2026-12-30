import SwiftUI
import AppKit
import AIMCore

// MARK: - Passive Opportunity Strip

struct OpportunityBannerStrip: View {
    var opportunities: [PassiveOpportunity]
    var onLaunch: (PassiveOpportunity) -> Void

    @State private var showAll = false
    private static let collapsedCount = 3

    var body: some View {
        let shown = showAll ? opportunities : Array(opportunities.prefix(Self.collapsedCount))
        let hidden = opportunities.count - min(opportunities.count, Self.collapsedCount)
        VStack(alignment: .leading, spacing: 9) {
            SectionTitleRow(
                title: "Créneaux pour le mode passif",
                trailing: "\(opportunities.count) créneau\(opportunities.count > 1 ? "x" : "")"
            )
            SurfaceCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, opp in
                        if index > 0 { Divider().opacity(0.4) }
                        opportunityRow(opp)
                    }
                    if hidden > 0 {
                        Divider().opacity(0.4)
                        Button {
                            withAnimation(.easeOut(duration: 0.18)) { showAll.toggle() }
                        } label: {
                            Text(showAll ? "Réduire" : "Tout afficher · \(hidden) de plus")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(AIMPalette.consoleBlue)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func opportunityRow(_ opp: PassiveOpportunity) -> some View {
        let color: Color = opp.urgency == .high ? AIMPalette.critical : (opp.urgency == .medium ? AIMPalette.warm : AIMPalette.surplus)
        return HStack(alignment: .center, spacing: 12) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(color)
                .frame(width: 3)
                .frame(maxHeight: .infinity)
                .padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(opp.accountName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                    Text(opp.headline)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let sug = opp.suggestion {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(color)
                        Text(sug.title)
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                PillBadge(text: opp.urgency.label, color: color, filled: opp.urgency == .high)
                if let deadline = opp.deadline {
                    LiveDeadlineText(date: deadline)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .fixedSize()
            Button {
                onLaunch(opp)
            } label: {
                Label("Lancer", systemImage: "play.fill")
            }
            .buttonStyle(.aimTinted)
            .tint(color)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: - Flagship Account Card

struct AccountCardView: View {
    var account: AccountReport
    var apiPool: APICreditPoolReport? = nil
    var onLaunch: () -> Void
    var onOpenDuet: (() -> Void)? = nil
    var onOpenAPIKeys: (() -> Void)? = nil
    var onEdit: (() -> Void)? = nil
    var onAdjust: ((Double) -> Void)? = nil

    private var risk: LossRisk { account.lossRisk(now: Date()) }

    private var cardAccent: Color? {
        switch risk {
        case .imminent: return AIMPalette.critical
        case .likely: return AIMPalette.warm
        default: return nil
        }
    }

    private var providerColor: Color {
        AIMPalette.providerColor(for: account.provider)
    }

    /// For Anthropic profiles, separate primary subscription windows from the compact API + Duet footer tiles
    /// so cards stay tight, structured, and visually balanced.
    private var primaryWindows: [WindowMetrics] {
        if account.provider == .claudeProfile {
            return account.windows.filter { $0.kind != .monthly && $0.kind != .trial }
        }
        return account.windows
    }

    private var duetWindow: WindowMetrics? {
        account.windows.first(where: { $0.kind == .trial })
    }

    var body: some View {
        SurfaceCard(accent: cardAccent, padding: 15) {
            VStack(alignment: .leading, spacing: 11) {
                header

                if !primaryWindows.isEmpty {
                    QuotaWindows(windows: primaryWindows)
                }

                // Sleek Sub-Tiles for Promotional API Credits (+ Claude Duet on Anthropic profiles)
                if account.provider == .claudeProfile {
                    HStack(alignment: .top, spacing: 8) {
                        anthropicPromoMiniTile
                        anthropicDuetMiniTile
                    }
                } else if account.provider == .chatgptCodex, apiPool?.promotionalCredit != nil {
                    anthropicPromoMiniTile
                }

                // Deduplicated Validity Chips (subscription renewal / free reset credits / purchased prepaid)
                let chips = metadataChips
                if !chips.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(chips.prefix(2).enumerated()), id: \.offset) { _, chip in
                            HStack(spacing: 5) {
                                Image(systemName: chip.symbol)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(chip.color)
                                Text(chip.text)
                                    .font(.system(size: 10.5))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                if let rolling = account.rolling {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            dailyAverage(rolling).fixedSize()
                            Spacer(minLength: 0)
                            depletion(rolling).fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            dailyAverage(rolling)
                            depletion(rolling)
                        }
                    }
                }

                if account.provider != .claudeProfile, let note = account.note, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)

                Divider().opacity(0.4)

                // Footer Actions
                HStack(spacing: 6) {
                    if let onAdjust {
                        HStack(spacing: 3) {
                            Button("−10") { onAdjust(-10) }
                            Button("+10") { onAdjust(10) }
                        }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                    }

                    if let onEdit {
                        Button(action: onEdit) {
                            Image(systemName: "pencil")
                        }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                        .help("Modifier crédits, essai Duet et dates de validité")
                    }

                    if let onOpenAPIKeys,
                       account.provider == .claudeProfile
                        || account.provider == .geminiAPI
                        || (account.provider == .chatgptCodex && apiPool?.promotionalCredit != nil) {
                        Button {
                            onOpenAPIKeys()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "key")
                                    .font(.system(size: 10))
                                if let count = apiPool?.keys.count, count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                }
                            }
                        }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                        .help("Voir les crédits API offerts et les clés liées")
                    }

                    if let onOpenDuet {
                        Button("Duet", action: onOpenDuet)
                            .buttonStyle(.aimGhost)
                            .controlSize(.small)
                            .help("Ouvrir Claude Duet")
                    }

                    Spacer(minLength: 0)

                    Button(action: onLaunch) {
                        let symbol = account.launchURL != nil ? "arrow.up.right.square" : "terminal"
                        ViewThatFits(in: .horizontal) {
                            Label(launchButtonLabel, systemImage: symbol).fixedSize()
                            Label(account.launchURL != nil ? "Ouvrir" : "Lancer", systemImage: symbol).fixedSize()
                            Image(systemName: symbol)
                        }
                    }
                    .accessibilityLabel(launchButtonLabel)
                    .help(launchButtonLabel)
                    .buttonStyle(.aimProminent)
                    .tint(providerColor)
                    .controlSize(.small)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 9) {
            ProviderIconBadge(icon: .account(account.provider), color: providerColor, size: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    CopyableIdentity(account.displayName, id: account.accountID)
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer(minLength: 0)
                    statusPill
                }
                HStack(spacing: 5) {
                    if let plan = account.planLabel {
                        Text(plan)
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.07)))
                    }
                    Text(account.source == AIMSource.localClaude ? "Cache local" : account.sourceLabel)
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                if let email = account.accountEmail, !email.isEmpty {
                    CopyableIdentity(email: email)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                if let date = account.capturedAt, account.isStale || account.source == AIMSource.localClaude {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        Text("Relevé \(AIMFormat.relativeAge(from: date, now: context.date))")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(AIMPalette.warm)
                    }
                }
            }
        }
        .frame(minHeight: account.provider == .claudeProfile ? 56 : 38, alignment: .top)
    }

    private func dailyAverage(_ rolling: RollingStats) -> some View {
        Text("Moy. \(AIMFormat.number(rolling.averageDailyPercent)) % / j")
            .font(.system(size: 10.5))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .help(rolling.summary)
            .accessibilityLabel(rolling.summary)
    }

    @ViewBuilder private func depletion(_ rolling: RollingStats) -> some View {
        if let burn = rolling.exhaustionDuration {
            Label("Épuisé dans \(burn)", systemImage: "flame")
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
                .help("Estimation au rythme des 12 dernières heures, avant la réinitialisation.")
        }
    }

    private var anthropicPromoMiniTile: some View {
        let promo = apiPool?.promotionalCredit
        let exp = promo?.expiresAt
        let hasRemaining = (promo?.remainingUSD ?? 0) > 0.5
        let tint = AIMPalette.creditColor(hasRemaining: hasRemaining, expiresAt: exp, normal: AIMPalette.consoleBlue)
        return Button {
            onOpenAPIKeys?()
        } label: {
            InsetTile(accent: (promo?.remainingUSD ?? 0) >= 50 ? tint : nil, padding: 9, cornerRadius: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        if let promo, promo.grantedUSD > 0 {
                            CircularCreditRing(remainingFraction: promo.remainingUSD / promo.grantedUSD, tint: tint, size: 16, lineWidth: 2)
                        }
                        Text("API OFFERTS")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 1)
                        if let exp {
                            LiveValidityCountdownText(targetDate: exp)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(tint)
                        }
                    }
                    .frame(minHeight: 17)
                    if let promo {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(AIMFormat.amount(promo.remainingUSD, unit: nil))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(AIMPalette.creditAmountColor(hasRemaining: hasRemaining, expiresAt: exp))
                            Text("/ \(AIMFormat.amount(promo.grantedUSD, unit: "USD"))")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        .minimumScaleFactor(0.85)
                        Text("Dépensé \(AIMFormat.amount(promo.spentUSD, unit: "USD"))")
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Non relevé")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    if let paid = apiPool?.purchasedCredit {
                        Text("Prépayé \(AIMFormat.amount(paid.remainingUSD, unit: "USD"))")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 68, alignment: .top)
            }
        }
        .buttonStyle(.plain)
        .disabled(onOpenAPIKeys == nil)
        .help(onOpenAPIKeys == nil ? "Aucun relevé API disponible" : "Ouvrir Clés & Crédits API pour cette organisation")
    }

    private var anthropicDuetMiniTile: some View {
        let duet = duetWindow
        let remPct = duet?.remainingPercent
        let validUntil = duet?.validUntil ?? duet?.resetsAt
        let hasLiveUSD = duet?.balanceText != nil

        return Button {
            if hasLiveUSD, let onOpenDuet {
                onOpenDuet()
            } else {
                onEdit?()
            }
        } label: {
            if let duet, let balanceText = duet.balanceText {
                let frac = (duet.remainingPercent ?? 0) / 100.0
                let hasRemaining = frac > 0.005
                let ringTint = AIMPalette.creditColor(hasRemaining: hasRemaining, expiresAt: validUntil, normal: AIMPalette.anthropic)
                let parts = balanceText.components(separatedBy: " / ")
                let leftAmount = parts.first ?? balanceText
                let rightLimit = parts.count > 1 ? "/ \(parts[1])" : nil

                InsetTile(accent: hasRemaining && frac >= 0.25 ? ringTint : nil, padding: 9, cornerRadius: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            CircularCreditRing(remainingFraction: frac, tint: ringTint, size: 16, lineWidth: 2)
                            ViewThatFits(in: .horizontal) {
                                Text("CLAUDE DUET").fixedSize()
                                Text("DUET").fixedSize()
                            }
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Claude Duet")
                                Spacer(minLength: 2)
                            if let validUntil {
                                LiveValidityCountdownText(targetDate: validUntil)
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(AIMPalette.creditColor(hasRemaining: hasRemaining, expiresAt: validUntil, normal: .secondary))
                            }
                        }
                        .frame(minHeight: 17)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(leftAmount.replacingOccurrences(of: " $", with: ""))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AIMPalette.creditAmountColor(hasRemaining: hasRemaining, expiresAt: validUntil))
                            if let rightLimit {
                                Text(rightLimit)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            } else {
                                Text("$")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .minimumScaleFactor(0.85)
                        if let detail = duet.detail, !detail.isEmpty {
                            Text(detail).font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                        if let validUntil {
                            Text("Réinit. \(AIMFormat.shortDeadline(validUntil, now: Date()))")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 68, alignment: .top)
                }
            } else {
                InsetTile(padding: 9, cornerRadius: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Image(systemName: "hourglass")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(validUntil != nil ? AIMPalette.warm : .secondary)
                            Text("Essai Duet")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.secondary)
                                .textCase(.uppercase)
                            Spacer(minLength: 0)
                            if let validUntil {
                                Text(AIMFormat.validityCountdown(to: validUntil, now: Date()))
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(validityTint(validUntil))
                            }
                        }
                        .frame(minHeight: 17)
                        if let remPct {
                            Text("\(AIMFormat.percent(remPct)) dispo")
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                        } else {
                            Text("Non relevé")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text(validUntil.map { "Fin : \(AIMFormat.shortDate($0))" } ?? "Via CodexBar Web")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 68, alignment: .top)
                }
            }
        }
        .buttonStyle(.plain)
        .help(hasLiveUSD ? "Ouvrir Claude Duet" : "Cliquer pour renseigner la date de fin d'essai Claude Duet")
    }

    // MARK: - Helpers

    private struct MetadataChip {
        let symbol: String
        let text: String
        let color: Color
    }

    private var metadataChips: [MetadataChip] {
        var out: [MetadataChip] = []
        let extras = account.validities.filter {
            $0.kind == .resetCreditExpiry || $0.kind == .subscriptionRenewal
        }
        for v in extras {
            out.append(MetadataChip(
                symbol: v.kind.symbolName,
                text: "\(v.title) · \(AIMFormat.deadline(v.date, now: Date())) (\(AIMFormat.validityCountdown(to: v.date, now: Date())))",
                color: validityTint(v.date)
            ))
        }
        return out
    }

    private var launchButtonLabel: String {
        if account.provider == .claudeProfile {
            return "Lancer \(account.displayName)"
        }
        return account.launchURL != nil ? "Ouvrir" : "Lancer"
    }

    private func validityTint(_ date: Date) -> Color {
        let secs = date.timeIntervalSinceNow
        if secs <= 48 * 3600 { return AIMPalette.critical }
        if secs <= 7 * 86_400 { return AIMPalette.warm }
        return AIMPalette.healthy
    }

    @ViewBuilder
    private var statusPill: some View {
        if account.isClaudeWeeklyUnknown {
            PillBadge(text: "Hebdo inconnu", color: .secondary)
                .help("Le quota hebdomadaire de Claude Code est indisponible. Consulte le diagnostic de ce compte.")
        } else {
            let window = account.riskWindow(now: Date())
            PillBadge(
                text: risk == .imminent
                    ? AIMPalette.label(for: risk, deadline: window?.lossDeadline)
                    : (window?.riskLabel(now: Date()) ?? risk.label),
                color: AIMPalette.color(for: risk),
                filled: risk == .imminent
            )
            .help(statusHelp)
        }
    }

    private var statusHelp: String {
        switch risk {
        case .imminent: return "Une part notable de ce quota sera perdue à sa réinitialisation, dans moins de 24 h."
        case .likely: return "Au rythme actuel, une part de ce quota restera inutilisée en fin de cycle."
        case .available: return "Capacité disponible, sans échéance proche."
        case .onPace: return "Consommation conforme au rythme du cycle, ou plus soutenue."
        case .exhausted: return "Quota consommé jusqu'à sa prochaine réinitialisation."
        case .blocked: return "Bloqué par un quota parent épuisé."
        case .unknown: return "Aucun relevé valable."
        }
    }
}

struct SilentAccountRow: View {
    var account: AccountReport
    var onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ProviderIconBadge(icon: .account(account.provider), color: .secondary, size: 24)

            VStack(alignment: .leading, spacing: 2) {
                CopyableIdentity(account.displayName, id: account.accountID)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                if let note = account.note {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            Button("Configurer") { onOpenSettings() }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
    }
}
