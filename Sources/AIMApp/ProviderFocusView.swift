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
        let now = Date()
        switch filter {
        case .all:
            return summary.accounts
        case .underUsed:
            return summary.accounts.filter(\.isUnderUsed)
        case .alerts:
            return summary.accounts.filter { $0.lossRisk(now: now).isUrgent }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if filter == .all {
                    ActionQueueView(model: model, family: family, onOpenAPIKeys: onOpenAPIKeys)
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
                        ProviderIcon.family(family).image(size: 24)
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
                AccountGrid {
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
                            tint: AIMPalette.creditColor(hasRemaining: promo.remainingUSD > 0.5, expiresAt: promo.expiresAt, normal: AIMPalette.consoleBlue),
                            size: 32,
                            lineWidth: 3.2
                        )
                    } else {
                        ProviderIconBadge(icon: .pool(pool.providerFamily), color: badgeColor, size: 30)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            CopyableIdentity(pool.displayName, id: pool.orgID)
                                .font(.system(size: 13, weight: .semibold))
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
                                .foregroundStyle(AIMPalette.creditAmountColor(hasRemaining: promo.remainingUSD > 0.5, expiresAt: promo.expiresAt))
                            if let purch = pool.purchasedCredit, purch.remainingUSD >= 0.01 {
                                Text("+ \(AIMFormat.amount(purch.remainingUSD, unit: "USD")) prépayé")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("sur \(AIMFormat.amount(promo.grantedUSD, unit: "USD"))")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        } else if isPaid, let paid = pool.purchasedCredit {
                            Text(AIMFormat.amount(paid.remainingUSD, unit: "USD"))
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(AIMPalette.surplus)
                            Text(pool.sourceLabel)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        } else {
                            PillBadge(
                                text: isPaid && pool.providerFamily == "gemini" ? "Post-payé" : "Non relevé",
                                color: .secondary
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
                            Text(AIMFormat.deadline(item.date, now: Date()))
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
