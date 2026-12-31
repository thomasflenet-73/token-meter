import Foundation
import SQLite3

/// What the database remembers about one file of an agent.
struct JournalState: Sendable, Equatable {
    var id: Int64
    var agent: AgentID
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
    /// What a reader of another form keeps between reads (`AgentReader`).
    var cursor: String?
    /// The reader version that last read it (ticket 09 reads again what an older one read).
    var readerVersion: Int
    var absent: Bool
}

/// What one read of a file hands to the database, in one transaction.
struct JournalWrite: Sendable {
    var agent: AgentID
    var readerVersion: Int
    /// Absolute path.
    var path: String
    var session: String
    var folder: String
    var isSubagent: Bool
    /// The file was rewritten: what its previous read gave goes away first
    /// (a response another file also gave stays).
    var replace: Bool
    /// The read started at byte 0 of a main journal: its first `cwd` sets the project.
    var setsProject: Bool
    var firstCwd: String?
    var size: Int
    var position: Int
    var mtime: Double
    var headHash: Data
    var tailHash: Data
    var cursor: String?
    var responses: [ReadResponse]
    /// The lines that only repeat a response: kept in `lines`, nothing else.
    var repeats: [RepeatedLine] = []
    var unrecognized: [UnrecognizedLine] = []
    /// The file is one session, `session` (a journal). False for a source
    /// that holds several (an agent's database): only the sessions its
    /// responses name get a row.
    var isOneSession = true
    /// What the file says about its session as a whole, when it knows
    /// (format 4): `.incomplete` for a Codex session with no token reading,
    /// which then shows as incomplete, never at zero. nil: as its responses say.
    var sessionPrecision: Precision? = nil
    /// The reader can tell (Codex): `sessionPrecision` is written, nil included.
    var knowsSessionPrecision = false
}

/// Totals of one group of responses: same 15-minute slot, provider, model,
/// mode, geo and price tier. Responses with web searches make their own
/// group: when that search has no price, only their cost is unknown.
struct UsageGroup: Sendable {
    var slot: Int
    var provider: String? = nil
    var model: String
    var mode: String?
    var geo: String?
    var longPrompt: Bool
    var responses: Int
    var tokens: TokenCounts
    /// The agent of these responses (ticket 08): the filter and the Agents page.
    var agent: AgentID = .claudeCode

    /// The start of the group's slot: the moment its price is taken from.
    var date: Date { Date(timeIntervalSince1970: Double(slot) * Database.slotSeconds) }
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

/// A session's project, span and agent (M2, ticket 08).
struct SessionSpanRow: Sendable {
    var project: String?
    var first: Double
    var last: Double
    var agent: AgentID
}

/// One agent in the database.
struct AgentRow: Sendable, Equatable {
    var id: AgentID
    var enabled: Bool
    var responses: Int
    var unrecognized: Int
    var lastUnrecognized: Double?
    /// Sessions marked incomplete (format 4).
    var incompleteSessions: Int = 0
    /// Sessions the agent has, with or without responses.
    var sessions: Int = 0
    /// Newest change of its journals still on disk, seconds since 1970.
    var lastJournalChange: Double? = nil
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
/// Format 3 (ticket 04): format 2, decided once for every agent (ticket 02),
/// plus `imports`, `machines` and `responses.import_id`. Schema version in
/// `PRAGMA user_version`; `migrations` takes a database from one format to
/// the next, after a copy in `Backups/` (`<name>-before-format<n>.sqlite`). Only numbers, dates, model ids, project paths and
/// identifiers go in, never a word of a conversation.
/// - `responses`: one row per response, raw tokens, never a cost. Agent,
///   machine, provider, model, mode, geo, reasoning (shown, never added),
///   the cost the agent announces, the precision, the reader version.
///   The price tier is not stored: `tm_long_prompt()` decides it when totals
///   are asked, so a new threshold or price applies to the past too.
/// - `lines`: every line (or row, or reading) that gave a response. A
///   response with more than one line had duplicates set aside (ticket 12);
///   a rewritten file takes away only the responses no other file still gives.
/// - `journals`: every file read and where the next read starts; `cursor`
///   for the forms that are not growing logs. Kept, marked absent, when the
///   file goes away: its responses stay.
/// - `sessions`: per agent, the project (first `cwd`) and the span.
/// - `unrecognized`: lines with tokens the reader did not understand. Only
///   those of journals still on disk are counted: a journal that Codex
///   replaced by its compressed copy would count them twice.
/// - `agents`: which agents are cut (not read, not counted, history kept).
/// - `meta`: key and value.
/// - `imports` (format 3): every import of another app's history (Compteur),
///   with what it read and added. An imported response points to it
///   (`responses.import_id`); it has no line, and a rewritten journal that
///   also gave it never takes it away.
/// - `machines` (format 3): the name of every machine other than this Mac
///   (`serveur`, « Serveur », for the server Compteur copied). Ticket 21 adds the rest.
/// - `sessions.precision` (format 4): what a reader says of a session as a
///   whole, NULL when its responses say it. `incomplete`: a Codex session
///   with no token reading (ticket 06), shown as incomplete, never at zero.
actor Database {
    static let schemaVersion: Int32 = 4
    /// A slot is 15 minutes: every real time zone offset is a multiple of it,
    /// so a slot never straddles midnight.
    static let slotSeconds = 900.0

    let url: URL
    let readOnly: Bool
    /// Decides the price tier of a response from its model, prompt length and moment (seconds since 1970).
    private let longPrompt: @Sendable (String, Int, Double) -> Bool
    /// Changes when the price table changes: cached totals are then made again.
    private let priceVersion: @Sendable () -> Int
    private var db: OpaquePointer?
    private var cache: [String: OpaquePointer] = [:]
    /// Tests only: the next `apply` calls fail just before COMMIT (rolled back).
    var failNextWrites = 0
    func failWrites(_ n: Int) { failNextWrites = n }
    /// Tests only: after `n` more `apply` calls that succeed, the next one fails (a cut in the middle of a pass).
    var writesBeforeFailure: Int?
    func failWrites(after n: Int) { writesBeforeFailure = n }
    private var groupsCache: (version: CacheVersion, groups: [UsageGroup])?
    private var projectGroupsCache: (version: CacheVersion, groups: [ProjectGroup], spans: [SessionSpanRow])?
    /// The data and the prices a cached total was made with.
    struct CacheVersion: Equatable { var data: Int; var prices: Int }

    /// The format `open` brings the database to: `schemaVersion`, except in
    /// tests that make a database of an older format.
    private let target: Int32
    /// A database of the first format set aside by `open` (`<name>.format1`):
    /// the engine imports it.
    private(set) var setAsideFirstFormatURL: URL?

    init(url: URL, readOnly: Bool, upTo target: Int32 = Database.schemaVersion,
         longPrompt: @escaping @Sendable (String, Int, Double) -> Bool = { model, length, seconds in
        PriceTable.standard.isLongPrompt(model: model, promptLength: length, at: Date(timeIntervalSince1970: seconds))
    }, priceVersion: @escaping @Sendable () -> Int = { 0 }) {
        self.url = url
        self.readOnly = readOnly
        self.target = target
        self.longPrompt = longPrompt
        self.priceVersion = priceVersion
    }

    var isOpen: Bool { db != nil }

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
        try connect()
        do {
            if readOnly {
                guard try userVersion() == Self.schemaVersion else { close(); return false }
            } else {
                if try setAsideFirstFormat() { try connect() }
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

    private func connect() throws {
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
        // The price tier, decided when totals are asked.
        let box = Unmanaged.passRetained(LongPromptBox(longPrompt)).toOpaque()
        // Not deterministic: the answer changes with the price table.
        sqlite3_create_function_v2(handle, "tm_long_prompt", 3, SQLITE_UTF8, box, { context, _, values in
            guard let context, let values, let raw = sqlite3_user_data(context) else { return }
            let box = Unmanaged<LongPromptBox>.fromOpaque(raw).takeUnretainedValue()
            let model = sqlite3_value_text(values[0]).map { String(cString: $0) } ?? ""
            sqlite3_result_int(context, box.decide(model, Int(sqlite3_value_int64(values[1])), sqlite3_value_double(values[2])) ? 1 : 0)
        }, nil, nil, { raw in
            if let raw { Unmanaged<LongPromptBox>.fromOpaque(raw).release() }
        })
    }

    /// A database of the first format (Compteur's tables, before ticket 02)
    /// is kept aside as `<name>.format1`, and a new one starts; the engine
    /// then imports it like Compteur's (`importCompteur`), so its history
    /// stays, the days its journals lost included. Returns true when it did,
    /// and the connection is closed.
    private func setAsideFirstFormat() throws -> Bool {
        guard try userVersion() == 1 else { return false }
        close()
        let fm = FileManager.default
        let aside = URL(fileURLWithPath: url.path + ".format1")
        for suffix in ["", "-wal", "-shm"] { try? fm.removeItem(atPath: aside.path + suffix) }
        for suffix in ["", "-wal", "-shm"] where fm.fileExists(atPath: url.path + suffix) {
            try fm.moveItem(atPath: url.path + suffix, toPath: aside.path + suffix)
        }
        setAsideFirstFormatURL = aside
        return true
    }

    func close() {
        for s in cache.values { sqlite3_finalize(s) }
        cache = [:]
        // `data_version` starts again on a new connection: totals kept from
        // the file before (a repair) would pass for fresh.
        groupsCache = nil
        projectGroupsCache = nil
        if let db {
            if !readOnly { _ = sqlite3_exec(db, "PRAGMA wal_checkpoint(TRUNCATE)", nil, nil, nil) }
            sqlite3_close_v2(db)
        }
        db = nil
    }

    /// Every format, in order: the SQL that takes a database from the format
    /// before to this one, in one transaction. A new file runs them all.
    /// Never change a step that shipped: add the next one.
    static let migrations: [(version: Int32, sql: String)] = [
        (2, """
        CREATE TABLE IF NOT EXISTS agents(
            id TEXT PRIMARY KEY,
            enabled INTEGER NOT NULL DEFAULT 1);
        CREATE TABLE IF NOT EXISTS journals(
            id INTEGER PRIMARY KEY,
            agent TEXT NOT NULL,
            path TEXT NOT NULL UNIQUE,
            session TEXT NOT NULL,
            is_subagent INTEGER NOT NULL,
            size INTEGER NOT NULL,
            position INTEGER NOT NULL,
            mtime REAL NOT NULL,
            head_hash BLOB NOT NULL,
            tail_hash BLOB NOT NULL,
            cursor TEXT,
            reader_version INTEGER NOT NULL,
            absent INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE IF NOT EXISTS sessions(
            agent TEXT NOT NULL,
            id TEXT NOT NULL,
            machine TEXT NOT NULL,
            project TEXT,
            folder TEXT,
            first_ts REAL,
            last_ts REAL,
            PRIMARY KEY(agent, id));
        CREATE TABLE IF NOT EXISTS responses(
            id INTEGER PRIMARY KEY,
            key TEXT NOT NULL UNIQUE,
            agent TEXT NOT NULL,
            machine TEXT NOT NULL,
            provider TEXT,
            model TEXT NOT NULL,
            ts REAL NOT NULL,
            slot INTEGER NOT NULL,
            session TEXT NOT NULL,
            is_subagent INTEGER NOT NULL,
            input INTEGER NOT NULL,
            output INTEGER NOT NULL,
            cache_write_5m INTEGER NOT NULL,
            cache_write_1h INTEGER NOT NULL,
            cache_read INTEGER NOT NULL,
            web_searches INTEGER NOT NULL,
            reasoning INTEGER NOT NULL,
            reported_cost REAL,
            mode TEXT,
            geo TEXT,
            stop_reason TEXT,
            precision TEXT NOT NULL,
            reader_version INTEGER NOT NULL);
        CREATE INDEX IF NOT EXISTS responses_session ON responses(agent, session);
        CREATE INDEX IF NOT EXISTS responses_totals ON responses(
            slot, provider, model, mode, geo, agent, input, output, cache_write_5m, cache_write_1h, cache_read,
            web_searches, reasoning);
        CREATE INDEX IF NOT EXISTS responses_ts ON responses(ts);
        CREATE TABLE IF NOT EXISTS lines(
            journal_id INTEGER NOT NULL,
            offset INTEGER NOT NULL,
            response_id INTEGER NOT NULL,
            PRIMARY KEY(journal_id, offset)) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS lines_response ON lines(response_id);
        CREATE TABLE IF NOT EXISTS unrecognized(
            journal_id INTEGER NOT NULL,
            offset INTEGER NOT NULL,
            agent TEXT NOT NULL,
            ts REAL,
            reason TEXT NOT NULL,
            PRIMARY KEY(journal_id, offset)) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        """),
        (3, """
        CREATE TABLE imports(
            id INTEGER PRIMARY KEY,
            source TEXT NOT NULL,
            at REAL NOT NULL,
            read INTEGER NOT NULL,
            added INTEGER NOT NULL);
        CREATE TABLE machines(
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL);
        ALTER TABLE responses ADD COLUMN import_id INTEGER;
        """),
        (4, """
        ALTER TABLE sessions ADD COLUMN precision TEXT;
        """),
    ]

    /// Brings the database to `target`, one format at a time, each in its own
    /// transaction. A database that already had a format is first copied to
    /// `Backups/<name>-before-format<n>.sqlite`; without that copy, nothing changes.
    private func migrate() throws {
        let version = try userVersion()
        if version > Self.schemaVersion {
            throw DatabaseError(code: SQLITE_SCHEMA, message: "database from a newer Token Meter (schema \(version))")
        }
        let steps = Self.migrations.filter { $0.version > version && $0.version <= target }
        guard !steps.isEmpty else { return }
        if version > 0 { try backupBeforeFormat(target) }
        for step in steps {
            try exec("BEGIN IMMEDIATE")
            do {
                try exec(step.sql)
                try exec("PRAGMA user_version = \(step.version)")
                if failNextMigrations > 0 {
                    failNextMigrations -= 1
                    throw DatabaseError(code: SQLITE_IOERR, message: "simulated migration error")
                }
                try exec("COMMIT")
            } catch {
                _ = sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
                throw error
            }
        }
    }

    /// Tests only: the next migration steps fail just before COMMIT (rolled back).
    var failNextMigrations = 0
    func failMigrations(_ n: Int) { failNextMigrations = n }

    private func backupBeforeFormat(_ version: Int32) throws {
        guard let db else { throw DatabaseError(code: SQLITE_MISUSE, message: "closed") }
        let backups = Backups(database: url)
        let destination = backups.beforeFormatURL(version)
        try FileManager.default.createDirectory(at: backups.folder, withIntermediateDirectories: true)
        let partial = destination.path + ".\(UUID().uuidString).partial"
        do {
            try SQLiteFile.copy(db, to: partial)
            guard Backups.healthyResponses(URL(fileURLWithPath: partial)) != nil else {
                throw DatabaseError(code: SQLITE_CORRUPT, message: "the copy before the change of format is not whole")
            }
            try Backups.moveInPlace(partial, destination.path)
        } catch {
            try? FileManager.default.removeItem(atPath: partial)
            throw error
        }
    }

    /// SQLite's own look at the whole file: true when nothing is damaged.
    func quickCheck() throws -> Bool {
        let s = try statement("PRAGMA quick_check")
        defer { sqlite3_reset(s) }
        guard sqlite3_step(s) == SQLITE_ROW else { return false }
        let first = text(s, 0)
        return first == "ok" && sqlite3_step(s) == SQLITE_DONE
    }

    // MARK: Reads for the engine

    func journalStates() throws -> [String: JournalState] {
        let s = try statement("""
        SELECT id,path,agent,session,is_subagent,size,position,mtime,head_hash,tail_hash,cursor,reader_version,absent FROM journals
        """)
        defer { sqlite3_reset(s) }
        var result: [String: JournalState] = [:]
        while sqlite3_step(s) == SQLITE_ROW {
            result[text(s, 1)!] = JournalState(
                id: sqlite3_column_int64(s, 0), agent: AgentID(text(s, 2)!), session: text(s, 3)!,
                isSubagent: sqlite3_column_int(s, 4) != 0,
                size: Int(sqlite3_column_int64(s, 5)), position: Int(sqlite3_column_int64(s, 6)),
                mtime: sqlite3_column_double(s, 7), headHash: blob(s, 8), tailHash: blob(s, 9),
                cursor: text(s, 10), readerVersion: Int(sqlite3_column_int64(s, 11)), absent: sqlite3_column_int(s, 12) != 0)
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

    // MARK: Agents

    /// Every agent the database knows: those of `known` (added, switched on)
    /// and those that only have responses (an import, a reader gone).
    func agentRows(known: [AgentID] = []) throws -> [AgentRow] {
        if !readOnly, !known.isEmpty {
            let add = try statement("INSERT OR IGNORE INTO agents(id, enabled) VALUES(?, 1)")
            for id in known { bind(add, 1, id.rawValue); try stepDone(add) }
        }
        let s = try statement("""
        WITH ids AS (SELECT id FROM agents UNION SELECT DISTINCT agent FROM responses)
        SELECT ids.id, COALESCE(a.enabled, 1),
               (SELECT COUNT(*) FROM responses r WHERE r.agent = ids.id),
               (SELECT COUNT(*) FROM unrecognized u JOIN journals j ON j.id = u.journal_id WHERE u.agent = ids.id AND j.absent = 0),
               (SELECT MAX(u.ts) FROM unrecognized u JOIN journals j ON j.id = u.journal_id WHERE u.agent = ids.id AND j.absent = 0),
               (SELECT COUNT(*) FROM sessions s WHERE s.agent = ids.id AND s.precision = 'incomplete'),
               (SELECT COUNT(*) FROM sessions s WHERE s.agent = ids.id),
               (SELECT MAX(j.mtime) FROM journals j WHERE j.agent = ids.id AND j.absent = 0)
        FROM ids LEFT JOIN agents a ON a.id = ids.id ORDER BY ids.id
        """)
        defer { sqlite3_reset(s) }
        var rows: [AgentRow] = []
        while sqlite3_step(s) == SQLITE_ROW {
            rows.append(AgentRow(id: AgentID(text(s, 0)!), enabled: sqlite3_column_int(s, 1) != 0,
                                 responses: Int(sqlite3_column_int64(s, 2)), unrecognized: Int(sqlite3_column_int64(s, 3)),
                                 lastUnrecognized: sqlite3_column_type(s, 4) == SQLITE_NULL ? nil : sqlite3_column_double(s, 4),
                                 incompleteSessions: Int(sqlite3_column_int64(s, 5)), sessions: Int(sqlite3_column_int64(s, 6)),
                                 lastJournalChange: sqlite3_column_type(s, 7) == SQLITE_NULL ? nil : sqlite3_column_double(s, 7)))
        }
        return rows
    }

    // MARK: Changes of form (ticket 09)

    /// Lines not understood per agent and 15-minute slot, in journals still on
    /// disk; a line with no date takes its journal's last change.
    func unrecognizedSlots() throws -> [FormatWatch.UnrecognizedSlot] {
        let s = try statement("""
        SELECT agent, CAST(at / \(Self.slotSeconds) AS INTEGER) AS slot, COUNT(*), MIN(at) FROM (
            SELECT u.agent AS agent, COALESCE(u.ts,
                (SELECT r.ts FROM lines l JOIN responses r ON r.id = l.response_id
                 WHERE l.journal_id = u.journal_id AND l.offset < u.offset ORDER BY l.offset DESC LIMIT 1),
                j.mtime) AS at
            FROM unrecognized u JOIN journals j ON j.id = u.journal_id WHERE j.absent = 0)
        GROUP BY agent, slot
        """)
        defer { sqlite3_reset(s) }
        var out: [FormatWatch.UnrecognizedSlot] = []
        while sqlite3_step(s) == SQLITE_ROW {
            out.append(.init(agent: AgentID(text(s, 0)!), slot: Int(sqlite3_column_int64(s, 1)),
                             count: Int(sqlite3_column_int64(s, 2)), first: sqlite3_column_double(s, 3)))
        }
        return out
    }

    /// Responses per slot of the agents named.
    func responseSlots(agents: Set<AgentID>) throws -> [FormatWatch.ResponseSlot] {
        guard !agents.isEmpty else { return [] }
        let s = try statement("SELECT slot, COUNT(*) FROM responses WHERE agent = ? GROUP BY slot")
        defer { sqlite3_reset(s) }
        var out: [FormatWatch.ResponseSlot] = []
        for agent in agents.sorted(by: { $0.rawValue < $1.rawValue }) {
            sqlite3_reset(s)
            bind(s, 1, agent.rawValue)
            while sqlite3_step(s) == SQLITE_ROW {
                out.append(.init(agent: agent, slot: Int(sqlite3_column_int64(s, 0)), count: Int(sqlite3_column_int64(s, 1))))
            }
        }
        return out
    }

    /// The sessions of the agents that have at least one incomplete session,
    /// with the last change of their main journal still on disk.
    func sessionsOfAgentsWithIncomplete() throws -> [FormatWatch.SessionRow] {
        let s = try statement("""
        SELECT s.agent, s.precision = 'incomplete',
               EXISTS (SELECT 1 FROM responses r WHERE r.agent = s.agent AND r.session = s.id),
               MAX(j.mtime)
        FROM sessions s JOIN journals j ON j.agent = s.agent AND j.session = s.id AND j.is_subagent = 0 AND j.absent = 0
        WHERE s.agent IN (SELECT DISTINCT agent FROM sessions WHERE precision = 'incomplete')
        GROUP BY s.agent, s.id
        """)
        defer { sqlite3_reset(s) }
        var out: [FormatWatch.SessionRow] = []
        while sqlite3_step(s) == SQLITE_ROW {
            out.append(.init(agent: AgentID(text(s, 0)!), incomplete: sqlite3_column_int(s, 1) != 0,
                             hasResponses: sqlite3_column_int(s, 2) != 0, changed: sqlite3_column_double(s, 3)))
        }
        return out
    }

    /// Agents that are cut.
    func disabledAgents() throws -> Set<AgentID> {
        let s = try statement("SELECT id FROM agents WHERE enabled = 0")
        defer { sqlite3_reset(s) }
        var out = Set<AgentID>()
        while sqlite3_step(s) == SQLITE_ROW { out.insert(AgentID(text(s, 0)!)) }
        return out
    }

    /// Cuts an agent or brings it back. Nothing is deleted.
    func setAgent(_ id: AgentID, enabled: Bool) throws {
        let s = try statement("INSERT INTO agents(id, enabled) VALUES(?, ?) ON CONFLICT(id) DO UPDATE SET enabled = excluded.enabled")
        defer { sqlite3_reset(s) }
        bind(s, 1, id.rawValue); sqlite3_bind_int(s, 2, enabled ? 1 : 0)
        try stepDone(s)
    }

    // MARK: Writes

    /// Writes what one session's files gave, in one transaction: the
    /// responses (merged with `Dedup.merge` rules when the key exists), their
    /// lines, the unrecognized lines, the file positions and the session
    /// row. Returns responses written.
    @discardableResult
    func apply(_ writes: [JournalWrite]) throws -> Int {
        try exec("BEGIN IMMEDIATE")
        do {
            var count = 0
            for w in writes { count += try write(w) }
            if let left = writesBeforeFailure {
                if left == 0 {
                    writesBeforeFailure = nil
                    throw DatabaseError(code: SQLITE_IOERR, message: "simulated write error")
                }
                writesBeforeFailure = left - 1
            }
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

    private struct SessionRef: Hashable { var agent: String; var id: String }

    private func write(_ w: JournalWrite) throws -> Int {
        // The file's row.
        let up = try statement("""
        INSERT INTO journals(agent,path,session,is_subagent,size,position,mtime,head_hash,tail_hash,cursor,reader_version,absent)
        VALUES(?,?,?,?,?,?,?,?,?,?,?,0)
        ON CONFLICT(path) DO UPDATE SET agent=excluded.agent, session=excluded.session, is_subagent=excluded.is_subagent,
            size=excluded.size, position=excluded.position, mtime=excluded.mtime,
            head_hash=excluded.head_hash, tail_hash=excluded.tail_hash, cursor=excluded.cursor,
            reader_version=excluded.reader_version, absent=0
        RETURNING id
        """)
        bind(up, 1, w.agent.rawValue); bind(up, 2, w.path); bind(up, 3, w.session); sqlite3_bind_int(up, 4, w.isSubagent ? 1 : 0)
        sqlite3_bind_int64(up, 5, Int64(w.size)); sqlite3_bind_int64(up, 6, Int64(w.position))
        sqlite3_bind_double(up, 7, w.mtime); bind(up, 8, w.headHash); bind(up, 9, w.tailHash); bind(up, 10, w.cursor)
        sqlite3_bind_int64(up, 11, Int64(w.readerVersion))
        guard sqlite3_step(up) == SQLITE_ROW else { sqlite3_reset(up); throw lastError() }
        let journalID = sqlite3_column_int64(up, 0)
        sqlite3_reset(up)

        // A rewritten file: its previous lines go, and the responses that no
        // other file still gives go with them.
        var touched: Set<SessionRef> = [SessionRef(agent: w.agent.rawValue, id: w.session)]
        if w.replace {
            let sel = try statement("""
            SELECT DISTINCT r.agent, r.session FROM lines l JOIN responses r ON r.id = l.response_id WHERE l.journal_id = ?
            """)
            sqlite3_bind_int64(sel, 1, journalID)
            while sqlite3_step(sel) == SQLITE_ROW { touched.insert(SessionRef(agent: text(sel, 0)!, id: text(sel, 1)!)) }
            sqlite3_reset(sel)
            try exec("CREATE TEMP TABLE IF NOT EXISTS replaced(id INTEGER PRIMARY KEY)")
            try exec("DELETE FROM temp.replaced")
            let keep = try statement("INSERT OR IGNORE INTO temp.replaced(id) SELECT response_id FROM lines WHERE journal_id = ?")
            sqlite3_bind_int64(keep, 1, journalID)
            try stepDone(keep)
            for sql in ["DELETE FROM lines WHERE journal_id = ?", "DELETE FROM unrecognized WHERE journal_id = ?"] {
                let del = try statement(sql)
                sqlite3_bind_int64(del, 1, journalID)
                try stepDone(del)
            }
            // An imported response stays: it is history the journal may no longer hold.
            try exec("""
            DELETE FROM responses WHERE id IN (SELECT id FROM temp.replaced) AND import_id IS NULL
                AND NOT EXISTS (SELECT 1 FROM lines WHERE lines.response_id = responses.id)
            """)
        }

        // The session rows. A journal is one session (Claude Code), but a
        // database or a rewritten file may hold several: every session its
        // responses name gets its row, its project from its first `cwd`.
        let ses = try statement("INSERT OR IGNORE INTO sessions(agent,id,machine,folder) VALUES(?,?,?,?)")
        let fill = try statement("UPDATE sessions SET project=COALESCE(project,?) WHERE agent=? AND id=?")
        if w.isOneSession || w.responses.contains(where: { $0.response.sessionID == w.session }) {
            bind(ses, 1, w.agent.rawValue); bind(ses, 2, w.session); bind(ses, 3, Machine.local); bind(ses, 4, w.folder)
            try stepDone(ses)
            if let cwd = w.firstCwd {
                let p = w.setsProject ? try statement("UPDATE sessions SET project=? WHERE agent=? AND id=?") : fill
                bind(p, 1, cwd); bind(p, 2, w.agent.rawValue); bind(p, 3, w.session)
                try stepDone(p)
            }
        }
        if w.knowsSessionPrecision && w.isOneSession {
            let p = try statement("UPDATE sessions SET precision=? WHERE agent=? AND id=?")
            bind(p, 1, w.sessionPrecision?.rawValue); bind(p, 2, w.agent.rawValue); bind(p, 3, w.session)
            try stepDone(p)
        }
        var others: [String: (machine: String, cwd: String?)] = [:]
        var order: [String] = []
        for item in w.responses where item.response.sessionID != w.session {
            let r = item.response
            if let known = others[r.sessionID] {
                if known.cwd == nil, let cwd = r.cwd { others[r.sessionID] = (known.machine, cwd) }
            } else {
                others[r.sessionID] = (r.machine, r.cwd); order.append(r.sessionID)
            }
        }
        for id in order {
            let other = others[id]!
            bind(ses, 1, w.agent.rawValue); bind(ses, 2, id); bind(ses, 3, other.machine); bind(ses, 4, w.folder)
            try stepDone(ses)
            if let cwd = other.cwd {
                bind(fill, 1, cwd); bind(fill, 2, w.agent.rawValue); bind(fill, 3, id)
                try stepDone(fill)
            }
            touched.insert(SessionRef(agent: w.agent.rawValue, id: id))
        }

        // The responses. On a key that exists, the same rule as `Dedup.merge`:
        // the preferred line (has a stop_reason, else more output) gives
        // tokens, stop_reason, mode, geo, model, provider and announced cost;
        // the timestamp is the oldest; agent and machine stay those of the
        // first line read. The session (and whether it is a subagent's) goes
        // with the oldest timestamp, so that a copy dated later (a Codex
        // fork) never takes its parent's responses, whatever the reading
        // order; on equal dates it stays the first one read.
        let ins = try statement("""
        INSERT INTO responses(key,agent,machine,provider,model,ts,slot,session,is_subagent,input,output,cache_write_5m,
                              cache_write_1h,cache_read,web_searches,reasoning,reported_cost,mode,geo,stop_reason,precision,
                              reader_version)
        VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        ON CONFLICT(key) DO UPDATE SET
            session = CASE WHEN excluded.ts < ts THEN excluded.session ELSE session END,
            is_subagent = CASE WHEN excluded.ts < ts THEN excluded.is_subagent ELSE is_subagent END,
            ts = MIN(ts, excluded.ts),
            slot = MIN(slot, excluded.slot),
            provider = CASE WHEN \(Self.newerWins) OR \(Self.prefersOrOlder) THEN excluded.provider ELSE provider END,
            model = CASE WHEN \(Self.newerWins) OR \(Self.prefersOrOlder) THEN excluded.model ELSE model END,
            input = CASE WHEN \(Self.newerWins) OR \(Self.prefers) THEN excluded.input ELSE input END,
            output = CASE WHEN \(Self.newerWins) OR \(Self.prefers) THEN excluded.output ELSE output END,
            cache_write_5m = CASE WHEN \(Self.newerWins) OR \(Self.prefers) THEN excluded.cache_write_5m ELSE cache_write_5m END,
            cache_write_1h = CASE WHEN \(Self.newerWins) OR \(Self.prefers) THEN excluded.cache_write_1h ELSE cache_write_1h END,
            cache_read = CASE WHEN \(Self.newerWins) OR \(Self.prefers) THEN excluded.cache_read ELSE cache_read END,
            web_searches = CASE WHEN \(Self.newerWins) OR \(Self.prefers) THEN excluded.web_searches ELSE web_searches END,
            reasoning = CASE WHEN \(Self.newerWins) OR \(Self.prefers) THEN excluded.reasoning ELSE reasoning END,
            reported_cost = CASE WHEN \(Self.newerWins) OR \(Self.prefersOrOlder) THEN excluded.reported_cost ELSE reported_cost END,
            mode = CASE WHEN \(Self.newerWins) OR \(Self.prefersOrOlder) THEN excluded.mode ELSE mode END,
            geo = CASE WHEN \(Self.newerWins) OR \(Self.prefersOrOlder) THEN excluded.geo ELSE geo END,
            stop_reason = CASE WHEN \(Self.newerWins) OR \(Self.prefers) THEN excluded.stop_reason ELSE stop_reason END,
            precision = CASE WHEN \(Self.newer) THEN excluded.precision ELSE precision END,
            reader_version = CASE WHEN \(Self.newer) THEN excluded.reader_version ELSE reader_version END
        RETURNING id
        """)
        let line = try statement("INSERT OR REPLACE INTO lines(journal_id, offset, response_id) VALUES(?,?,?)")
        // A response that changes session leaves its old one: its range is recomputed too.
        let previous = try statement("""
        SELECT agent, session FROM responses WHERE key=? AND session<>? AND ts>?
        """)
        var count = 0
        for item in w.responses {
            let r = item.response
            sqlite3_reset(previous)
            bind(previous, 1, r.key); bind(previous, 2, r.sessionID); sqlite3_bind_double(previous, 3, r.timestamp.timeIntervalSince1970)
            if sqlite3_step(previous) == SQLITE_ROW { touched.insert(SessionRef(agent: text(previous, 0)!, id: text(previous, 1)!)) }
            sqlite3_reset(previous)
            sqlite3_reset(ins)
            bind(ins, 1, r.key); bind(ins, 2, r.agent.rawValue); bind(ins, 3, r.machine); bind(ins, 4, r.provider); bind(ins, 5, r.model)
            let seconds = r.timestamp.timeIntervalSince1970
            sqlite3_bind_double(ins, 6, seconds)
            sqlite3_bind_int64(ins, 7, Int64((seconds / Self.slotSeconds).rounded(.down)))
            bind(ins, 8, r.sessionID)
            sqlite3_bind_int(ins, 9, r.isSubagent ? 1 : 0)
            sqlite3_bind_int64(ins, 10, Int64(r.tokens.input))
            sqlite3_bind_int64(ins, 11, Int64(r.tokens.output))
            sqlite3_bind_int64(ins, 12, Int64(r.tokens.cacheWrite5m))
            sqlite3_bind_int64(ins, 13, Int64(r.tokens.cacheWrite1h))
            sqlite3_bind_int64(ins, 14, Int64(r.tokens.cacheRead))
            sqlite3_bind_int64(ins, 15, Int64(r.tokens.webSearches))
            sqlite3_bind_int64(ins, 16, Int64(r.tokens.reasoning))
            if let cost = r.reportedCost { sqlite3_bind_double(ins, 17, cost) } else { sqlite3_bind_null(ins, 17) }
            bind(ins, 18, r.mode)
            bind(ins, 19, r.inferenceGeo)
            bind(ins, 20, r.stopReason)
            bind(ins, 21, r.precision.rawValue)
            sqlite3_bind_int64(ins, 22, Int64(w.readerVersion))
            guard sqlite3_step(ins) == SQLITE_ROW else { sqlite3_reset(ins); throw lastError() }
            let responseID = sqlite3_column_int64(ins, 0)
            sqlite3_reset(ins)
            sqlite3_bind_int64(line, 1, journalID); sqlite3_bind_int64(line, 2, Int64(item.offset)); sqlite3_bind_int64(line, 3, responseID)
            try stepDone(line)
            count += 1
        }

        // Lines that only repeat a response of the journal.
        if !w.repeats.isEmpty {
            let again = try statement("INSERT OR REPLACE INTO lines(journal_id, offset, response_id) SELECT ?, ?, id FROM responses WHERE key=?")
            for r in w.repeats {
                sqlite3_bind_int64(again, 1, journalID); sqlite3_bind_int64(again, 2, Int64(r.offset)); bind(again, 3, r.key)
                try stepDone(again)
            }
        }

        // Lines it did not understand.
        if !w.unrecognized.isEmpty {
            let un = try statement("INSERT OR REPLACE INTO unrecognized(journal_id, offset, agent, ts, reason) VALUES(?,?,?,?,?)")
            for u in w.unrecognized {
                sqlite3_bind_int64(un, 1, journalID); sqlite3_bind_int64(un, 2, Int64(u.offset)); bind(un, 3, w.agent.rawValue)
                if let at = u.at { sqlite3_bind_double(un, 4, at.timeIntervalSince1970) } else { sqlite3_bind_null(un, 4) }
                bind(un, 5, u.reason)
                try stepDone(un)
            }
        }

        // First and last response of every session touched.
        let range = try statement("""
        UPDATE sessions SET first_ts=(SELECT MIN(ts) FROM responses WHERE agent=sessions.agent AND session=sessions.id),
                            last_ts=(SELECT MAX(ts) FROM responses WHERE agent=sessions.agent AND session=sessions.id)
        WHERE agent=? AND id=?
        """)
        for ref in touched {
            bind(range, 1, ref.agent); bind(range, 2, ref.id)
            try stepDone(range)
        }
        return count
    }

    /// What describes the response (model, mode, provider, region, announced
    /// cost): from the preferred line, and between two equal lines from the
    /// older one, with the session (a Codex copy may lack its parent's settings).
    private static let prefersOrOlder = """
    (\(prefers) OR ((excluded.stop_reason IS NOT NULL) = (stop_reason IS NOT NULL) AND excluded.output = output
                     AND excluded.ts < ts))
    """

    /// The candidate comes from a newer version of the reader than the
    /// stored row (ticket 09): it gives the version and the precision, and
    /// its tokens win over the preference rule (see `newerWins`). Never over
    /// an imported row (version 0): Compteur's history is not a reader's mistake.
    /// SQLite reads every bare column of the `SET` from the row before the
    /// update, so the order of the assignments does not matter.
    private static let newer = "(excluded.reader_version > reader_version AND import_id IS NULL)"
    /// A line read by a newer reader gives the tokens, unless it is a partial
    /// line (no stop_reason) and the stored one is final: the final copy may
    /// come from a journal the agent deleted, which can never be read again
    /// (ticket 09). The date and the session always follow the oldest copy.
    private static let newerWins = "(\(newer) AND (excluded.stop_reason IS NOT NULL OR stop_reason IS NULL))"

    /// The candidate (`excluded`) is preferred over the stored row.
    private static let prefers = """
    ((excluded.stop_reason IS NOT NULL) > (stop_reason IS NOT NULL)
     OR ((excluded.stop_reason IS NOT NULL) = (stop_reason IS NOT NULL) AND excluded.output > output))
    """

    /// Files that were not found on disk: kept, marked absent. Their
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

    /// Responses of the agents that are not cut.
    private static let counted = "agent NOT IN (SELECT id FROM agents WHERE enabled = 0)"
    /// The price tier of a row, decided now with the price of its slot.
    private static let tier = "tm_long_prompt(model, input + cache_write_5m + cache_write_1h + cache_read, slot * \(slotSeconds))"
    private static let sums = """
    COUNT(*), SUM(input), SUM(output), SUM(cache_write_5m), SUM(cache_write_1h), SUM(cache_read), SUM(web_searches), SUM(reasoning)
    """

    /// Reads the 8 columns of `sums` from column `i`.
    private func sums(_ s: OpaquePointer, from i: Int32) -> (Int, TokenCounts) {
        func n(_ k: Int32) -> Int { Int(sqlite3_column_int64(s, i + k)) }
        return (n(0), TokenCounts(input: n(1), output: n(2), cacheWrite5m: n(3), cacheWrite1h: n(4), cacheRead: n(5),
                                  webSearches: n(6), reasoning: n(7)))
    }

    /// Raw sums by 15-minute slot, provider, model, mode, geo and tier. The
    /// engine turns slots into days (time zone) and groups into dollars
    /// (prices). Cut agents are left out. Cached until another connection commits.
    func usageGroups() throws -> [UsageGroup] {
        let version = CacheVersion(data: try dataVersion(), prices: priceVersion())
        if let c = groupsCache, c.version == version { return c.groups }
        let s = try statement("""
        SELECT slot, provider, model, mode, geo, \(Self.tier) AS long_prompt, \(Self.sums), agent
        FROM responses WHERE \(Self.counted) GROUP BY slot, provider, model, mode, geo, agent, long_prompt, web_searches > 0
        """)
        defer { sqlite3_reset(s) }
        var groups: [UsageGroup] = []
        var rc = sqlite3_step(s)
        while rc == SQLITE_ROW {
            defer { rc = sqlite3_step(s) }
            let (count, tokens) = sums(s, from: 6)
            groups.append(UsageGroup(slot: Int(sqlite3_column_int64(s, 0)), provider: text(s, 1), model: text(s, 2)!,
                                     mode: text(s, 3), geo: text(s, 4), longPrompt: sqlite3_column_int(s, 5) != 0,
                                     responses: count, tokens: tokens, agent: agent(s, 14)))
        }
        // A read that stops on an error is never kept as the totals.
        if rc != SQLITE_DONE { throw lastError(rc) }
        groupsCache = (version, groups)
        return groups
    }

    /// The same sums as `usageGroups`, split by project too, and the first
    /// and last response of every session that has one (M2). Cut agents are
    /// left out. Cached until another connection commits.
    func projectGroups() throws -> (groups: [ProjectGroup], spans: [SessionSpanRow]) {
        let version = CacheVersion(data: try dataVersion(), prices: priceVersion())
        if let c = projectGroupsCache, c.version == version { return (c.groups, c.spans) }
        let s = try statement("""
        SELECT r.slot, r.provider, r.model, r.mode, r.geo,
               tm_long_prompt(r.model, r.input + r.cache_write_5m + r.cache_write_1h + r.cache_read, r.slot * \(Self.slotSeconds)) AS long_prompt,
               s.project, COUNT(*), SUM(r.input), SUM(r.output), SUM(r.cache_write_5m), SUM(r.cache_write_1h),
               SUM(r.cache_read), SUM(r.web_searches), SUM(r.reasoning), MIN(r.ts), MAX(r.ts), r.agent
        FROM responses r LEFT JOIN sessions s ON s.agent = r.agent AND s.id = r.session
        WHERE r.\(Self.counted)
        GROUP BY r.slot, r.provider, r.model, r.mode, r.geo, r.agent, long_prompt, r.web_searches > 0, s.project
        """)
        var groups: [ProjectGroup] = []
        var rc = sqlite3_step(s)
        while rc == SQLITE_ROW {
            defer { rc = sqlite3_step(s) }
            let (count, tokens) = sums(s, from: 7)
            groups.append(ProjectGroup(
                group: UsageGroup(slot: Int(sqlite3_column_int64(s, 0)), provider: text(s, 1), model: text(s, 2)!,
                                  mode: text(s, 3), geo: text(s, 4), longPrompt: sqlite3_column_int(s, 5) != 0,
                                  responses: count, tokens: tokens, agent: agent(s, 17)),
                project: text(s, 6), first: sqlite3_column_double(s, 15), last: sqlite3_column_double(s, 16)))
        }
        sqlite3_reset(s)
        if rc != SQLITE_DONE { throw lastError(rc) }
        let t = try statement("""
        SELECT project, first_ts, last_ts, agent FROM sessions WHERE last_ts IS NOT NULL AND first_ts IS NOT NULL AND \(Self.counted)
        """)
        var spans: [SessionSpanRow] = []
        var rcSpans = sqlite3_step(t)
        while rcSpans == SQLITE_ROW {
            spans.append(SessionSpanRow(project: text(t, 0), first: sqlite3_column_double(t, 1), last: sqlite3_column_double(t, 2),
                                        agent: agent(t, 3)))
            rcSpans = sqlite3_step(t)
        }
        sqlite3_reset(t)
        if rcSpans != SQLITE_DONE { throw lastError(rcSpans) }
        projectGroupsCache = (version, groups, spans)
        return (groups, spans)
    }

    /// Sums of the responses at or after `since` (seconds since 1970), by
    /// slot, provider, model, mode, geo and tier (the slot gives the price of
    /// the moment). For the 24 last hours of Vue d'ensemble. Cut agents are left out.
    func groups(since: Double) throws -> [UsageGroup] {
        let s = try statement("""
        SELECT slot, provider, model, mode, geo, \(Self.tier) AS long_prompt, \(Self.sums), agent
        FROM responses WHERE ts >= ? AND \(Self.counted) GROUP BY slot, provider, model, mode, geo, agent, long_prompt, web_searches > 0
        """)
        defer { sqlite3_reset(s) }
        sqlite3_bind_double(s, 1, since)
        var groups: [UsageGroup] = []
        while sqlite3_step(s) == SQLITE_ROW {
            let (count, tokens) = sums(s, from: 6)
            groups.append(UsageGroup(slot: Int(sqlite3_column_int64(s, 0)), provider: text(s, 1), model: text(s, 2)!, mode: text(s, 3),
                                     geo: text(s, 4), longPrompt: sqlite3_column_int(s, 5) != 0, responses: count, tokens: tokens,
                                     agent: agent(s, 14)))
        }
        return groups
    }

    /// The absent journals whose file is still there under another path: archived
    /// (`archived_sessions`) or compressed (`.zst`). Their lines are the same
    /// lines, so they are no duplicates (P-025).
    private func movedJournals() throws -> [Int64] {
        let s = try statement("""
        SELECT j.id, j.path, z.path FROM journals j JOIN journals z ON z.agent = j.agent AND z.session = j.session AND z.absent = 0
        WHERE j.absent = 1
        """)
        defer { sqlite3_reset(s) }
        func name(_ path: String) -> String {
            let last = (path as NSString).lastPathComponent
            return last.hasSuffix(".zst") ? String(last.dropLast(4)) : last
        }
        var out: Set<Int64> = []
        while sqlite3_step(s) == SQLITE_ROW {
            if name(text(s, 1)!) == name(text(s, 2)!) { out.insert(sqlite3_column_int64(s, 0)) }
        }
        return out.sorted()
    }

    /// What one amount is made of (ticket 12): its responses read one by one,
    /// cut agents left out, never kept.
    func origin(of scope: AmountScope, prices: PriceTable, timeZone: TimeZone) throws -> AmountOrigin {
        var tally = OriginTally(scope: scope, prices: prices, timeZone: timeZone)
        var conditions = ["r.\(Self.counted)"]
        var numbers: [Double] = []
        var words: [String] = []
        if case let .last24Hours(since) = scope.span {
            conditions.append("r.ts >= ?")
            numbers.append(since.timeIntervalSince1970)
        }
        let slots = OriginTally.slots(of: scope, timeZone: timeZone)
        if let first = slots.first { conditions.append("r.slot >= ?"); numbers.append(Double(first)) }
        if let end = slots.end { conditions.append("r.slot < ?"); numbers.append(Double(end)) }
        if let agent = scope.agent { conditions.append("r.agent = ?"); words.append(agent.rawValue) }
        switch scope.project {
        case .any: break
        case .unknown: conditions.append("s.project IS NULL")
        case let .path(path): conditions.append("s.project = ?"); words.append(path)
        }
        // Kept in a table: the statement stays the same, whatever their number.
        try exec("CREATE TEMP TABLE IF NOT EXISTS moved(id INTEGER PRIMARY KEY)")
        try exec("DELETE FROM temp.moved")
        for id in try movedJournals() { try exec("INSERT INTO temp.moved(id) VALUES(\(id))") }
        let s = try statement("""
        SELECT r.id, r.ts, r.slot, r.model, r.mode, r.geo, s.project, r.session, r.agent, r.is_subagent,
               r.input, r.output, r.cache_write_5m, r.cache_write_1h, r.cache_read, r.web_searches, r.reasoning, r.reported_cost,
               (SELECT COUNT(*) FROM lines l WHERE l.response_id = r.id AND l.journal_id NOT IN (SELECT id FROM temp.moved)), i.at
        FROM responses r LEFT JOIN sessions s ON s.agent = r.agent AND s.id = r.session LEFT JOIN imports i ON i.id = r.import_id
        WHERE \(conditions.joined(separator: " AND "))
        """)
        defer { sqlite3_reset(s) }
        var i: Int32 = 1
        for number in numbers { sqlite3_bind_double(s, i, number); i += 1 }
        for word in words { bind(s, i, word); i += 1 }
        func n(_ k: Int32) -> Int { Int(sqlite3_column_int64(s, k)) }
        func real(_ k: Int32) -> Double? { sqlite3_column_type(s, k) == SQLITE_NULL ? nil : sqlite3_column_double(s, k) }
        var rc = sqlite3_step(s)
        while rc == SQLITE_ROW {
            tally.add(OriginRow(
                id: sqlite3_column_int64(s, 0), ts: sqlite3_column_double(s, 1), slot: n(2), model: text(s, 3) ?? ModelName.unknown,
                mode: text(s, 4), geo: text(s, 5), project: text(s, 6), session: text(s, 7) ?? "", agent: agent(s, 8), isSubagent: n(9) != 0,
                tokens: TokenCounts(input: n(10), output: n(11), cacheWrite5m: n(12), cacheWrite1h: n(13), cacheRead: n(14),
                                    webSearches: n(15), reasoning: n(16)),
                reportedCost: real(17), lines: n(18), imported: real(19).map { Date(timeIntervalSince1970: $0) }))
            rc = sqlite3_step(s)
        }
        if rc != SQLITE_DONE { throw lastError(rc) }
        return tally.result()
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
        SELECT key,ts,model,session,is_subagent,input,output,cache_write_5m,cache_write_1h,cache_read,web_searches,mode,geo,
               stop_reason,agent,machine,provider,reasoning,reported_cost,precision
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
                                    cacheRead: Int(sqlite3_column_int64(s, 9)), webSearches: Int(sqlite3_column_int64(s, 10)),
                                    reasoning: Int(sqlite3_column_int64(s, 17))),
                mode: text(s, 11), inferenceGeo: text(s, 12), stopReason: text(s, 13),
                agent: AgentID(text(s, 14)!), machine: text(s, 15)!, provider: text(s, 16),
                reportedCost: sqlite3_column_type(s, 18) == SQLITE_NULL ? nil : sqlite3_column_double(s, 18),
                precision: Precision(rawValue: text(s, 19)!) ?? .exact))
        }
        return out
    }

    /// Claude Code's sessions with their project: (id, project).
    func sessionProjects(agent: AgentID = .claudeCode) throws -> [String: String?] {
        let s = try statement("SELECT id, project FROM sessions WHERE agent = ?")
        defer { sqlite3_reset(s) }
        bind(s, 1, agent.rawValue)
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

    /// An agent column, read once per distinct id: rows of the same agent share one string.
    private func agent(_ s: OpaquePointer, _ i: Int32) -> AgentID {
        guard let bytes = sqlite3_column_text(s, i) else { return .claudeCode }
        let length = Int(sqlite3_column_bytes(s, i))
        if length == 11, memcmp(bytes, "claude-code", 11) == 0 { return .claudeCode }
        if length == 5, memcmp(bytes, "codex", 5) == 0 { return .codex }
        return AgentID(String(cString: bytes))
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

/// Holds the price-tier rule for the SQL function `tm_long_prompt`.
private final class LongPromptBox: Sendable {
    let decide: @Sendable (String, Int, Double) -> Bool
    init(_ decide: @escaping @Sendable (String, Int, Double) -> Bool) { self.decide = decide }
}

// MARK: Importing Compteur's history (P-016)

extension Database {
    /// Adds the responses of a copy of Compteur's database (its format 1, or
    /// Token Meter's first format, the same tables), in one transaction:
    /// - every response, with its own key: a response this database already
    ///   has (read from a journal that is still there, or imported before)
    ///   keeps what it has, so importing twice adds nothing;
    /// - agent Claude Code, provider Anthropic, precision exact; machine
    ///   `serveur` when Compteur read it from its copy of the server
    ///   (journal path starting with `@`), `local` otherwise;
    /// - every session with its project, a server's project named by
    ///   `CompteurImport.serverProject` (`serveur:` and the `-2` folders grouped).
    /// `copy` must be a copy: it is attached to this connection.
    func importCompteur(copy: URL, source: String, at now: Date) throws -> CompteurImportResult {
        guard let db else { throw DatabaseError(code: SQLITE_MISUSE, message: "closed") }
        let attach = try statement("ATTACH DATABASE ? AS src")
        bind(attach, 1, copy.path)
        try stepDone(attach)
        defer { _ = sqlite3_exec(db, "DETACH DATABASE src", nil, nil, nil) }

        guard try scalar("PRAGMA src.user_version") == 1,
              try scalar("SELECT COUNT(*) FROM src.sqlite_master WHERE type='table' AND name IN ('responses','sessions','journals')") == 3,
              try scalar("SELECT COUNT(*) FROM pragma_table_info('responses','src') WHERE name IN ('fast','journal_id','long_prompt')") == 3
        else { throw CompteurImportError.notCompteur }

        try exec("BEGIN IMMEDIATE")
        do {
            let open = try statement("INSERT INTO imports(source, at, read, added) VALUES(?, ?, 0, 0) RETURNING id")
            bind(open, 1, source); sqlite3_bind_double(open, 2, now.timeIntervalSince1970)
            guard sqlite3_step(open) == SQLITE_ROW else { sqlite3_reset(open); throw lastError() }
            let importID = sqlite3_column_int64(open, 0)
            sqlite3_reset(open)

            let read = Int(try scalar("SELECT COUNT(*) FROM src.responses"))
            let server = Machine.compteurServer
            let add = try statement("""
            INSERT INTO responses(key,agent,machine,provider,model,ts,slot,session,is_subagent,input,output,cache_write_5m,
                                  cache_write_1h,cache_read,web_searches,reasoning,reported_cost,mode,geo,stop_reason,precision,
                                  reader_version,import_id)
            SELECT r.key, ?, CASE WHEN j.path LIKE '@%' THEN ? ELSE ? END, 'anthropic', r.model, r.ts,
                   CAST(r.ts / \(Self.slotSeconds) AS INTEGER),
                   r.session, r.is_subagent, r.input, r.output, r.cache_write_5m, r.cache_write_1h, r.cache_read, r.web_searches,
                   0, NULL, CASE WHEN r.fast <> 0 THEN 'fast' END, r.geo, r.stop_reason, ?, 0, ?
            FROM src.responses r LEFT JOIN src.journals j ON j.id = r.journal_id
            WHERE true
            ON CONFLICT(key) DO NOTHING
            """)
            bind(add, 1, AgentID.claudeCode.rawValue); bind(add, 2, server); bind(add, 3, Machine.local)
            bind(add, 4, Precision.exact.rawValue); sqlite3_bind_int64(add, 5, importID)
            try stepDone(add)
            let added = Int(sqlite3_changes(db))

            // Sessions: Compteur's, then any session a response names without a row.
            let sessions = try statement("""
            SELECT s.id, s.project, s.folder,
                   EXISTS(SELECT 1 FROM src.responses r JOIN src.journals j ON j.id = r.journal_id
                          WHERE r.session = s.id AND j.path LIKE '@%')
            FROM src.sessions s
            """)
            var rows: [(id: String, project: String?, folder: String?, server: Bool)] = []
            while sqlite3_step(sessions) == SQLITE_ROW {
                let project = text(sessions, 1)
                rows.append((text(sessions, 0)!, project, text(sessions, 2),
                             sqlite3_column_int(sessions, 3) != 0 || CompteurImport.isServerProject(project)))
            }
            sqlite3_reset(sessions)
            let put = try statement("""
            INSERT INTO sessions(agent,id,machine,project,folder) VALUES(?,?,?,?,?)
            ON CONFLICT(agent,id) DO UPDATE SET project = COALESCE(sessions.project, excluded.project),
                                                folder = COALESCE(sessions.folder, excluded.folder)
            """)
            var anyServer = false
            for row in rows {
                anyServer = anyServer || row.server
                let project = row.server ? row.project.map(CompteurImport.serverProject) : row.project
                bind(put, 1, AgentID.claudeCode.rawValue); bind(put, 2, row.id); bind(put, 3, row.server ? server : Machine.local)
                bind(put, 4, project); bind(put, 5, row.folder)
                try stepDone(put)
            }
            let orphans = try statement("""
            INSERT OR IGNORE INTO sessions(agent,id,machine)
            SELECT DISTINCT ?, r.session, CASE WHEN j.path LIKE '@%' THEN ? ELSE ? END
            FROM src.responses r LEFT JOIN src.journals j ON j.id = r.journal_id
            """)
            bind(orphans, 1, AgentID.claudeCode.rawValue); bind(orphans, 2, server); bind(orphans, 3, Machine.local)
            try stepDone(orphans)
            let spans = try statement("""
            UPDATE sessions SET first_ts=(SELECT MIN(ts) FROM responses WHERE agent=sessions.agent AND session=sessions.id),
                                last_ts=(SELECT MAX(ts) FROM responses WHERE agent=sessions.agent AND session=sessions.id)
            WHERE agent = ? AND id IN (SELECT session FROM src.responses UNION SELECT id FROM src.sessions)
            """)
            bind(spans, 1, AgentID.claudeCode.rawValue)
            try stepDone(spans)
            let srcServer = try scalar("SELECT EXISTS(SELECT 1 FROM src.journals WHERE path LIKE '@%')") != 0; anyServer = anyServer || srcServer
            if anyServer {
                let machine = try statement("INSERT OR IGNORE INTO machines(id, name) VALUES(?, ?)")
                bind(machine, 1, server); bind(machine, 2, Machine.compteurServerName)
                try stepDone(machine)
            }
            let serverCount = Int(try scalar("""
            SELECT COUNT(*) FROM src.responses r JOIN src.journals j ON j.id = r.journal_id WHERE j.path LIKE '@%'
            """))
            let close = try statement("UPDATE imports SET read = ?, added = ? WHERE id = ?")
            sqlite3_bind_int64(close, 1, Int64(read)); sqlite3_bind_int64(close, 2, Int64(added)); sqlite3_bind_int64(close, 3, importID)
            try stepDone(close)
            if failNextWrites > 0 {
                failNextWrites -= 1
                throw DatabaseError(code: SQLITE_IOERR, message: "simulated write error")
            }
            try exec("COMMIT")
            return CompteurImportResult(read: read, added: added, server: serverCount)
        } catch {
            _ = sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
            throw error
        }
    }

    /// True when an import from `source` (a path) is recorded.
    func wasImported(source: String) throws -> Bool {
        let s = try statement("SELECT EXISTS(SELECT 1 FROM imports WHERE source = ?)")
        defer { sqlite3_reset(s) }
        bind(s, 1, source)
        return sqlite3_step(s) == SQLITE_ROW && sqlite3_column_int(s, 0) != 0
    }

    /// Every import recorded, the newest first (Réglages > Données).
    func imports() throws -> [ImportRecord] {
        let s = try statement("SELECT source, at, read, added FROM imports ORDER BY at DESC")
        defer { sqlite3_reset(s) }
        var out: [ImportRecord] = []
        while sqlite3_step(s) == SQLITE_ROW {
            out.append(ImportRecord(source: text(s, 0) ?? "", at: Date(timeIntervalSince1970: sqlite3_column_double(s, 1)),
                                    read: Int(sqlite3_column_int64(s, 2)), added: Int(sqlite3_column_int64(s, 3))))
        }
        return out
    }

    /// For « Tout effacer » (ticket 07): every response with the journals it
    /// was read from (none for an import). The engine decides which of
    /// those journals are still on disk.
    func responseSources() throws -> [(slot: Int, journals: [Int64])] {
        let s = try statement("""
        SELECT r.slot, (SELECT group_concat(l.journal_id) FROM lines l WHERE l.response_id = r.id) FROM responses r
        """)
        defer { sqlite3_reset(s) }
        var out: [(slot: Int, journals: [Int64])] = []
        while sqlite3_step(s) == SQLITE_ROW {
            let ids = (text(s, 1) ?? "").split(separator: ",").compactMap { Int64($0) }
            out.append((Int(sqlite3_column_int64(s, 0)), ids))
        }
        return out
    }

    /// Every journal that the last pass saw on disk: id and path.
    func presentJournals() throws -> [(id: Int64, path: String)] {
        let s = try statement("SELECT id, path FROM journals WHERE absent = 0")
        defer { sqlite3_reset(s) }
        var out: [(id: Int64, path: String)] = []
        while sqlite3_step(s) == SQLITE_ROW { out.append((sqlite3_column_int64(s, 0), text(s, 1) ?? "")) }
        return out
    }
}

/// One import of another app's history, as the database recorded it.
public struct ImportRecord: Sendable, Equatable {
    public var source: String
    public var at: Date
    public var read: Int
    public var added: Int
}
