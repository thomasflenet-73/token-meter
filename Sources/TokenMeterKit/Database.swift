import Foundation
import SQLite3

/// What the database remembers about one journal file.
struct JournalState: Sendable, Equatable {
    var id: Int64
    var session: String
    var isSubagent: Bool
    /// Bytes seen at the last read.
    var size: Int
    /// Where the next read starts: just after the last complete line.
    var position: Int
    var mtime: Double
    /// SHA-256 of the first `min(4096, position)` bytes.
    var headHash: Data
    /// SHA-256 of the `min(4096, position)` bytes before `position`.
    var tailHash: Data
    var absent: Bool
}

/// What one journal read hands to the database, in one transaction.
struct JournalWrite: Sendable {
    var path: String
    var session: String
    var folder: String
    var isSubagent: Bool
    /// The journal was rewritten: its first-read responses go away first.
    var replace: Bool
    /// The read started at byte 0 of a main journal: its first `cwd` sets the project.
    var setsProject: Bool
    var firstCwd: String?
    var size: Int
    var position: Int
    var mtime: Double
    var headHash: Data
    var tailHash: Data
    var responses: [Response]
}

/// Totals of one group of responses: same 15-minute slot, model, speed, geo and tier.
struct UsageGroup: Sendable {
    var slot: Int
    var model: String
    var isFast: Bool
    var geo: String?
    var longPrompt: Bool
    var responses: Int
    var tokens: TokenCounts
}

/// A `UsageGroup` that also knows its project (M2).
struct ProjectGroup: Sendable {
    var group: UsageGroup
    /// The session's project, nil when unknown.
    var project: String?
    /// Oldest and newest response of the group, seconds since 1970 (M3: a day's hours of activity).
    var first: Double = 0
    var last: Double = 0
}

struct DatabaseError: Error, CustomStringConvertible {
    var code: Int32
    var message: String
    var description: String { "SQLite \(code): \(message)" }
}

/// Token Meter's own SQLite database (system `SQLite3`, WAL, one writer).
/// One instance owns one connection and is the only code that touches it.
/// The engine makes a writer instance and a read-only instance, so reading
/// totals never waits for a write.
///
/// Tables: `journals` (files read and where), `sessions`, `responses` (raw
/// tokens, never a cost), `meta`. Schema version in `PRAGMA user_version`.
actor Database {
    static let schemaVersion: Int32 = 1
    /// A slot is 15 minutes: every real time zone offset is a multiple of it,
    /// so a slot never straddles midnight.
    static let slotSeconds = 900.0

    let url: URL
    let readOnly: Bool
    private var db: OpaquePointer?
    private var cache: [String: OpaquePointer] = [:]
    /// Tests only: the next `apply` calls fail just before COMMIT (rolled back).
    var failNextWrites = 0
    func failWrites(_ n: Int) { failNextWrites = n }
    private var groupsCache: (version: Int, groups: [UsageGroup])?
    private var projectGroupsCache: (version: Int, groups: [ProjectGroup], spans: [(project: String?, first: Double, last: Double)])?

    init(url: URL, readOnly: Bool) {
        self.url = url
        self.readOnly = readOnly
    }

    isolated deinit {
        for s in cache.values { sqlite3_finalize(s) }
        if let db { sqlite3_close_v2(db) }
    }

    // MARK: Opening

    /// Opens (and for the writer creates or migrates) the database.
    /// Returns false for a read-only open when there is nothing to read yet.
    @discardableResult
    func open() throws -> Bool {
        if db != nil { return true }
        let fm = FileManager.default
        if readOnly {
            guard fm.fileExists(atPath: url.path) else { return false }
        } else {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        var handle: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        let rc = sqlite3_open_v2(url.path, &handle, flags | SQLITE_OPEN_FULLMUTEX, nil)
        guard rc == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            if let handle { sqlite3_close_v2(handle) }
            throw DatabaseError(code: rc, message: message)
        }
        db = handle
        sqlite3_busy_timeout(handle, 10_000)
        do {
            if readOnly {
                guard try userVersion() == Self.schemaVersion else { close(); return false }
            } else {
                try exec("PRAGMA journal_mode=WAL")
                try exec("PRAGMA synchronous=NORMAL")
                try exec("PRAGMA temp_store=MEMORY")
                try exec("PRAGMA cache_size=-32000")
                try migrate()
            }
        } catch {
            close()
            throw error
        }
        return true
    }

    func close() {
        for s in cache.values { sqlite3_finalize(s) }
        cache = [:]
        if let db {
            if !readOnly { _ = sqlite3_exec(db, "PRAGMA wal_checkpoint(TRUNCATE)", nil, nil, nil) }
            sqlite3_close_v2(db)
        }
        db = nil
    }

    private func migrate() throws {
        let version = try userVersion()
        if version > Self.schemaVersion {
            throw DatabaseError(code: SQLITE_SCHEMA, message: "database from a newer Token Meter (schema \(version))")
        }
        if version < 1 {
            try exec("BEGIN IMMEDIATE")
            do {
                try exec("""
                CREATE TABLE IF NOT EXISTS journals(
                    id INTEGER PRIMARY KEY,
                    path TEXT NOT NULL UNIQUE,
                    session TEXT NOT NULL,
                    is_subagent INTEGER NOT NULL,
                    size INTEGER NOT NULL,
                    position INTEGER NOT NULL,
                    mtime REAL NOT NULL,
                    head_hash BLOB NOT NULL,
                    tail_hash BLOB NOT NULL,
                    absent INTEGER NOT NULL DEFAULT 0);
                CREATE TABLE IF NOT EXISTS sessions(
                    id TEXT PRIMARY KEY,
                    project TEXT,
                    folder TEXT,
                    first_ts REAL,
                    last_ts REAL);
                CREATE TABLE IF NOT EXISTS responses(
                    id INTEGER PRIMARY KEY,
                    key TEXT NOT NULL UNIQUE,
                    ts REAL NOT NULL,
                    slot INTEGER NOT NULL,
                    model TEXT NOT NULL,
                    session TEXT NOT NULL,
                    is_subagent INTEGER NOT NULL,
                    input INTEGER NOT NULL,
                    output INTEGER NOT NULL,
                    cache_write_5m INTEGER NOT NULL,
                    cache_write_1h INTEGER NOT NULL,
                    cache_read INTEGER NOT NULL,
                    web_searches INTEGER NOT NULL,
                    fast INTEGER NOT NULL,
                    geo TEXT,
                    stop_reason TEXT,
                    long_prompt INTEGER NOT NULL,
                    journal_id INTEGER NOT NULL);
                CREATE INDEX IF NOT EXISTS responses_journal ON responses(journal_id);
                CREATE INDEX IF NOT EXISTS responses_session ON responses(session);
                CREATE INDEX IF NOT EXISTS responses_totals ON responses(
                    slot, model, fast, geo, long_prompt, input, output, cache_write_5m, cache_write_1h, cache_read, web_searches);
                CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
                PRAGMA user_version = 1;
                """)
                try exec("COMMIT")
            } catch {
                _ = sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
                throw error
            }
        }
    }

    // MARK: Reads for the engine

    func journalStates() throws -> [String: JournalState] {
        let s = try statement("SELECT id,path,session,is_subagent,size,position,mtime,head_hash,tail_hash,absent FROM journals")
        defer { sqlite3_reset(s) }
        var result: [String: JournalState] = [:]
        while sqlite3_step(s) == SQLITE_ROW {
            result[text(s, 1)!] = JournalState(
                id: sqlite3_column_int64(s, 0), session: text(s, 2)!, isSubagent: sqlite3_column_int(s, 3) != 0,
                size: Int(sqlite3_column_int64(s, 4)), position: Int(sqlite3_column_int64(s, 5)),
                mtime: sqlite3_column_double(s, 6), headHash: blob(s, 7), tailHash: blob(s, 8),
                absent: sqlite3_column_int(s, 9) != 0)
        }
        return result
    }

    func meta(_ key: String) throws -> String? {
        let s = try statement("SELECT value FROM meta WHERE key=?")
        defer { sqlite3_reset(s) }
        bind(s, 1, key)
        return sqlite3_step(s) == SQLITE_ROW ? text(s, 0) : nil
    }

    func setMeta(_ key: String, _ value: String?) throws {
        if let value {
            let s = try statement("INSERT INTO meta(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value")
            defer { sqlite3_reset(s) }
            bind(s, 1, key); bind(s, 2, value)
            try stepDone(s)
        } else {
            let s = try statement("DELETE FROM meta WHERE key=?")
            defer { sqlite3_reset(s) }
            bind(s, 1, key)
            try stepDone(s)
        }
    }

    // MARK: Writes

    /// Writes what one session's journals gave, in one transaction: the
    /// responses (merged with `Dedup.merge` rules when the key exists), the
    /// journal positions and the session row. Returns responses written.
    @discardableResult
    func apply(_ writes: [JournalWrite]) throws -> Int {
        try exec("BEGIN IMMEDIATE")
        do {
            var count = 0
            for w in writes { count += try write(w) }
            if failNextWrites > 0 {
                failNextWrites -= 1
                throw DatabaseError(code: SQLITE_IOERR, message: "simulated write error")
            }
            try exec("COMMIT")
            return count
        } catch {
            _ = sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
            throw error
        }
    }

    private func write(_ w: JournalWrite) throws -> Int {
        // The journal row.
        let up = try statement("""
        INSERT INTO journals(path,session,is_subagent,size,position,mtime,head_hash,tail_hash,absent)
        VALUES(?,?,?,?,?,?,?,?,0)
        ON CONFLICT(path) DO UPDATE SET session=excluded.session, is_subagent=excluded.is_subagent,
            size=excluded.size, position=excluded.position, mtime=excluded.mtime,
            head_hash=excluded.head_hash, tail_hash=excluded.tail_hash, absent=0
        RETURNING id
        """)
        bind(up, 1, w.path); bind(up, 2, w.session); sqlite3_bind_int(up, 3, w.isSubagent ? 1 : 0)
        sqlite3_bind_int64(up, 4, Int64(w.size)); sqlite3_bind_int64(up, 5, Int64(w.position))
        sqlite3_bind_double(up, 6, w.mtime); bind(up, 7, w.headHash); bind(up, 8, w.tailHash)
        guard sqlite3_step(up) == SQLITE_ROW else { sqlite3_reset(up); throw lastError() }
        let journalID = sqlite3_column_int64(up, 0)
        sqlite3_reset(up)

        // A rewritten journal: its first-read responses are replaced.
        var touched: Set<String> = [w.session]
        if w.replace {
            let sel = try statement("SELECT DISTINCT session FROM responses WHERE journal_id=?")
            sqlite3_bind_int64(sel, 1, journalID)
            while sqlite3_step(sel) == SQLITE_ROW { touched.insert(text(sel, 0)!) }
            sqlite3_reset(sel)
            let del = try statement("DELETE FROM responses WHERE journal_id=?")
            sqlite3_bind_int64(del, 1, journalID)
            try stepDone(del)
        }

        // The session row.
        let ses = try statement("INSERT OR IGNORE INTO sessions(id,folder) VALUES(?,?)")
        bind(ses, 1, w.session); bind(ses, 2, w.folder)
        try stepDone(ses)
        if let cwd = w.firstCwd {
            let sql = w.setsProject ? "UPDATE sessions SET project=? WHERE id=?"
                : "UPDATE sessions SET project=COALESCE(project,?) WHERE id=?"
            let p = try statement(sql)
            bind(p, 1, cwd); bind(p, 2, w.session)
            try stepDone(p)
        }

        // The responses. On a key that exists, the same rule as `Dedup.merge`:
        // the preferred line (has a stop_reason, else more output) gives
        // tokens, stop_reason, speed, geo, model; the timestamp is the oldest;
        // session and journal stay those of the first line read.
        let ins = try statement("""
        INSERT INTO responses(key,ts,slot,model,session,is_subagent,input,output,cache_write_5m,cache_write_1h,
                              cache_read,web_searches,fast,geo,stop_reason,long_prompt,journal_id)
        VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        ON CONFLICT(key) DO UPDATE SET
            ts = MIN(ts, excluded.ts),
            slot = MIN(slot, excluded.slot),
            model = CASE WHEN \(Self.prefers) THEN excluded.model ELSE model END,
            input = CASE WHEN \(Self.prefers) THEN excluded.input ELSE input END,
            output = CASE WHEN \(Self.prefers) THEN excluded.output ELSE output END,
            cache_write_5m = CASE WHEN \(Self.prefers) THEN excluded.cache_write_5m ELSE cache_write_5m END,
            cache_write_1h = CASE WHEN \(Self.prefers) THEN excluded.cache_write_1h ELSE cache_write_1h END,
            cache_read = CASE WHEN \(Self.prefers) THEN excluded.cache_read ELSE cache_read END,
            web_searches = CASE WHEN \(Self.prefers) THEN excluded.web_searches ELSE web_searches END,
            fast = CASE WHEN \(Self.prefers) THEN excluded.fast ELSE fast END,
            geo = CASE WHEN \(Self.prefers) THEN excluded.geo ELSE geo END,
            long_prompt = CASE WHEN \(Self.prefers) THEN excluded.long_prompt ELSE long_prompt END,
            stop_reason = CASE WHEN \(Self.prefers) THEN excluded.stop_reason ELSE stop_reason END
        """)
        var count = 0
        for r in w.responses {
            sqlite3_reset(ins)
            bind(ins, 1, r.key)
            let seconds = r.timestamp.timeIntervalSince1970
            sqlite3_bind_double(ins, 2, seconds)
            sqlite3_bind_int64(ins, 3, Int64((seconds / Self.slotSeconds).rounded(.down)))
            bind(ins, 4, r.model); bind(ins, 5, r.sessionID)
            sqlite3_bind_int(ins, 6, r.isSubagent ? 1 : 0)
            sqlite3_bind_int64(ins, 7, Int64(r.tokens.input))
            sqlite3_bind_int64(ins, 8, Int64(r.tokens.output))
            sqlite3_bind_int64(ins, 9, Int64(r.tokens.cacheWrite5m))
            sqlite3_bind_int64(ins, 10, Int64(r.tokens.cacheWrite1h))
            sqlite3_bind_int64(ins, 11, Int64(r.tokens.cacheRead))
            sqlite3_bind_int64(ins, 12, Int64(r.tokens.webSearches))
            sqlite3_bind_int(ins, 13, r.isFast ? 1 : 0)
            bind(ins, 14, r.inferenceGeo)
            bind(ins, 15, r.stopReason)
            sqlite3_bind_int(ins, 16, r.tokens.promptLength > PriceTable.longPromptThreshold ? 1 : 0)
            sqlite3_bind_int64(ins, 17, journalID)
            guard sqlite3_step(ins) == SQLITE_DONE else { sqlite3_reset(ins); throw lastError() }
            count += 1
        }
        sqlite3_reset(ins)

        // First and last response of every session touched.
        let range = try statement("""
        UPDATE sessions SET first_ts=(SELECT MIN(ts) FROM responses WHERE session=sessions.id),
                            last_ts=(SELECT MAX(ts) FROM responses WHERE session=sessions.id)
        WHERE id=?
        """)
        for id in touched {
            bind(range, 1, id)
            try stepDone(range)
        }
        return count
    }

    /// The candidate (`excluded`) is preferred over the stored row.
    private static let prefers = """
    ((excluded.stop_reason IS NOT NULL) > (stop_reason IS NOT NULL)
     OR ((excluded.stop_reason IS NOT NULL) = (stop_reason IS NOT NULL) AND excluded.output > output))
    """

    /// Journals that were not found on disk: kept, marked absent. Their
    /// responses stay (S-009).
    func markAbsent(paths: [String]) throws {
        guard !paths.isEmpty else { return }
        try exec("BEGIN IMMEDIATE")
        do {
            let s = try statement("UPDATE journals SET absent=1 WHERE path=?")
            for p in paths { bind(s, 1, p); try stepDone(s) }
            try exec("COMMIT")
        } catch {
            _ = sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
            throw error
        }
    }

    // MARK: Totals

    /// Raw sums by 15-minute slot, model, speed, geo and tier. The engine
    /// turns slots into days (time zone) and groups into dollars (prices).
    /// Cached until another connection commits.
    func usageGroups() throws -> [UsageGroup] {
        let version = try dataVersion()
        if let c = groupsCache, c.version == version { return c.groups }
        let s = try statement("""
        SELECT slot, model, fast, geo, long_prompt, COUNT(*),
               SUM(input), SUM(output), SUM(cache_write_5m), SUM(cache_write_1h), SUM(cache_read), SUM(web_searches)
        FROM responses GROUP BY slot, model, fast, geo, long_prompt
        """)
        defer { sqlite3_reset(s) }
        var groups: [UsageGroup] = []
        while sqlite3_step(s) == SQLITE_ROW {
            groups.append(UsageGroup(
                slot: Int(sqlite3_column_int64(s, 0)), model: text(s, 1)!, isFast: sqlite3_column_int(s, 2) != 0,
                geo: text(s, 3), longPrompt: sqlite3_column_int(s, 4) != 0, responses: Int(sqlite3_column_int64(s, 5)),
                tokens: TokenCounts(input: Int(sqlite3_column_int64(s, 6)), output: Int(sqlite3_column_int64(s, 7)),
                                    cacheWrite5m: Int(sqlite3_column_int64(s, 8)), cacheWrite1h: Int(sqlite3_column_int64(s, 9)),
                                    cacheRead: Int(sqlite3_column_int64(s, 10)), webSearches: Int(sqlite3_column_int64(s, 11)))))
        }
        groupsCache = (version, groups)
        return groups
    }

    /// The same sums as `usageGroups`, split by project too, and the first
    /// and last response of every session that has one (M2). Cached until
    /// another connection commits.
    func projectGroups() throws -> (groups: [ProjectGroup], spans: [(project: String?, first: Double, last: Double)]) {
        let version = try dataVersion()
        if let c = projectGroupsCache, c.version == version { return (c.groups, c.spans) }
        let s = try statement("""
        SELECT r.slot, r.model, r.fast, r.geo, r.long_prompt, s.project, COUNT(*),
               SUM(r.input), SUM(r.output), SUM(r.cache_write_5m), SUM(r.cache_write_1h), SUM(r.cache_read), SUM(r.web_searches),
               MIN(r.ts), MAX(r.ts)
        FROM responses r LEFT JOIN sessions s ON s.id = r.session
        GROUP BY r.slot, r.model, r.fast, r.geo, r.long_prompt, s.project
        """)
        var groups: [ProjectGroup] = []
        while sqlite3_step(s) == SQLITE_ROW {
            groups.append(ProjectGroup(group: UsageGroup(
                slot: Int(sqlite3_column_int64(s, 0)), model: text(s, 1)!, isFast: sqlite3_column_int(s, 2) != 0,
                geo: text(s, 3), longPrompt: sqlite3_column_int(s, 4) != 0, responses: Int(sqlite3_column_int64(s, 6)),
                tokens: TokenCounts(input: Int(sqlite3_column_int64(s, 7)), output: Int(sqlite3_column_int64(s, 8)),
                                    cacheWrite5m: Int(sqlite3_column_int64(s, 9)), cacheWrite1h: Int(sqlite3_column_int64(s, 10)),
                                    cacheRead: Int(sqlite3_column_int64(s, 11)), webSearches: Int(sqlite3_column_int64(s, 12)))),
                project: text(s, 5), first: sqlite3_column_double(s, 13), last: sqlite3_column_double(s, 14)))
        }
        sqlite3_reset(s)
        let t = try statement("SELECT project, first_ts, last_ts FROM sessions WHERE last_ts IS NOT NULL AND first_ts IS NOT NULL")
        var spans: [(project: String?, first: Double, last: Double)] = []
        while sqlite3_step(t) == SQLITE_ROW {
            spans.append((text(t, 0), sqlite3_column_double(t, 1), sqlite3_column_double(t, 2)))
        }
        sqlite3_reset(t)
        projectGroupsCache = (version, groups, spans)
        return (groups, spans)
    }

    /// Sums of the responses at or after `since` (seconds since 1970), by
    /// model, speed, geo and tier (`slot` is 0). For the 24 last hours of Vue d'ensemble.
    func groups(since: Double) throws -> [UsageGroup] {
        let s = try statement("""
        SELECT model, fast, geo, long_prompt, COUNT(*),
               SUM(input), SUM(output), SUM(cache_write_5m), SUM(cache_write_1h), SUM(cache_read), SUM(web_searches)
        FROM responses WHERE ts >= ? GROUP BY model, fast, geo, long_prompt
        """)
        defer { sqlite3_reset(s) }
        sqlite3_bind_double(s, 1, since)
        var groups: [UsageGroup] = []
        while sqlite3_step(s) == SQLITE_ROW {
            groups.append(UsageGroup(
                slot: 0, model: text(s, 0)!, isFast: sqlite3_column_int(s, 1) != 0,
                geo: text(s, 2), longPrompt: sqlite3_column_int(s, 3) != 0, responses: Int(sqlite3_column_int64(s, 4)),
                tokens: TokenCounts(input: Int(sqlite3_column_int64(s, 5)), output: Int(sqlite3_column_int64(s, 6)),
                                    cacheWrite5m: Int(sqlite3_column_int64(s, 7)), cacheWrite1h: Int(sqlite3_column_int64(s, 8)),
                                    cacheRead: Int(sqlite3_column_int64(s, 9)), webSearches: Int(sqlite3_column_int64(s, 10)))))
        }
        return groups
    }

    private func dataVersion() throws -> Int {
        let s = try statement("PRAGMA data_version")
        defer { sqlite3_reset(s) }
        return sqlite3_step(s) == SQLITE_ROW ? Int(sqlite3_column_int64(s, 0)) : 0
    }

    // MARK: Inspection (tests and diagnostics)

    func scalar(_ sql: String) throws -> Int64 {
        let s = try statement(sql)
        defer { sqlite3_reset(s) }
        return sqlite3_step(s) == SQLITE_ROW ? sqlite3_column_int64(s, 0) : 0
    }

    func fileSizeOnDisk() -> Int {
        var total = 0
        for suffix in ["", "-wal", "-shm"] {
            let a = try? FileManager.default.attributesOfItem(atPath: url.path + suffix)
            total += (a?[.size] as? Int) ?? 0
        }
        return total
    }

    /// Every stored response, as `Response` (cwd is not stored).
    func allResponses() throws -> [Response] {
        let s = try statement("""
        SELECT key,ts,model,session,is_subagent,input,output,cache_write_5m,cache_write_1h,cache_read,web_searches,fast,geo,stop_reason
        FROM responses
        """)
        defer { sqlite3_reset(s) }
        var out: [Response] = []
        while sqlite3_step(s) == SQLITE_ROW {
            out.append(Response(
                key: text(s, 0)!, timestamp: Date(timeIntervalSince1970: sqlite3_column_double(s, 1)), model: text(s, 2)!,
                sessionID: text(s, 3)!, isSubagent: sqlite3_column_int(s, 4) != 0, cwd: nil,
                tokens: TokenCounts(input: Int(sqlite3_column_int64(s, 5)), output: Int(sqlite3_column_int64(s, 6)),
                                    cacheWrite5m: Int(sqlite3_column_int64(s, 7)), cacheWrite1h: Int(sqlite3_column_int64(s, 8)),
                                    cacheRead: Int(sqlite3_column_int64(s, 9)), webSearches: Int(sqlite3_column_int64(s, 10))),
                isFast: sqlite3_column_int(s, 11) != 0, inferenceGeo: text(s, 12), stopReason: text(s, 13)))
        }
        return out
    }

    /// Sessions with their project: (id, project).
    func sessionProjects() throws -> [String: String?] {
        let s = try statement("SELECT id, project FROM sessions")
        defer { sqlite3_reset(s) }
        var out: [String: String?] = [:]
        while sqlite3_step(s) == SQLITE_ROW { out[text(s, 0)!] = text(s, 1) }
        return out
    }

    func userVersionValue() throws -> Int32 { try userVersion() }

    func pragmaText(_ name: String) throws -> String {
        let s = try statement("PRAGMA \(name)")
        defer { sqlite3_reset(s) }
        return sqlite3_step(s) == SQLITE_ROW ? (text(s, 0) ?? "") : ""
    }

    // MARK: SQLite helpers

    private func userVersion() throws -> Int32 {
        let s = try statement("PRAGMA user_version")
        defer { sqlite3_reset(s) }
        return sqlite3_step(s) == SQLITE_ROW ? sqlite3_column_int(s, 0) : 0
    }

    private func exec(_ sql: String) throws {
        guard let db else { throw DatabaseError(code: SQLITE_MISUSE, message: "closed") }
        var err: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &err)
        if rc != SQLITE_OK {
            let message = err.map { String(cString: $0) } ?? "error"
            sqlite3_free(err)
            throw DatabaseError(code: rc, message: message)
        }
    }

    private func statement(_ sql: String) throws -> OpaquePointer {
        if let s = cache[sql] { sqlite3_reset(s); return s }
        guard let db else { throw DatabaseError(code: SQLITE_MISUSE, message: "closed") }
        var s: OpaquePointer?
        guard sqlite3_prepare_v3(db, sql, -1, UInt32(SQLITE_PREPARE_PERSISTENT), &s, nil) == SQLITE_OK, let s else {
            throw lastError()
        }
        cache[sql] = s
        return s
    }

    private func stepDone(_ s: OpaquePointer) throws {
        let rc = sqlite3_step(s)
        sqlite3_reset(s)
        if rc != SQLITE_DONE { throw lastError(rc) }
    }

    private func lastError(_ code: Int32? = nil) -> DatabaseError {
        DatabaseError(code: code ?? (db.map { sqlite3_errcode($0) } ?? SQLITE_ERROR),
                      message: db.map { String(cString: sqlite3_errmsg($0)) } ?? "closed")
    }

    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func bind(_ s: OpaquePointer, _ i: Int32, _ value: String?) {
        if let value { sqlite3_bind_text(s, i, value, -1, transient) } else { sqlite3_bind_null(s, i) }
    }

    private func bind(_ s: OpaquePointer, _ i: Int32, _ value: Data) {
        _ = value.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                sqlite3_bind_blob(s, i, base, Int32(raw.count), transient)
            } else {
                sqlite3_bind_zeroblob(s, i, 0)
            }
        }
    }

    private func text(_ s: OpaquePointer, _ i: Int32) -> String? {
        sqlite3_column_text(s, i).map { String(cString: $0) }
    }

    private func blob(_ s: OpaquePointer, _ i: Int32) -> Data {
        let n = Int(sqlite3_column_bytes(s, i))
        guard n > 0, let p = sqlite3_column_blob(s, i) else { return Data() }
        return Data(bytes: p, count: n)
    }
}
