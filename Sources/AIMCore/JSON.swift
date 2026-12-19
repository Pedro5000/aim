import Foundation
import CoreFoundation

public enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public subscript(key: String) -> JSONValue? {
        if case .object(let dict) = self { return dict[key] }
        return nil
    }

    public var object: [String: JSONValue]? {
        if case .object(let dict) = self { return dict }
        return nil
    }

    public var array: [JSONValue]? {
        if case .array(let items) = self { return items }
        return nil
    }

    public var string: String? {
        switch self {
        case .string(let s): return s
        case .number(let n):
            if n.rounded() == n, abs(n) < 1e15 { return String(Int64(n)) }
            return String(n)
        default: return nil
        }
    }

    public var double: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s):
            let cleaned = s.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: ".")
            if let direct = Double(cleaned) { return direct }
            let filtered = cleaned.filter { "0123456789.-".contains($0) }
            return Double(filtered)
        default: return nil
        }
    }

    public var bool: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }
}

public enum JSON {
    public static func parse(_ data: Data) -> JSONValue? {
        guard !data.isEmpty,
              let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        return convert(raw)
    }

    public static func parse(_ text: String) -> JSONValue? {
        guard let data = text.data(using: .utf8) else { return nil }
        return parse(data)
    }

    private static func convert(_ any: Any) -> JSONValue {
        switch any {
        case is NSNull:
            return .null
        case let value as NSNumber:
            if CFGetTypeID(value) == CFBooleanGetTypeID() {
                return .bool(value.boolValue)
            }
            return .number(value.doubleValue)
        case let value as Bool:
            return .bool(value)
        case let value as String:
            return .string(value)
        case let value as [Any]:
            return .array(value.map(convert))
        case let value as [String: Any]:
            var out: [String: JSONValue] = [:]
            out.reserveCapacity(value.count)
            for (k, v) in value {
                out[k] = convert(v)
            }
            return .object(out)
        default:
            return .null
        }
    }
}

public enum AIMDateParser {
    public static func parse(_ value: JSONValue?) -> Date? {
        guard let value else { return nil }
        switch value {
        case .number(let number):
            return date(fromUnix: number)
        case .string(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            if let unix = Double(trimmed), unix > 1_000_000_000 {
                return date(fromUnix: unix)
            }
            return parseISO(trimmed)
        default:
            return nil
        }
    }

    public static func date(fromUnix unix: Double) -> Date {
        if unix > 10_000_000_000 {
            return Date(timeIntervalSince1970: unix / 1000)
        }
        return Date(timeIntervalSince1970: unix)
    }

    public static func parseISO(_ text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = fractional.date(from: text) { return d }

        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        if let d = standard.date(from: text) { return d }

        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(secondsFromGMT: 0)
        day.dateFormat = "yyyy-MM-dd"
        return day.date(from: text)
    }

    public static func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(secondsFromGMT: 0)
        return f.string(from: date)
    }
}

public enum JSONWalk {
    public static func firstNumber(_ object: JSONValue, keys: [String]) -> Double? {
        for key in keys {
            if let value = object[key]?.double { return value }
        }
        return nil
    }

    public static func firstDate(_ object: JSONValue, keys: [String]) -> Date? {
        for key in keys {
            if let value = AIMDateParser.parse(object[key]) { return value }
        }
        return nil
    }

    public static func firstString(_ object: JSONValue, keys: [String]) -> String? {
        for key in keys {
            if let value = object[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return nil
    }
}
