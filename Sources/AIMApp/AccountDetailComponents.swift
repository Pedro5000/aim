import SwiftUI
import AppKit
import AIMCore

// MARK: - Executive KPI Summary Strip

struct KPISummaryStrip: View {
    var state: DashboardState
    var onJumpToAPICredits: () -> Void
    var onJumpToValidities: () -> Void
    var onJumpToProjects: () -> Void

    private var underUsedCount: Int {
        state.activeAccounts.filter(\.isUnderUsed).count
    }

    private var soonValiditiesCount: Int {
        let horizon = Double(state.settings.expiryWarningDays) * 86_400
        let now = Date()
        return state.validities.filter {
            let delta = $0.date.timeIntervalSince(now)
            return delta > 0 && delta <= horizon
        }.count
    }

    var body: some View {
        let promoRem = state.totalPromotionalRemainingUSD
        let promoGrant = state.totalPromotionalGrantedUSD
        let promoSpent = state.totalPromotionalSpentUSD
        let promoFrac = promoGrant > 0 ? promoRem / promoGrant : 0

        HStack(spacing: 12) {
            Button(action: onJumpToAPICredits) {
                SurfaceCard(accent: AIMPalette.consoleBlue, padding: 13) {
                    HStack(spacing: 12) {
                        CircularCreditRing(
                            remainingFraction: promoFrac,
                            tint: promoFrac > 0.25 ? AIMPalette.consoleBlue : AIMPalette.warm,
                            size: 36,
                            lineWidth: 3.5
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("CRÉDITS OFFERTS")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.secondary)
                                .tracking(0.8)
                            Text(AIMFormat.amount(promoRem, unit: "USD"))
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        Text("Dép. \(AIMFormat.amount(promoSpent, unit: "USD")) · \(state.promotionalPools.count) pools")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .buttonStyle(.plain)

            kpiCard(
                title: "MEILLEURE MARGE",
                value: state.ranking.first.map { "+\(Int($0.surplusPercent.rounded())) %" } ?? "\(underUsedCount)",
                subtitle: state.ranking.first.map { "\($0.title) · \(underUsedCount) sous-utilisés" } ?? "rythme homogène",
                tint: underUsedCount > 0 ? AIMPalette.surplus : .secondary,
                symbol: "sparkles",
                action: nil
            )

            kpiCard(
                title: "ÉCHÉANCES ≤ \(state.settings.expiryWarningDays) J",
                value: "\(soonValiditiesCount)",
                subtitle: state.validities.first.map { "\($0.title) · \(AIMFormat.shortDate($0.date))" } ?? "aucune urgence",
                tint: soonValiditiesCount > 0 ? AIMPalette.warm : AIMPalette.healthy,
                symbol: "calendar.badge.clock",
                action: onJumpToValidities
            )

            kpiCard(
                title: "MODE PASSIF PRÊT",
                value: "\(state.opportunities.count)",
                subtitle: state.opportunities.first?.suggestion?.title ?? "ajoute des idées passives",
                tint: state.opportunities.isEmpty ? .secondary : AIMPalette.surplus,
                symbol: "bolt.badge.clock",
                action: onJumpToProjects
            )
        }
    }

    @ViewBuilder
    private func kpiCard(title: String, value: String, subtitle: String, tint: Color, symbol: String, action: (() -> Void)?) -> some View {
        let card = SurfaceCard(accent: tint == .secondary ? nil : tint, padding: 13) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .tracking(0.8)
                        .lineLimit(1)
                }
                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        if let action {
            Button(action: action) { card }.buttonStyle(.plain)
        } else {
            card
        }
    }
}

// MARK: - Passive Opportunity Strip

struct OpportunityBannerStrip: View {
    var opportunities: [PassiveOpportunity]
    var onLaunch: (PassiveOpportunity) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionTitleRow(
                title: "À exploiter maintenant · mode passif",
                trailing: "\(opportunities.count) créneau\(opportunities.count > 1 ? "x" : "")"
            )
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 11) {
                    ForEach(opportunities.prefix(5)) { opp in
                        opportunityCard(opp)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func opportunityCard(_ opp: PassiveOpportunity) -> some View {
        let color: Color = opp.urgency == .high ? AIMPalette.warm : AIMPalette.surplus
        return SurfaceCard(accent: color, padding: 12, cornerRadius: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    PillBadge(text: opp.urgency.label, color: color, filled: opp.urgency == .high)
                    Text(opp.accountName)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let deadline = opp.deadline {
                        Text(AIMFormat.validityCountdown(to: deadline, now: Date()))
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(color)
                    }
                }
                Text(opp.headline)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let sug = opp.suggestion {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(color)
                        Text(sug.title)
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                HStack {
                    Spacer()
                    Button {
                        onLaunch(opp)
                    } label: {
                        Label("Lancer", systemImage: "play.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(.aimProminent)
                    .tint(color)
                    .controlSize(.mini)
                }
            }
            .frame(width: 268, alignment: .leading)
        }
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

    private var cardAccent: Color? {
        if account.isExhausted || account.worstHealth == .critical { return AIMPalette.critical }
        if account.isUnderUsed { return AIMPalette.surplus }
        if account.worstHealth == .warm { return AIMPalette.warm }
        return nil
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
                            if let plan = account.planLabel {
                                Text(plan)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(Color.primary.opacity(0.07))
                                    )
                            }
                        }
                        HStack(spacing: 5) {
                            Text(account.source == AIMSource.localClaude ? "Cache local" : account.sourceLabel)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .help(account.sourceLabel)
                            if let capturedAt = account.capturedAt, account.isStale || account.source == AIMSource.localClaude {
                                Text("· \(AIMFormat.relativeAge(from: capturedAt, now: Date()))")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(AIMPalette.warm)
                                    .fixedSize()
                            }
                            if let email = account.accountEmail, account.source != AIMSource.localClaude {
                                Text("· \(email)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.tertiary)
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
                            let urgent = (rolling.estimatedHoursToExhaustion ?? 99) <= 12
                            HStack(spacing: 3) {
                                Image(systemName: "flame.fill")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text(burn)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(urgent ? AIMPalette.critical : AIMPalette.warm)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill((urgent ? AIMPalette.critical : AIMPalette.warm).opacity(0.14)))
                            .lineLimit(1)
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
        let ringTint: Color = rem <= 1 ? AIMPalette.critical : (frac < 0.25 ? AIMPalette.warm : AIMPalette.consoleBlue)

        return Button {
            onOpenAPIKeys?()
        } label: {
            InsetTile(accent: rem >= 50 ? AIMPalette.consoleBlue : nil, padding: 9, cornerRadius: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        CircularCreditRing(remainingFraction: frac, tint: ringTint, size: 17, lineWidth: 2.3)
                        Text("API offerts")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        if let exp = promo?.expiresAt {
                            LiveValidityCountdownText(targetDate: exp)
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(validityTint(exp))
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(AIMFormat.amount(rem, unit: nil))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(rem <= 1 ? AIMPalette.critical : .primary)
                        Text("/ \(Int(grant.rounded())) $")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .monospacedDigit()
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    Text("Dép. \(AIMFormat.amount(spent, unit: "USD"))\(apiPool?.purchasedCredit.map { " · +\(AIMFormat.amount($0.remainingUSD, unit: "USD"))" } ?? "")")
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
                let ringTint: Color = frac <= 0.02 ? AIMPalette.critical : (frac < 0.25 ? AIMPalette.warm : AIMPalette.anthropic)
                let parts = balanceText.components(separatedBy: " / ")
                let leftAmount = parts.first ?? balanceText
                let rightLimit = parts.count > 1 ? "/ \(parts[1])" : nil

                InsetTile(accent: frac >= 0.25 ? AIMPalette.anthropic : nil, padding: 9, cornerRadius: 10) {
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
                                    .foregroundStyle(validityTint(validUntil))
                            }
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(leftAmount.replacingOccurrences(of: " $", with: ""))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(frac <= 0.02 ? AIMPalette.critical : .primary)
                            if let rightLimit {
                                Text(rightLimit)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.tertiary)
                                    .monospacedDigit()
                            } else {
                                Text("$")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        let sub = [
                            duet.detail,
                            validUntil.map { "Reset \(AIMFormat.shortDate($0))" }
                        ].compactMap { $0 }.joined(separator: " · ")
                        Text(sub.isEmpty ? "Crédits hebdo Duet" : sub)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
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
                                .foregroundStyle(.tertiary)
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
                text: "\(v.title) · \(AIMFormat.shortDate(v.date)) (\(AIMFormat.validityCountdown(to: v.date, now: Date())))",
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
        } else if account.isExhausted {
            PillBadge(text: "Épuisé", color: AIMPalette.critical, filled: true)
        } else if account.worstHealth == .critical {
            PillBadge(text: "Critique", color: AIMPalette.critical)
        } else if account.isEndOfCycleOnPace {
            PillBadge(text: "Fin de cycle", color: AIMPalette.warm)
        } else if account.isUnderUsed {
            PillBadge(text: "Sous-utilisé", color: AIMPalette.surplus)
        } else if account.worstHealth == .warm {
            PillBadge(text: "Élevé", color: AIMPalette.warm)
        } else {
            PillBadge(text: "Actif", color: AIMPalette.healthy)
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
