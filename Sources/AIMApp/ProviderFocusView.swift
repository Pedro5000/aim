import SwiftUI
import AppKit
import AIMCore

struct ProviderFocusView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var model: AppModel
    var family: ProviderFamily
    @Binding var filter: OverviewFilter
    var onOpenAPIKeys: () -> Void
    var onOpenValidities: () -> Void
    var onOpenSettings: () -> Void
    var editAction: (AccountReport) -> (() -> Void)?
    var supportsManualStep: (AccountReport) -> Bool

    @State private var showSilentAccounts = false

    private var summary: ProviderFocusSummary {
        model.state.providerFocus(for: family)
    }

    private var accent: Color {
        AIMPalette.providerFamilyColor(family)
    }

    private var filteredAccounts: [AccountReport] {
        switch filter {
        case .all:
            return summary.accounts
        case .underUsed:
            return summary.accounts.filter(\.isUnderUsed)
        case .alerts:
            return summary.accounts.filter { $0.worstHealth >= .warm }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                kpiHeroStrip

                if !summary.opportunities.isEmpty && filter == .all {
                    OpportunityBannerStrip(opportunities: summary.opportunities) { opp in
                        model.launchOpportunity(opp)
                    }
                }

                accountsSection

                if !summary.promotionalPools.isEmpty || !summary.paidPools.isEmpty {
                    apiCreditsSection
                }

                if !summary.validities.isEmpty {
                    validitiesSection
                }

                if !summary.silentAccounts.isEmpty && filter == .all {
                    silentSection
                }
            }
            .padding(22)
        }
    }

    // MARK: - Provider KPI Hero Strip

    private var kpiHeroStrip: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(minimum: 180), spacing: 12), count: 4),
            spacing: 12
        ) {
            // 1. Active quotas & health
            kpiTile(tokens: t, accent: accent) {
                HStack(spacing: 6) {
                    Image(systemName: family.symbolName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("QUOTAS ACTIFS")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .tracking(0.8)
                    Spacer()
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(summary.accounts.count)")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    if summary.worstHealth != .silent {
                        let allExhausted = !summary.accounts.isEmpty && summary.accounts.allSatisfy(\.isExhausted)
                        PillBadge(
                            text: AIMPalette.label(for: summary.worstHealth, isExhausted: allExhausted),
                            color: AIMPalette.color(for: summary.worstHealth),
                            filled: allExhausted
                        )
                    }
                }
                Text(summary.accounts.isEmpty ? "Clés API uniquement" : "\(summary.accounts.filter(\.isUnderUsed).count) sous-utilisé(s)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            // 2. Best usable headroom
            kpiTile(tokens: t, accent: summary.bestRemainingPercent.map { $0 >= 30 ? AIMPalette.surplus : AIMPalette.warm }) {
                HStack(spacing: 6) {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AIMPalette.surplus)
                    Text("MEILLEURE MARGE")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .tracking(0.8)
                    Spacer()
                }
                if let rem = summary.bestRemainingPercent, let name = summary.bestAccountName {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(AIMFormat.percent(rem))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(rem >= 30 ? AIMPalette.surplus : AIMPalette.warm)
                        Text("restant")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 4) {
                        Text(summary.bestWindowLabel.map { "\(name) · \($0)" } ?? name)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let accID = summary.bestAccountID {
                            Button {
                                model.launchDirectly(accountID: accID)
                            } label: {
                                Text("Lancer →")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(accent)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    Text("—")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(.tertiary)
                    Text("Aucun quota en %")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }

            // 3. API credits (promo + paid)
            Button(action: onOpenAPIKeys) {
                kpiTile(tokens: t, accent: summary.promotionalGrantedUSD > 0 ? AIMPalette.consoleBlue : nil) {
                    HStack(spacing: 6) {
                        Image(systemName: "key.horizontal.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AIMPalette.consoleBlue)
                        Text("CRÉDITS & API")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .tracking(0.8)
                        Spacer()
                    }
                    if summary.promotionalGrantedUSD > 0 {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(AIMFormat.amount(summary.promotionalRemainingUSD, unit: "USD"))
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AIMPalette.consoleBlue)
                            Text("offerts")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        let extraPaid = summary.paidPools.isEmpty ? "" : " · +\(summary.paidPools.count) payante"
                        Text("sur \(AIMFormat.amount(summary.promotionalGrantedUSD, unit: "USD"))\(extraPaid)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if let paid = summary.paidPools.first {
                        if let bal = paid.purchasedCredit?.remainingUSD {
                            Text(AIMFormat.amount(bal, unit: "USD"))
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AIMPalette.surplus)
                        } else {
                            Text(paid.isLive ? "Clé active" : "Clé locale")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(paid.isLive ? AIMPalette.surplus : .secondary)
                        }
                        Text(paid.statusSummary ?? "Crédit payé (prépayé)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("—")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(.tertiary)
                        Text("Aucun crédit API lié")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)

            // 4. Next deadline
            Button(action: onOpenValidities) {
                kpiTile(tokens: t, accent: nextValidityAccent) {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(nextValidityAccent ?? .secondary)
                        Text("PROCHAINE ÉCHÉANCE")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .tracking(0.8)
                        Spacer()
                    }
                    if let next = summary.nextValidity {
                        LiveValidityCountdownText(targetDate: next.date)
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(nextValidityAccent ?? .primary)
                            .lineLimit(1)
                        Text("\(next.title) · \(AIMFormat.shortDate(next.date))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("—")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(.tertiary)
                        Text("Aucune échéance connue")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var nextValidityAccent: Color? {
        guard let next = summary.nextValidity else { return nil }
        let delta = next.date.timeIntervalSinceNow
        if delta <= 48 * 3600 { return AIMPalette.critical }
        if delta <= 7 * 86_400 { return AIMPalette.warm }
        return AIMPalette.healthy
    }

    private func kpiTile<Content: View>(
        tokens t: AIMSurfaceTokens,
        accent: Color?,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        SurfaceCard(accent: accent, padding: 13, cornerRadius: 13) {
            VStack(alignment: .leading, spacing: 6) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Accounts Grid

    @ViewBuilder
    private var accountsSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 12) {
                SectionTitleRow(
                    title: "Quotas \(family.displayName)",
                    trailing: "\(filteredAccounts.count) compte\(filteredAccounts.count > 1 ? "s" : "")"
                )
                if summary.accounts.count > 1 {
                    AIMSegmentedControl(
                        options: OverviewFilter.allCases,
                        selection: $filter,
                        title: \.rawValue,
                        compact: true
                    )
                    .frame(width: 280)
                }
            }

            if filteredAccounts.isEmpty {
                SurfaceCard(padding: 24) {
                    VStack(spacing: 6) {
                        Image(systemName: family.symbolName)
                            .font(.system(size: 22))
                            .foregroundStyle(accent.opacity(0.7))
                        Text(summary.accounts.isEmpty ? "Aucun quota abonnement actif pour \(family.displayName)" : "Aucun compte dans ce filtre")
                            .font(.system(size: 13, weight: .semibold))
                        if !summary.paidPools.isEmpty {
                            Text("Les clés API payantes associées sont affichées ci-dessous.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 310, maximum: 520), spacing: 14, alignment: .top)],
                    alignment: .leading,
                    spacing: 14
                ) {
                    ForEach(filteredAccounts) { account in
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
                            onOpenAPIKeys: matchingPool != nil ? onOpenAPIKeys : nil,
                            onEdit: editAction(account),
                            onAdjust: supportsManualStep(account) ? { delta in
                                model.adjustBudget(accountID: account.accountID, provider: account.provider, delta: delta)
                            } : nil
                        )
                    }
                }
            }
        }
    }

    // MARK: - Inline API Credits & Keys for This Provider

    private var apiCreditsSection: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        let allPools = summary.promotionalPools + summary.paidPools
        return VStack(alignment: .leading, spacing: 11) {
            SectionTitleRow(
                title: "Clés & Crédits API · \(family.shortName)",
                trailing: "\(allPools.count) pool\(allPools.count > 1 ? "s" : "")",
                actionTitle: "Tout gérer →",
                actionColor: AIMPalette.consoleBlue,
                onAction: onOpenAPIKeys
            )

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 300, maximum: 520), spacing: 12, alignment: .top)],
                alignment: .leading,
                spacing: 12
            ) {
                ForEach(allPools) { pool in
                    poolCompactCard(pool, tokens: t)
                }
            }
        }
    }

    private func poolCompactCard(_ pool: APICreditPoolReport, tokens t: AIMSurfaceTokens) -> some View {
        let isPaid = pool.billingKind == .paidPrepaid
        let badgeColor = isPaid ? AIMPalette.surplus : AIMPalette.consoleBlue
        return SurfaceCard(padding: 13, cornerRadius: 13) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    if let promo = pool.promotionalCredit, promo.grantedUSD > 0 {
                        CircularCreditRing(
                            remainingFraction: promo.remainingUSD / promo.grantedUSD,
                            tint: promo.remainingUSD <= 1 ? AIMPalette.critical : AIMPalette.consoleBlue,
                            size: 32,
                            lineWidth: 3.2
                        )
                    } else {
                        ProviderIconBadge(symbol: "key.fill", color: badgeColor, size: 30)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(pool.displayName)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                            PillBadge(
                                text: isPaid ? "Crédit payé" : "Offerts",
                                color: badgeColor
                            )
                        }
                        Text(pool.statusSummary ?? pool.organizationName)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    VStack(alignment: .trailing, spacing: 2) {
                        if let promo = pool.promotionalCredit {
                            Text(AIMFormat.amount(promo.remainingUSD, unit: "USD"))
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(promo.remainingUSD <= 1 ? AIMPalette.critical : .primary)
                            Text("sur \(AIMFormat.amount(promo.grantedUSD, unit: "USD"))")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        } else if let paid = pool.purchasedCredit {
                            Text(AIMFormat.amount(paid.remainingUSD, unit: "USD"))
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AIMPalette.surplus)
                            Text(pool.sourceLabel)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        } else {
                            PillBadge(
                                text: pool.isLive ? "Live" : pool.sourceLabel,
                                color: pool.isLive ? AIMPalette.surplus : .secondary
                            )
                        }
                    }
                }

                if !pool.keys.isEmpty {
                    Divider().opacity(0.35)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(pool.keys.prefix(3)) { key in
                            HStack(spacing: 6) {
                                Text(key.name)
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.primary.opacity(0.88))
                                    .lineLimit(1)
                                if !key.keyHint.isEmpty {
                                    Text(key.keyHint)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Text(key.scope)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(t.inset))
                            }
                        }
                        if pool.keys.count > 3 {
                            Text("+\(pool.keys.count - 3) autre(s) clé(s)")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Provider Validities

    private var validitiesSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionTitleRow(
                title: "Échéances · \(family.shortName)",
                trailing: "\(summary.validities.count)",
                actionTitle: "Toutes les échéances →",
                actionColor: AIMPalette.consoleBlue,
                onAction: onOpenValidities
            )

            SurfaceCard(padding: 12, cornerRadius: 13) {
                VStack(spacing: 0) {
                    ForEach(Array(summary.validities.prefix(6).enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 { Divider().opacity(0.35).padding(.vertical, 7) }
                        HStack(spacing: 10) {
                            Circle()
                                .fill(validityColor(for: item))
                                .frame(width: 7, height: 7)
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(item.title)
                                    .font(.system(size: 12, weight: .semibold))
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text(item.accountName)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                    if let rem = item.remainingSummary, !rem.isEmpty {
                                        Text("· \(rem)")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            Spacer(minLength: 8)
                            Text(AIMFormat.shortDate(item.date))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            PillBadge(
                                text: AIMFormat.validityCountdown(to: item.date, now: Date()),
                                color: validityColor(for: item)
                            )
                        }
                    }
                }
            }
        }
    }

    private func validityColor(for item: ValidityNotice) -> Color {
        let delta = item.date.timeIntervalSinceNow
        if delta <= 48 * 3600 { return AIMPalette.critical }
        if delta <= 7 * 86_400 { return AIMPalette.warm }
        return accent
    }

    // MARK: - Silent / Optional Accounts for This Provider

    private var silentSection: some View {
        SurfaceCard(padding: 13) {
            DisclosureGroup(isExpanded: $showSilentAccounts) {
                VStack(spacing: 0) {
                    ForEach(Array(summary.silentAccounts.enumerated()), id: \.element.id) { index, account in
                        if index > 0 { Divider().opacity(0.4) }
                        SilentAccountRow(account: account, onOpenSettings: onOpenSettings)
                    }
                }
                .padding(.top, 8)
            } label: {
                HStack(spacing: 8) {
                    Text("Comptes optionnels \(family.shortName)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    PillBadge(text: "\(summary.silentAccounts.count)", color: .secondary)
                }
            }
        }
    }
}
