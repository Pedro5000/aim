import Foundation
import SQLite3
import Security
import CommonCrypto
import CryptoKit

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

/// An OpenAI Platform OAuth onboarding session discovered in a browser's localStorage.
public struct OpenAIPlatformBrowserSession: Equatable, Sendable {
    public var label: String
    public var accessToken: String
    public var activeOrgID: String?

    public init(label: String, accessToken: String, activeOrgID: String? = nil) {
        self.label = label
        self.accessToken = accessToken
        self.activeOrgID = activeOrgID
    }
}

/// Raw TanStack Query cache (`console-query-cache-v1`) persisted by `console.x.com` in browser localStorage.
public struct XDeveloperBrowserCache: Equatable, Sendable {
    public var label: String
    public var rawJSON: String

    public init(label: String, rawJSON: String) {
        self.label = label
        self.rawJSON = rawJSON
    }
}

/// Non-blocking cache for the macOS `Chrome Safe Storage` Keychain secret so a pending
/// user authorization sheet never stalls unrelated quota collectors.
private final class ChromeKeychainCache: @unchecked Sendable {
    static let shared = ChromeKeychainCache()

    private final class Request: @unchecked Sendable {
        let done = DispatchGroup()
        var password: String?
        var denied = false
    }

    private let lock = NSLock()
    private var cachedDerivedKey: Data?
    private var inFlight: Request?
    private var lastDeniedAt: Date?

    func derivedKeyNonBlocking(timeout: DispatchTimeInterval = .milliseconds(250)) -> Data? {
        let existing: Data? = lock.withLock { cachedDerivedKey }
        if let existing { return existing }

        let (request, started): (Request?, Bool) = lock.withLock {
            if let deniedAt = lastDeniedAt, Date().timeIntervalSince(deniedAt) < 300 {
                return (nil, false)
            }
            if let req = inFlight {
                return (req, false)
            }
            let req = Request()
            inFlight = req
            req.done.enter()
            DispatchQueue.global(qos: .utility).async {
                let (pwd, denied) = Self.readChromeSafeStoragePassword()
                req.password = pwd
                req.denied = denied
                if let pwd, let key = BrowserCookieReader.deriveChromeMacKey(password: pwd) {
                    self.lock.withLock {
                        self.cachedDerivedKey = key
                        self.inFlight = nil
                    }
                } else {
                    self.lock.withLock {
                        if denied { self.lastDeniedAt = Date() }
                        self.inFlight = nil
                    }
                }
                req.done.leave()
            }
            return (req, true)
        }

        guard let request else { return nil }
        guard request.done.wait(timeout: started ? .now() + timeout : .now()) == .success else {
            return nil
        }
        return lock.withLock { cachedDerivedKey }
    }

    private static func readChromeSafeStoragePassword() -> (password: String?, denied: Bool) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Chrome Safe Storage",
            kSecAttrAccount as String: "Chrome",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data,
           let pwd = String(data: data, encoding: .utf8), !pwd.isEmpty {
            return (pwd, false)
        }
        let denied = (status == errSecUserCanceled || status == errSecAuthFailed || status == errSecInteractionNotAllowed)
        return (nil, denied)
    }
}

/// Read-only cookie extraction for Firefox (`cookies.sqlite`), Safari (`Cookies.binarycookies`),
/// and Chrome (`Cookies`, macOS v10/v24) so multi-account consoles logged into separate browsers
/// can all be queried independently.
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

    /// Scans Firefox profiles, Safari, and Chrome profiles for `platform.claude.com` sessions containing `sessionKey`.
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
                candidates.append(BrowserCookieCandidate(
                    label: "Firefox",
                    cookieHeader: formatHeader(cookies),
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

        // 3. Chrome profiles (only touches `Chrome Safe Storage` Keychain if a profile actually holds
        //    a `platform.claude.com` `sessionKey` row, and never blocks if authorization is pending).
        let chromeRoot = (home as NSString).appendingPathComponent("Library/Application Support/Google/Chrome")
        let chromeDBs = chromeCookieDatabasesWithSessionKey(root: chromeRoot, hosts: claudePlatformHosts)
        if !chromeDBs.isEmpty, let derivedKey = ChromeKeychainCache.shared.derivedKeyNonBlocking() {
            for entry in chromeDBs {
                let cookies = readChromeCookies(databasePath: entry.path, hosts: claudePlatformHosts, derivedKey: derivedKey)
                guard let sessionKey = cookies["sessionKey"], !sessionKey.isEmpty,
                      seenSessionKeys.insert(sessionKey).inserted else {
                    continue
                }
                let label = entry.profile == "Default" ? "Chrome" : "Chrome (\(entry.profile))"
                candidates.append(BrowserCookieCandidate(
                    label: label,
                    cookieHeader: formatHeader(cookies),
                    sessionKey: sessionKey
                ))
            }
        }

        return candidates
    }

    // MARK: - OpenAI Platform browser localStorage (Firefox & Safari)

    /// Scans Firefox and Safari `platform.openai.com` localStorage for signed-in sessions.
    public static func openAIPlatformBrowserSessions(home: String) -> [OpenAIPlatformBrowserSession] {
        var out: [OpenAIPlatformBrowserSession] = []
        var seenTokens = Set<String>()

        // 1. Firefox profiles (`storage/default/https+++platform.openai.com/ls/data.sqlite`)
        let ffRoot = (home as NSString).appendingPathComponent("Library/Application Support/Firefox/Profiles")
        if let dirs = try? FileManager.default.contentsOfDirectory(atPath: ffRoot) {
            for dir in dirs.sorted() {
                let lsPath = ((ffRoot as NSString).appendingPathComponent(dir) as NSString)
                    .appendingPathComponent("storage/default/https+++platform.openai.com/ls/data.sqlite")
                guard FileManager.default.isReadableFile(atPath: lsPath),
                      let session = readFirefoxOpenAISession(databasePath: lsPath),
                      seenTokens.insert(session.accessToken).inserted else {
                    continue
                }
                out.append(session)
            }
        }

        // 2. Safari WebKit WebsiteData (`origin` file mentioning `platform.openai.com` + `LocalStorage/localstorage.sqlite3`)
        let safariWebData = (home as NSString)
            .appendingPathComponent("Library/Containers/com.apple.Safari/Data/Library/WebKit/WebsiteData/Default")
        for lsPath in safariLocalStoragePaths(root: safariWebData, domain: "platform.openai.com") {
            guard let session = readSafariOpenAISession(databasePath: lsPath),
                  seenTokens.insert(session.accessToken).inserted else {
                continue
            }
            out.append(session)
        }

        return out
    }

    /// Scans Firefox and Safari `console.x.com` localStorage for `console-query-cache-v1` (read-only, zero network).
    public static func xDeveloperConsoleCaches(home: String) -> [XDeveloperBrowserCache] {
        var out: [XDeveloperBrowserCache] = []

        let ffRoot = (home as NSString).appendingPathComponent("Library/Application Support/Firefox/Profiles")
        if let dirs = try? FileManager.default.contentsOfDirectory(atPath: ffRoot) {
            for dir in dirs.sorted() {
                let lsPath = ((ffRoot as NSString).appendingPathComponent(dir) as NSString)
                    .appendingPathComponent("storage/default/https+++console.x.com/ls/data.sqlite")
                guard FileManager.default.isReadableFile(atPath: lsPath),
                      let json = readFirefoxLocalStorageValue(databasePath: lsPath, key: "console-query-cache-v1"),
                      !json.isEmpty else {
                    continue
                }
                out.append(XDeveloperBrowserCache(label: "Firefox", rawJSON: json))
            }
        }

        let safariWebData = (home as NSString)
            .appendingPathComponent("Library/Containers/com.apple.Safari/Data/Library/WebKit/WebsiteData/Default")
        for lsPath in safariLocalStoragePaths(root: safariWebData, domain: "console.x.com") {
            guard let json = readSafariLocalStorageValue(databasePath: lsPath, key: "console-query-cache-v1"),
                  !json.isEmpty else {
                continue
            }
            out.append(XDeveloperBrowserCache(label: "Safari", rawJSON: json))
        }

        return out
    }

    public static func readFirefoxLocalStorageValue(databasePath: String, key: String) -> String? {
        withCopiedSQLite(at: databasePath) { db -> String? in
            let sql = "SELECT value, compression_type, conversion_type FROM data WHERE key = ? LIMIT 1;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
            defer { sqlite3_finalize(stmt) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            _ = key.withCString { sqlite3_bind_text(stmt, 1, $0, -1, transient) }
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            let blobBytes = sqlite3_column_bytes(stmt, 0)
            guard blobBytes > 0, let blobPtr = sqlite3_column_blob(stmt, 0) else { return nil }
            let rawBlob = Data(bytes: blobPtr, count: Int(blobBytes))
            let compType = Int(sqlite3_column_int(stmt, 1))
            let convType = Int(sqlite3_column_int(stmt, 2))
            let payload: Data
            if compType == 1 {
                guard let decompressed = snappyDecompress(rawBlob) else { return nil }
                payload = decompressed
            } else {
                payload = rawBlob
            }
            return convType == 0
                ? String(data: payload, encoding: .utf16LittleEndian)
                : String(data: payload, encoding: .utf8)
        } ?? nil
    }

    public static func readSafariLocalStorageValue(databasePath: String, key: String) -> String? {
        withCopiedSQLite(at: databasePath) { db -> String? in
            let sql = "SELECT value FROM ItemTable WHERE key = ? LIMIT 1;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
            defer { sqlite3_finalize(stmt) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            _ = key.withCString { sqlite3_bind_text(stmt, 1, $0, -1, transient) }
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            let blobBytes = sqlite3_column_bytes(stmt, 0)
            guard blobBytes > 0, let blobPtr = sqlite3_column_blob(stmt, 0) else { return nil }
            let data = Data(bytes: blobPtr, count: Int(blobBytes))
            return String(data: data, encoding: .utf16LittleEndian) ?? String(data: data, encoding: .utf8)
        } ?? nil
    }

    /// Reads `oai-auth:onboard` and `oai/activeOrg` from a Firefox `ls/data.sqlite` database.
    public static func readFirefoxOpenAISession(databasePath: String) -> OpenAIPlatformBrowserSession? {
        withCopiedSQLite(at: databasePath) { db -> OpenAIPlatformBrowserSession? in
            let sql = "SELECT key, value, compression_type, conversion_type FROM data WHERE key IN ('oai-auth:onboard', 'oai/activeOrg');"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
            defer { sqlite3_finalize(stmt) }

            var values: [String: String] = [:]
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let keyPtr = sqlite3_column_text(stmt, 0) else { continue }
                let key = String(cString: keyPtr)
                let blobBytes = sqlite3_column_bytes(stmt, 1)
                guard blobBytes > 0, let blobPtr = sqlite3_column_blob(stmt, 1) else { continue }
                let rawBlob = Data(bytes: blobPtr, count: Int(blobBytes))
                let compType = Int(sqlite3_column_int(stmt, 2))
                let convType = Int(sqlite3_column_int(stmt, 3))

                let payload: Data
                if compType == 1 {
                    guard let decompressed = snappyDecompress(rawBlob) else { continue }
                    payload = decompressed
                } else {
                    payload = rawBlob
                }
                let text = convType == 0
                    ? String(data: payload, encoding: .utf16LittleEndian)
                    : String(data: payload, encoding: .utf8)
                if let text { values[key] = text }
            }
            return buildOpenAISession(label: "Firefox", onboardJSON: values["oai-auth:onboard"], activeOrgRaw: values["oai/activeOrg"])
        } ?? nil
    }

    /// Reads `oai-auth:onboard` and `oai/activeOrg` from a Safari `localstorage.sqlite3` database.
    public static func readSafariOpenAISession(databasePath: String) -> OpenAIPlatformBrowserSession? {
        withCopiedSQLite(at: databasePath) { db -> OpenAIPlatformBrowserSession? in
            let sql = "SELECT key, value FROM ItemTable WHERE key IN ('oai-auth:onboard', 'oai/activeOrg');"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
            defer { sqlite3_finalize(stmt) }

            var values: [String: String] = [:]
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let keyPtr = sqlite3_column_text(stmt, 0) else { continue }
                let key = String(cString: keyPtr)
                let blobBytes = sqlite3_column_bytes(stmt, 1)
                guard blobBytes > 0, let blobPtr = sqlite3_column_blob(stmt, 1) else { continue }
                let data = Data(bytes: blobPtr, count: Int(blobBytes))
                if let text = String(data: data, encoding: .utf16LittleEndian) ?? String(data: data, encoding: .utf8) {
                    values[key] = text
                }
            }
            return buildOpenAISession(label: "Safari", onboardJSON: values["oai-auth:onboard"], activeOrgRaw: values["oai/activeOrg"])
        } ?? nil
    }

    /// Decompresses raw Snappy blocks (used by Firefox `ls/data.sqlite` `compression_type = 1`).
    public static func snappyDecompress(_ src: Data) -> Data? {
        let bytes = [UInt8](src)
        guard !bytes.isEmpty else { return nil }

        // Read uncompressed length varint
        var idx = 0
        var uncompressedLength = 0
        var shift = 0
        while idx < bytes.count {
            let b = bytes[idx]; idx += 1
            uncompressedLength |= Int(b & 0x7F) << shift
            if (b & 0x80) == 0 { break }
            shift += 7
            if shift > 28 { return nil }
        }
        guard uncompressedLength >= 0, uncompressedLength <= 4 * 1024 * 1024 else { return nil }

        var out: [UInt8] = []
        out.reserveCapacity(uncompressedLength)

        while idx < bytes.count {
            let tag = bytes[idx]; idx += 1
            let tagType = tag & 0x03
            if tagType == 0 {
                // Literal
                var length = Int(tag >> 2)
                if length < 60 {
                    length += 1
                } else {
                    let extraBytes = length - 59
                    guard idx + extraBytes <= bytes.count else { return nil }
                    var len = 0
                    for bIdx in 0..<extraBytes {
                        len |= Int(bytes[idx + bIdx]) << (8 * bIdx)
                    }
                    idx += extraBytes
                    length = len + 1
                }
                guard length > 0, idx + length <= bytes.count, out.count + length <= uncompressedLength else { return nil }
                out.append(contentsOf: bytes[idx..<(idx + length)])
                idx += length
            } else {
                // Copy with 1-, 2-, or 4-byte offset
                let length: Int
                let offset: Int
                if tagType == 1 {
                    guard idx < bytes.count else { return nil }
                    length = Int((tag >> 2) & 0x07) + 4
                    offset = (Int(tag & 0xE0) << 3) | Int(bytes[idx])
                    idx += 1
                } else if tagType == 2 {
                    guard idx + 2 <= bytes.count else { return nil }
                    length = Int(tag >> 2) + 1
                    offset = Int(bytes[idx]) | (Int(bytes[idx + 1]) << 8)
                    idx += 2
                } else {
                    guard idx + 4 <= bytes.count else { return nil }
                    length = Int(tag >> 2) + 1
                    offset = Int(bytes[idx])
                        | (Int(bytes[idx + 1]) << 8)
                        | (Int(bytes[idx + 2]) << 16)
                        | (Int(bytes[idx + 3]) << 24)
                    idx += 4
                }
                guard offset > 0, offset <= out.count, out.count + length <= uncompressedLength else { return nil }
                for _ in 0..<length {
                    out.append(out[out.count - offset])
                }
            }
        }
        guard out.count == uncompressedLength else { return nil }
        return Data(out)
    }

    private static func buildOpenAISession(
        label: String,
        onboardJSON: String?,
        activeOrgRaw: String?
    ) -> OpenAIPlatformBrowserSession? {
        guard let onboardJSON, let data = onboardJSON.data(using: .utf8),
              let root = JSON.parse(data),
              let token = root["accessToken"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else {
            return nil
        }
        let cleanedOrg = activeOrgRaw?
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"")))
        return OpenAIPlatformBrowserSession(
            label: label,
            accessToken: token,
            activeOrgID: (cleanedOrg?.isEmpty == false) ? cleanedOrg : nil
        )
    }

    private static func safariLocalStoragePaths(root: String, domain: String) -> [String] {
        let fm = FileManager.default
        guard let topDirs = try? fm.contentsOfDirectory(atPath: root) else { return [] }
        let needle = Data(domain.utf8)
        var paths: [String] = []
        for top in topDirs.sorted() {
            let topPath = (root as NSString).appendingPathComponent(top)
            guard let subDirs = try? fm.contentsOfDirectory(atPath: topPath) else { continue }
            for sub in subDirs.sorted() {
                let subPath = (topPath as NSString).appendingPathComponent(sub)
                let originPath = (subPath as NSString).appendingPathComponent("origin")
                guard let originData = try? Data(contentsOf: URL(fileURLWithPath: originPath)),
                      originData.range(of: needle) != nil else {
                    continue
                }
                let lsPath = ((subPath as NSString).appendingPathComponent("LocalStorage") as NSString)
                    .appendingPathComponent("localstorage.sqlite3")
                if fm.isReadableFile(atPath: lsPath) {
                    paths.append(lsPath)
                }
            }
        }
        return paths
    }

    /// Copies a Firefox `cookies.sqlite` (with WAL/SHM if present) to a private temp directory
    /// and extracts matching host cookies without locking the running browser.
    public static func readFirefoxCookies(databasePath: String, hosts: Set<String>) -> [String: String] {
        guard !hosts.isEmpty else { return [:] }
        return withCopiedSQLite(at: databasePath) { db in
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
        } ?? [:]
    }

    /// Derives Chromium's macOS AES-128 cookie key from the `Chrome Safe Storage` password
    /// (PBKDF2-HMAC-SHA1, salt `"saltysalt"`, 1003 iterations, 16 bytes).
    public static func deriveChromeMacKey(password: String) -> Data? {
        let key = SymmetricKey(data: Data(password.utf8))
        var blockInput = Data("saltysalt".utf8)
        blockInput.append(contentsOf: [0, 0, 0, 1]) // block index 1 (big-endian)

        var u = Data(HMAC<Insecure.SHA1>.authenticationCode(for: blockInput, using: key))
        var result = [UInt8](u)
        for _ in 1..<1003 {
            u = Data(HMAC<Insecure.SHA1>.authenticationCode(for: u, using: key))
            for i in 0..<result.count {
                result[i] ^= u[i]
            }
        }
        return Data(result.prefix(kCCKeySizeAES128))
    }

    /// Decrypts a Chromium macOS `v10` cookie blob, stripping Chromium 130+ (`dbVersion >= 24`)
    /// 32-byte `SHA256(host_key)` domain binding prefixes when present.
    public static func decryptChromeV10Value(
        _ encrypted: Data,
        hostKey: String,
        dbVersion: Int,
        derivedKey: Data
    ) -> String? {
        guard encrypted.count > 3, derivedKey.count == kCCKeySizeAES128 else { return nil }
        guard encrypted[0] == 0x76, encrypted[1] == 0x31, encrypted[2] == 0x30 else { return nil } // "v10"
        let ciphertext = encrypted.dropFirst(3)
        guard !ciphertext.isEmpty, ciphertext.count % kCCBlockSizeAES128 == 0 else { return nil }

        let iv = Data(repeating: 0x20, count: kCCBlockSizeAES128)
        var out = Data(count: ciphertext.count + kCCBlockSizeAES128)
        var outLength: size_t = 0

        let status = out.withUnsafeMutableBytes { outBuf in
            ciphertext.withUnsafeBytes { inBuf in
                derivedKey.withUnsafeBytes { keyBuf in
                    iv.withUnsafeBytes { ivBuf in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES128),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBuf.baseAddress, kCCKeySizeAES128,
                            ivBuf.baseAddress,
                            inBuf.baseAddress, ciphertext.count,
                            outBuf.baseAddress, outBuf.count,
                            &outLength
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess, outLength <= out.count else { return nil }
        var plain = out.prefix(outLength)

        if dbVersion >= 24, plain.count >= 32 {
            let expectedHash = Data(SHA256.hash(data: Data(hostKey.utf8)))
            if plain.prefix(32) == expectedHash {
                plain = plain.dropFirst(32)
            }
        }
        return String(data: plain, encoding: .utf8)
    }

    /// Reads and decrypts matching Chrome cookies from a copied SQLite `Cookies` file.
    public static func readChromeCookies(
        databasePath: String,
        hosts: Set<String>,
        derivedKey: Data
    ) -> [String: String] {
        guard !hosts.isEmpty else { return [:] }
        return withCopiedSQLite(at: databasePath) { db in
            var dbVersion = 0
            var metaStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT value FROM meta WHERE key = 'version';", -1, &metaStmt, nil) == SQLITE_OK,
               let metaStmt {
                defer { sqlite3_finalize(metaStmt) }
                if sqlite3_step(metaStmt) == SQLITE_ROW, let ptr = sqlite3_column_text(metaStmt, 0) {
                    dbVersion = Int(String(cString: ptr)) ?? 0
                }
            }

            let sortedHosts = hosts.sorted()
            let placeholders = Array(repeating: "?", count: sortedHosts.count).joined(separator: ",")
            let sql = "SELECT host_key, name, value, encrypted_value FROM cookies WHERE host_key IN (\(placeholders)) ORDER BY length(host_key) ASC;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [:] }
            defer { sqlite3_finalize(stmt) }

            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            for (idx, host) in sortedHosts.enumerated() {
                sqlite3_bind_text(stmt, Int32(idx + 1), host, -1, transient)
            }

            var cookies: [String: String] = [:]
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let hostPtr = sqlite3_column_text(stmt, 0),
                      let namePtr = sqlite3_column_text(stmt, 1) else { continue }
                let hostKey = String(cString: hostPtr)
                let name = String(cString: namePtr)
                guard !name.isEmpty else { continue }

                if let valPtr = sqlite3_column_text(stmt, 2) {
                    let plain = String(cString: valPtr)
                    if !plain.isEmpty {
                        cookies[name] = plain
                        continue
                    }
                }
                let blobBytes = sqlite3_column_bytes(stmt, 3)
                if blobBytes > 0, let blobPtr = sqlite3_column_blob(stmt, 3) {
                    let encrypted = Data(bytes: blobPtr, count: Int(blobBytes))
                    if let decrypted = decryptChromeV10Value(encrypted, hostKey: hostKey, dbVersion: dbVersion, derivedKey: derivedKey),
                       !decrypted.isEmpty {
                        cookies[name] = decrypted
                    }
                }
            }
            return cookies
        } ?? [:]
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

    // MARK: - Private helpers

    private static func chromeCookieDatabasesWithSessionKey(
        root: String,
        hosts: Set<String>
    ) -> [(profile: String, path: String)] {
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: root) else { return [] }
        let profileDirs = entries
            .filter { $0 == "Default" || $0.hasPrefix("Profile ") }
            .sorted()
        var found: [(profile: String, path: String)] = []
        for dir in profileDirs {
            let dbPath = ((root as NSString).appendingPathComponent(dir) as NSString)
                .appendingPathComponent("Cookies")
            guard FileManager.default.isReadableFile(atPath: dbPath) else { continue }
            let hasKey = withCopiedSQLite(at: dbPath) { db -> Bool in
                let sortedHosts = hosts.sorted()
                let placeholders = Array(repeating: "?", count: sortedHosts.count).joined(separator: ",")
                let sql = "SELECT 1 FROM cookies WHERE host_key IN (\(placeholders)) AND name = 'sessionKey' LIMIT 1;"
                var stmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return false }
                defer { sqlite3_finalize(stmt) }
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                for (idx, host) in sortedHosts.enumerated() {
                    sqlite3_bind_text(stmt, Int32(idx + 1), host, -1, transient)
                }
                return sqlite3_step(stmt) == SQLITE_ROW
            } ?? false
            if hasKey {
                found.append((dir, dbPath))
            }
        }
        return found
    }

    private static func withCopiedSQLite<T>(at databasePath: String, body: (OpaquePointer) -> T) -> T? {
        let fm = FileManager.default
        guard fm.isReadableFile(atPath: databasePath) else { return nil }

        let tempDir = fm.temporaryDirectory.appendingPathComponent("aim-db-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        } catch {
            return nil
        }
        defer { try? fm.removeItem(at: tempDir) }

        let baseName = (databasePath as NSString).lastPathComponent
        let dst = tempDir.appendingPathComponent(baseName)
        do {
            try fm.copyItem(at: URL(fileURLWithPath: databasePath), to: dst)
            for suffix in ["-wal", "-shm"] {
                let srcExtra = databasePath + suffix
                if fm.isReadableFile(atPath: srcExtra) {
                    try? fm.copyItem(
                        at: URL(fileURLWithPath: srcExtra),
                        to: tempDir.appendingPathComponent(baseName + suffix)
                    )
                }
            }
        } catch {
            return nil
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(dst.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(db) }
        return body(db)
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
