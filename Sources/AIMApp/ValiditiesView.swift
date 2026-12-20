import SwiftUI
import AIMCore

struct ValiditiesView: View {
    var model: AppModel
    var onEditAccount: (AccountReport) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionTitleRow(
                    title: "Dates de validité, renouvellements & expirations",
                    trailing: "\(model.state.validities.count) échéances"
                )

                if model.state.validities.isEmpty {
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
                    SurfaceCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(model.state.validities.enumerated()), id: \.element.id) { index, notice in
                                if index > 0 { Divider().opacity(0.5) }
                                validityRow(notice)
                            }
                        }
                    }
                }

                // Also list next quota resets (5h / weekly) for complete visibility
                let upcomingResets: [(account: AccountReport, window: WindowMetrics, date: Date)] = model.state.activeAccounts.flatMap { acc in
                    acc.windows.compactMap { win -> (AccountReport, WindowMetrics, Date)? in
                        guard let r = win.resetsAt, win.kind == .session || win.kind == .weekly || win.kind == .scopedWeekly else { return nil }
                        return (acc, win, r)
                    }
                }.sorted { $0.date < $1.date }

                if !upcomingResets.isEmpty {
                    SectionTitleRow(title: "Prochains resets de quotas (5 h / Hebdo / Fable)", trailing: "\(upcomingResets.count)")
                    SurfaceCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(upcomingResets.enumerated()), id: \.offset) { index, item in
                                if index > 0 { Divider().opacity(0.5) }
                                HStack(spacing: 12) {
                                    Circle()
                                        .fill(AIMPalette.color(for: item.window.health))
                                        .frame(width: 8, height: 8)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(item.account.displayName) · \(item.window.label)")
                                            .font(.system(size: 12.5, weight: .semibold))
                                        Text(item.window.remainingPercent.map { "\(AIMFormat.percent($0)) restant" } ?? "—")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        LiveCountdownText(resetsAt: item.date)
                                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        Text(item.date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func validityRow(_ notice: ValidityNotice) -> some View {
        let secs = notice.date.timeIntervalSinceNow
        let color: Color = secs <= 48 * 3600 ? AIMPalette.critical : (secs <= Double(model.state.settings.expiryWarningDays) * 86_400 ? AIMPalette.warm : AIMPalette.healthy)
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
                Text(AIMFormat.validityCountdown(to: notice.date, now: Date()))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
                Text(AIMFormat.shortDate(notice.date))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if let acc = matchingAccount,
               acc.provider == .claudeProfile || acc.provider == .geminiOpenClaw || acc.provider == .geminiAPI || acc.provider == .mammouth {
                Button("Modifier") { onEditAccount(acc) }
                    .buttonStyle(.aimGhost)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
