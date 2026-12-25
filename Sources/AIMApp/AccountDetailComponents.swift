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
                // Header
                HStack(alignment: .top, spacing: 10) {
                    ProviderIconBadge(symbol: account.provider.symbolName, color: providerColor, size: 30)

                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 6) {
                            Text(account.displayName)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.86)
                            if let plan = account.planLabel {
                                Text(plan)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 2)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(Color.primary.opacity(0.07))
                                    )
                                    .fixedSize()
                            }
                        }
                        HStack(spacing: 5) {
                            Text(account.source == AIMSource.localClaude ? "Cache local" : account.sourceLabel)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .help(account.sourceLabel)
                            if let capturedAt = account.capturedAt, account.isStale || account.source == AIMSource.localClaude {
                                Text("· relevé \(AIMFormat.relativeAge(from: capturedAt, now: Date()))")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(AIMPalette.warm)
                                    .fixedSize()
                            }
                            if let email = account.accountEmail, account.source != AIMSource.localClaude {
                                Text("· \(email)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        if account.source == AIMSource.localClaude, let email = account.accountEmail {
                            Text(email)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    Spacer(minLength: 4)

                    statusPill
                }

                // Primary Quota Windows
                if !primaryWindows.isEmpty {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(primaryWindows) { window in
                            QuotaWindowRow(window: window)
                        }
                    }
                }

                // Sleek Sub-Tiles for Promotional API Credits (+ Claude Duet on Anthropic profiles)
                if account.provider == .claudeProfile {
                    HStack(spacing: 8) {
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
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                if let rolling = account.rolling {
                    HStack(spacing: 8) {
                        Text(rolling.summary)
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                        if let burn = rolling.exhaustionLabel {
                            HStack(spacing: 3) {
                                Image(systemName: "flame")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text("Épuisé dans \(burn)")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.primary.opacity(0.07)))
                            .lineLimit(1)
                            .help("Au rythme des 12 dernières heures, ce quota sera épuisé avant sa réinitialisation.")
                        }
                    }
                }

                if account.provider != .claudeProfile, let note = account.note, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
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

                    Spacer()

                    Button(action: onLaunch) {
                        Label(
                            launchButtonLabel,
                            systemImage: account.launchURL != nil ? "arrow.up.right.square" : "terminal"
                        )
                    }
                    .buttonStyle(.aimProminent)
                    .tint(providerColor)
                    .controlSize(.small)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: - Anthropic Compact Sub-Tiles

    private var anthropicPromoMiniTile: some View {
        let promo = apiPool?.promotionalCredit
        let rem = promo?.remainingUSD ?? 0
        let grant = promo?.grantedUSD ?? 200
        let spent = promo?.spentUSD ?? 0
        let frac = grant > 0 ? rem / grant : 0
        let hasRemaining = rem > 0.5
        let exp = promo?.expiresAt
        let ringTint = AIMPalette.creditColor(hasRemaining: hasRemaining, expiresAt: exp, normal: AIMPalette.consoleBlue)

        return Button {
            onOpenAPIKeys?()
        } label: {
            InsetTile(accent: hasRemaining && rem >= 50 ? ringTint : nil, padding: 9, cornerRadius: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        CircularCreditRing(remainingFraction: frac, tint: ringTint, size: 17, lineWidth: 2.3)
                        Text("API offerts")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        if let exp {
                            LiveValidityCountdownText(targetDate: exp)
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(AIMPalette.creditColor(hasRemaining: hasRemaining, expiresAt: exp, normal: .secondary))
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(AIMFormat.amount(rem, unit: nil))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AIMPalette.creditAmountColor(hasRemaining: hasRemaining, expiresAt: exp))
                        Text("/ \(Int(grant.rounded())) $")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    Text("Dépensé \(AIMFormat.amount(spent, unit: "USD"))\(apiPool?.purchasedCredit.map { " · +\(AIMFormat.amount($0.remainingUSD, unit: "USD")) payés" } ?? "")")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
        .help("Ouvrir Clés & Crédits API pour cette organisation")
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
                        HStack(spacing: 6) {
                            CircularCreditRing(remainingFraction: frac, tint: ringTint, size: 17, lineWidth: 2.3)
                            Text("Claude Duet")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                                .textCase(.uppercase)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            if let validUntil {
                                LiveValidityCountdownText(targetDate: validUntil)
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(AIMPalette.creditColor(hasRemaining: hasRemaining, expiresAt: validUntil, normal: .secondary))
                            }
                        }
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
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        let sub = [
                            duet.detail,
                            validUntil.map { "Réinit. \(AIMFormat.shortDeadline($0, now: Date()))" }
                        ].compactMap { $0 }.joined(separator: " · ")
                        Text(sub.isEmpty ? "Crédits hebdo Duet" : sub)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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
                            .lineLimit(1)
                    }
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
            ProviderIconBadge(symbol: account.provider.symbolName, color: .secondary, size: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(account.displayName)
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
