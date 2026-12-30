import SwiftUI
import AppKit
import AIMCore

// MARK: - Obsidian & Ceramic Adaptive Surface Tokens

struct AIMSurfaceTokens {
    let canvas: Color
    let canvasTopGlow: Color
    let sidebar: Color
    let card: Color
    let cardElevated: Color
    let inset: Color
    let hairline: Color
    let topRim: Color
    let bottomRim: Color
    let trackBg: Color
    let shadowColor: Color

    static func resolve(_ scheme: ColorScheme) -> AIMSurfaceTokens {
        if scheme == .dark {
            return AIMSurfaceTokens(
                canvas: Color(red: 0.045, green: 0.053, blue: 0.072),          // #0B0D12
                canvasTopGlow: Color(red: 0.12, green: 0.22, blue: 0.42),
                sidebar: Color(red: 0.060, green: 0.070, blue: 0.095),         // #0F1218
                card: Color(red: 0.088, green: 0.102, blue: 0.138),            // #161A23
                cardElevated: Color(red: 0.112, green: 0.130, blue: 0.175),    // #1C212D
                inset: Color(red: 0.064, green: 0.075, blue: 0.102),           // #10131A
                hairline: Color.white.opacity(0.075),
                topRim: Color.white.opacity(0.13),
                bottomRim: Color.white.opacity(0.04),
                trackBg: Color.white.opacity(0.085),
                shadowColor: Color.black.opacity(0.38)
            )
        } else {
            return AIMSurfaceTokens(
                canvas: Color(red: 0.955, green: 0.962, blue: 0.976),          // #F4F5F9
                canvasTopGlow: Color(red: 0.72, green: 0.84, blue: 0.99),
                sidebar: Color(red: 0.925, green: 0.934, blue: 0.954),         // #ECEEF3
                card: Color.white,
                cardElevated: Color(red: 0.985, green: 0.988, blue: 0.996),
                inset: Color(red: 0.945, green: 0.953, blue: 0.970),
                hairline: Color.black.opacity(0.08),
                topRim: Color.black.opacity(0.09),
                bottomRim: Color.black.opacity(0.05),
                trackBg: Color.black.opacity(0.075),
                shadowColor: Color.black.opacity(0.06)
            )
        }
    }
}

// MARK: - Semantic & Provider Color Palette

enum AIMPalette {
    // Telemetry health accents
    static let surplus  = Color(red: 0.14, green: 0.84, blue: 0.56)   // Vivid Emerald
    static let healthy  = Color(red: 0.24, green: 0.73, blue: 0.98)   // Luminous Sky
    static let moderate = Color(red: 0.42, green: 0.55, blue: 0.99)   // Electric Indigo
    static let warm     = Color(red: 0.97, green: 0.66, blue: 0.18)   // Amber Gold
    static let critical = Color(red: 0.96, green: 0.28, blue: 0.40)   // Coral Rose
    static let silent   = Color.secondary

    // Brand family accents (Claude Console / Linear inspired)
    static let anthropic = Color(red: 0.91, green: 0.54, blue: 0.36)  // Warm Terracotta
    static let gemini    = Color(red: 0.36, green: 0.62, blue: 0.99)  // Electric Cobalt
    static let openai    = Color(red: 0.18, green: 0.83, blue: 0.66)  // Crisp Mint
    static let grok      = Color(red: 0.67, green: 0.56, blue: 0.98)  // Silver Violet
    static let elevenLabs = Color(red: 0.94, green: 0.45, blue: 0.56) // Rose Coral
    static let mammouth  = Color(red: 0.86, green: 0.42, blue: 0.74)  // Warm Orchid
    static let consoleBlue = Color(red: 0.38, green: 0.58, blue: 0.98)

    static func color(for health: QuotaHealth) -> Color {
        switch health {
        case .surplus: return surplus
        case .healthy: return healthy
        case .moderate: return moderate
        case .warm: return warm
        case .critical: return critical
        case .silent: return silent
        }
    }

    /// Alert colours are reserved for quota or credit about to be lost; an exhausted quota is grey.
    static func color(for risk: LossRisk) -> Color {
        switch risk {
        case .imminent: return critical
        case .likely: return warm
        case .available: return surplus
        case .onPace: return healthy
        case .exhausted, .blocked, .unknown: return Color.secondary
        }
    }

    /// Short status label; an imminent loss names its local deadline.
    static func label(for risk: LossRisk, deadline: Date?, now: Date = Date()) -> String {
        if risk == .imminent, let deadline {
            return "Avant \(AIMFormat.shortDeadline(deadline, now: now))"
        }
        return risk.label
    }

    /// Ring and countdown tint for expiring offered credits or Duet allowances:
    /// grey when exhausted, red within 24 h of expiry, orange within a week, otherwise `normal`.
    static func creditColor(
        hasRemaining: Bool,
        expiresAt: Date?,
        normal: Color,
        now: Date = Date()
    ) -> Color {
        guard hasRemaining else { return .secondary }
        if let expiresAt {
            let secs = expiresAt.timeIntervalSince(now)
            if secs <= LossRisk.imminentHorizon { return critical }
            if secs <= Double(UsageActionEngine.minimumCreditHorizonDays) * 86_400 { return warm }
        }
        return normal
    }

    /// Amount text tint for expiring credits: grey when exhausted, red within 24 h, otherwise primary.
    static func creditAmountColor(
        hasRemaining: Bool,
        expiresAt: Date?,
        now: Date = Date()
    ) -> Color {
        guard hasRemaining else { return .secondary }
        if let expiresAt, expiresAt.timeIntervalSince(now) <= LossRisk.imminentHorizon {
            return critical
        }
        return .primary
    }

    static func color(for status: DiagnosticStatus) -> Color {
        switch status {
        case .ok: return surplus
        case .empty: return warm
        case .unavailable: return .secondary
        case .error: return critical
        }
    }

    static func providerColor(for provider: ProviderKind) -> Color {
        switch provider {
        case .claudeProfile, .claudeDuet, .anthropicAPI:
            return anthropic
        case .antigravityGemini, .antigravityClaude, .geminiWeb, .geminiOpenClaw, .geminiCLI, .geminiMonthlyCredits, .geminiAPI:
            return gemini
        case .chatgptCodex, .openaiAPI:
            return openai
        case .grok, .grokExternal, .xaiAPI:
            return grok
        case .elevenLabs:
            return elevenLabs
        case .mammouth:
            return mammouth
        case .cursor, .custom:
            return healthy
        }
    }

    static func providerFamilyColor(_ family: ProviderFamily) -> Color {
        switch family {
        case .anthropic: return anthropic
        case .gemini: return gemini
        case .openai: return openai
        case .xai: return grok
        case .other: return elevenLabs
        }
    }

    static func providerFamilyColor(_ family: String) -> Color {
        switch family.lowercased() {
        case "anthropic": return anthropic
        case "gemini", "google": return gemini
        case "openai": return openai
        case "xai", "grok": return grok
        case "elevenlabs": return elevenLabs
        case "mammouth": return mammouth
        default: return healthy
        }
    }

    static func scopeColor(_ scope: String) -> Color {
        let low = scope.lowercased()
        if low.contains("local") { return healthy }
        if low.contains("prod") { return warm }
        if low.contains("payant") || low.contains("paid") { return surplus }
        return Color(red: 0.56, green: 0.48, blue: 0.96) // Default purple like Claude Console
    }

    static func label(for health: QuotaHealth, isExhausted: Bool = false, isEndOfCycle: Bool = false) -> String {
        if isExhausted { return "Épuisé" }
        if isEndOfCycle && (health == .warm || health == .critical) { return "Fin de cycle" }
        switch health {
        case .surplus: return "Sous-utilisé"
        case .healthy: return "Confortable"
        case .moderate: return "Dans le rythme"
        case .warm: return "Élevé"
        case .critical: return "Critique"
        case .silent: return "Sans signal"
        }
    }
}

extension AppearanceMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

// MARK: - Core Surfaces & Badges

struct SurfaceCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    var accent: Color? = nil
    var padding: CGFloat = 14
    var cornerRadius: CGFloat = 14
    var elevated: Bool = false
    @ViewBuilder var content: () -> Content
    @State private var hovering = false

    var body: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        let dark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    shape.fill(elevated ? t.cardElevated : t.card)
                    if let accent {
                        shape.fill(
                            LinearGradient(
                                colors: [accent.opacity(colorScheme == .dark ? 0.11 : 0.06), Color.clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                    // Soft light falling from the top edge
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(dark ? (hovering ? 0.055 : 0.03) : 0.0), Color.clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                }
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            accent?.opacity((dark ? 0.45 : 0.35) + (hovering ? 0.2 : 0)) ?? t.topRim.opacity(hovering ? 1.6 : 1),
                            accent?.opacity((dark ? 0.14 : 0.12) + (hovering ? 0.1 : 0)) ?? t.bottomRim.opacity(hovering ? 1.6 : 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            )
            .shadow(color: t.shadowColor.opacity(0.55), radius: 1.5, x: 0, y: 1)
            .shadow(
                color: hovering ? (accent?.opacity(dark ? 0.22 : 0.16) ?? t.shadowColor) : t.shadowColor,
                radius: (dark ? 10 : 6) + (hovering ? 5 : 0),
                x: 0,
                y: (dark ? 4 : 2) + (hovering ? 2 : 0)
            )
            .onHover { inside in
                withAnimation(.easeOut(duration: 0.18)) { hovering = inside }
            }
    }
}

struct InsetTile<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    var accent: Color? = nil
    var padding: CGFloat = 10
    var cornerRadius: CGFloat = 10
    @ViewBuilder var content: () -> Content

    var body: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(t.inset))
            .overlay(
                shape.strokeBorder(
                    accent?.opacity(0.28) ?? t.hairline,
                    lineWidth: 1
                )
            )
    }
}

struct PillBadge: View {
    var text: String
    var color: Color
    var filled: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(filled ? Color.white : color)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: filled
                                ? [color.opacity(0.92), color]
                                : [color.opacity(0.19), color.opacity(0.11)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(filled ? Color.clear : color.opacity(0.22), lineWidth: 0.75)
            )
            .fixedSize()
    }
}

struct ScopeBadge: View {
    var scope: String

    var body: some View {
        let color = AIMPalette.scopeColor(scope)
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(color)
                .frame(width: 8, height: 8)
            Text(scope)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.9))
                .lineLimit(1)
        }
    }
}

struct ProviderIconBadge: View {
    var icon: ProviderIcon
    var color: Color
    var size: CGFloat = 30

    var body: some View {
        icon.image(size: (size * 0.62).rounded())
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.30), color.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [color.opacity(0.48), color.opacity(0.14)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: color.opacity(0.18), radius: 4, x: 0, y: 1)
    }
}

/// Circular progress ring inspired by Claude Console's promotional credit ring (`$199.99 of $200.00`).
struct CircularCreditRing: View {
    @Environment(\.colorScheme) private var colorScheme
    var remainingFraction: Double
    var tint: Color = AIMPalette.consoleBlue
    var size: CGFloat = 36
    var lineWidth: CGFloat = 3.5

    var body: some View {
        let clamped = min(1, max(0, remainingFraction))
        let t = AIMSurfaceTokens.resolve(colorScheme)
        ZStack {
            Circle()
                .stroke(t.trackBg, lineWidth: lineWidth)
            if clamped > 0.004 {
                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [tint.opacity(0.65), tint]),
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: tint.opacity(colorScheme == .dark ? 0.45 : 0.2), radius: 3.5)
            }
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.55, dampingFraction: 0.85), value: clamped)
    }
}

struct SectionTitleRow: View {
    var title: String
    var trailing: String? = nil
    var actionTitle: String? = nil
    var actionColor: Color = AIMPalette.consoleBlue
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(1.1)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
            if let actionTitle, let onAction {
                Button(action: onAction) {
                    Text(actionTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(actionColor)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Sleek glass-obsidian segmented switcher for the main header and menu bar popover.
struct AIMSegmentedControl<Option: Hashable & Identifiable>: View {
    @Environment(\.colorScheme) private var colorScheme
    var options: [Option]
    @Binding var selection: Option
    var title: (Option) -> String
    var badge: ((Option) -> Int)? = nil
    var compact: Bool = false
    @Namespace private var selectionSpace

    var body: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        HStack(spacing: 3) {
            ForEach(options) { option in
                let isSelected = selection == option
                let count = badge?(option) ?? 0
                Button {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                        selection = option
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(title(option))
                            .font(.system(size: compact ? 11 : 11.5, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        if count > 0 {
                            Text("\(count)")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? Color.white : AIMPalette.surplus)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(isSelected ? Color.white.opacity(0.2) : AIMPalette.surplus.opacity(0.18))
                                )
                        }
                    }
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, compact ? 8 : 10)
                    .padding(.vertical, compact ? 5 : 5.5)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous)
                                .fill(t.cardElevated)
                                .overlay(
                                    RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous)
                                        .strokeBorder(
                                            LinearGradient(colors: [t.topRim, t.bottomRim], startPoint: .top, endPoint: .bottom),
                                            lineWidth: 1
                                        )
                                )
                                .shadow(color: t.shadowColor.opacity(0.8), radius: 3, x: 0, y: 1)
                                .matchedGeometryEffect(id: "selection", in: selectionSpace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: compact ? 9.5 : 10.5, style: .continuous)
                .fill(t.inset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: compact ? 9.5 : 10.5, style: .continuous)
                .strokeBorder(t.hairline, lineWidth: 1)
        )
    }
}

/// Crisp CoreGraphics template icon for the macOS menu bar so it renders sharply on Retina displays
/// in both Dark and Light menu bars without SwiftUI Shape clipping issues.
enum MenuBarIconRenderer {
    private static let unknown = makeGaugeImage(remainingFraction: nil, urgent: false)
    private static let unknownUrgent = makeGaugeImage(remainingFraction: nil, urgent: true)

    private static var cache: [Int: NSImage] = [:]
    private static let lock = NSLock()

    static func image(remainingPercent: Double?, urgent: Bool = false) -> NSImage {
        guard let remainingPercent, remainingPercent.isFinite else {
            return urgent ? unknownUrgent : unknown
        }
        let clamped = min(100, max(0, remainingPercent))
        let step = Int((clamped / 5.0).rounded()) // 0...20
        return cachedImage(step: step, urgent: urgent)
    }

    private static func cachedImage(step: Int, urgent: Bool) -> NSImage {
        let key = step * 2 + (urgent ? 1 : 0)
        lock.lock()
        defer { lock.unlock() }
        if let existing = cache[key] {
            return existing
        }
        let built = makeGaugeImage(remainingFraction: Double(step) / 20.0, urgent: urgent)
        cache[key] = built
        return built
    }

    private static func makeGaugeImage(remainingFraction: Double?, urgent: Bool) -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let center = CGPoint(x: rect.midX, y: rect.midY - 0.5)
            let radius: CGFloat = 6.0

            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setLineWidth(1.55)
            ctx.setLineCap(.round)

            // 240° gauge arc across the top (from ~8 o'clock clockwise to ~4 o'clock)
            ctx.addArc(
                center: center,
                radius: radius,
                startAngle: -.pi * 0.17,
                endAngle: .pi * 1.17,
                clockwise: false
            )
            ctx.strokePath()

            if let remainingFraction {
                let angle = .pi * (1.12 - 1.24 * remainingFraction)
                let needleLength: CGFloat = 4.65
                let tip = CGPoint(
                    x: center.x + CGFloat(cos(angle)) * needleLength,
                    y: center.y + CGFloat(sin(angle)) * needleLength
                )
                ctx.move(to: center)
                ctx.addLine(to: tip)
                ctx.strokePath()
            }

            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillEllipse(in: CGRect(x: center.x - 1.35, y: center.y - 1.35, width: 2.7, height: 2.7))

            if urgent {
                let badgeCenter = CGPoint(x: rect.maxX - 2.4, y: rect.maxY - 2.4)
                ctx.setBlendMode(.clear)
                ctx.fillEllipse(in: CGRect(x: badgeCenter.x - 2.3, y: badgeCenter.y - 2.3, width: 4.6, height: 4.6))
                ctx.setBlendMode(.normal)
                ctx.setFillColor(NSColor.black.cgColor)
                ctx.fillEllipse(in: CGRect(x: badgeCenter.x - 1.55, y: badgeCenter.y - 1.55, width: 3.1, height: 3.1))
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

// MARK: - Buttons

struct AIMButtonStyle: ButtonStyle {
    enum Kind { case ghost, tinted, prominent }
    var kind: Kind = .ghost

    func makeBody(configuration: Configuration) -> some View {
        AIMButtonBody(kind: kind, configuration: configuration)
    }
}

extension ButtonStyle where Self == AIMButtonStyle {
    static var aimGhost: AIMButtonStyle { AIMButtonStyle(kind: .ghost) }
    static var aimTinted: AIMButtonStyle { AIMButtonStyle(kind: .tinted) }
    static var aimProminent: AIMButtonStyle { AIMButtonStyle(kind: .prominent) }
}

private struct AIMButtonBody: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false
    let kind: AIMButtonStyle.Kind
    let configuration: ButtonStyleConfiguration

    private var metrics: (font: CGFloat, h: CGFloat, v: CGFloat, radius: CGFloat) {
        switch controlSize {
        case .mini: return (10.5, 8, 3.5, 6.5)
        case .small: return (11.5, 10, 4.5, 7.5)
        default: return (13, 14, 6.5, 9)
        }
    }

    private var foreground: AnyShapeStyle {
        switch kind {
        case .ghost: return AnyShapeStyle(Color.primary.opacity(0.88))
        case .tinted: return AnyShapeStyle(.tint)
        case .prominent: return AnyShapeStyle(Color.white)
        }
    }

    var body: some View {
        let t = AIMSurfaceTokens.resolve(colorScheme)
        let dark = colorScheme == .dark
        let m = metrics
        let shape = RoundedRectangle(cornerRadius: m.radius, style: .continuous)
        let pressed = configuration.isPressed

        configuration.label
            .font(.system(size: m.font, weight: kind == .ghost ? .medium : .semibold))
            .lineLimit(1)
            .foregroundStyle(foreground)
            .shadow(color: kind == .prominent ? Color.black.opacity(0.28) : .clear, radius: 0.5, x: 0, y: 0.5)
            .padding(.horizontal, m.h)
            .padding(.vertical, m.v)
            .background {
                switch kind {
                case .ghost:
                    shape.fill(dark
                        ? Color.white.opacity(hovering ? 0.12 : 0.065)
                        : Color.black.opacity(hovering ? 0.085 : 0.045))
                case .tinted:
                    shape.fill(.tint).opacity(hovering ? 0.24 : 0.14)
                case .prominent:
                    ZStack {
                        shape.fill(.tint)
                            .blur(radius: 5)
                            .opacity(hovering ? (dark ? 0.34 : 0.22) : (dark ? 0.14 : 0.08))
                            .offset(y: 1.5)
                        shape.fill(.tint)
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.26), Color.white.opacity(0.0), Color.black.opacity(0.12)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }
            }
            .overlay {
                switch kind {
                case .ghost:
                    shape.strokeBorder(
                        LinearGradient(colors: [t.topRim, t.bottomRim], startPoint: .top, endPoint: .bottom),
                        lineWidth: 1
                    )
                case .tinted:
                    shape.strokeBorder(.tint, lineWidth: 1).opacity(0.34)
                case .prominent:
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.42), Color.white.opacity(0.04)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                }
            }
            .contentShape(shape)
            .scaleEffect(pressed ? 0.965 : 1)
            .brightness(pressed ? -0.07 : (hovering && kind != .ghost ? 0.04 : 0))
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: pressed)
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}
