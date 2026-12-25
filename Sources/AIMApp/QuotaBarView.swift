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

struct QuotaWindowRow: View {
    var window: WindowMetrics
    var compact: Bool = false

    private var risk: LossRisk { window.lossRisk(now: Date()) }

    private var tint: Color {
        AIMPalette.color(for: risk).opacity(risk.isInactive ? 0.55 : 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(window.label)
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
                    .foregroundStyle(risk.isInactive ? Color.secondary : Color.primary.opacity(0.92))
                    .lineLimit(1)

                if !compact { statusBadge }

                Spacer(minLength: 4)

                readoutView
            }

            if let remaining = window.remainingPercent, !window.isBlockedByParent {
                PrecisionQuotaBar(
                    remainingFraction: remaining / 100.0,
                    expectedRemainingFraction: window.expectedRemainingPercent.map { $0 / 100.0 },
                    tint: tint,
                    barHeight: compact ? 4.5 : 6
                )
                .animation(.spring(response: 0.6, dampingFraction: 0.86), value: remaining)
                .help(barTooltip)
            }

            if !compact {
                // Side by side when both fit, otherwise the deadline goes under the caption instead of truncating.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        captionText.lineLimit(1).fixedSize()
                        Spacer(minLength: 4)
                        deadlineText.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        captionText
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        deadlineText.lineLimit(1)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder
    private var captionText: some View {
        if let line = secondaryCaption {
            Text(line)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var deadlineText: some View {
        if let validUntil = window.validUntil, window.kind == .trial || window.kind == .monthly {
            LiveDeadlineText(date: validUntil, prefix: "Validité : ", showCountdown: false, short: true)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(risk == .imminent ? AIMPalette.critical : .secondary)
        } else if let resetsAt = window.resetsAt, !window.isExpired {
            LiveDeadlineText(date: resetsAt, prefix: "Réinitialisation ", short: true)
                .font(.system(size: 11))
                .foregroundStyle(risk == .imminent ? AIMPalette.critical : .secondary)
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch risk {
        case .blocked:
            PillBadge(text: window.blockedReason ?? "Bloqué", color: .secondary)
        case .exhausted:
            PillBadge(text: "Épuisé", color: .secondary)
        case .unknown where window.isExpired:
            PillBadge(text: "Échu", color: .secondary)
        case .imminent:
            PillBadge(text: AIMPalette.label(for: risk, deadline: window.lossDeadline), color: AIMPalette.critical)
        case .likely:
            PillBadge(text: risk.label, color: AIMPalette.warm)
        case .available where window.isUnderUsed:
            if let surplus = window.surplusPercent {
                PillBadge(text: "+\(Int(surplus.rounded())) % d'avance", color: AIMPalette.surplus)
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var readoutView: some View {
        if let rem = window.remainingPercent {
            HStack(spacing: 3) {
                Text(AIMFormat.percent(rem))
                    .font(.system(size: compact ? 11.5 : 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(risk.isInactive ? Color.secondary : (risk == .imminent ? AIMPalette.critical : Color.primary))
                    .strikethrough(window.isBlockedByParent)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.35), value: rem)
                Text(window.isBlockedByParent ? "bloqué" : "restant")
                    .font(.system(size: compact ? 9.5 : 10.5))
                    .foregroundStyle(.secondary)
            }
            .fixedSize()
        } else if let balance = window.balanceText {
            Text(balance)
                .font(.system(size: compact ? 11 : 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .fixedSize()
        } else {
            HStack(spacing: 4) {
                Text("—")
                    .font(.system(size: compact ? 11.5 : 13, weight: .bold, design: .rounded))
                Text("Inconnu")
                    .font(.system(size: compact ? 9.5 : 10.5))
            }
            .foregroundStyle(.secondary)
            .fixedSize()
        }
    }

    private var secondaryCaption: String? {
        if let balance = window.balanceText, window.usedPercent != nil {
            return balance
        }
        if window.kind == .trial || window.usedPercent == nil {
            return window.detail ?? window.summaryLine
        }
        return window.summaryLine ?? window.detail
    }

    private var barTooltip: String {
        var parts: [String] = []
        if let rem = window.remainingPercent {
            parts.append("Restant : \(AIMFormat.percent(rem))")
        }
        if let expected = window.expectedRemainingPercent {
            parts.append("Repère : \(AIMFormat.percent(expected)) attendus à ce stade du cycle")
        }
        if let surplus = window.surplusPercent, surplus >= 1, !window.isBlockedByParent {
            parts.append("Avance sur le rythme : +\(Int(surplus.rounded())) pts")
        }
        return parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        let pct = window.remainingPercent.map { "\(AIMFormat.percent($0)) restant" } ?? window.balanceText ?? "solde inconnu"
        return "\(window.label), \(pct), \(risk.label)"
    }
}
