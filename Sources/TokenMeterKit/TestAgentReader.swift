import Foundation

/// A small fake agent, for tests only: it proves that two readers fill one
/// database without mixing (P-011). Its format is made up and unlike Claude
/// Code's on purpose, with the traps of real agents: input that includes the
/// cache (it subtracts), reasoning tokens apart (shown, never added), a cost
/// it announces itself, a service mode, and lines it cannot understand.
///
/// `<root>/<session>.jsonl`, one turn per line:
/// `{"kind":"turn","id":"t1","at":"2026-11-30T10:00:00Z","model":"…","provider":"…","cwd":"/…",
///   "mode":"flex","tokens":{"input":1200,"cached":200,"output":300,"reasoning":50},"cost":0.0123}`
/// Other kinds of lines are skipped; a turn whose `tokens` cannot be read is unrecognized.
/// See Fixtures/test-agent/README.md.
///
/// Version 2 (ticket 09, for the tests of a reader that changes): a turn may
/// carry its counts under `usage` instead of `tokens` (version 1 does not
/// understand it: unrecognized), and `web` gives its web searches (version 1
/// leaves them at 0).
struct TestAgentReader: AgentReader {
    static let info = AgentInfo(id: .testAgent, name: Lang.current.text("Test Agent", comment: "The name of a fake agent the tests use"), form: .growingLog, precision: .exact, readerVersion: 1)
    let info: AgentInfo
    let roots: [URL]
    private let log = GrowingLog()
    var bytesRead: Int { log.bytesRead.total }

    init(root: URL, version: Int = 1) {
        roots = Self.unique([root])
        var info = Self.info
        info.readerVersion = version
        self.info = info
    }

    func discover() -> [SourceFile] {
        roots.flatMap { root in
            ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).sorted().compactMap { file(root: root, name: $0) }
        }
    }

    func discover(changes: Set<String>, under root: URL) -> Discovery {
        var discovery = Discovery()
        for path in changes where !path.contains("/") && path.hasSuffix(".jsonl") {
            if let f = file(root: root, name: path) { discovery.files.append(f) } else { discovery.missing.append(root.path + "/" + path) }
        }
        return discovery
    }

    private func file(root: URL, name: String) -> SourceFile? {
        guard name.hasSuffix(".jsonl"), name.count > 6, !name.hasPrefix(".") else { return nil }
        let path = root.path + "/" + name
        guard let st = GrowingLog.regularFile(path) else { return nil }
        return SourceFile(agent: info.id, path: path, relative: name, session: String(name.dropLast(6)),
                          folder: root.lastPathComponent, isSubagent: false, size: st.size, mtime: st.mtime)
    }

    func read(_ file: SourceFile, state: JournalState?) throws -> JournalWrite {
        try log.read(file, state: state, info: info) { line, _ in Self.parse(line, session: file.session, version: info.readerVersion) }
    }

    private struct Line: Decodable {
        var kind: String?
        var id: String?
        var at: String?
        var model: String?
        var provider: String?
        var cwd: String?
        var mode: String?
        var tokens: Tokens?
        var usage: Tokens?
        var web: Int?
        var cost: Double?
    }

    private struct Tokens: Decodable {
        var input: Int
        var cached: Int?
        var output: Int
        var reasoning: Int?
    }

    static func parse(_ line: Data, session: String, version: Int = 1) -> LineOutcome {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else {
            return line.range(of: Data("\"tokens\"".utf8)) != nil ? .unrecognized(reason: "broken JSON", at: nil) : .skipped
        }
        guard object["kind"] as? String == "turn" else { return .skipped }
        let at = (object["at"] as? String).flatMap(LogLine.parseTimestamp)
        guard let turn = try? JSONDecoder().decode(Line.self, from: line), let tokens = turn.tokens ?? (version >= 2 ? turn.usage : nil) else {
            return .unrecognized(reason: "unknown tokens", at: at)
        }
        guard let id = turn.id, let at, let model = turn.model else { return .unrecognized(reason: "no id, date or model", at: at) }
        let cached = tokens.cached ?? 0
        let counts = TokenCounts(input: max(0, tokens.input - cached), output: tokens.output, cacheRead: cached,
                                 webSearches: version >= 2 ? turn.web ?? 0 : 0, reasoning: tokens.reasoning ?? 0)
        return .response(Response(
            key: "\(AgentID.testAgent.rawValue):\(session):\(id)", timestamp: at, model: model, sessionID: session,
            isSubagent: false, cwd: turn.cwd, tokens: counts, mode: turn.mode, inferenceGeo: nil, stopReason: "end_turn",
            agent: .testAgent, machine: Machine.local, provider: turn.provider, reportedCost: turn.cost, precision: .exact))
    }
}
