import Foundation

// Taking back Compteur's history (P-016). Compteur is the app Token Meter
// comes from: its database keeps days Claude Code has already deleted from
// its logs, and the sessions of a server whose logs it copied. The import
// opens that database read-only, copies it whole, and adds the copy's
// responses to Token Meter's database (`Database.importCompteur`).

/// What an import did.
public struct CompteurImportResult: Sendable, Equatable {
    /// Responses in Compteur's database.
    public var read: Int
    /// Responses Token Meter did not have yet.
    public var added: Int
    /// Responses of the server, now under the machine « Serveur ».
    public var server: Int

    /// Responses Token Meter already had (read from a journal that is still
    /// there, or imported before): counted once.
    public var alreadyThere: Int { read - added }

    /// What the app says once the import is over: two sentences.
    public func sentences(lang: Lang = .current) -> [String] {
        [lang.text("\(added) responses added from Compteur.", comment: "After importing Compteur's database: responses that were new"),
         lang.text("\(alreadyThere) responses were already counted.", comment: "After importing Compteur's database: responses Token Meter already had, counted once")]
    }
}

public enum CompteurImportError: Error, Equatable {
    /// The file is not a database of Compteur (or of Token Meter's first format).
    case notCompteur
    /// SQLite would have let the import write into the source: refused.
    case sourceNotReadOnly
}

public enum CompteurImport {
    /// Where Compteur keeps its database on this Mac.
    public static var defaultSource: URL {
        URL.homeDirectory.appending(path: "Library/Application Support/Compteur/Compteur.sqlite")
    }

    /// The prefix Compteur puts in front of a server project.
    static let serverPrefix = "serveur:"

    static func isServerProject(_ project: String?) -> Bool { project?.hasPrefix(serverPrefix) == true }

    /// The project of a server session, named as Compteur names it
    /// (`ServerLogs.project(fromCwd:)` in Compteur): `serveur:` in front of
    /// the folder, and a second or third folder of the same repository
    /// (`…/agenda-2`, up to `-99`) counts for the repository. Only for the
    /// server: a folder of this Mac keeps its name. Older Compteur databases
    /// stored some projects before that grouping; it is done again here.
    public static func serverProject(_ project: String) -> String {
        var path = project.hasPrefix(serverPrefix) ? String(project.dropFirst(serverPrefix.count)) : project
        let last = (path as NSString).lastPathComponent
        if let dash = last.lastIndex(of: "-") {
            let base = last[..<dash], number = last[last.index(after: dash)...]
            if !base.isEmpty, (1...2).contains(number.count), number.allSatisfy({ $0 >= "0" && $0 <= "9" }),
               let n = Int(number), n >= 2 {
                path = (path as NSString).deletingLastPathComponent + "/" + base
            }
        }
        return serverPrefix + path
    }

    /// Copies `source` whole into `copy`, never writing to it:
    /// - opened read-only, SQLite itself refusing any write, and copied in one
    ///   read: a consistent picture even while Compteur writes;
    /// - when SQLite cannot open it read-only (a database in WAL mode whose
    ///   app is closed has no `-shm` file, and a read-only connection may not
    ///   make one), its bytes are copied, with its `-wal` file, and the copy
    ///   is opened. The copy must then pass SQLite's own check.
    static func copySource(_ source: URL, to copy: URL) throws {
        let fm = FileManager.default
        do {
            let file = try SQLiteFile(path: source.path, readOnly: true)
            defer { file.close() }
            guard file.isReadOnly else { throw CompteurImportError.sourceNotReadOnly }
            try file.copy(to: copy.path)
            return
        } catch let error as DatabaseError where error.code == 14 { // SQLITE_CANTOPEN
            guard fm.fileExists(atPath: source.path) else { throw error }
        }
        for suffix in ["", "-wal", "-shm", "-journal"] { try? fm.removeItem(atPath: copy.path + suffix) }
        try fm.copyItem(at: source, to: copy)
        if fm.fileExists(atPath: source.path + "-wal") { try fm.copyItem(atPath: source.path + "-wal", toPath: copy.path + "-wal") }
        let file = try SQLiteFile(path: copy.path, readOnly: false)
        defer { file.close() }
        try file.exec("PRAGMA journal_mode=DELETE")
        guard try file.rows("PRAGMA quick_check").first?.first == "ok" else {
            throw DatabaseError(code: 11, message: "the copy of Compteur's database is not whole")
        }
    }
}
