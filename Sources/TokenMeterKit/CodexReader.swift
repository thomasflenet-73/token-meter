import Foundation

/// Codex's reader (P-012): journals that only grow, one per session
/// ("rollouts"), under `sessions/` and `archived_sessions/` of `$CODEX_HOME`
/// (comma separated), or of `~/.codex` when it is not set. Old journals may
/// be compressed (`.jsonl.zst`). Files are opened read-only and never written.
///
/// A response is a new token reading: an `event_msg` line whose payload is
/// `token_count`, with `info.last_token_usage` (this request) and
/// `info.total_token_usage` (the thread's running total). The traps, after
/// ccusage (MIT) and Codex's own code:
/// - The same reading is often written twice in a row: a reading whose
///   running total did not move is not a response.
/// - `input_tokens` includes the cache, read (`cached_input_tokens`) and
///   written (`cache_write_input_tokens`): both are taken out of the input.
///   `reasoning_output_tokens` is inside `output_tokens`: shown, never added.
/// - A copied session (a fork, a subagent given its parent's history) starts
///   with its parent's readings, sometimes under the date of the copy. A
///   response's key is made of the running total and the request's counts,
///   never of the file or the date, so a copied reading has the key of the
///   original and counts once (the oldest date wins); the child's own
///   requests have new running totals, so they count.
/// - The same session in `sessions/` and `archived_sessions/`, or compressed
///   and not, gives the same keys: once. Next to its plain copy, a compressed
///   one is not read at all (Codex reads the plain one).
/// - The model comes from the last `turn_context` above; none: « Modèle
///   inconnu » (`ModelName.unknown`), so « Prix inconnu ».
/// - The service tier comes from the last `thread_settings_applied`:
///   `priority` (and the old `fast`) is "fast", `flex` and `ultrafast` keep
///   their name, `default` and `standard` are the standard price; a tier it
///   does not know is kept as it is and has no price.
/// - A remote compaction's usage (`token_usage_record` whose `response_id` a
///   `compacted` line names, in either order) is a response of its own,
///   unless a token reading between the two already counted it (a local
///   compaction).
/// - A session with no token reading at all is marked incomplete (format 4).
struct CodexReader: AgentReader {
    static let info = AgentInfo(id: .codex, name: "Codex", form: .growingLog, precision: .exact, readerVersion: 3)
    var info: AgentInfo { Self.info }
    /// `sessions` and `archived_sessions` of every Codex home, in order.
    let roots: [URL]
    private let log = GrowingLog()
    var bytesRead: Int { log.bytesRead.total }

    init(roots: [URL]) {
        self.roots = Self.unique(roots)
    }

    /// The folders for this environment: those of `CODEX_HOME` when it is
    /// set (comma separated, like ccusage), otherwise `~/.codex`.
    static func folders(environment: [String: String], home: URL) -> [URL] {
        let custom = (environment["CODEX_HOME"] ?? "")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .map { path in
                let expanded = path == "~" ? home.path : path.hasPrefix("~/") ? home.path + path.dropFirst(1) : path
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
        let homes = custom.isEmpty ? [home.appending(path: ".codex", directoryHint: .isDirectory)] : custom
        return unique(homes.flatMap { [$0.appending(path: "sessions", directoryHint: .isDirectory),
                                       $0.appending(path: "archived_sessions", directoryHint: .isDirectory)] })
    }

    // MARK: Discovery

    static let plain = ".jsonl"
    static let compressed = ".jsonl.zst"

    func discover() -> [SourceFile] {
        var found: [SourceFile] = []
        for root in roots { walk(root: root, dir: root.path, into: &found) }
        return found
    }

    func discover(changes: Set<String>, under root: URL) -> Discovery {
        var discovery = Discovery()
        var seen = Set<String>()
        func add(_ f: SourceFile) { if seen.insert(f.path).inserted { discovery.files.append(f) } }
        let fm = FileManager.default
        for change in changes.sorted() {
            let path = root.path + "/" + change
            if change.hasSuffix(Self.compressed) {
                if let f = file(root: root, path: path) { add(f) } else if !fm.fileExists(atPath: path) { discovery.missing.append(path) }
            } else if change.hasSuffix(Self.plain) {
                if let f = file(root: root, path: path) { add(f) } else { discovery.missing.append(path) }
                // The plain copy went away: its compressed copy is now the one to read.
                if let z = file(root: root, path: path + ".zst") { add(z) }
            } else {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                    var below: [SourceFile] = []
                    walk(root: root, dir: path, into: &below)
                    below.forEach(add)
                }
                // Listed whole (or gone): a known file under it that was not found is gone.
                discovery.rescanned.append(path + "/")
            }
        }
        return discovery
    }

    private func walk(root: URL, dir: String, into found: inout [SourceFile]) {
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return }
        for name in entries.sorted() where !name.hasPrefix(".") {
            let path = dir + "/" + name
            if name.hasSuffix(Self.plain) || name.hasSuffix(Self.compressed) {
                if let f = file(root: root, path: path) { found.append(f) }
            } else if !name.contains(".") || GrowingLog.regularFile(path) == nil {
                walk(root: root, dir: path, into: &found)
            }
        }
    }

    /// One journal, nil when the path is not one, does not exist, or is a
    /// compressed copy next to its plain one.
    private func file(root: URL, path: String) -> SourceFile? {
        let name = (path as NSString).lastPathComponent
        let isCompressed = name.hasSuffix(Self.compressed)
        guard !name.hasPrefix("."), isCompressed || name.hasSuffix(Self.plain) else { return nil }
        if isCompressed, GrowingLog.regularFile(String(path.dropLast(4))) != nil { return nil }
        guard let st = GrowingLog.regularFile(path) else { return nil }
        let stem = String(name.dropLast(isCompressed ? Self.compressed.count : Self.plain.count))
        guard !stem.isEmpty else { return nil }
        let relative = String(path.dropFirst(root.path.count + 1))
        return SourceFile(agent: info.id, path: path, relative: relative, session: Self.sessionID(stem: stem),
                          folder: root.lastPathComponent, isSubagent: false, size: st.size, mtime: st.mtime)
    }

    /// The thread id at the end of a rollout's name
    /// (`rollout-2026-03-31T17-58-37-<uuid>`), or the whole name.
    static func sessionID(stem: String) -> String {
        guard stem.count >= 36 else { return stem }
        let tail = String(stem.suffix(36))
        let dashes = tail.enumerated().filter { $0.element == "-" }.map(\.offset)
        let hex = tail.allSatisfy { $0 == "-" || $0.isHexDigit }
        return dashes == [8, 13, 18, 23] && hex ? tail.lowercased() : stem
    }

    // MARK: Reading

    func read(_ file: SourceFile, state: JournalState?) throws -> JournalWrite {
        let finish: (Memory, inout JournalWrite) -> Void = { memory, write in
            write.knowsSessionPrecision = true
            write.sessionPrecision = memory.readings == 0 ? .incomplete : nil
            // The project comes from the session's own `session_meta`, even with no response.
            if write.firstCwd == nil { write.firstCwd = memory.cwd }
        }
        if file.path.hasSuffix(Self.compressed) {
            return try log.readCompressed(file, state: state, info: info, fresh: Memory(), parse: { line, _, memory in
                Self.parse(line, session: file.session, memory: &memory)
            }, finish: finish)
        }
        return try log.read(file, state: state, info: info, fresh: Memory(), parse: { line, _, memory in
            Self.parse(line, session: file.session, memory: &memory)
        }, finish: finish)
    }

    /// What the reader remembers from one line to the next, kept in the
    /// journal's cursor.
    struct Memory: Codable, Equatable {
        /// The session's own `session_meta` was seen (a copied one follows it in a fork).
        var meta = false
        var cwd: String?
        var provider: String?
        var subagent = false
        var model: String?
        /// nil: standard.
        var mode: String?
        /// The running total of the last reading that had one.
        var total: Usage?
        /// The running total rebuilt from the requests, for readings with no total.
        var rebuilt = Usage()
        /// The key of the last reading, nil when it was not a response, and its own usage:
        /// the same reading again repeats it.
        var lastKey: String?
        var lastUsage: Usage?
        /// Token readings with usage seen, repeated ones included.
        var readings = 0
        /// Compaction usage waiting for its `compacted` line, by response id.
        var pending: [String: Pending] = [:]
        /// Order of `pending`, oldest first (kept short).
        var pendingOrder: [String] = []
        /// `compacted` lines waiting for their usage.
        var compacted: [String] = []
        /// Response ids already counted (or already in a reading).
        var emitted: [String] = []
        var latestRecord: String?
    }

    struct Pending: Codable, Equatable {
        var usage: Usage
        var thread: Usage?
        var at: Double
        var model: String?
        var mode: String?
    }

    /// One set of Codex counters. `input` includes `cached` and `cacheWrite`;
    /// `output` includes `reasoning`; `total` is input plus output.
    struct Usage: Codable, Equatable {
        var input = 0
        var cached = 0
        var cacheWrite = 0
        var output = 0
        var reasoning = 0
        var total = 0

        var isEmpty: Bool { input == 0 && cached == 0 && cacheWrite == 0 && output == 0 && reasoning == 0 && total == 0 }
        /// Nothing billed: no input, no output. When its context is full,
        /// Codex writes a reading with only `total_tokens` (to fill the
        /// window): that is not a request.
        var billsNothing: Bool { input == 0 && output == 0 }
        var list: [Int] { [input, cached, cacheWrite, output, reasoning, total] }

        /// The cache can never be more than the input (as ccusage reads it).
        var normalized: Usage {
            var u = self
            u.cached = min(max(0, u.cached), max(0, u.input))
            u.cacheWrite = min(max(0, u.cacheWrite), max(0, u.input - u.cached))
            return u
        }

        static func - (a: Usage, b: Usage) -> Usage {
            Usage(input: max(0, a.input - b.input), cached: max(0, a.cached - b.cached),
                  cacheWrite: max(0, a.cacheWrite - b.cacheWrite), output: max(0, a.output - b.output),
                  reasoning: max(0, a.reasoning - b.reasoning), total: max(0, a.total - b.total))
        }

        static func + (a: Usage, b: Usage) -> Usage {
            Usage(input: a.input + b.input, cached: a.cached + b.cached, cacheWrite: a.cacheWrite + b.cacheWrite,
                  output: a.output + b.output, reasoning: a.reasoning + b.reasoning, total: a.total + b.total)
        }

        /// Reads Codex's `TokenUsage` object. nil when it is not one.
        init?(_ value: Any?) {
            guard let object = value as? [String: Any] else { return nil }
            // Ticket 09: renamed counters (`input` for `input_tokens`) are not a reading of 0 tokens.
            // A reading with only `total_tokens` stays one (Codex writes it when its context is full).
            if object["input_tokens"] == nil, object["output_tokens"] == nil,
               object.keys.contains(where: { !Self.knownKeys.contains($0) }) { return nil }
            func int(_ key: String) -> Int? {
                guard let v = object[key] else { return 0 }
                if v is NSNull { return 0 }
                guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
                let d = n.doubleValue
                guard d.isFinite, d >= 0, d < 1e15 else { return nil }
                return Int(d)
            }
            guard let input = int("input_tokens"), let cached = int("cached_input_tokens"),
                  let write = int("cache_write_input_tokens"), let creation = int("cache_creation_input_tokens"),
                  let output = int("output_tokens"), let reasoning = int("reasoning_output_tokens"),
                  let total = int("total_tokens") else { return nil }
            self.input = input
            self.cached = cached
            self.cacheWrite = object["cache_write_input_tokens"] != nil ? write : creation
            self.output = output
            self.reasoning = reasoning
            // Old readings have no total: input plus output.
            self.total = object["total_tokens"] == nil ? input + output : total
        }

        static let knownKeys: Set<String> = ["input_tokens", "cached_input_tokens", "cache_write_input_tokens",
                                             "cache_creation_input_tokens", "output_tokens", "reasoning_output_tokens", "total_tokens"]

        init(input: Int = 0, cached: Int = 0, cacheWrite: Int = 0, output: Int = 0, reasoning: Int = 0, total: Int = 0) {
            self.input = input
            self.cached = cached
            self.cacheWrite = cacheWrite
            self.output = output
            self.reasoning = reasoning
            self.total = total
        }

        /// Token Meter's counts: input without the cache, reasoning apart.
        var counts: TokenCounts {
            TokenCounts(input: max(0, input - cached - cacheWrite), output: output, cacheWrite5m: cacheWrite,
                        cacheRead: cached, reasoning: min(reasoning, output))
        }
    }

    /// The lines worth decoding: everything else (the conversation itself) is skipped unread.
    private static let markers: [Data] = ["session_meta", "turn_context", "token_count", "thread_settings_applied",
                                          "token_usage_record", "compacted"].map { Data("\"\($0)\"".utf8) }
    private static let tokenMarkers: [Data] = ["token_count", "token_usage_record"].map { Data("\"\($0)\"".utf8) }

    /// Keeps the memory's lists short: a session copies thousands of lines.
    private static let keep = 512

    static func parse(_ line: Data, session: String, memory: inout Memory) -> LineOutcome {
        guard markers.contains(where: { line.range(of: $0) != nil }) else { return .skipped }
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else {
            return tokenMarkers.contains(where: { line.range(of: $0) != nil }) ? .unrecognized(reason: "broken JSON", at: nil) : .skipped
        }
        let type = object["type"] as? String
        let payload = object["payload"] as? [String: Any]
        let at = (object["timestamp"] as? String).flatMap(LogLine.parseTimestamp)

        switch type {
        case "session_meta":
            // The first one is the session's own; a fork then copies its parent's.
            guard !memory.meta, let payload else { return .skipped }
            memory.meta = true
            memory.cwd = (payload["cwd"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            memory.provider = (payload["model_provider"] as? String).flatMap { $0.isEmpty ? nil : $0.lowercased() }
            if let source = payload["source"] as? [String: Any], source["subagent"] != nil { memory.subagent = true }
            return .skipped
        case "turn_context":
            if let model = payload.flatMap(Self.model) { memory.model = model }
            if memory.cwd == nil, let cwd = payload?["cwd"] as? String, !cwd.isEmpty { memory.cwd = cwd }
            return .skipped
        case "compacted":
            guard let id = (payload?["compaction_response_id"] as? String)?.trimmingCharacters(in: .whitespaces), !id.isEmpty else { return .skipped }
            if let pending = memory.pending[id] {
                memory.pending[id] = nil
                memory.pendingOrder.removeAll { $0 == id }
                guard !memory.emitted.contains(id) else { return .skipped }
                remember(id, in: &memory.emitted)
                return .response(response(key: "\(AgentID.codex.rawValue):response:\(id)", usage: pending.usage,
                                          at: Date(timeIntervalSince1970: pending.at), model: pending.model,
                                          mode: pending.mode, session: session, memory: memory))
            }
            if !memory.compacted.contains(id) { remember(id, in: &memory.compacted) }
            return .skipped
        case "token_usage_record":
            return record(payload, at: at, session: session, memory: &memory)
        case "event_msg":
            switch payload?["type"] as? String {
            case "thread_settings_applied":
                // A settings line without a tier keeps the previous one.
                if at != nil, let settings = payload?["thread_settings"] as? [String: Any], let tier = settings["service_tier"] {
                    memory.mode = mode(tier as? String)
                }
                return .skipped
            case "token_count":
                return reading(payload!, at: at, session: session, memory: &memory)
            default:
                return .skipped
            }
        default:
            return .skipped
        }
    }

    /// `priority` and the old `fast` are Codex's fast mode, now named "fast"
    /// in OpenAI's prices; `default` and `standard` are the standard price.
    static func mode(_ tier: String?) -> String? {
        guard let tier = tier?.trimmingCharacters(in: .whitespaces).lowercased(), !tier.isEmpty else { return nil }
        switch tier {
        case "priority", "fast": return "fast"
        case "default", "standard": return nil
        default: return tier
        }
    }

    private static func model(_ payload: [String: Any]) -> String? {
        for key in ["model", "model_name"] {
            if let m = (payload[key] as? String)?.trimmingCharacters(in: .whitespaces), !m.isEmpty { return m }
        }
        if let m = ((payload["metadata"] as? [String: Any])?["model"] as? String)?.trimmingCharacters(in: .whitespaces), !m.isEmpty { return m }
        return nil
    }

    /// One `token_count` line.
    private static func reading(_ payload: [String: Any], at: Date?, session: String, memory: inout Memory) -> LineOutcome {
        guard let info = payload["info"], !(info is NSNull) else { return .skipped }  // rate limits only
        guard let infoObject = info as? [String: Any] else { return .unrecognized(reason: "unknown token_count", at: at) }
        let lastValue = infoObject["last_token_usage"], totalValue = infoObject["total_token_usage"]
        let last = lastValue.flatMap { $0 is NSNull ? nil : Usage($0) }
        let total = totalValue.flatMap { $0 is NSNull ? nil : Usage($0) }
        if (lastValue != nil && !(lastValue is NSNull) && last == nil) || (totalValue != nil && !(totalValue is NSNull) && total == nil) {
            return .unrecognized(reason: "unknown token_count", at: at)
        }
        guard last != nil || total != nil else { return .skipped }
        memory.readings += 1

        // A reading whose running total did not move repeats the one before.
        let advanced = total.map { $0 != memory.total } ?? true
        var delta: Usage?
        if let last, advanced { delta = last }
        else if let total { delta = total - (memory.total ?? Usage()) }
        if let total { memory.total = total }
        guard var usage = delta?.normalized, !usage.billsNothing else {
            // The same reading again, usage and total, repeats its response. With another usage
            // (Codex estimates its context again) or a total that moved, it repeats nothing.
            if advanced { memory.lastKey = nil } else if let key = memory.lastKey, last == memory.lastUsage { return .repeated(key: key) }
            return .skipped
        }
        memory.lastKey = nil
        if usage.total == 0 { usage.total = usage.input + usage.output }
        let running: Usage
        if let total { running = total; memory.rebuilt = total } else { memory.rebuilt = memory.rebuilt + usage; running = memory.rebuilt }

        // A local compaction's usage is in this reading: do not count it twice.
        if advanced, let id = memory.latestRecord, let pending = memory.pending[id],
           pending.usage == usage || (pending.thread != nil && pending.thread == total?.normalized) {
            memory.pending[id] = nil
            memory.pendingOrder.removeAll { $0 == id }
            remember(id, in: &memory.emitted)
        }
        memory.latestRecord = nil

        guard let at else { return .unrecognized(reason: "token_count without a date", at: nil) }
        let model = (payload["model"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? Self.model(infoObject) ?? memory.model
        let key = "\(AgentID.codex.rawValue):" + running.list.map(String.init).joined(separator: ",")
            + "/" + usage.list.map(String.init).joined(separator: ",")
        memory.lastKey = key
        memory.lastUsage = last
        return .response(response(key: key, usage: usage, at: at, model: model, mode: memory.mode, session: session, memory: memory))
    }

    /// One `token_usage_record` line: counted only when a `compacted` line names it.
    private static func record(_ payload: [String: Any]?, at: Date?, session: String, memory: inout Memory) -> LineOutcome {
        guard let payload, let id = (payload["response_id"] as? String)?.trimmingCharacters(in: .whitespaces), !id.isEmpty else { return .skipped }
        guard !memory.emitted.contains(id) else { return .skipped }
        guard let raw = payload["usage"], !(raw is NSNull) else { return .skipped }
        guard let usage = Usage(raw)?.normalized else { return .unrecognized(reason: "unknown token_usage_record", at: at) }
        guard let at else { return .unrecognized(reason: "token_usage_record without a date", at: nil) }
        guard !usage.billsNothing else { return .skipped }
        var full = usage
        if full.total == 0 { full.total = full.input + full.output }
        let thread = payload["thread_token_usage"].flatMap { $0 is NSNull ? nil : Usage($0)?.normalized }
        let model = Self.model(payload) ?? memory.model
        memory.latestRecord = id
        if memory.compacted.contains(id) {
            memory.compacted.removeAll { $0 == id }
            remember(id, in: &memory.emitted)
            return .response(response(key: "\(AgentID.codex.rawValue):response:\(id)", usage: full, at: at, model: model,
                                      mode: memory.mode, session: session, memory: memory))
        }
        if memory.pending[id] == nil {
            memory.pending[id] = Pending(usage: full, thread: thread, at: at.timeIntervalSince1970, model: model, mode: memory.mode)
            memory.pendingOrder.append(id)
            if memory.pendingOrder.count > keep {
                memory.pending[memory.pendingOrder.removeFirst()] = nil
            }
        }
        return .skipped
    }

    private static func remember(_ id: String, in list: inout [String]) {
        list.append(id)
        if list.count > keep { list.removeFirst(list.count - keep) }
    }

    private static func response(key: String, usage: Usage, at: Date, model: String?, mode: String?,
                                 session: String, memory: Memory) -> Response {
        Response(key: key, timestamp: at, model: model ?? ModelName.unknown, sessionID: session,
                 isSubagent: memory.subagent, cwd: memory.cwd, tokens: usage.counts, mode: mode,
                 inferenceGeo: nil, stopReason: nil, agent: .codex, machine: Machine.local,
                 provider: memory.provider ?? "openai", reportedCost: nil, precision: .exact)
    }
}
