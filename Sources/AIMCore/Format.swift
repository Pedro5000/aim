import Foundation

public enum AIMFormat {
    public static func percent(_ value: Double) -> String {
        let clamped = QuotaMath.clampPercent(value)
        let rounded = clamped.rounded()
        if abs(clamped - rounded) < 0.05 {
            return "\(Int(rounded)) %"
        }
        let text = String(format: "%.1f", clamped).replacingOccurrences(of: ".", with: ",")
        return "\(text) %"
    }

    public static func number(_ value: Double, digits: Int = 1) -> String {
        if digits <= 0 || abs(value - value.rounded()) < 0.05 {
            return formatGroupedInteger(Int(value.rounded()))
        }
        return String(format: "%.\(digits)f", value).replacingOccurrences(of: ".", with: ",")
    }

    public static func amount(_ value: Double, unit: String?) -> String {
        let clean = abs(value) < 0.005 ? 0.0 : value
        let body: String
        if abs(clean - clean.rounded()) < 0.005 {
            body = formatGroupedInteger(Int(clean.rounded()))
        } else {
            let formatted = String(format: "%.2f", clean)
            let parts = formatted.split(separator: ".")
            if parts.count == 2, let intVal = Int(parts[0]) {
                body = "\(formatGroupedInteger(intVal)),\(parts[1])"
            } else {
                body = formatted.replacingOccurrences(of: ".", with: ",")
            }
        }
        if let unit, !unit.isEmpty {
            if unit.uppercased() == "USD" || unit == "$" {
                return "\(body) $"
            }
            return "\(body) \(unit)"
        }
        return body
    }

    private static func formatGroupedInteger(_ value: Int) -> String {
        let negative = value < 0
        let digits = String(abs(value))
        guard digits.count > 3 else { return negative ? "-\(digits)" : digits }
        var groups: [String] = []
        var idx = digits.endIndex
        while idx > digits.startIndex {
            let start = digits.index(idx, offsetBy: -3, limitedBy: digits.startIndex) ?? digits.startIndex
            groups.append(String(digits[start..<idx]))
            idx = start
        }
        let joined = groups.reversed().joined(separator: "\u{202F}")
        return negative ? "-\(joined)" : joined
    }

    public static func shortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: Date())
            ? "d MMM"
            : "d MMM yyyy"
        return f.string(from: date)
    }

    /// Local wall-clock deadline: "aujourd'hui à 6 h", "demain à 14 h 30", "vendredi à 16 h", "le 3 janv. à 9 h".
    public static func deadline(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0
        let minute = parts.minute ?? 0
        let time = minute == 0 ? "\(hour) h" : String(format: "%d h %02d", hour, minute)
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: date)
        ).day ?? 0

        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        switch days {
        case 0: return "aujourd'hui à \(time)"
        case 1: return "demain à \(time)"
        case -1: return "hier à \(time)"
        case 2...6:
            f.dateFormat = "EEEE"
            return "\(f.string(from: date)) à \(time)"
        default:
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            f.dateFormat = sameYear ? "d MMM" : "d MMM yyyy"
            return "le \(f.string(from: date)) à \(time)"
        }
    }

    /// Compact form for badges: "6 h", "demain 6 h", "vendredi 16 h 30", "31 déc. 9 h".
    public static func shortDeadline(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let full = deadline(date, now: now, calendar: calendar)
        if full.hasPrefix("aujourd'hui à ") { return String(full.dropFirst("aujourd'hui à ".count)) }
        let trimmed = full.hasPrefix("le ") ? String(full.dropFirst(3)) : full
        return trimmed.replacingOccurrences(of: " à ", with: " ")
    }

    public static func validityCountdown(to date: Date, now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds <= 0 { return "Expiré" }
        let hours = Int(seconds / 3600)
        if hours < 24 {
            return "\(max(1, hours)) h"
        }
        let days = Int(ceil(seconds / 86_400))
        return "J-\(days)"
    }

    public static func countdown(to date: Date, now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds <= 0 { return "Reset imminent" }
        let totalMinutes = Int(seconds / 60)
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        if days >= 1 {
            return "\(days) j \(hours) h"
        }
        if hours >= 1 {
            return String(format: "%d h %02d", hours, minutes)
        }
        return "\(max(1, minutes)) min"
    }

    public static func relativeAge(from date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 90 { return "à l'instant" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "il y a \(minutes) min" }
        let hours = minutes / 60
        if hours < 24 { return "il y a \(hours) h" }
        let days = hours / 24
        return "il y a \(days) j"
    }

    public static func pace(_ ratio: Double) -> String {
        let text = String(format: "%.2f", ratio).replacingOccurrences(of: ".", with: ",")
        return "rythme \(text)×"
    }

    public static func surplusSummary(used: Double, elapsed: Double) -> String {
        let u = Int(used.rounded())
        let e = Int(elapsed.rounded())
        let diff = elapsed - used
        if used >= 99.5 {
            return "Quota atteint (\(u) % utilisé à \(e) % de la période)"
        }
        if diff >= 15 && elapsed >= 20 {
            return "\(u) % utilisé à \(e) % de la période · ~\(Int(diff.rounded())) % de marge"
        }
        if diff >= 5 {
            return "\(u) % utilisé à \(e) % de la période · légère avance"
        }
        if used > elapsed + 8 {
            return "\(u) % utilisé à \(e) % de la période · rythme élevé"
        }
        return "\(u) % utilisés · \(e) % du cycle écoulé"
    }

    public static func sourceDisplayName(_ source: String) -> String {
        switch source {
        case AIMSource.agy: return "agy CLI"
        case AIMSource.grok: return "grok CLI"
        case AIMSource.codexbar: return "CodexBar"
        case AIMSource.codexbarWeb: return "CodexBar Web"
        case AIMSource.codexbarCLI: return "CodexBar CLI"
        case AIMSource.codexbarPlatform: return "Console Anthropic"
        case AIMSource.codexbarGoogleDev: return "Google Cloud Console"
        case AIMSource.localCodex: return "Session Codex locale"
        case AIMSource.localClaude: return "Cache Claude Code"
        case AIMSource.anthropicAPI: return "API Anthropic"
        case AIMSource.openaiAPI: return "API OpenAI"
        case AIMSource.openaiPlatformWeb: return "OpenAI Platform Web"
        case AIMSource.xaiAPI: return "API xAI"
        case AIMSource.xDeveloperWeb: return "X Developer Console"
        case AIMSource.geminiAPI: return "API Gemini"
        case AIMSource.elevenLabsAPI: return "API ElevenLabs"
        case AIMSource.mammouth: return "Mammouth AI"
        case AIMSource.openClaw: return "OpenClaw"
        case AIMSource.probe: return "Sonde shell"
        case AIMSource.manual: return "Suivi manuel"
        case AIMSource.demo: return "Données démo"
        default: return source
        }
    }

    public static func planDisplayName(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        switch raw.lowercased() {
        case "prolite", "pro_lite", "pro-lite": return "Pro Lite"
        case "plus": return "Plus"
        case "pro": return "Pro"
        case "max": return "Max"
        case "max_20x", "claude max 20x": return "Max 20×"
        case "ultra": return "Max 20×"
        case "premium": return "Premium"
        case "free": return "Free"
        case "starter": return "Starter"
        case "creator": return "Creator"
        case "scale": return "Scale"
        case "business": return "Business"
        case "console session": return "Console"
        default: return raw
        }
    }

    /// Parses natural English & ISO expiry phrases emitted by CodexBar such as:
    /// `"Expires Dec 17, 2027 (UTC)"`, `"Expires 2027-12-09"`, or `"Expires Mar 9 at 3:59 PM"`.
    public static func parseEnglishExpiryDate(from text: String, relativeTo now: Date) -> Date? {
        let normalized = text
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")

        // Pattern 0: ISO date "Expires 2027-12-09"
        if let regex = try? NSRegularExpression(pattern: #"Expires\s+(\d{4}-\d{2}-\d{2})"#, options: .caseInsensitive),
           let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)),
           let range = Range(match.range(at: 1), in: normalized) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(secondsFromGMT: 0)
            f.dateFormat = "yyyy-MM-dd"
            if let d = f.date(from: String(normalized[range])) { return d }
        }

        // Pattern 1: "Expires Dec 17, 2027"
        if let regex = try? NSRegularExpression(pattern: #"Expires\s+([A-Za-z]{3,9}\s+\d{1,2},\s+\d{4})"#, options: .caseInsensitive),
           let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)),
           let range = Range(match.range(at: 1), in: normalized) {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(secondsFromGMT: 0)
            for fmt in ["MMM d, yyyy", "MMMM d, yyyy"] {
                f.dateFormat = fmt
                if let d = f.date(from: String(normalized[range])) { return d }
            }
        }

        // Pattern 2: "Expires Mar 9" (infer current or next calendar year)
        if let regex = try? NSRegularExpression(pattern: #"Expires\s+([A-Za-z]{3,9}\s+\d{1,2})\b"#, options: .caseInsensitive),
           let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)),
           let range = Range(match.range(at: 1), in: normalized) {
            let cal = Calendar(identifier: .gregorian)
            let year = cal.component(.year, from: now)
            let fragment = String(normalized[range])
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone.current
            for fmt in ["MMM d yyyy", "MMMM d yyyy"] {
                f.dateFormat = fmt
                if let d = f.date(from: "\(fragment) \(year)") {
                    if d < now.addingTimeInterval(-86_400) {
                        return f.date(from: "\(fragment) \(year + 1)")
                    }
                    return d
                }
            }
        }
        return nil
    }

    /// Parses CodexBar credit descriptions such as:
    /// `"$199.99 of $200.00 left · Expires Jan 17, 2027 (UTC)"` or `"$4.70 of $10.00 left · Expires 2027-12-09"`.
    public static func parseCreditDescription(
        _ text: String,
        relativeTo now: Date
    ) -> (remainingUSD: Double, grantedUSD: Double, expiresAt: Date?)? {
        let normalized = text
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "\u{202F}", with: " ")
        guard let regex = try? NSRegularExpression(
            pattern: #"\$?([0-9]+(?:\.[0-9]+)?)\s+of\s+\$?([0-9]+(?:\.[0-9]+)?)\s+left"#,
            options: .caseInsensitive
        ),
        let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)),
        let r1 = Range(match.range(at: 1), in: normalized),
        let r2 = Range(match.range(at: 2), in: normalized),
        let rem = Double(normalized[r1]),
        let total = Double(normalized[r2]),
        total > 0 else {
            return nil
        }
        let expiry = parseEnglishExpiryDate(from: text, relativeTo: now)
        return (rem, total, expiry)
    }
}

public enum ResetCalendar {
    public static func startOfMonth(containing date: Date, calendar: Calendar = .current) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? date
    }

    public static func startOfNextMonth(after date: Date, calendar: Calendar = .current) -> Date {
        let start = startOfMonth(containing: date, calendar: calendar)
        return calendar.date(byAdding: .month, value: 1, to: start) ?? date.addingTimeInterval(30 * 24 * 3600)
    }

    /// Resolves the active monthly subscription cycle `(start, end, isEstimated, rolledOver)` from an anchor renewal/expiry date.
    /// When `anchor` has passed (`anchor <= now`), advances month-by-month so monthly subscription API credits renew automatically.
    public static func monthlyBillingCycle(
        anchor: Date?,
        dateGranted: Date? = nil,
        now: Date,
        calendar: Calendar = .current
    ) -> (start: Date, end: Date, isEstimated: Bool, rolledOver: Bool) {
        guard let anchor else {
            let start = dateGranted.flatMap { $0 <= now ? $0 : nil } ?? startOfMonth(containing: now, calendar: calendar)
            let end = startOfNextMonth(after: now, calendar: calendar)
            return (start, end, true, false)
        }
        if anchor > now {
            let naturalStart = calendar.date(byAdding: .month, value: -1, to: anchor) ?? anchor.addingTimeInterval(-30 * 86_400)
            let start: Date
            if let granted = dateGranted, granted > naturalStart && granted <= now {
                start = granted
            } else {
                start = naturalStart
            }
            return (start, anchor, false, false)
        }
        var months = 1
        var prev = anchor
        var next = calendar.date(byAdding: .month, value: months, to: anchor) ?? anchor.addingTimeInterval(30 * 86_400)
        while next <= now && months < 120 {
            prev = next
            months += 1
            next = calendar.date(byAdding: .month, value: months, to: anchor) ?? next.addingTimeInterval(30 * 86_400)
        }
        return (prev, next, false, true)
    }
}

public enum QuotaMath {
    public static func clampPercent(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(100, max(0, value))
    }

    public static func normalize(_ window: QuotaWindow) -> QuotaWindow {
        var copy = window
        if copy.usedPercent == nil, let remaining = copy.remainingPercent {
            copy.usedPercent = 100 - remaining
        }
        if copy.remainingPercent == nil, let used = copy.usedPercent {
            copy.remainingPercent = 100 - used
        }
        if copy.usedPercent == nil, let used = copy.usedAmount, let limit = copy.limitAmount, limit > 0 {
            copy.usedPercent = used / limit * 100
            copy.remainingPercent = 100 - (copy.usedPercent ?? 0)
            if copy.balance == nil {
                copy.balance = max(0, limit - used)
            }
        }
        if copy.usedPercent == nil, let balance = copy.balance, let limit = copy.limitAmount, limit > 0 {
            copy.usedPercent = (limit - balance) / limit * 100
            copy.remainingPercent = balance / limit * 100
            if copy.usedAmount == nil {
                copy.usedAmount = max(0, limit - balance)
            }
        }
        if let used = copy.usedPercent {
            copy.usedPercent = clampPercent(used)
        }
        if let remaining = copy.remainingPercent {
            copy.remainingPercent = clampPercent(remaining)
        }
        if copy.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            copy.label = copy.kind.defaultLabel
        }
        return copy
    }

    public static func kind(forSeconds seconds: TimeInterval) -> WindowKind {
        if seconds <= 6 * 3600 { return .session }
        if seconds <= 36 * 3600 { return .daily }
        if seconds <= 10 * 24 * 3600 { return .weekly }
        return .monthly
    }

    public static func label(kind: WindowKind, seconds: TimeInterval?) -> String {
        switch kind {
        case .session:
            if let seconds {
                let hours = Int((seconds / 3600).rounded())
                if hours > 0 && hours != 5 { return "\(hours) h" }
            }
            return "5 h"
        case .daily:
            return "24 h"
        case .weekly:
            return "Hebdo"
        case .scopedWeekly:
            return "Fable"
        case .monthly:
            return "Mensuel"
        case .trial:
            return "Essai Duet"
        case .rateLimit:
            return "Débit RPM"
        case .balance:
            return "Crédits"
        case .other:
            return "Fenêtre"
        }
    }

    public static func elapsedPercent(window: QuotaWindow, now: Date) -> Double? {
        guard let resetsAt = window.resetsAt else { return nil }
        let duration = window.windowSeconds ?? window.kind.defaultDuration
        guard let duration, duration > 0 else { return nil }
        let start = resetsAt.addingTimeInterval(-duration)
        let elapsed = now.timeIntervalSince(start)
        return clampPercent(elapsed / duration * 100)
    }
}
