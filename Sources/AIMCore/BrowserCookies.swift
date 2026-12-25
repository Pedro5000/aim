import Foundation
import SQLite3

/// A browser cookie header discovered locally for a specific web console.
public struct BrowserCookieCandidate: Equatable, Sendable {
    public var label: String
    public var cookieHeader: String
    public var sessionKey: String

    public init(label: String, cookieHeader: String, sessionKey: String) {
        self.label = label
        self.cookieHeader = cookieHeader
        self.sessionKey = sessionKey
    }
}

/// Read-only cookie extraction for Firefox (`cookies.sqlite`) and Safari (`Cookies.binarycookies`)
/// so multi-account consoles logged into separate browsers can all be queried independently.
public enum BrowserCookieReader {
    public static let claudePlatformHosts: Set<String> = [
        "platform.claude.com",
        ".platform.claude.com",
        "claude.com",
        ".claude.com"
    ]

    /// Accepts either a raw `sessionKey` value (`sk-ant-sid01-…`) or a full `Cookie:` header.
    public static func normalizeCookieHeader(_ raw: String) -> (header: String, sessionKey: String)? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.lowercased().hasPrefix("cookie:") {
            text = String(text.dropFirst("cookie:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !text.isEmpty else { return nil }

        if !text.contains("=") && !text.contains(";") {
            return ("sessionKey=\(text)", text)
        }

        let pairs = text.split(separator: ";").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        for pair in pairs {
            guard let eq = pair.firstIndex(of: "=") else { continue }
            let name = String(pair[..<eq]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = String(pair[pair.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if name.lowercased() == "sessionkey", !value.isEmpty {
                return (text, value)
            }
        }
        return nil
    }

    /// Scans Firefox profiles and Safari for `platform.claude.com` sessions containing `sessionKey`.
    public static func claudePlatformBrowserCookies(home: String) -> [BrowserCookieCandidate] {
        var candidates: [BrowserCookieCandidate] = []
        var seenSessionKeys = Set<String>()

        // 1. Firefox profiles (plain SQLite, readable without extra macOS permissions)
        let profilesRoot = (home as NSString).appendingPathComponent("Library/Application Support/Firefox/Profiles")
        if let dirs = try? FileManager.default.contentsOfDirectory(atPath: profilesRoot) {
            for dir in dirs.sorted() {
                let dbPath = ((profilesRoot as NSString).appendingPathComponent(dir) as NSString)
                    .appendingPathComponent("cookies.sqlite")
                guard FileManager.default.isReadableFile(atPath: dbPath) else { continue }
                let cookies = readFirefoxCookies(databasePath: dbPath, hosts: claudePlatformHosts)
                guard let sessionKey = cookies["sessionKey"], !sessionKey.isEmpty,
                      seenSessionKeys.insert(sessionKey).inserted else {
                    continue
                }
                let header = formatHeader(cookies)
                candidates.append(BrowserCookieCandidate(
                    label: "Firefox",
                    cookieHeader: header,
                    sessionKey: sessionKey
                ))
            }
        }

        // 2. Safari binary cookies (succeeds when Full Disk Access is granted, skips silently otherwise)
        let safariPaths = [
            (home as NSString).appendingPathComponent("Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies"),
            (home as NSString).appendingPathComponent("Library/Cookies/Cookies.binarycookies")
        ]
        for path in safariPaths {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { continue }
            let cookies = parseSafariBinaryCookies(data, hosts: claudePlatformHosts)
            guard let sessionKey = cookies["sessionKey"], !sessionKey.isEmpty,
                  seenSessionKeys.insert(sessionKey).inserted else {
                continue
            }
            candidates.append(BrowserCookieCandidate(
                label: "Safari",
                cookieHeader: formatHeader(cookies),
                sessionKey: sessionKey
            ))
            break
        }

        return candidates
    }

    /// Copies a Firefox `cookies.sqlite` (with WAL/SHM if present) to a private temp directory
    /// and extracts matching host cookies without locking the running browser.
    public static func readFirefoxCookies(databasePath: String, hosts: Set<String>) -> [String: String] {
        let fm = FileManager.default
        guard fm.isReadableFile(atPath: databasePath), !hosts.isEmpty else { return [:] }

        let tempDir = fm.temporaryDirectory.appendingPathComponent("aim-ff-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            return [:]
        }
        defer { try? fm.removeItem(at: tempDir) }

        let dst = tempDir.appendingPathComponent("cookies.sqlite")
        do {
            try fm.copyItem(at: URL(fileURLWithPath: databasePath), to: dst)
            for suffix in ["-wal", "-shm"] {
                let srcExtra = databasePath + suffix
                if fm.isReadableFile(atPath: srcExtra) {
                    try? fm.copyItem(
                        at: URL(fileURLWithPath: srcExtra),
                        to: tempDir.appendingPathComponent("cookies.sqlite" + suffix)
                    )
                }
            }
        } catch {
            return [:]
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(dst.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return [:]
        }
        defer { sqlite3_close(db) }

        let sortedHosts = hosts.sorted()
        let placeholders = Array(repeating: "?", count: sortedHosts.count).joined(separator: ",")
        let sql = "SELECT host, name, value FROM moz_cookies WHERE host IN (\(placeholders)) ORDER BY length(host) ASC;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [:] }
        defer { sqlite3_finalize(stmt) }

        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (idx, host) in sortedHosts.enumerated() {
            sqlite3_bind_text(stmt, Int32(idx + 1), host, -1, transient)
        }

        var cookies: [String: String] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let namePtr = sqlite3_column_text(stmt, 1),
                  let valuePtr = sqlite3_column_text(stmt, 2) else { continue }
            let name = String(cString: namePtr)
            let value = String(cString: valuePtr)
            if !name.isEmpty {
                cookies[name] = value
            }
        }
        return cookies
    }

    /// Parses macOS Safari `Cookies.binarycookies` (`cook` format) and returns cookies matching `hosts`.
    public static func parseSafariBinaryCookies(_ data: Data, hosts: Set<String>) -> [String: String] {
        guard data.count >= 8, !hosts.isEmpty else { return [:] }
        let bytes = [UInt8](data)
        // Magic "cook"
        guard bytes[0] == 0x63, bytes[1] == 0x6F, bytes[2] == 0x6F, bytes[3] == 0x6B else { return [:] }

        let pageCount = Int(readUInt32BE(bytes, at: 4))
        let headerEnd = 8 + pageCount * 4
        guard pageCount > 0, pageCount < 10_000, headerEnd <= bytes.count else { return [:] }

        var pageSizes: [Int] = []
        pageSizes.reserveCapacity(pageCount)
        for i in 0..<pageCount {
            pageSizes.append(Int(readUInt32BE(bytes, at: 8 + i * 4)))
        }

        // Collect (hostLength, name, value) so more specific hosts override broader parent domains.
        var matches: [(hostLength: Int, name: String, value: String)] = []
        var offset = headerEnd
        for pageSize in pageSizes {
            guard pageSize >= 12, offset + pageSize <= bytes.count else { break }
            let pageStart = offset
            offset += pageSize

            // Page header magic: 0x00000100
            guard bytes[pageStart] == 0x00,
                  bytes[pageStart + 1] == 0x00,
                  bytes[pageStart + 2] == 0x01,
                  bytes[pageStart + 3] == 0x00 else {
                continue
            }

            let cookieCount = Int(readUInt32LE(bytes, at: pageStart + 4))
            let offsetsEnd = pageStart + 8 + cookieCount * 4
            guard cookieCount > 0, cookieCount < 100_000, offsetsEnd <= pageStart + pageSize else { continue }

            for i in 0..<cookieCount {
                let relOffset = Int(readUInt32LE(bytes, at: pageStart + 8 + i * 4))
                let cStart = pageStart + relOffset
                guard cStart >= pageStart, cStart + 32 <= pageStart + pageSize else { continue }

                let urlOff = Int(readUInt32LE(bytes, at: cStart + 16))
                let nameOff = Int(readUInt32LE(bytes, at: cStart + 20))
                let valOff = Int(readUInt32LE(bytes, at: cStart + 28))
                let pageEnd = pageStart + pageSize

                guard let host = readCString(bytes, from: cStart + urlOff, limit: pageEnd),
                      hosts.contains(host.lowercased()),
                      let name = readCString(bytes, from: cStart + nameOff, limit: pageEnd),
                      let value = readCString(bytes, from: cStart + valOff, limit: pageEnd),
                      !name.isEmpty else {
                    continue
                }
                matches.append((host.count, name, value))
            }
        }

        matches.sort { $0.hostLength < $1.hostLength }
        var out: [String: String] = [:]
        for item in matches {
            out[item.name] = item.value
        }
        return out
    }

    private static func formatHeader(_ cookies: [String: String]) -> String {
        cookies
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "; ")
    }

    private static func readUInt32BE(_ bytes: [UInt8], at idx: Int) -> UInt32 {
        (UInt32(bytes[idx]) << 24)
            | (UInt32(bytes[idx + 1]) << 16)
            | (UInt32(bytes[idx + 2]) << 8)
            | UInt32(bytes[idx + 3])
    }

    private static func readUInt32LE(_ bytes: [UInt8], at idx: Int) -> UInt32 {
        UInt32(bytes[idx])
            | (UInt32(bytes[idx + 1]) << 8)
            | (UInt32(bytes[idx + 2]) << 16)
            | (UInt32(bytes[idx + 3]) << 24)
    }

    private static func readCString(_ bytes: [UInt8], from start: Int, limit: Int) -> String? {
        guard start >= 0, start < limit, limit <= bytes.count else { return nil }
        var end = start
        while end < limit && bytes[end] != 0 {
            end += 1
        }
        guard end < limit else { return nil }
        return String(bytes: bytes[start..<end], encoding: .utf8)
    }
}
