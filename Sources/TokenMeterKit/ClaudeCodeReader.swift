import Foundation

/// Claude Code's reader: journals that only grow, one per session, under a
/// `projects` folder (S-001, S-003). Files are opened read-only and never written.
///
/// Where it looks: every folder of `CLAUDE_CONFIG_DIR` (comma separated),
/// then `~/.config/claude` and `~/.claude` (ccusage drops the last two when
/// the variable is set; Token Meter keeps them); in each, the `projects` folder.
struct ClaudeCodeReader: AgentReader {
    // Verified on real journals of the Mac of departure, against ccusage (tickets 02 and 06).
    static let info = AgentInfo(id: .claudeCode, name: "Claude Code", form: .growingLog, precision: .exact, readerVersion: 2, verified: true)
    let info: AgentInfo
    /// `projects` folders, in order: when one journal is under two of them,
    /// both give the same keys and it counts once.
    let roots: [URL]
    private let log = GrowingLog()
    var bytesRead: Int { log.bytesRead.total }

    /// `version`: tests only, a later version of this reader (ticket 09 reads again what an older one read).
    init(roots: [URL], version: Int = Self.info.readerVersion) {
        self.roots = Self.unique(roots)
        var info = Self.info
        info.readerVersion = version
        self.info = info
    }

    /// The `projects` folders for this environment. `environment` is the
    /// app's, completed with the login shell's (`ShellEnvironment`): an app
    /// opened from the Finder does not get the variables of a terminal.
    static func folders(environment: [String: String], home: URL) -> [URL] {
        let custom = (environment["CLAUDE_CONFIG_DIR"] ?? "")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .map { path in
                let expanded = path == "~" ? home.path : path.hasPrefix("~/") ? home.path + path.dropFirst(1) : path
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
        // The usual folders stay: sessions written before the variable was
        // set, or by another profile, are still there.
        let configs = custom + [home.appending(path: ".config/claude", directoryHint: .isDirectory),
                                home.appending(path: ".claude", directoryHint: .isDirectory)]
        return unique(configs.map { $0.appending(path: "projects", directoryHint: .isDirectory) })
    }

    // MARK: Discovery

    /// The layout of a path relative to a root, nil when it is not a
    /// journal: only `<project>/<x>.jsonl` and `<project>/<session>/subagents/<x>.jsonl`.
    static func layout(of relative: [String]) -> (session: String, folder: String, isSubagent: Bool)? {
        guard let last = relative.last, last.hasSuffix(".jsonl"), last.count > 6, !last.hasPrefix(".") else { return nil }
        if relative.count == 2 {
            return (String(last.dropLast(6)), relative[0], false)
        }
        // Anywhere under `subagents/`, workflow folders included.
        if relative.count >= 4, relative[2] == "subagents" {
            return (relative[1], relative[0], true)
        }
        return nil
    }

    func discover() -> [SourceFile] {
        roots.flatMap { discover(root: $0, project: nil) }
    }

    func discover(changes: Set<String>, under root: URL) -> Discovery {
        var discovery = Discovery()
        var projects = Set<String>()
        var files: [String] = []
        for path in changes {
            let parts = path.split(separator: "/").map(String.init)
            guard let first = parts.first else { continue }
            if parts.last?.hasSuffix(".jsonl") == true, Self.layout(of: parts) != nil {
                files.append(path)
            } else if parts.count <= 3 || parts[2] == "subagents" {
                projects.insert(first)
            }
        }
        for project in projects.sorted() {
            discovery.files += discover(root: root, project: project)
            discovery.rescanned.append(root.path + "/" + project + "/")
        }
        for path in files where !projects.contains(String(path.split(separator: "/")[0])) {
            if let file = file(root: root, parts: path.split(separator: "/").map(String.init)) {
                discovery.files.append(file)
            } else {
                discovery.missing.append(root.path + "/" + path)
            }
        }
        return discovery
    }

    /// Every journal under a root, or under one of its project folders.
    private func discover(root: URL, project: String?) -> [SourceFile] {
        let fm = FileManager.default
        var found: [SourceFile] = []
        let projects = project.map { [$0] } ?? ((try? fm.contentsOfDirectory(atPath: root.path)) ?? []).sorted()
        for p in projects where !p.hasPrefix(".") {
            let pdir = root.path + "/" + p
            guard let entries = try? fm.contentsOfDirectory(atPath: pdir) else { continue }
            for e in entries.sorted() {
                if e.hasSuffix(".jsonl") {
                    if let f = file(root: root, parts: [p, e]) { found.append(f) }
                } else if !e.contains(".") {
                    // A session folder: look for `subagents/` only.
                    let sdir = pdir + "/" + e + "/subagents"
                    guard fm.fileExists(atPath: sdir) else { continue }
                    discoverBelow(root: root, dir: sdir, parts: [p, e, "subagents"], into: &found)
                }
            }
        }
        return found
    }

    private func discoverBelow(root: URL, dir: String, parts: [String], into found: inout [SourceFile]) {
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return }
        for f in entries.sorted() {
            if f.hasSuffix(".jsonl") {
                if let file = file(root: root, parts: parts + [f]) { found.append(file) }
            } else if f != ".DS_Store" {
                discoverBelow(root: root, dir: dir + "/" + f, parts: parts + [f], into: &found)
            }
        }
    }

    /// One journal, nil when the path is not one or the file does not exist.
    private func file(root: URL, parts: [String]) -> SourceFile? {
        guard let layout = Self.layout(of: parts) else { return nil }
        let relative = parts.joined(separator: "/")
        let path = root.path + "/" + relative
        guard let st = GrowingLog.regularFile(path) else { return nil }
        return SourceFile(agent: info.id, path: path, relative: relative, session: layout.session, folder: layout.folder,
                          isSubagent: layout.isSubagent, size: st.size, mtime: st.mtime)
    }

    // MARK: Reading

    func read(_ file: SourceFile, state: JournalState?) throws -> JournalWrite {
        try log.read(file, state: state, info: info) { line, offset in
            LogLine.classify(line, journal: file.relative, offset: offset, sessionID: file.session, isSubagent: file.isSubagent)
        }
    }
}
