import SwiftUI
import AIMCore

private enum ValidityHorizonGroup: Int, CaseIterable, Identifiable {
    case urgent
    case week
    case month
    case later

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .urgent: return "Urgent · sous 48 h"
        case .week: return "Cette semaine · sous 7 jours"
        case .month: return "Ce mois-ci · sous 30 jours"
        case .later: return "Plus tard"
        }
    }

    static func classify(_ date: Date, now: Date = Date()) -> ValidityHorizonGroup {
        let secs = date.timeIntervalSince(now)
        if secs <= 48 * 3600 { return .urgent }
        if secs <= 7 * 86_400 { return .week }
        if secs <= 30 * 86_400 { return .month }
        return .later
    }
}

struct ValiditiesView: View {
    var model: AppModel
    var onEditAccount: (AccountReport) -> Void

    private var groupedValidities: [(group: ValidityHorizonGroup, items: [ValidityNotice])] {
        let now = Date()
        return ValidityHorizonGroup.allCases.compactMap { group in
            let matches = model.state.validities.filter { ValidityHorizonGroup.classify($0.date, now: now) == group }
            return matches.isEmpty ? nil : (group, matches)
        }
    }

    private var upcomingResets: [(account: AccountReport, window: WindowMetrics, date: Date)] {
        model.state.activeAccounts.flatMap { acc in
            acc.windows.compactMap { win -> (AccountReport, WindowMetrics, Date)? in
                guard let r = win.resetsAt,
                      win.kind == .session || win.kind == .weekly || win.kind == .scopedWeekly else { return nil }
                return (acc, win, r)
            }
        }.sorted { $0.date < $1.date }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if model.state.validities.isEmpty {
                    SectionTitleRow(
                        title: "Dates de validité, renouvellements & expirations",
                        trailing: "0 échéance"
                    )
                    SurfaceCard(padding: 24) {
                        VStack(spacing: 8) {
                            Image(systemName: "calendar.badge.clock")
                                .font(.system(size: 24))
                                .foregroundStyle(.secondary)
                            Text("Aucune échéance détectée")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Les dates de renouvellement et de crédits gratuits sont extraites automatiquement de CodexBar ; tu peux aussi renseigner les dates de fin d'essai Claude Duet et de tes crédits API via le crayon sur chaque carte.")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    ForEach(groupedValidities, id: \.group.id) { bucket in
                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitleRow(
                                title: bucket.group.title,
                                trailing: "\(bucket.items.count) échéance\(bucket.items.count > 1 ? "s" : "")"
                            )
                            SurfaceCard(accent: bucket.group == .urgent ? AIMPalette.critical : nil, padding: 0) {
                                VStack(spacing: 0) {
                                    ForEach(Array(bucket.items.enumerated()), id: \.element.id) { index, notice in
                                        if index > 0 { Divider().opacity(0.45) }
                                        validityRow(notice)
                                    }
                                }
                            }
                        }
                    }
                }

                if !upcomingResets.isEmpty {
                    SectionTitleRow(
                        title: "Prochains resets de quotas (5 h / Hebdo / Fable)",
                        trailing: "\(upcomingResets.count)"
                    )
                    SurfaceCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(upcomingResets.enumerated()), id: \.offset) { index, item in
                                if index > 0 { Divider().opacity(0.45) }
                                resetRow(account: item.account, window: item.window, date: item.date)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func resetRow(account: AccountReport, window: WindowMetrics, date: Date) -> some View {
        let canExploitNow = !window.isBlockedByParent && (window.remainingPercent ?? 0) >= 10 && date.timeIntervalSinceNow <= 24 * 3600
        let dotColor: Color = window.isBlockedByParent
            ? .secondary
            : (window.isExhausted ? AIMPalette.critical : AIMPalette.color(for: window.health))

        return HStack(spacing: 12) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("\(account.displayName) · \(window.label)")
                        .font(.system(size: 12.5, weight: .semibold))
                    if window.isBlockedByParent {
                        PillBadge(text: "Bloqué par Hebdo", color: .secondary)
                    } else if window.isExhausted {
                        PillBadge(text: "Épuisé", color: AIMPalette.critical, filled: true)
                    } else if canExploitNow {
                        PillBadge(text: "À exploiter", color: AIMPalette.surplus)
                    }
                }
                Text(window.remainingPercent.map { "\(AIMFormat.percent($0)) restant" } ?? "—")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                LiveCountdownText(resetsAt: date)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(date.timeIntervalSinceNow <= 6 * 3600 && canExploitNow ? AIMPalette.warm : .primary)
                Text(date.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }

            if canExploitNow {
                Button {
                    model.launchDirectly(accountID: account.accountID)
                } label: {
                    Label("Lancer", systemImage: account.launchURL != nil ? "arrow.up.right" : "terminal")
                }
                .buttonStyle(.aimTinted)
                .tint(AIMPalette.providerColor(for: account.provider))
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func validityRow(_ notice: ValidityNotice) -> some View {
        let secs = notice.date.timeIntervalSinceNow
        let color: Color = secs <= 48 * 3600
            ? AIMPalette.critical
            : (secs <= Double(model.state.settings.expiryWarningDays) * 86_400 ? AIMPalette.warm : AIMPalette.healthy)
        let matchingAccount = model.state.activeAccounts.first { $0.accountID == notice.accountID }

        return HStack(spacing: 12) {
            Image(systemName: notice.kind.symbolName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(color.opacity(0.14))
                )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(notice.accountName)
                        .font(.system(size: 13, weight: .semibold))
                    PillBadge(text: notice.kind.label, color: color)
                    if notice.isEstimated {
                        Text("(fin de mois par défaut)")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }
                Text(notice.title + (notice.remainingSummary.map { " · \($0)" } ?? ""))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                LiveValidityCountdownText(targetDate: notice.date)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(color)
                Text(AIMFormat.shortDate(notice.date))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if let acc = matchingAccount {
                if notice.kind == .creditRenewal && (acc.provider == .claudeProfile || acc.provider == .geminiAPI) {
                    Button("Clés API") {
                        model.selectSidebar(.tab(.apiKeys))
                    }
                    .buttonStyle(.aimGhost)
                    .controlSize(.small)
                } else if model.editTarget(for: acc) != nil {
                    Button("Modifier") { onEditAccount(acc) }
                        .buttonStyle(.aimGhost)
                        .controlSize(.small)
                }
            } else if notice.kind == .creditRenewal,
                      model.state.apiPools.contains(where: { $0.orgID == notice.accountID }) {
                Button("Clés API") {
                    model.selectSidebar(.tab(.apiKeys))
                }
                .buttonStyle(.aimGhost)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
