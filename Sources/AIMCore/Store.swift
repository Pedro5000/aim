import Foundation
import SQLite3

public protocol AIMStoring: Sendable {
    func loadSettings() throws -> AppSettings
    func saveSettings(_ settings: AppSettings) throws
    func insertSnapshots(_ snapshots: [AccountSnapshot]) throws
    func samples(since: Date) throws -> [UsageSample]
    func latestSnapshots(since: Date) throws -> [AccountSnapshot]
    func loadTasks() throws -> [ManualTask]
    func upsertTask(_ task: ManualTask) throws
    func deleteTask(id: String) throws
    func loadPlatformCache() throws -> [String: CachedPlatformBilling]
    func savePlatformCache(_ cache: [String: CachedPlatformBilling]) throws
    func loadAutopilotRuns() throws -> [AutopilotRunRecord]
    func saveAutopilotRuns(_ runs: [AutopilotRunRecord]) throws
    func prune(before: Date) throws
}

public final class MemoryStore: AIMStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var settings = AppSettings.default
    private var rows: [String: (snapshot: AccountSnapshot, window: QuotaWindow)] = [:]
    private var tasks: [ManualTask] = []
    private var platformCache: [String: CachedPlatformBilling] = [:]
    private var autopilotRuns: [AutopilotRunRecord] = []

    public init() {}

    public func loadSettings() throws -> AppSettings {
        lock.lock(); defer { lock.unlock() }
        return settings
    }

    public func saveSettings(_ settings: AppSettings) throws {
        lock.lock(); defer { lock.unlock() }
        self.settings = settings
    }

    public func insertSnapshots(_ snapshots: [AccountSnapshot]) throws {
        lock.lock(); defer { lock.unlock() }
        for snap in snapshots {
            let ts = Int(snap.capturedAt.timeIntervalSince1970)
            for raw in snap.windows {
                let win = QuotaMath.normalize(raw)
                let key = "\(snap.accountID)|\(win.kind.rawValue)|\(win.label)|\(ts)"
                rows[key] = (snap, win)
            }
        }
    }

    public func samples(since: Date) throws -> [UsageSample] {
        lock.lock(); defer { lock.unlock() }
        return rows.values
            .filter { $0.snapshot.capturedAt >= since }
            .compactMap { entry -> UsageSample? in
                guard let used = entry.window.usedPercent else { return nil }
                return UsageSample(
                    accountID: entry.snapshot.accountID,
                    windowKind: entry.window.kind,
                    label: entry.window.label,
                    capturedAt: entry.snapshot.capturedAt,
                    usedPercent: used,
                    usedAmount: entry.window.usedAmount,
                    resetsAt: entry.window.resetsAt
                )
            }
            .sorted { $0.capturedAt < $1.capturedAt }
    }

    public func latestSnapshots(since: Date) throws -> [AccountSnapshot] {
        lock.lock(); defer { lock.unlock() }
        let recent = rows.values.filter { $0.snapshot.capturedAt >= since }
        var latestByAccount: [String: Date] = [:]
        for entry in recent {
            if let existing = latestByAccount[entry.snapshot.accountID] {
                if entry.snapshot.capturedAt > existing { latestByAccount[entry.snapshot.accountID] = entry.snapshot.capturedAt }
            } else {
                latestByAccount[entry.snapshot.accountID] = entry.snapshot.capturedAt
            }
        }
        var grouped: [String: AccountSnapshot] = [:]
        for entry in recent {
            guard let maxDate = latestByAccount[entry.snapshot.accountID],
                  abs(entry.snapshot.capturedAt.timeIntervalSince(maxDate)) <= 1 else { continue }
            if var existing = grouped[entry.snapshot.accountID] {
                existing.windows.append(entry.window)
                grouped[entry.snapshot.accountID] = existing
            } else {
                var snap = entry.snapshot
                snap.windows = [entry.window]
                grouped[entry.snapshot.accountID] = snap
            }
        }
        return Array(grouped.values)
    }

    public func loadTasks() throws -> [ManualTask] {
        lock.lock(); defer { lock.unlock() }
        return tasks.sorted { $0.createdAt < $1.createdAt }
    }

    public func upsertTask(_ task: ManualTask) throws {
        lock.lock(); defer { lock.unlock() }
        if let idx = tasks.firstIndex(where: { $0.id == task.id }) { tasks[idx] = task } else { tasks.append(task) }
    }

    public func deleteTask(id: String) throws {
        lock.lock(); defer { lock.unlock() }
        tasks.removeAll { $0.id == id }
    }

    public func loadPlatformCache() throws -> [String: CachedPlatformBilling] {
        lock.lock(); defer { lock.unlock() }
        return platformCache
    }

    public func savePlatformCache(_ cache: [String: CachedPlatformBilling]) throws {
        lock.lock(); defer { lock.unlock() }
        platformCache = cache
    }

    public func loadAutopilotRuns() throws -> [AutopilotRunRecord] {
        lock.lock(); defer { lock.unlock() }
        return autopilotRuns.sorted { $0.launchedAt > $1.launchedAt }
    }

    public func saveAutopilotRuns(_ runs: [AutopilotRunRecord]) throws {
        lock.lock(); defer { lock.unlock() }
        autopilotRuns = Array(runs.sorted { $0.launchedAt > $1.launchedAt }.prefix(50))
    }

    public func prune(before: Date) throws {
        lock.lock(); defer { lock.unlock() }
        rows = rows.filter { $0.value.snapshot.capturedAt >= before }
    }
}

public final class SQLiteStore: AIMStoring, @unchecked Sendable {
    private static let schemaVersion: Int32 = 3
    private let queue = DispatchQueue(label: "com.aim.sqlite")
    private var db: OpaquePointer?

    public init(path: String) throws {
        let directory = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory)

        var handle: OpaquePointer?
        if sqlite3_open(path, &handle) != SQLITE_OK {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "ouverture SQLite impossible"
            if let handle { sqlite3_close(handle) }
            throw AIMError.sqlite(msg)
        }
        db = handle
        sqlite3_busy_timeout(handle, 3000)
        try exec("PRAGMA journal_mode=WAL;")
        try exec("PRAGMA foreign_keys=ON;")
        try migrate()
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    public func loadSettings() throws -> AppSettings {
        try queue.sync {
            let sql = "SELECT value FROM meta WHERE key = 'settings_v3' LIMIT 1;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw AIMError.sqlite(errmsg())
            }
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW, let cStr = sqlite3_column_text(stmt, 0),
                  let data = String(cString: cStr).data(using: .utf8) else {
                return .default
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return (try? decoder.decode(AppSettings.self, from: data)) ?? .default
        }
    }

    public func saveSettings(_ settings: AppSettings) throws {
        try queue.sync {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(settings)
            guard let json = String(data: data, encoding: .utf8) else {
                throw AIMError.sqlite("Encodage réglages impossible.")
            }
            try execSingleText(
                "INSERT INTO meta(key, value) VALUES('settings_v3', ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value;",
                value: json
            )
            try? exec("PRAGMA wal_checkpoint(TRUNCATE);")
        }
    }

    public func insertSnapshots(_ snapshots: [AccountSnapshot]) throws {
        try queue.sync {
            try exec("BEGIN IMMEDIATE;")
            do {
                for snap in snapshots {
                    for raw in snap.windows {
                        try upsertRow(snapshot: snap, window: QuotaMath.normalize(raw))
                    }
                }
                try exec("COMMIT;")
            } catch {
                try? exec("ROLLBACK;")
                throw error
            }
        }
    }

    public func samples(since: Date) throws -> [UsageSample] {
        try queue.sync {
            let sql = """
            SELECT account_id, window_kind, label, captured_at, used_percent, used_amount, resets_at
            FROM snapshots
            WHERE captured_at >= ? AND used_percent IS NOT NULL
            ORDER BY captured_at ASC;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw AIMError.sqlite(errmsg())
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, Int64(since.timeIntervalSince1970))
            var out: [UsageSample] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(UsageSample(
                    accountID: text(stmt, 0),
                    windowKind: WindowKind(rawValue: text(stmt, 1)) ?? .other,
                    label: text(stmt, 2),
                    capturedAt: Date(timeIntervalSince1970: Double(sqlite3_column_int64(stmt, 3))),
                    usedPercent: sqlite3_column_double(stmt, 4),
                    usedAmount: optionalDouble(stmt, 5),
                    resetsAt: optionalDate(stmt, 6)
                ))
            }
            return out
        }
    }

    public func latestSnapshots(since: Date) throws -> [AccountSnapshot] {
        try queue.sync {
            let sql = """
            SELECT s.account_id, s.provider, s.display_name, s.window_kind, s.label, s.captured_at,
                   s.used_percent, s.remaining_percent, s.used_amount, s.limit_amount, s.unit,
                   s.resets_at, s.valid_until, s.window_seconds, s.balance, s.detail, s.source,
                   s.plan_label, s.note, s.email, s.launch_cli, s.launch_url
            FROM snapshots s
            INNER JOIN (
                SELECT account_id, MAX(captured_at) AS max_ts
                FROM snapshots
                WHERE captured_at >= ?
                GROUP BY account_id
            ) latest ON s.account_id = latest.account_id AND s.captured_at = latest.max_ts
            ORDER BY s.account_id ASC;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw AIMError.sqlite(errmsg())
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, Int64(since.timeIntervalSince1970))

            var grouped: [String: AccountSnapshot] = [:]
            while sqlite3_step(stmt) == SQLITE_ROW {
                let accountID = text(stmt, 0)
                let window = QuotaWindow(
                    kind: WindowKind(rawValue: text(stmt, 3)) ?? .other,
                    label: text(stmt, 4),
                    usedPercent: optionalDouble(stmt, 6),
                    remainingPercent: optionalDouble(stmt, 7),
                    usedAmount: optionalDouble(stmt, 8),
                    limitAmount: optionalDouble(stmt, 9),
                    unit: optionalText(stmt, 10),
                    resetsAt: optionalDate(stmt, 11),
                    validUntil: optionalDate(stmt, 12),
                    windowSeconds: optionalDouble(stmt, 13),
                    balance: optionalDouble(stmt, 14),
                    detail: optionalText(stmt, 15)
                )
                if var existing = grouped[accountID] {
                    existing.windows.append(window)
                    grouped[accountID] = existing
                } else {
                    grouped[accountID] = AccountSnapshot(
                        accountID: accountID,
                        provider: ProviderKind(rawValue: text(stmt, 1)) ?? .custom,
                        displayName: text(stmt, 2),
                        capturedAt: Date(timeIntervalSince1970: Double(sqlite3_column_int64(stmt, 5))),
                        source: text(stmt, 16),
                        windows: [window],
                        planLabel: optionalText(stmt, 17),
                        accountEmail: optionalText(stmt, 19),
                        note: optionalText(stmt, 18),
                        launchCLI: optionalText(stmt, 20),
                        launchURL: optionalText(stmt, 21)
                    )
                }
            }
            return Array(grouped.values)
        }
    }

    public func loadTasks() throws -> [ManualTask] {
        try queue.sync {
            let sql = "SELECT json FROM tasks ORDER BY created_at ASC;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw AIMError.sqlite(errmsg()) }
            defer { sqlite3_finalize(stmt) }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            var out: [ManualTask] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let cStr = sqlite3_column_text(stmt, 0),
                      let data = String(cString: cStr).data(using: .utf8),
                      let task = try? decoder.decode(ManualTask.self, from: data) else { continue }
                out.append(task)
            }
            return out
        }
    }

    public func upsertTask(_ task: ManualTask) throws {
        try queue.sync {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(task)
            guard let json = String(data: data, encoding: .utf8) else { throw AIMError.sqlite("Encodage tâche impossible.") }
            let sql = """
            INSERT INTO tasks(id, created_at, json) VALUES(?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET json = excluded.json;
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw AIMError.sqlite(errmsg()) }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, task.id)
            sqlite3_bind_double(stmt, 2, task.createdAt.timeIntervalSince1970)
            bindText(stmt, 3, json)
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw AIMError.sqlite(errmsg()) }
        }
    }

    public func deleteTask(id: String) throws {
        try queue.sync {
            let sql = "DELETE FROM tasks WHERE id = ?;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw AIMError.sqlite(errmsg()) }
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, 1, id)
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw AIMError.sqlite(errmsg()) }
        }
    }

    public func loadPlatformCache() throws -> [String: CachedPlatformBilling] {
        try queue.sync {
            let sql = "SELECT value FROM meta WHERE key = 'platform_billing_cache_v1' LIMIT 1;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw AIMError.sqlite(errmsg())
            }
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW, let cStr = sqlite3_column_text(stmt, 0),
                  let data = String(cString: cStr).data(using: .utf8) else {
                return [:]
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return (try? decoder.decode([String: CachedPlatformBilling].self, from: data)) ?? [:]
        }
    }

    public func savePlatformCache(_ cache: [String: CachedPlatformBilling]) throws {
        try queue.sync {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(cache)
            guard let json = String(data: data, encoding: .utf8) else {
                throw AIMError.sqlite("Encodage cache plateforme impossible.")
            }
            try execSingleText(
                "INSERT INTO meta(key, value) VALUES('platform_billing_cache_v1', ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value;",
                value: json
            )
            try? exec("PRAGMA wal_checkpoint(TRUNCATE);")
        }
    }

    public func loadAutopilotRuns() throws -> [AutopilotRunRecord] {
        try queue.sync {
            let sql = "SELECT value FROM meta WHERE key = 'autopilot_runs_v1' LIMIT 1;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw AIMError.sqlite(errmsg())
            }
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW, let cStr = sqlite3_column_text(stmt, 0),
                  let data = String(cString: cStr).data(using: .utf8) else {
                return []
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return ((try? decoder.decode([AutopilotRunRecord].self, from: data)) ?? [])
                .sorted { $0.launchedAt > $1.launchedAt }
        }
    }

    public func saveAutopilotRuns(_ runs: [AutopilotRunRecord]) throws {
        try queue.sync {
            let trimmed = Array(runs.sorted { $0.launchedAt > $1.launchedAt }.prefix(50))
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(trimmed)
            guard let json = String(data: data, encoding: .utf8) else {
                throw AIMError.sqlite("Encodage historique auto-pilote impossible.")
            }
            try execSingleText(
                "INSERT INTO meta(key, value) VALUES('autopilot_runs_v1', ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value;",
                value: json
            )
            try? exec("PRAGMA wal_checkpoint(TRUNCATE);")
        }
    }

    public func prune(before: Date) throws {
        try queue.sync {
            let sql = "DELETE FROM snapshots WHERE captured_at < ?;"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw AIMError.sqlite(errmsg()) }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, Int64(before.timeIntervalSince1970))
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw AIMError.sqlite(errmsg()) }
        }
    }

    // MARK: - Migration

    private func migrate() throws {
        let currentVersion = readUserVersion()
        try exec("CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);")
        try exec("CREATE TABLE IF NOT EXISTS tasks (id TEXT PRIMARY KEY, created_at REAL NOT NULL, json TEXT NOT NULL);")

        if currentVersion < Self.schemaVersion {
            try exec("DROP TABLE IF EXISTS snapshots;")
            try exec("""
            CREATE TABLE snapshots (
                account_id TEXT NOT NULL,
                provider TEXT NOT NULL,
                display_name TEXT NOT NULL,
                window_kind TEXT NOT NULL,
                label TEXT NOT NULL,
                captured_at INTEGER NOT NULL,
                used_percent REAL,
                remaining_percent REAL,
                used_amount REAL,
                limit_amount REAL,
                unit TEXT,
                resets_at REAL,
                valid_until REAL,
                window_seconds REAL,
                balance REAL,
                detail TEXT,
                source TEXT NOT NULL,
                plan_label TEXT,
                note TEXT,
                email TEXT,
                launch_cli TEXT,
                launch_url TEXT,
                PRIMARY KEY (account_id, window_kind, label, captured_at)
            );
            """)
            try exec("CREATE INDEX IF NOT EXISTS idx_snapshots_captured ON snapshots(captured_at);")
            try exec("PRAGMA user_version = \(Self.schemaVersion);")
        }
    }

    private func readUserVersion() -> Int32 {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA user_version;", -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return sqlite3_column_int(stmt, 0)
    }

    private func upsertRow(snapshot: AccountSnapshot, window: QuotaWindow) throws {
        let sql = """
        INSERT OR REPLACE INTO snapshots(
            account_id, provider, display_name, window_kind, label, captured_at,
            used_percent, remaining_percent, used_amount, limit_amount, unit,
            resets_at, valid_until, window_seconds, balance, detail, source,
            plan_label, note, email, launch_cli, launch_url
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw AIMError.sqlite(errmsg()) }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, snapshot.accountID)
        bindText(stmt, 2, snapshot.provider.rawValue)
        bindText(stmt, 3, snapshot.displayName)
        bindText(stmt, 4, window.kind.rawValue)
        bindText(stmt, 5, window.label)
        sqlite3_bind_int64(stmt, 6, Int64(snapshot.capturedAt.timeIntervalSince1970))
        bindOptionalDouble(stmt, 7, window.usedPercent)
        bindOptionalDouble(stmt, 8, window.remainingPercent)
        bindOptionalDouble(stmt, 9, window.usedAmount)
        bindOptionalDouble(stmt, 10, window.limitAmount)
        bindOptionalText(stmt, 11, window.unit)
        bindOptionalDate(stmt, 12, window.resetsAt)
        bindOptionalDate(stmt, 13, window.validUntil)
        bindOptionalDouble(stmt, 14, window.windowSeconds)
        bindOptionalDouble(stmt, 15, window.balance)
        bindOptionalText(stmt, 16, window.detail)
        bindText(stmt, 17, snapshot.source)
        bindOptionalText(stmt, 18, snapshot.planLabel)
        bindOptionalText(stmt, 19, snapshot.note)
        bindOptionalText(stmt, 20, snapshot.accountEmail)
        bindOptionalText(stmt, 21, snapshot.launchCLI)
        bindOptionalText(stmt, 22, snapshot.launchURL)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw AIMError.sqlite(errmsg()) }
    }

    private func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? errmsg()
            sqlite3_free(err)
            throw AIMError.sqlite(msg)
        }
    }

    private func execSingleText(_ sql: String, value: String) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw AIMError.sqlite(errmsg()) }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, value)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw AIMError.sqlite(errmsg()) }
    }

    private func errmsg() -> String {
        guard let db else { return "SQLite fermé" }
        return String(cString: sqlite3_errmsg(db))
    }

    private func bindText(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String) {
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        _ = value.withCString { sqlite3_bind_text(stmt, idx, $0, -1, transient) }
    }

    private func bindOptionalText(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String?) {
        if let value { bindText(stmt, idx, value) } else { sqlite3_bind_null(stmt, idx) }
    }

    private func bindOptionalDouble(_ stmt: OpaquePointer?, _ idx: Int32, _ value: Double?) {
        if let value { sqlite3_bind_double(stmt, idx, value) } else { sqlite3_bind_null(stmt, idx) }
    }

    private func bindOptionalDate(_ stmt: OpaquePointer?, _ idx: Int32, _ value: Date?) {
        if let value { sqlite3_bind_double(stmt, idx, value.timeIntervalSince1970) } else { sqlite3_bind_null(stmt, idx) }
    }

    private func text(_ stmt: OpaquePointer?, _ idx: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: c)
    }

    private func optionalText(_ stmt: OpaquePointer?, _ idx: Int32) -> String? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL else { return nil }
        let s = text(stmt, idx)
        return s.isEmpty ? nil : s
    }

    private func optionalDouble(_ stmt: OpaquePointer?, _ idx: Int32) -> Double? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, idx)
    }

    private func optionalDate(_ stmt: OpaquePointer?, _ idx: Int32) -> Date? {
        optionalDouble(stmt, idx).map { Date(timeIntervalSince1970: $0) }
    }
}
