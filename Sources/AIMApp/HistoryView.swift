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

struct HistoryView: View {
    var model: AppModel
    @State private var selectedAccountID: String = ""
    @State private var horizon: HistoryHorizon = .week

    private var accountsWithSignal: [AccountReport] {
        model.state.activeAccounts
    }

    private var currentAccount: AccountReport? {
        accountsWithSignal.first(where: { $0.accountID == selectedAccountID }) ?? accountsWithSignal.first
    }

    private var filteredSamples: [UsageSample] {
        guard let account = currentAccount else { return [] }
        let cutoff = Date().addingTimeInterval(-Double(horizon.rawValue) * 86_400)
        return account.history
            .filter { $0.capturedAt >= cutoff }
            .sorted { $0.capturedAt < $1.capturedAt }
    }

    var body: some View {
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
                        .frame(maxWidth: 280)
                    }

                    Spacer()

                    Picker("Période", selection: $horizon) {
                        ForEach(HistoryHorizon.allCases) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }

                if let account = currentAccount {
                    SurfaceCard(padding: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(account.displayName)
                                        .font(.system(size: 15, weight: .semibold))
                                    Text("Évolution de la consommation (%) sur \(horizon.label)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let rolling = account.rolling {
                                    PillBadge(text: rolling.summary, color: AIMPalette.healthy)
                                }
                            }

                            if filteredSamples.count < 2 {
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
                                .frame(height: 220)
                            } else {
                                let tint = AIMPalette.color(for: account.worstHealth)
                                Chart(filteredSamples) { sample in
                                    AreaMark(
                                        x: .value("Date", sample.capturedAt),
                                        y: .value("Utilisé %", sample.usedPercent)
                                    )
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [tint.opacity(0.28), tint.opacity(0.02)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .interpolationMethod(.monotone)

                                    LineMark(
                                        x: .value("Date", sample.capturedAt),
                                        y: .value("Utilisé %", sample.usedPercent)
                                    )
                                    .foregroundStyle(tint)
                                    .lineStyle(StrokeStyle(lineWidth: 2))
                                    .interpolationMethod(.monotone)

                                    PointMark(
                                        x: .value("Date", sample.capturedAt),
                                        y: .value("Utilisé %", sample.usedPercent)
                                    )
                                    .foregroundStyle(tint)
                                    .symbolSize(24)
                                }
                                .chartYScale(domain: 0...100)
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
                                .frame(height: 260)
                            }
                        }
                    }

                    // Summary breakdown of windows for this account
                    if !account.windows.isEmpty {
                        SurfaceCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionTitleRow(title: "Fenêtres actuelles")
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
            }
            .padding(20)
        }
    }
}
