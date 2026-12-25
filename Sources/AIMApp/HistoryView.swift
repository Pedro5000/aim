import SwiftUI
import Charts
import AIMCore

enum HistoryHorizon: Int, CaseIterable, Identifiable {
    case day = 1
    case week = 7
    case month = 30

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .day: return "24 h"
        case .week: return "7 jours"
        case .month: return "30 jours"
        }
    }
}

private enum HistoryCompareMode: String, CaseIterable, Identifiable {
    case single = "Compte unique"
    case family = "Comparer fournisseur"

    var id: String { rawValue }
}

private struct PlottedSample: Identifiable {
    let id: String
    let accountID: String
    let accountName: String
    let capturedAt: Date
    let usedPercent: Double
}

struct HistoryView: View {
    @Environment(\.colorScheme) private var colorScheme
    var model: AppModel
    @State private var selectedAccountID: String = ""
    @State private var horizon: HistoryHorizon = .week
    @State private var compareMode: HistoryCompareMode = .single
    @State private var hoveredDate: Date?

    private var accountsWithSignal: [AccountReport] {
        model.state.activeAccounts
    }

    private var currentAccount: AccountReport? {
        accountsWithSignal.first(where: { $0.accountID == selectedAccountID }) ?? accountsWithSignal.first
    }

    private var comparedAccounts: [AccountReport] {
        guard let current = currentAccount else { return [] }
        if compareMode == .single {
            return [current]
        }
        let siblings = accountsWithSignal.filter { $0.provider.family == current.provider.family }
        return siblings.isEmpty ? [current] : siblings
    }

    private var cutoffDate: Date {
        Date().addingTimeInterval(-Double(horizon.rawValue) * 86_400)
    }

    private var plottedSamples: [PlottedSample] {
        var out: [PlottedSample] = []
        for account in comparedAccounts {
            let sorted = account.history
                .filter { $0.capturedAt >= cutoffDate }
                .sorted { $0.capturedAt < $1.capturedAt }
            for (idx, s) in sorted.enumerated() {
                out.append(PlottedSample(
                    id: "\(account.accountID)|\(idx)|\(s.capturedAt.timeIntervalSince1970)",
                    accountID: account.accountID,
                    accountName: account.displayName,
                    capturedAt: s.capturedAt,
                    usedPercent: s.usedPercent
                ))
            }
        }
        return out
    }

    private var detectedResets: [Date] {
        guard compareMode == .single, let account = currentAccount else { return [] }
        let sorted = account.history
            .filter { $0.capturedAt >= cutoffDate }
            .sorted { $0.capturedAt < $1.capturedAt }
        guard sorted.count >= 2 else { return [] }
        var resets: [Date] = []
        for idx in 1..<sorted.count {
            if sorted[idx].usedPercent + 15 < sorted[idx - 1].usedPercent {
                resets.append(sorted[idx].capturedAt)
            }
        }
        return resets
    }

    private var hoveredReadouts: [(name: String, date: Date, used: Double, color: Color)] {
        guard let hoveredDate else { return [] }
        return comparedAccounts.enumerated().compactMap { idx, acc in
            let samples = acc.history.filter { $0.capturedAt >= cutoffDate }
            guard let nearest = samples.min(by: {
                abs($0.capturedAt.timeIntervalSince(hoveredDate)) < abs($1.capturedAt.timeIntervalSince(hoveredDate))
            }) else { return nil }
            return (acc.displayName, nearest.capturedAt, nearest.usedPercent, seriesColor(for: acc, index: idx))
        }
    }

    private func seriesColor(for account: AccountReport, index: Int) -> Color {
        if compareMode == .single {
            return AIMPalette.color(for: account.worstHealth)
        }
        let palette: [Color] = [
            AIMPalette.anthropic,
            AIMPalette.consoleBlue,
            AIMPalette.surplus,
            AIMPalette.grok,
            AIMPalette.warm,
            AIMPalette.elevenLabs
        ]
        return palette[index % palette.count]
    }

    var body: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    if !accountsWithSignal.isEmpty {
                        Picker("Compte", selection: Binding(
                            get: { currentAccount?.accountID ?? "" },
                            set: { selectedAccountID = $0 }
                        )) {
                            ForEach(accountsWithSignal) { account in
                                Text(account.displayName).tag(account.accountID)
                            }
                        }
                        .frame(maxWidth: 260)
                    }

                    AIMSegmentedControl(
                        options: HistoryCompareMode.allCases,
                        selection: $compareMode,
                        title: \.rawValue,
                        compact: true
                    )
                    .frame(width: 268)

                    Spacer()

                    AIMSegmentedControl(
                        options: HistoryHorizon.allCases,
                        selection: $horizon,
                        title: \.label,
                        compact: true
                    )
                    .frame(width: 210)
                }

                if let account = currentAccount {
                    SurfaceCard(padding: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(compareMode == .single
                                         ? account.displayName
                                         : "\(account.provider.family.displayName) · \(comparedAccounts.count) comptes")
                                        .font(.system(size: 15, weight: .semibold))
                                    Text("Consommation (%) sur \(horizon.label) · Survole la courbe pour inspecter un instant précis")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !hoveredReadouts.isEmpty, let firstDate = hoveredReadouts.first?.date {
                                    HStack(spacing: 10) {
                                        Text(firstDate.formatted(date: .abbreviated, time: .shortened))
                                            .font(.system(size: 10.5, weight: .medium))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                        ForEach(Array(hoveredReadouts.enumerated()), id: \.offset) { _, item in
                                            HStack(spacing: 4) {
                                                Circle().fill(item.color).frame(width: 6, height: 6)
                                                if compareMode == .family {
                                                    Text(item.name)
                                                        .font(.system(size: 10.5, weight: .medium))
                                                        .foregroundStyle(.secondary)
                                                }
                                                Text("\(AIMFormat.percent(item.used)) utilisé")
                                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                                    .monospacedDigit()
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.inset))
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(t.hairline, lineWidth: 1))
                                } else if compareMode == .single, let rolling = account.rolling {
                                    PillBadge(text: rolling.summary, color: AIMPalette.healthy)
                                }
                            }

                            if compareMode == .family && comparedAccounts.count > 1 {
                                HStack(spacing: 14) {
                                    ForEach(Array(comparedAccounts.enumerated()), id: \.element.id) { idx, acc in
                                        Button {
                                            selectedAccountID = acc.accountID
                                            compareMode = .single
                                        } label: {
                                            HStack(spacing: 5) {
                                                Circle()
                                                    .fill(seriesColor(for: acc, index: idx))
                                                    .frame(width: 7, height: 7)
                                                Text(acc.displayName)
                                                    .font(.system(size: 11, weight: .medium))
                                                if let rem = acc.headline?.remainingPercent {
                                                    Text("(\(AIMFormat.percent(rem)) rest.)")
                                                        .font(.system(size: 10.5))
                                                        .monospacedDigit()
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    Spacer()
                                }
                            }

                            let accountsWithEnoughPoints = comparedAccounts.filter { acc in
                                acc.history.filter { $0.capturedAt >= cutoffDate }.count >= 2
                            }

                            if accountsWithEnoughPoints.isEmpty {
                                VStack(spacing: 8) {
                                    Image(systemName: "chart.xyaxis.line")
                                        .font(.system(size: 26))
                                        .foregroundStyle(.secondary)
                                    Text("Pas encore assez de points sur cette période")
                                        .font(.system(size: 13, weight: .medium))
                                    Text("AIM enregistre automatiquement un relevé dédupliqué dans SQLite à chaque actualisation (\(model.state.settings.refreshMinutes) min).")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 230)
                            } else {
                                let showAllDots = plottedSamples.count <= 36
                                Chart {
                                    ForEach(Array(comparedAccounts.enumerated()), id: \.element.id) { idx, acc in
                                        let color = seriesColor(for: acc, index: idx)
                                        let samples = acc.history
                                            .filter { $0.capturedAt >= cutoffDate }
                                            .sorted { $0.capturedAt < $1.capturedAt }

                                        if compareMode == .single {
                                            ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                                                AreaMark(
                                                    x: .value("Date", sample.capturedAt),
                                                    y: .value("Utilisé %", sample.usedPercent)
                                                )
                                                .foregroundStyle(
                                                    LinearGradient(
                                                        colors: [color.opacity(0.26), color.opacity(0.02)],
                                                        startPoint: .top,
                                                        endPoint: .bottom
                                                    )
                                                )
                                                .interpolationMethod(.linear)
                                            }
                                        }

                                        ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                                            LineMark(
                                                x: .value("Date", sample.capturedAt),
                                                y: .value("Utilisé %", sample.usedPercent),
                                                series: .value("Compte", acc.displayName)
                                            )
                                            .foregroundStyle(color)
                                            .lineStyle(StrokeStyle(lineWidth: 2))
                                            .interpolationMethod(.linear)

                                            if showAllDots {
                                                PointMark(
                                                    x: .value("Date", sample.capturedAt),
                                                    y: .value("Utilisé %", sample.usedPercent)
                                                )
                                                .foregroundStyle(color)
                                                .symbolSize(22)
                                            }
                                        }
                                    }

                                    ForEach(detectedResets, id: \.self) { resetDate in
                                        RuleMark(x: .value("Réinitialisation", resetDate))
                                            .foregroundStyle(Color.secondary.opacity(0.35))
                                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                            .annotation(position: .top, alignment: .leading) {
                                                Text("Réinit.")
                                                    .font(.system(size: 9, weight: .semibold))
                                                    .foregroundStyle(.secondary)
                                            }
                                    }

                                    if let hoveredDate {
                                        RuleMark(x: .value("Curseur", hoveredDate))
                                            .foregroundStyle(Color.primary.opacity(0.45))
                                            .lineStyle(StrokeStyle(lineWidth: 1))

                                        ForEach(Array(hoveredReadouts.enumerated()), id: \.offset) { _, item in
                                            PointMark(
                                                x: .value("Date", item.date),
                                                y: .value("Utilisé %", item.used)
                                            )
                                            .foregroundStyle(item.color)
                                            .symbolSize(52)
                                        }
                                    }
                                }
                                .chartYScale(domain: 0...100)
                                .chartXSelection(value: $hoveredDate)
                                .chartYAxis {
                                    AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                                        AxisGridLine()
                                        AxisValueLabel {
                                            if let v = value.as(Int.self) {
                                                Text("\(v) %").font(.system(size: 10)).monospacedDigit()
                                            }
                                        }
                                    }
                                }
                                .frame(height: 270)
                            }
                        }
                    }

                    // Summary breakdown of windows for the selected account
                    if !account.windows.isEmpty {
                        SurfaceCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionTitleRow(title: "Fenêtres actuelles · \(account.displayName)")
                                ForEach(account.windows) { window in
                                    QuotaWindowRow(window: window)
                                }
                            }
                        }
                    }
                } else {
                    SurfaceCard(padding: 24) {
                        Text("Aucun compte actif à tracer.")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }

                lossLedgerCard
            }
            .padding(20)
        }
    }

    // MARK: - Unused quota at the end of each cycle

    private var lossLedgerCard: some View {
        let now = Date()
        let summaries = WasteLedger.summary(accounts: accountsWithSignal, now: now)
        let autoLaunches = model.state.autopilotRuns.filter {
            $0.succeeded && $0.launchedAt >= now.addingTimeInterval(-30 * 86_400)
        }.count

        return SurfaceCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitleRow(
                    title: "Quota non utilisé en fin de cycle · 30 jours",
                    trailing: autoLaunches > 0 ? "\(autoLaunches) lancement\(autoLaunches > 1 ? "s" : "") auto réussi\(autoLaunches > 1 ? "s" : "")" : nil
                )
                if summaries.isEmpty {
                    Text("Aucun cycle terminé avec des relevés sur les 30 derniers jours.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(summaries.enumerated()), id: \.element.id) { index, summary in
                        if index > 0 { Divider().opacity(0.4) }
                        lossRow(summary)
                    }
                    Text("Dernier relevé avant chaque réinitialisation (Hebdo ou Mensuel, sans compter Fable une seconde fois). Un cycle sans relevé dans les \(Int(WasteLedger.closingTolerance / 3600)) h qui précèdent sa fin est marqué « données insuffisantes » et reste hors de la moyenne.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func lossRow(_ summary: AccountLossSummary) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.accountName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                if let avg = summary.averageUnusedPercent {
                    Text("\(AIMFormat.percent(avg)) inutilisés en moyenne · \(summary.documentedCycles.count) cycle\(summary.documentedCycles.count > 1 ? "s" : "") documenté\(summary.documentedCycles.count > 1 ? "s" : "") sur \(summary.cycles.count)")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else {
                    Text("Données insuffisantes · \(summary.cycles.count) cycle\(summary.cycles.count > 1 ? "s" : "") sans relevé de clôture")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 220, alignment: .leading)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                ForEach(summary.cycles.suffix(5)) { cycle in
                    let text = cycle.unusedPercent.map { AIMFormat.percent($0) } ?? "?"
                    let color: Color = cycle.unusedPercent.map { $0 >= 15 ? AIMPalette.warm : Color.secondary } ?? Color.secondary
                    PillBadge(text: "\(AIMFormat.shortDate(cycle.cycleEnd)) · \(text)", color: color)
                        .help(cycle.unusedPercent == nil
                              ? "Données insuffisantes : aucun relevé dans les \(Int(WasteLedger.closingTolerance / 3600)) h avant la fin du cycle"
                              : "\(cycle.windowLabel) : part restante au dernier relevé avant la réinitialisation")
                }
            }
        }
        .padding(.vertical, 2)
    }
}
