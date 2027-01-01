import Foundation
import SQLite3

// Keeping the history (P-015): a copy of the database every day, the seven
// last ones kept, and a damaged database replaced by the newest healthy copy.
// Everything here works on files, with connections of its own: the live
// database is only ever read, so the app keeps reading and writing meanwhile.

/// One SQLite file opened outside `Database`: a backup, a copy being made,
/// Compteur's database. One instance, one connection, one thread at a time.
final class SQLiteFile {
    private(set) var handle: OpaquePointer?
    let path: String

    init(path: String, readOnly: Bool) throws {
        self.path = path
        var h: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        let rc = sqlite3_open_v2(path, &h, flags, nil)
        guard rc == SQLITE_OK, let h else {
            let message = h.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            if let h { sqlite3_close_v2(h) }
            throw DatabaseError(code: rc, message: message)
        }
        handle = h
        sqlite3_busy_timeout(h, 10_000)
    }

    deinit { close() }

    func close() {
        if let handle { sqlite3_close_v2(handle) }
        handle = nil
    }

    /// True when SQLite itself refuses every write on this connection.
    var isReadOnly: Bool { handle.map { sqlite3_db_readonly($0, "main") == 1 } ?? true }

    func exec(_ sql: String) throws {
        guard let handle else { throw DatabaseError(code: SQLITE_MISUSE, message: "closed") }
        var err: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(handle, sql, nil, nil, &err)
        if rc != SQLITE_OK {
            let message = err.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(handle))
            sqlite3_free(err)
            throw DatabaseError(code: rc, message: message)
        }
    }

    /// Every row of a query, each column as text (nil for NULL).
    func rows(_ sql: String, _ args: [String] = []) throws -> [[String?]] {
        guard let handle else { throw DatabaseError(code: SQLITE_MISUSE, message: "closed") }
        var s: OpaquePointer?
        let rc = sqlite3_prepare_v2(handle, sql, -1, &s, nil)
        guard rc == SQLITE_OK, let s else { throw DatabaseError(code: rc, message: String(cString: sqlite3_errmsg(handle))) }
        defer { sqlite3_finalize(s) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, a) in args.enumerated() { sqlite3_bind_text(s, Int32(i + 1), a, -1, transient) }
        var out: [[String?]] = []
        while true {
            let step = sqlite3_step(s)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw DatabaseError(code: step, message: String(cString: sqlite3_errmsg(handle))) }
            out.append((0..<sqlite3_column_count(s)).map { i in sqlite3_column_text(s, i).map { String(cString: $0) } })
        }
        return out
    }

    func int(_ sql: String) throws -> Int64 {
        Int64(try rows(sql).first?.first.flatMap { $0 } ?? "0") ?? 0
    }

    /// Copies this whole database into a new file at `path`, in one read
    /// (a consistent picture even while another connection writes), and
    /// leaves the copy in rollback mode so it opens read-only anywhere.
    func copy(to path: String) throws {
        guard let handle else { throw DatabaseError(code: SQLITE_MISUSE, message: "closed") }
        try Self.copy(handle, to: path)
    }

    /// The same, from any open connection (the live database's own, before a change of format).
    static func copy(_ handle: OpaquePointer, to path: String) throws {
        let fm = FileManager.default
        for suffix in ["", "-wal", "-shm", "-journal"] { try? fm.removeItem(atPath: path + suffix) }
        let destination = try SQLiteFile(path: path, readOnly: false)
        defer {
            destination.close()
            // The copy is one file: nothing of its own stays beside it.
            for suffix in ["-wal", "-shm", "-journal"] { try? fm.removeItem(atPath: path + suffix) }
        }
        guard let backup = sqlite3_backup_init(destination.handle, "main", handle, "main") else {
            throw DatabaseError(code: sqlite3_errcode(destination.handle), message: String(cString: sqlite3_errmsg(destination.handle)))
        }
        let rc = sqlite3_backup_step(backup, -1)
        sqlite3_backup_finish(backup)
        guard rc == SQLITE_DONE else { throw DatabaseError(code: rc, message: "backup failed") }
        try destination.exec("PRAGMA journal_mode=DELETE")
    }
}

/// A copy of the database in the `Backups` folder next to it.
public struct BackupFile: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// One per day, the seven last ones kept: `TokenMeter-2026-12-27.sqlite`.
        case daily(DayKey)
        /// Made just before the database changes format: `TokenMeter-before-format3.sqlite`.
        case beforeFormat(Int)
        /// The database as it was just before a restore (ticket 07), the three last ones kept:
        /// `TokenMeter-before-restore-20261227-214500.sqlite`.
        case beforeRestore
    }
    public var url: URL
    public var kind: Kind
}

/// The `Backups` folder of one database.
struct Backups: Sendable {
    /// How many daily copies are kept.
    static let keep = 7
    let database: URL

    var folder: URL { database.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true) }
    private var stem: String { database.deletingPathExtension().lastPathComponent }

    func dailyURL(_ day: DayKey) -> URL { folder.appendingPathComponent("\(stem)-\(day).sqlite") }
    func beforeFormatURL(_ version: Int32) -> URL { folder.appendingPathComponent("\(stem)-before-format\(version).sqlite") }

    /// Every copy, daily ones newest first, then the ones made before a change
    /// of format, newest format first, then the ones made before a restore, newest first.
    func all() -> [BackupFile] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var daily: [BackupFile] = []
        var formats: [BackupFile] = []
        var restore: [BackupFile] = []
        for name in names where name.hasPrefix(stem + "-") && name.hasSuffix(".sqlite") {
            let middle = String(name.dropFirst(stem.count + 1).dropLast(7))
            let url = folder.appendingPathComponent(name)
            if middle.hasPrefix("before-restore-") {
                restore.append(BackupFile(url: url, kind: .beforeRestore))
            } else if middle.hasPrefix("before-format"), let n = Int(middle.dropFirst(13)) {
                formats.append(BackupFile(url: url, kind: .beforeFormat(n)))
            } else if let day = Self.day(middle) {
                daily.append(BackupFile(url: url, kind: .daily(day)))
            }
        }
        func dayOf(_ b: BackupFile) -> DayKey { if case .daily(let d) = b.kind { d } else { DayKey(year: 0, month: 1, day: 1) } }
        func formatOf(_ b: BackupFile) -> Int { if case .beforeFormat(let n) = b.kind { n } else { 0 } }
        return daily.sorted { dayOf($0) > dayOf($1) } + formats.sorted { formatOf($0) > formatOf($1) }
            + restore.sorted { $0.url.lastPathComponent > $1.url.lastPathComponent }
    }

    static func day(_ text: String) -> DayKey? {
        let parts = text.split(separator: "-")
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        return DayKey(year: y, month: m, day: d)
    }

    /// A copy SQLite finds whole, of a format this Token Meter can open, with its tables:
    /// the number of responses it holds, nil when it cannot be used.
    ///
    /// Today's copy may be made again meanwhile and take this one's place: macOS
    /// then fails the reading of the old file (`SQLITE_IOERR_VNODE`), which says
    /// nothing about the new one. That one is read instead.
    static func healthyResponses(_ url: URL) -> Int64? {
        func file() -> Int? { (try? FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int) ?? nil }
        for _ in 0..<5 {
            let before = file()
            if let count = responsesOfHealthyFile(url) { return count }
            if file() == before { return nil }
        }
        return nil
    }

    private static func responsesOfHealthyFile(_ url: URL) -> Int64? {
        guard let file = try? SQLiteFile(path: url.path, readOnly: true) else { return nil }
        defer { file.close() }
        guard let check = try? file.rows("PRAGMA quick_check"), check.count == 1, check.first?.first == "ok",
              let version = try? file.int("PRAGMA user_version"), version >= 2, version <= Int64(Database.schemaVersion),
              let count = try? file.int("SELECT COUNT(*) FROM responses") else { return nil }
        return count
    }

    /// Copies the live database to `url`, through its own read-only
    /// connection: writers and readers of the live database go on meanwhile.
    /// The copy is written under a temporary name, checked, then moved into
    /// place, so a copy cut in the middle never takes the place of a good one.
    func copy(to url: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        sweepPartials()
        // A name of its own: two copies of the same day at once never mix.
        let partial = url.path + ".\(UUID().uuidString).partial"
        let source = try SQLiteFile(path: database.path, readOnly: true)
        defer { source.close() }
        do {
            try source.copy(to: partial)
            guard Self.healthyResponses(URL(fileURLWithPath: partial)) != nil else {
                throw DatabaseError(code: SQLITE_CORRUPT, message: "the copy is not whole")
            }
            try Self.moveInPlace(partial, url.path)
        } catch {
            try? FileManager.default.removeItem(atPath: partial)
            throw error
        }
    }

    /// Copies cut in the middle by a crash or a forced quit (`.partial`, and
    /// their `-journal`) would stay forever. A copy takes well under a
    /// minute: an older one is left over, never one under way.
    func sweepPartials(olderThan age: TimeInterval = 60, now: Date = Date()) {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.contains(".partial") {
            let path = folder.appendingPathComponent(name).path
            let date = (try? fm.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
            if now.timeIntervalSince(date) > age { try? fm.removeItem(atPath: path) }
        }
    }

    /// `rename`: the file at `to`, if any, is replaced in one step; no moment without one.
    static func moveInPlace(_ from: String, _ to: String) throws {
        guard rename(from, to) == 0 else {
            throw DatabaseError(code: SQLITE_IOERR, message: String(cString: strerror(errno)))
        }
    }

    enum DailyOutcome: Equatable {
        case made(URL)
        /// Today's copy was already there.
        case already
        /// The database holds far fewer responses than the newest copy: no
        /// copy today, and no old copy removed, so a database emptied by
        /// mistake never pushes the good copies out.
        case skippedSmaller(live: Int64, newest: Int64)
    }

    /// Today's copy, unless it exists (`again`: made anew, after an import),
    /// then only the seven newest daily copies are kept.
    func makeDaily(day: DayKey, again: Bool = false) throws -> DailyOutcome {
        let url = dailyURL(day)
        if !again, FileManager.default.fileExists(atPath: url.path) { return .already }
        let existing = all().filter { if case .daily = $0.kind { true } else { false } }
        if let newest = existing.first, let kept = Self.healthyResponses(newest.url), kept > 0 {
            let source = try SQLiteFile(path: database.path, readOnly: true)
            let live = try source.int("SELECT COUNT(*) FROM responses")
            source.close()
            if live * 10 < kept * 9 { return .skippedSmaller(live: live, newest: kept) }
        }
        try copy(to: url)
        let daily = all().filter { if case .daily = $0.kind { true } else { false } }
        for old in daily.dropFirst(Self.keep) { try? FileManager.default.removeItem(at: old.url) }
        return .made(url)
    }

    /// The newest copy that can be used: daily ones first, then the ones made before a change of format.
    func newestHealthy() -> BackupFile? {
        all().first { Self.healthyResponses($0.url) != nil }
    }
}

/// Replacing a damaged database, so that a cut at any moment leaves either
/// the damaged file or the copy in place, never nothing.
enum Repair {
    static func restoringURL(_ database: URL) -> URL { URL(fileURLWithPath: database.path + ".restoring") }
    /// The notice of a database rebuilt without a backup, until the new database holds it.
    static func pendingNoticeURL(_ database: URL) -> URL { URL(fileURLWithPath: database.path + ".repair-notice") }

    /// A database that is gone or empty, or whose header no format of Token
    /// Meter writes, while a healthy copy is there to take its place. With
    /// no copy, it is a first launch (or a new start) and nothing is lost.
    static func looksLost(_ database: URL) -> Bool {
        let backups = Backups(database: database)
        guard !backups.all().isEmpty else { return false }
        let fm = FileManager.default
        let size = (try? fm.attributesOfItem(atPath: database.path)[.size] as? Int) ?? 0
        let lost: Bool
        if !fm.fileExists(atPath: database.path) || size == 0 {
            // Whatever its `-wal` holds: SQLite drops the log of an empty file
            // and starts anew. A replacement cut in the middle was finished before.
            lost = true
        } else if let file = try? SQLiteFile(path: database.path, readOnly: true) {
            defer { file.close() }
            let version = (try? file.int("PRAGMA user_version")) ?? -1
            let tables = (try? file.int("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='responses'")) ?? 0
            // 0 with tables: the header was wiped. Below 0 or past 1000: no format will ever get there.
            lost = (version == 0 && tables > 0) || version < 0 || version > 1000
        } else {
            lost = false // SQLite's own check decides.
        }
        return lost && backups.newestHealthy() != nil
    }

    /// A replacement cut between its two moves: the copy is put in place.
    /// A copy left beside a database that is there is dropped.
    static func finishInterrupted(_ database: URL) {
        let fm = FileManager.default
        let restoring = restoringURL(database)
        guard fm.fileExists(atPath: restoring.path) else { return }
        if fm.fileExists(atPath: database.path) {
            try? fm.removeItem(at: restoring)
        } else {
            for suffix in ["-wal", "-shm"] { try? fm.removeItem(atPath: database.path + suffix) }
            try? fm.moveItem(at: restoring, to: database)
        }
    }

    /// Sets the damaged database aside (`<name>.damaged`, with its `-wal`,
    /// only the last one kept) and puts the newest healthy copy in its place,
    /// marked with the notice the app shows. Without a usable copy, the place
    /// is left empty: the engine starts a new database and reads the logs.
    @discardableResult
    static func replace(_ database: URL, now: Date) throws -> RepairNotice {
        let fm = FileManager.default
        let backups = Backups(database: database)
        let restoring = restoringURL(database)
        var notice = RepairNotice(at: now, backupDay: nil)
        try? fm.removeItem(at: restoring)
        if let copy = backups.newestHealthy() {
            try fm.copyItem(at: copy.url, to: restoring)
            switch copy.kind {
            case .daily(let day): notice.backupDay = day.description
            case .beforeFormat, .beforeRestore:
                let attributes = try? fm.attributesOfItem(atPath: copy.url.path)
                let date = (attributes?[.modificationDate] as? Date) ?? now
                notice.backupDay = DayKey(date).description
            }
            let file = try SQLiteFile(path: restoring.path, readOnly: false)
            // SQLite's quick check does not compare indexes to their tables: a
            // copy taken from a file with a damaged index carries it, and the
            // next read would fail again on it. Rebuilt from the tables here.
            try file.exec("REINDEX")
            try file.exec("CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)")
            let quoted = notice.json.replacingOccurrences(of: "'", with: "''")
            try file.exec("INSERT INTO meta(key,value) VALUES('\(RepairNotice.metaKey)','\(quoted)') ON CONFLICT(key) DO UPDATE SET value=excluded.value")
            file.close()
        } else {
            // Written before anything moves: a cut after it still tells the person.
            try Data(notice.json.utf8).write(to: pendingNoticeURL(database), options: .atomic)
        }
        let aside = database.path + ".damaged"
        for suffix in ["", "-wal", "-shm"] { try? fm.removeItem(atPath: aside + suffix) }
        for suffix in ["", "-wal", "-shm"] where fm.fileExists(atPath: database.path + suffix) {
            try fm.moveItem(atPath: database.path + suffix, toPath: aside + suffix)
        }
        if fm.fileExists(atPath: restoring.path) { try fm.moveItem(at: restoring, to: database) }
        return notice
    }
}
