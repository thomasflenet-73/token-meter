import CryptoKit
import Foundation

// Réglages > Données and Agents (ticket 07): what the person can do with
// what Token Meter keeps. Restore a backup, erase everything, choose the
// folder of an agent, and the guard that keeps every test away from the
// real database.

// MARK: The guard

/// Tests and the app's test runs may only change a database that lives in a
/// temporary folder: a mistake in a test can never restore, erase or import
/// into the person's real database.
public enum TestSafety {
    /// True in a test process: XCTest or Swift Testing loaded, or the app
    /// run on a test store (`APP_STORE`).
    public static let isTestRun: Bool = {
        let env = ProcessInfo.processInfo.environment
        if !(env["APP_STORE"] ?? "").isEmpty { return true }
        if env["XCTestConfigurationFilePath"] != nil || env["XCTestSessionIdentifier"] != nil { return true }
        if Bundle.allBundles.contains(where: { $0.bundlePath.hasSuffix(".xctest") }) { return true }
        return NSClassFromString("XCTestCase") != nil
    }()

    /// The folders a test may change a database in.
    public static var temporaryFolders: [String] {
        var folders = ["/tmp/", "/private/tmp/"]
        let temp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        folders.append(temp.hasSuffix("/") ? temp : temp + "/")
        if temp.hasPrefix("/private/") { folders.append(String(temp.dropFirst(8)) + (temp.hasSuffix("/") ? "" : "/")) }
        return folders
    }

    /// True when `database` may be restored, erased or imported into:
    /// always outside tests; in a test only in a temporary folder.
    public static func allows(_ database: URL, inTest: Bool = isTestRun) -> Bool {
        guard inTest else { return true }
        let path = database.standardizedFileURL.path
        return temporaryFolders.contains { path.hasPrefix($0) }
    }

    static func check(_ database: URL) throws {
        guard allows(database) else { throw DataControlError.notATestDatabase(database.path) }
    }
}

public enum DataControlError: Error, Equatable {
    /// A test asked to change a database that is not in a temporary folder.
    case notATestDatabase(String)
    /// The chosen backup cannot be used (damaged, or of an unknown format).
    case unusableBackup
    /// The database of the moment could not be copied before a restore: nothing was changed.
    case cannotKeepCurrent
    /// « Tout effacer » could not delete every file: the marker stays, the next launch tries again.
    case eraseIncomplete([String])
    /// « Tout effacer » could not even start (a full disk): nothing was erased.
    case eraseNotStarted
}

// MARK: Erasing (« Tout effacer »)

/// What erasing would lose for good: the responses whose journals the
/// agents have already deleted (or that came from an import), by day.
public struct ErasePreview: Sendable, Equatable {
    /// Days with at least one response that no journal on this Mac gives any more.
    public var lostDays: Int
    public var lostResponses: Int
    /// Responses in the database now.
    public var responses: Int
    /// Backups that will be deleted with it.
    public var backups: Int

    public init(lostDays: Int, lostResponses: Int, responses: Int, backups: Int) {
        self.lostDays = lostDays
        self.lostResponses = lostResponses
        self.responses = responses
        self.backups = backups
    }
}

/// Erasing in steps that a crash can cut: a marker is written first, and
/// every launch finishes an erase it finds before opening the database.
enum Erase {
    static func markerURL(_ database: URL) -> URL { URL(fileURLWithPath: database.path + ".erasing") }

    /// The files an erase cut short could not delete, while its marker is
    /// there; nil when no erase waits. Looks only, deletes nothing.
    static func leftOver(_ database: URL) -> [String]? {
        let fm = FileManager.default
        guard let data = fm.contents(atPath: markerURL(database).path) else { return nil }
        let extra = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        var paths = Backups(database: database).all().map(\.url.path) + extra
        for suffix in ["", "-wal", "-shm", "-journal"] {
            paths += [database.path + suffix, database.path + ".damaged" + suffix, database.path + ".format1" + suffix]
        }
        paths += [Repair.restoringURL(database).path, Repair.pendingNoticeURL(database).path]
        return paths.filter { fm.fileExists(atPath: $0) }
    }

    /// Starts an erase: the marker names the other files to delete (the prices).
    static func begin(_ database: URL, alsoFiles extra: [URL]) throws {
        try FileManager.default.createDirectory(at: database.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text = extra.map(\.path).joined(separator: "\n")
        try Data(text.utf8).write(to: markerURL(database), options: .atomic)
    }

    /// Deletes every file Token Meter keeps for this database, then the
    /// marker. Nothing else: the agents' logs and other apps' files are
    /// never named here. Does nothing without a marker. Returns nil when
    /// there was no marker, else the files that are still there (the marker
    /// then stays: the next opening tries again).
    @discardableResult
    static func finishInterrupted(_ database: URL) -> [String]? {
        let fm = FileManager.default
        let marker = markerURL(database)
        guard let data = fm.contents(atPath: marker.path) else { return nil }
        let extra = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        // The backups first: a database left without them is never restored from one.
        let backups = Backups(database: database)
        for file in backups.all() { try? fm.removeItem(at: file.url) }
        let stem = database.deletingPathExtension().lastPathComponent + "-"
        for name in (try? fm.contentsOfDirectory(atPath: backups.folder.path)) ?? [] where name.hasPrefix(stem) {
            try? fm.removeItem(at: backups.folder.appendingPathComponent(name))
        }
        if (try? fm.contentsOfDirectory(atPath: backups.folder.path))?.isEmpty == true { try? fm.removeItem(at: backups.folder) }
        var paths: [String] = []
        for suffix in ["", "-wal", "-shm", "-journal"] {
            paths.append(database.path + suffix)
            paths.append(database.path + ".damaged" + suffix)
            paths.append(database.path + ".format1" + suffix)
        }
        paths += [Repair.restoringURL(database).path, Repair.pendingNoticeURL(database).path]
        for path in paths + extra { try? fm.removeItem(atPath: path) }
        // A folder of extra files left empty goes too (`Prices/`).
        for folder in Set(extra.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }) {
            if (try? fm.contentsOfDirectory(atPath: folder))?.isEmpty == true { try? fm.removeItem(atPath: folder) }
        }
        // Whatever could not be deleted keeps the marker: a backup left beside
        // a deleted database would otherwise be taken back at the next launch.
        let left = (paths + extra + backups.all().map(\.url.path)).filter { fm.fileExists(atPath: $0) }
        if left.isEmpty { try? fm.removeItem(at: marker) }
        return left
    }
}

// MARK: Restoring

extension Backups {
    /// How many copies made before a restore are kept.
    static let keepBeforeRestore = 3

    /// A new copy of the database as it is just before a restore: restoring
    /// it undoes the restore. Named by the second, so a second restore never
    /// replaces the copy made before the first.
    func beforeRestoreURL(at date: Date) -> URL {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let stamp = String(format: "%04d%02d%02d-%02d%02d%02d", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!)
        var url = folder.appendingPathComponent("\(database.deletingPathExtension().lastPathComponent)-before-restore-\(stamp).sqlite")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(database.deletingPathExtension().lastPathComponent)-before-restore-\(stamp)-\(n).sqlite")
            n += 1
        }
        return url
    }

    /// Keeps the three newest copies made before a restore, the one just
    /// made (`keeping`), and the one with the most responses: trying several
    /// backups in a row never loses the database the person started from.
    func pruneBeforeRestore(keeping: URL? = nil) {
        let copies = all().filter { $0.kind == .beforeRestore }
        let fullest = copies.max { (Self.healthyResponses($0.url) ?? -1) < (Self.healthyResponses($1.url) ?? -1) }
        for old in copies.dropFirst(Self.keepBeforeRestore)
        where old.url.standardizedFileURL != keeping?.standardizedFileURL && old.url != fullest?.url {
            try? FileManager.default.removeItem(at: old.url)
        }
    }

    /// A database SQLite cannot read, or one with nothing in it yet: the only
    /// kind a restore may put aside when it cannot copy it first. A healthy
    /// database of a newer format is neither: it is never touched.
    static func isUnreadableOrEmpty(_ url: URL) -> Bool {
        guard let file = try? SQLiteFile(path: url.path, readOnly: true) else { return true }
        defer { file.close() }
        guard let check = try? file.rows("PRAGMA quick_check"), check.count == 1, check.first?.first == "ok" else { return true }
        guard let version = try? file.int("PRAGMA user_version") else { return true }
        return version == 0
    }
}

// MARK: Agents cut

/// The agents the person cut, kept beside the database (`<database>.agents.json`)
/// and not only in it: « Tout effacer » and a restore replace the database,
/// never this file, so a cut agent stays cut. The engine sets the database
/// from it each time it opens one. Absent: the database says (an older app).
enum CutAgents {
    static func url(_ database: URL) -> URL { URL(fileURLWithPath: database.path + ".agents.json") }

    static func read(_ database: URL) -> Set<AgentID>? {
        guard let data = try? Data(contentsOf: url(database)),
              let ids = try? JSONDecoder().decode([String].self, from: data) else { return nil }
        return Set(ids.map { AgentID($0) })
    }

    static func write(_ cut: Set<AgentID>, _ database: URL) throws {
        let data = try JSONEncoder().encode(cut.map(\.rawValue).sorted())
        try data.write(to: url(database), options: .atomic)
    }
}

// MARK: Folders of the agents

/// A folder the person chose for an agent in Réglages > Agents. It comes
/// before the folders found on the Mac: only it is read for that agent.
public enum AgentFolders {
    /// The folders an agent reads when `chosen` is set: Claude Code takes
    /// `projects` inside the chosen folder when there is one (the person
    /// may pick `~/.claude` or `~/.claude/projects`); Codex takes `sessions`
    /// and `archived_sessions` inside a Codex home, else the folder itself.
    public static func roots(for agent: AgentID, chosen: URL) -> [URL] {
        let fm = FileManager.default
        func isFolder(_ url: URL) -> Bool {
            var directory: ObjCBool = false
            return fm.fileExists(atPath: url.path, isDirectory: &directory) && directory.boolValue
        }
        let folder = URL(fileURLWithPath: chosen.path, isDirectory: true)
        switch agent {
        case .claudeCode:
            let projects = folder.appending(path: "projects", directoryHint: .isDirectory)
            return [isFolder(projects) ? projects : folder]
        case .codex:
            let inside = [folder.appending(path: "sessions", directoryHint: .isDirectory),
                          folder.appending(path: "archived_sessions", directoryHint: .isDirectory)]
            return inside.contains(where: isFolder) ? inside : [folder]
        default:
            return [folder]
        }
    }
}

// MARK: Discreet mode

/// Mode discret (P-027): each project gets a number, « Projet 1 », in the
/// order it was first used. A number never changes while the mode is on:
/// projects that appear later take the next numbers.
public struct ProjectNumbers: Sendable, Equatable {
    /// The numbers, by a print of each project's path (`key(_:)`), never the
    /// path itself: the app keeps this table in its preferences, which
    /// « Tout effacer » does not erase, and a path names the project.
    public private(set) var numbers: [String: Int] = [:]

    public init() {}

    /// Numbers kept from before (the app keeps them while the mode stays on, across launches).
    public init(numbers: [String: Int]) { self.numbers = numbers }

    public var isEmpty: Bool { numbers.isEmpty }

    /// The print a path is kept under: its SHA-256, in hexadecimal.
    public static func key(_ path: String) -> String {
        SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Gives a number to every project of `snapshot` that has none yet:
    /// first used first, then by path.
    public mutating func extend(with snapshot: UsageSnapshot) {
        var first: [String: Date] = [:]
        for s in snapshot.sessions {
            guard let p = s.project, number(of: p) == nil else { continue }
            first[p] = min(first[p] ?? s.first, s.first)
        }
        for row in snapshot.rows {
            guard let p = row.project, first[p] == nil, number(of: p) == nil else { continue }
            first[p] = row.day.date()
        }
        var next = (numbers.values.max() ?? 0) + 1
        for (path, _) in first.sorted(by: { ($0.value, $0.key) < ($1.value, $1.key) }) {
            numbers[Self.key(path)] = next
            next += 1
        }
    }

    public func number(of path: String) -> Int? { numbers[Self.key(path)] }
}
