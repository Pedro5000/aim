import SwiftUI
import AIMCore

struct PrecisionQuotaBar: View, Animatable {
    @Environment(\.colorScheme) private var colorScheme
    var usedFraction: Double
    var animatableData: Double {
        get { usedFraction }
        set { usedFraction = newValue }
    }
    var elapsedFraction: Double?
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
            let trackPath = Path(roundedRect: trackRect, cornerRadius: radius)
            ctx.fill(trackPath, with: .color(t.trackBg))

            let clampedUsed = min(1, max(0, usedFraction))
            let fillEndX = clampedUsed > 0.004 ? min(w, max(barHeight, w * clampedUsed)) : 0

            // Highlight exploitable surplus gap between current usage and elapsed cycle time
            if let elapsedFraction {
                let clampedElapsed = min(0.985, max(0.015, elapsedFraction))
                let tickX = (w * clampedElapsed).rounded()
                if tickX > fillEndX + 3 {
                    let gapStart = max(0, fillEndX - (fillEndX > 0 ? radius * 0.5 : 0))
                    let gapRect = CGRect(x: gapStart, y: trackY, width: tickX - gapStart, height: barHeight)
                    let gapPath = Path(roundedRect: gapRect, cornerRadius: fillEndX > 0 ? 1.5 : radius)
                    ctx.fill(
                        gapPath,
                        with: .color(AIMPalette.surplus.opacity(colorScheme == .dark ? 0.25 : 0.20))
                    )
                }
            }

            if clampedUsed > 0.004 {
                let fillRect = CGRect(x: 0, y: trackY, width: fillEndX, height: barHeight)
                let fillPath = Path(roundedRect: fillRect, cornerRadius: radius)
                if colorScheme == .dark {
                    var glow = ctx
                    glow.addFilter(.blur(radius: 3))
                    glow.fill(fillPath, with: .color(tint.opacity(0.38)))
                }
                let gradient = Gradient(colors: [tint.opacity(0.66), tint])
                ctx.fill(
                    fillPath,
                    with: .linearGradient(
                        gradient,
                        startPoint: CGPoint(x: 0, y: trackY),
                        endPoint: CGPoint(x: fillRect.maxX, y: trackY)
                    )
                )
                // Specular band on the upper half of the fill
                let glossRect = CGRect(x: 0, y: trackY, width: fillRect.width, height: barHeight / 2)
                var gloss = ctx
                gloss.clip(to: fillPath)
                gloss.fill(
                    Path(glossRect),
                    with: .linearGradient(
                        Gradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.02)]),
                        startPoint: CGPoint(x: 0, y: trackY),
                        endPoint: CGPoint(x: 0, y: glossRect.maxY)
                    )
                )
            }

            if let elapsedFraction {
                let clampedElapsed = min(0.985, max(0.015, elapsedFraction))
                let tickX = (w * clampedElapsed).rounded()
                let haloRect = CGRect(x: tickX - 2, y: 0, width: 4, height: h)
                ctx.fill(
                    Path(roundedRect: haloRect, cornerRadius: 2),
                    with: .color(t.card.opacity(0.85))
                )
                let tickRect = CGRect(x: tickX - 0.9, y: 0.5, width: 1.8, height: h - 1)
                ctx.fill(
                    Path(roundedRect: tickRect, cornerRadius: 0.9),
                    with: .color(Color.primary.opacity(0.9))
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

struct LiveValidityCountdownText: View {
    var targetDate: Date
    var showShortDate: Bool = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let countdown = AIMFormat.validityCountdown(to: targetDate, now: context.date)
            if showShortDate {
                Text("\(AIMFormat.shortDate(targetDate)) · \(countdown)")
                    .monospacedDigit()
            } else {
                Text(countdown)
                    .monospacedDigit()
            }
        }
    }
}

struct QuotaWindowRow: View {
    var window: WindowMetrics
    var compact: Bool = false

    private var tint: Color {
        window.isBlockedByParent ? Color.secondary.opacity(0.45) : AIMPalette.color(for: window.health)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(window.label)
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
                    .foregroundStyle(window.isBlockedByParent ? Color.secondary : Color.primary.opacity(0.92))
                    .lineLimit(1)

                if window.isBlockedByParent {
                    PillBadge(text: window.blockedReason ?? "Bloqué", color: .secondary)
                } else if !compact, window.isExhausted {
                    PillBadge(text: "Épuisé", color: AIMPalette.critical, filled: true)
                } else if !compact, window.isUnderUsed, let surplus = window.surplusPercent {
                    PillBadge(text: "+\(Int(surplus.rounded())) %", color: AIMPalette.surplus)
                } else if !compact, window.isEndOfCycleOnPace {
                    PillBadge(text: "Fin de cycle", color: AIMPalette.warm)
                } else if !compact, window.health == .critical {
                    PillBadge(text: "Critique", color: AIMPalette.critical)
                } else if !compact, window.isExpired {
                    PillBadge(text: "Échu", color: .secondary)
                }

                Spacer(minLength: 4)

                readoutView
            }

            if let used = window.usedPercent {
                PrecisionQuotaBar(
                    usedFraction: used / 100.0,
                    elapsedFraction: (window.isExpired || window.isBlockedByParent || window.kind == .trial) ? nil : window.elapsedPercent.map { $0 / 100.0 },
                    tint: tint,
                    barHeight: compact ? 4.5 : 6
                )
                .opacity(window.isBlockedByParent ? 0.55 : 1)
                .animation(.spring(response: 0.6, dampingFraction: 0.86), value: used)
                .help(barTooltip)
            }

            if !compact {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let line = secondaryCaption {
                        Text(line)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 4)
                    if let validUntil = window.validUntil, window.kind == .trial || window.kind == .monthly {
                        LiveValidityCountdownText(targetDate: validUntil, showShortDate: true)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(validityColor(validUntil))
                    } else if let resetsAt = window.resetsAt {
                        LiveCountdownText(resetsAt: resetsAt, prefix: "Reset ")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    @ViewBuilder
    private var readoutView: some View {
        if let rem = window.remainingPercent {
            HStack(spacing: 3) {
                Text(AIMFormat.percent(rem))
                    .font(.system(size: compact ? 11.5 : 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(window.isBlockedByParent ? Color.secondary.opacity(0.65) : (window.health == .critical ? AIMPalette.critical : Color.primary))
                    .strikethrough(window.isBlockedByParent)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.35), value: rem)
                Text(window.isBlockedByParent ? "bloqué" : "restant")
                    .font(.system(size: compact ? 9.5 : 10.5))
                    .foregroundStyle(.tertiary)
            }
            .fixedSize()
        } else if let balance = window.balanceText {
            Text(balance)
                .font(.system(size: compact ? 11 : 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .fixedSize()
        } else {
            Text("À renseigner")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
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

    private func validityColor(_ date: Date) -> Color {
        let secs = date.timeIntervalSinceNow
        if secs <= 48 * 3600 { return AIMPalette.critical }
        if secs <= 5 * 86_400 { return AIMPalette.warm }
        return .secondary
    }

    private var barTooltip: String {
        var parts: [String] = []
        if let used = window.usedPercent {
            parts.append("Consommé : \(AIMFormat.percent(used))")
        }
        if let rem = window.remainingPercent {
            parts.append("Restant : \(AIMFormat.percent(rem))")
        }
        if let elapsed = window.elapsedPercent, !window.isExpired, window.kind != .trial {
            parts.append("Temps écoulé (repère blanc) : \(AIMFormat.percent(elapsed))")
        }
        if let surplus = window.surplusPercent, surplus >= 1, !window.isBlockedByParent {
            parts.append("Marge exploitable (zone verte) : +\(Int(surplus.rounded())) pts")
        }
        return parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        let pct = window.remainingPercent.map { "\(AIMFormat.percent($0)) restant" } ?? window.balanceText ?? "sans signal"
        return "\(window.label), \(pct)"
    }
}
