import Foundation

extension WindowMetrics {
    /// Signed difference in percentage points. Surplus used for ranking cannot be negative.
    public var paceDifference: Int? {
        guard hasSignal, !isExpired, !isBlockedByParent, !isExhausted,
              let remaining = remainingPercent, let expected = expectedRemainingPercent else { return nil }
        return Int((remaining - expected).rounded())
    }
}

extension Array where Element == WindowMetrics {
    /// Compare at display precision, but never collapse separate cycles or trial expirations.
    public var sharedWeeklyReset: Date? {
        let weekly = filter { $0.kind == .weekly || $0.kind == .scopedWeekly }
        guard weekly.contains(where: { $0.kind == .scopedWeekly }),
              let date = weekly.first(where: { $0.kind == .weekly })?.resetsAt,
              weekly.allSatisfy({ window in
                  guard !window.isExpired, let reset = window.resetsAt else { return false }
                  return Calendar.current.isDate(reset, equalTo: date, toGranularity: .minute)
              }) else { return nil }
        return date
    }
}

extension Array where Element == UsageAction {
    public var recommendationGroups: (urgent: [UsageAction], suggestions: [UsageAction]) {
        var urgent: [UsageAction] = []
        var suggestions: [UsageAction] = []
        for action in self {
            if action.risk.isUrgent {
                urgent.append(action)
            } else {
                suggestions.append(action)
            }
        }
        return (urgent, suggestions)
    }
}

extension AIMFormat {
    public static func reportedUSD(_ amount: Double?) -> String {
        amount.map { AIMFormat.amount($0, unit: "USD") } ?? "Non relevé"
    }

    public static func compactReset(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        guard date > now else { return "Réinitialisation imminente" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        let day = switch days {
        case 0: ""
        case 1: "'Demain' "
        case 2...6: "EEE "
        default: "d MMM "
        }
        f.dateFormat = day + (calendar.component(.minute, from: date) == 0 ? "H 'h'" : "H 'h' mm")
        let text = f.string(from: date)
        return text.prefix(1).uppercased() + text.dropFirst() + " · dans " + countdown(to: date, now: now)
    }
}
