import SwiftUI
import AIMCore

/// Horizontal gauge: the filled part is what is left, the tick is what should be left
/// at this point of the cycle with regular consumption.
struct PrecisionQuotaBar: View, Animatable {
    @Environment(\.colorScheme) private var colorScheme
    var remainingFraction: Double
    var animatableData: Double {
        get { remainingFraction }
        set { remainingFraction = newValue }
    }
    var expectedRemainingFraction: Double?
    var tint: Color
    var barHeight: CGFloat = 6.5

    var body: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        Canvas { ctx, size in
            let w = max(1, size.width)
            let h = size.height
            let trackY = (h - barHeight) / 2
            let radius = barHeight / 2

            let trackRect = CGRect(x: 0, y: trackY, width: w, height: barHeight)
            ctx.fill(Path(roundedRect: trackRect, cornerRadius: radius), with: .color(t.trackBg))

            let clamped = min(1, max(0, remainingFraction))
            if clamped > 0.004 {
                let fillEndX = min(w, max(barHeight, w * clamped))
                let fillRect = CGRect(x: 0, y: trackY, width: fillEndX, height: barHeight)
                let fillPath = Path(roundedRect: fillRect, cornerRadius: radius)
                if colorScheme == .dark {
                    var glow = ctx
                    glow.addFilter(.blur(radius: 2.5))
                    glow.fill(fillPath, with: .color(tint.opacity(0.28)))
                }
                ctx.fill(
                    fillPath,
                    with: .linearGradient(
                        Gradient(colors: [tint.opacity(0.7), tint]),
                        startPoint: CGPoint(x: 0, y: trackY),
                        endPoint: CGPoint(x: fillRect.maxX, y: trackY)
                    )
                )
                let glossRect = CGRect(x: 0, y: trackY, width: fillRect.width, height: barHeight / 2)
                var gloss = ctx
                gloss.clip(to: fillPath)
                gloss.fill(
                    Path(glossRect),
                    with: .linearGradient(
                        Gradient(colors: [Color.white.opacity(0.26), Color.white.opacity(0.02)]),
                        startPoint: CGPoint(x: 0, y: trackY),
                        endPoint: CGPoint(x: 0, y: glossRect.maxY)
                    )
                )
            }

            if let expectedRemainingFraction {
                let clampedExpected = min(0.985, max(0.015, expectedRemainingFraction))
                let tickX = (w * clampedExpected).rounded()
                ctx.fill(
                    Path(roundedRect: CGRect(x: tickX - 2, y: 0, width: 4, height: h), cornerRadius: 2),
                    with: .color(t.card.opacity(0.85))
                )
                ctx.fill(
                    Path(roundedRect: CGRect(x: tickX - 0.9, y: 0.5, width: 1.8, height: h - 1), cornerRadius: 0.9),
                    with: .color(Color.primary.opacity(0.85))
                )
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: barHeight + 5)
        .accessibilityHidden(true)
    }
}

struct LiveCountdownText: View {
    var resetsAt: Date
    var prefix: String = ""

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            Text(prefix + AIMFormat.countdown(to: resetsAt, now: context.date))
                .monospacedDigit()
        }
    }
}

/// Local wall-clock deadline followed by the countdown, e.g. "vendredi à 16 h · 2 j 4 h".
struct LiveDeadlineText: View {
    var date: Date
    var prefix: String = ""
    var showCountdown: Bool = true
    var short: Bool = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let local = short
                ? AIMFormat.shortDeadline(date, now: context.date)
                : AIMFormat.deadline(date, now: context.date)
            let countdown = date > context.date ? AIMFormat.countdown(to: date, now: context.date) : nil
            Text(prefix + local + (showCountdown ? countdown.map { " · \($0)" } ?? "" : ""))
                .monospacedDigit()
        }
        .help(date.formatted(date: .complete, time: .shortened))
    }
}

struct LiveValidityCountdownText: View {
    var targetDate: Date
    var showShortDate: Bool = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let countdown = AIMFormat.validityCountdown(to: targetDate, now: context.date)
            if showShortDate {
                Text("\(AIMFormat.shortDeadline(targetDate, now: context.date)) · \(countdown)")
                    .monospacedDigit()
            } else {
                Text(countdown)
                    .monospacedDigit()
            }
        }
        .help(targetDate.formatted(date: .complete, time: .shortened))
    }
}

struct QuotaWindows: View {
    let windows: [WindowMetrics]

    var body: some View {
        let shared = windows.sharedWeeklyReset
        let parent = windows.first { $0.isCurrentWeekly }
        VStack(alignment: .leading, spacing: 9) {
            ForEach(windows) { window in
                let weekly = window.kind == .weekly || window.kind == .scopedWeekly
                QuotaWindowRow(window: window, hideReset: weekly && shared != nil, parent: parent)
            }
            if let shared {
                ResetLine(date: shared, shared: true)
            }
        }
    }
}

private struct ResetLine: View {
    let date: Date
    var shared = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            HStack(spacing: 5) {
                Image(systemName: "arrow.clockwise")
                Text((shared ? "Réinit. commune · " : "") + AIMFormat.compactReset(date, now: context.date))
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(helpText)
        .help(helpText)
    }

    private var helpText: String {
        (shared ? "Réinitialisation commune des quotas hebdomadaires" : "Réinitialisation")
            + " · " + date.formatted(date: .complete, time: .shortened)
    }
}

private struct QuotaWindowRow: View {
    let window: WindowMetrics
    let hideReset: Bool
    let parent: WindowMetrics?
    private var risk: LossRisk { window.lossRisk(now: Date()) }

    private var limitation: String? {
        guard window.kind == .scopedWeekly, !window.isBlockedByParent,
              let parent, let cap = parent.remainingPercent, let rem = window.remainingPercent,
              cap < rem else { return nil }
        return "Limité par \(parent.label)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ViewThatFits(in: .horizontal) {
                gaugeHeader(compact: false)
                gaugeHeader(compact: true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack { title; Spacer(minLength: 4); readout(compact: true) }
                    status
                }
            }
            .frame(minHeight: 19)
            if window.isBlockedByParent {
                Color.clear.frame(height: 11).accessibilityHidden(true)
            } else if let remaining = window.remainingPercent {
                PrecisionQuotaBar(
                    remainingFraction: remaining / 100,
                    expectedRemainingFraction: window.expectedRemainingPercent.map { $0 / 100 },
                    tint: AIMPalette.color(for: risk).opacity(risk.isInactive ? 0.55 : 1),
                    barHeight: 6
                )
                .animation(.spring(response: 0.6, dampingFraction: 0.86), value: remaining)
            }
            if let balance = window.balanceText, window.remainingPercent != nil {
                Text(balance).font(.system(size: 11)).foregroundStyle(.secondary)
            } else if !window.hasSignal, let detail = window.detail {
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if let until = window.validUntil, window.kind == .trial || window.kind == .monthly {
                LiveDeadlineText(date: until, prefix: "Validité · ", showCountdown: false, short: true)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(risk == .imminent ? AIMPalette.critical : .secondary)
            } else if !hideReset, let date = window.resetsAt, !window.isExpired {
                ResetLine(date: date)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .help(details)
        .accessibilityElement(children: .combine)
        .accessibilityHint(details)
    }

    private func gaugeHeader(compact: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            title.fixedSize()
            status
            Spacer(minLength: 2)
            readout(compact: compact).fixedSize()
        }
    }

    private var title: some View {
        Text(window.label)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(risk.isInactive ? Color.secondary : Color.primary.opacity(0.92))
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var status: some View {
        switch risk {
        case .blocked:
            PillBadge(text: window.blockedReason ?? "Bloqué", color: .secondary)
        case .exhausted:
            PillBadge(text: "Épuisé", color: .secondary)
        case .unknown where window.isExpired:
            PillBadge(text: "Échu", color: .secondary)
        case .imminent, .likely:
            PillBadge(text: AIMPalette.label(for: risk, deadline: window.lossDeadline), color: AIMPalette.color(for: risk))
        default:
            if let limitation {
                Text(limitation)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
    }

    @ViewBuilder private func readout(compact: Bool) -> some View {
        if let rem = window.remainingPercent {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(AIMFormat.percent(rem))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(risk.isInactive ? Color.secondary : (risk == .imminent ? AIMPalette.critical : Color.primary))
                    .strikethrough(window.isBlockedByParent)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.35), value: rem)
                if !window.isBlockedByParent && !compact {
                    Text("restants").font(.system(size: 10.5)).foregroundStyle(.secondary)
                }
                if let delta = window.paceDifference, delta != 0 {
                    let suffix = delta > 0 && !compact ? " d’avance" : ""
                    Text("· \(delta > 0 ? "+" : "−")\(abs(delta)) pt\(abs(delta) > 1 ? "s" : "")\(suffix)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(window.isUnderUsed && !risk.isUrgent ? AIMPalette.surplus : Color.secondary)
                }
            }
            .monospacedDigit()
            .fixedSize()
        } else {
            Text(window.balanceText ?? "Non relevé")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(window.balanceText == nil ? Color.secondary : Color.primary)
                .monospacedDigit()
        }
    }

    private var details: String {
        var lines = [window.summaryLine, window.detail, limitation].compactMap { $0 }
        if let expected = window.expectedRemainingPercent {
            lines.append("Solde attendu à ce stade : \(AIMFormat.percent(expected))")
        }
        if let delta = window.paceDifference, delta != 0 {
            lines.append("\(abs(delta)) point\(abs(delta) == 1 ? "" : "s") \(delta > 0 ? "d’avance" : "sous le solde attendu")")
        }
        if let date = window.resetsAt {
            lines.append("Réinitialisation · \(date.formatted(date: .complete, time: .shortened))")
        }
        return lines.isEmpty ? risk.label : lines.joined(separator: "\n")
    }
}
