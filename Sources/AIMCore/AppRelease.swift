import Foundation

public struct AppRelease: Comparable {
    public let version: String
    private let parts: [Int]

    public init?(_ version: String) {
        let fields = version.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3, fields.allSatisfy({ field in
            guard let value = Int(field) else { return false }
            return value >= 0 && String(value) == field
        }) else { return nil }
        self.version = version
        parts = fields.compactMap { Int($0) }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.parts.lexicographicallyPrecedes(rhs.parts)
    }

    public static func exchange(_ first: URL, _ second: URL) throws {
        guard renamex_np(first.path, second.path, UInt32(RENAME_SWAP)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
