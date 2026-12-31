import Foundation
import Testing
@testable import TokenMeterKit

// P-012: Codex's reader (ticket 06). The totals come from
// `Fixtures/codex/reference.json`, computed outside the app.

private let paris = TimeZone(identifier: "Europe/Paris")!
private func number(_ any: Any?) -> Double { (any as? NSNumber)?.doubleValue ?? -1 }
private func sid(_ n: Int) -> String { String(format: "c0de%04x-0000-4000-8000-%012x", n, n) }

extension Workspace {
    /// A copy of Codex's fake home (`sessions`, `archived_sessions`).
    func copyCodex() throws -> URL {
        let home = root.appendingPathComponent("codex")
        try FileManager.default.copyItem(at: Self.fixtures.appendingPathComponent("codex/home"), to: home)
        return home
    }

    func codexReader(_ home: URL) -> CodexReader {
        CodexReader(roots: CodexReader.folders(environment: ["CODEX_HOME": home.path], home: home))
    }

    func codexEngine(_ home: URL, database: URL? = nil) -> LogEngine {
        LogEngine(readers: [codexReader(home)], databaseURL: database ?? self.database, timeZone: paris)
    }
}

/// A Zstandard frame of raw (uncompressed) blocks: a valid `.zst` made
/// without a compressor, cut into blocks of `block` bytes.
private func rawZstd(_ text: Data, block: Int = 100_000) -> Data {
    var out = Data([0x28, 0xB5, 0x2F, 0xFD])      // magic, little endian
    out.append(0x00)                               // no content size, no checksum, no dictionary
    out.append(7 << 3)                             // window 2^17 = 128 KiB
    var start = 0
    repeat {
        let end = min(text.count, start + block)
        let last: UInt32 = end == text.count ? 1 : 0
        let header = last | (0 << 1) | (UInt32(end - start) << 3)
        out.append(contentsOf: [UInt8(header & 0xFF), UInt8((header >> 8) & 0xFF), UInt8((header >> 16) & 0xFF)])
        out.append(text[start..<end])
        start = end
    } while start < text.count
    return out
}

/// One Codex line.
private func line(_ at: String?, _ type: String, _ payload: [String: Any]) -> Data {
    var entry: [String: Any] = ["type": type, "payload": payload]
    if let at { entry["timestamp"] = at }
    return try! JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys])
}

private func usage(_ input: Int, cached: Int = 0, write: Int = 0, output: Int = 0, reasoning: Int = 0) -> [String: Any] {
    ["input_tokens": input, "cached_input_tokens": cached, "cache_write_input_tokens": write,
     "output_tokens": output, "reasoning_output_tokens": reasoning, "total_tokens": input + output]
}

private func reading(_ at: String, last: [String: Any]?, total: [String: Any]?) -> Data {
    var info: [String: Any] = [:]
    if let last { info["last_token_usage"] = last }
    if let total { info["total_token_usage"] = total }
    return line(at, "event_msg", ["type": "token_count", "info": info])
}

private func responses(_ lines: [Data], session: String = "s") -> (responses: [Response], unrecognized: Int, memory: CodexReader.Memory) {
    var memory = CodexReader.Memory()
    var out: [Response] = []
    var unrecognized = 0
    for l in lines {
        switch CodexReader.parse(l, session: session, memory: &memory) {
        case .response(let r): out.append(r)
        case .unrecognized: unrecognized += 1
        case .skipped, .repeated: break
        }
    }
    return (out, unrecognized, memory)
}

@Suite(.serialized)
struct CodexTests {
    // MARK: [unit] The fake journals give the reference totals, to the token and the cent

    @Test func theFakeJournalsGiveTheReferenceTotals() async throws {
        let ws = try Workspace(copyFixtures: false)
        let home = try ws.copyCodex()
        let ref = try Reference(agent: "codex")
        let engine = ws.codexEngine(home)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(log.finished?.unreadable.isEmpty == true)

        let days = try await engine.dailyUsage()
        #expect(Set(days.keys.map(\.description)) == Set(ref.days.keys))
        for (key, expected) in ref.days {
            let usage = try #require(days.first { $0.key.description == key }?.value)
            #expect(Double(usage.responses) == number(expected["responses"]), "responses \(key)")
            #expect(Double(usage.tokens) == number(expected["tokens"]), "tokens \(key)")
            #expect(Double(usage.unknownPriceResponses) == number(expected["unknownPriceResponses"]), "unknown \(key)")
            #expect(abs(usage.cost - number(expected["cost"])) < 1e-9, "cost \(key): \(usage.cost)")
        }

        let stored = try await engine.writer.allResponses()
        #expect(stored.count == ref.int("responses"))
        let sum = stored.reduce(TokenCounts()) { $0 + $1.tokens }
        let tokens = ref.tokens
        #expect(Double(sum.input) == number(tokens["input"]) && Double(sum.output) == number(tokens["output"]))
        #expect(Double(sum.cacheRead) == number(tokens["cacheRead"]))
        #expect(Double(sum.cacheWrite5m + sum.cacheWrite1h) == number(tokens["cacheWrite"]) && sum.cacheWrite1h == 0)
        #expect(Double(sum.reasoning) == number(tokens["reasoning"]))
        #expect(Double(sum.total) == number(tokens["total"]))
        #expect(stored.allSatisfy { $0.agent == .codex && $0.provider == "openai" && $0.precision == .exact && $0.machine == Machine.local })

        // By model and by project, as the pages show them.
        let snapshot = try await engine.usageSnapshot()
        let models = ref.json["models"] as? [String: [String: Any]] ?? [:]
        #expect(Set(snapshot.rows.map(\.model)) == Set(models.keys))
        for (model, expected) in models {
            let rows = snapshot.rows.filter { $0.model == model }
            #expect(Double(rows.reduce(0) { $0 + $1.responses }) == number(expected["responses"]), "model \(model)")
            #expect(Double(rows.reduce(0) { $0 + $1.tokens.total }) == number(expected["tokens"]), "model \(model)")
            #expect(Double(rows.reduce(0) { $0 + $1.unknownPriceResponses }) == number(expected["unknownPriceResponses"]), "model \(model)")
            #expect(abs(rows.reduce(0) { $0 + $1.cost } - number(expected["cost"])) < 1e-9, "model \(model)")
        }
        for (project, expected) in ref.projects {
            let rows = snapshot.rows.filter { $0.project == project }
            #expect(Double(rows.reduce(0) { $0 + $1.responses }) == number(expected["responses"]), "project \(project)")
            #expect(Double(rows.reduce(0) { $0 + $1.tokens.total }) == number(expected["tokens"]), "project \(project)")
        }
        #expect(snapshot.rows.allSatisfy { $0.responses > 0 })

        // Sessions: every one in its project; the one with no reading is
        // incomplete, and is in no page (no row, no span at zero).
        let projects = ref.json["sessionProjects"] as? [String: String] ?? [:]
        let gotProjects = try await engine.writer.sessionProjects(agent: .codex)
        #expect(gotProjects == projects, "\(gotProjects.filter { projects[$0.key] != $0.value }) \(projects.keys.filter { gotProjects[$0] == nil })")
        let incomplete = ref.json["incompleteSessions"] as? [String] ?? []
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions WHERE agent='codex' AND precision='incomplete'") == Int64(incomplete.count))
        for id in incomplete {
            #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions WHERE id='\(id)' AND precision='incomplete'") == 1)
            #expect(!stored.contains { $0.sessionID == id })
        }
        #expect(snapshot.sessions.count == ref.int("sessions") - incomplete.count)
        let agents = try await engine.agents()
        let codex = try #require(agents.first { $0.info.id == .codex })
        #expect(codex.responses == ref.int("responses") && codex.sessions == ref.int("sessions"))
        #expect(codex.incompleteSessions == incomplete.count)
        #expect(codex.unrecognizedLines == ref.int("unrecognizedLines"))
        #expect(codex.lastUnrecognized != nil)
        engine.stop()
    }

    // MARK: [unit] ccusage gives the same tokens, except where the rules differ (Fixtures/codex/README.md)

    @Test func ccusageAgreesExceptTheListedCases() throws {
        let data = try Data(contentsOf: Workspace.fixtures.appendingPathComponent("codex/ccusage-20.1.4-daily.json"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let daily = try #require(json["daily"] as? [[String: Any]])
        let ref = try Reference(agent: "codex")
        #expect(Set(daily.compactMap { $0["date"] as? String }) == Set(ref.days.keys))
        // Tokens: one case apart, 2026-11-20 (a reading whose running total
        // cannot be read: ccusage starts again from zero).
        for day in daily {
            let date = try #require(day["date"] as? String)
            let theirs = number(day["totalTokens"]), ours = number(ref.days[date]?["tokens"])
            #expect(date == "2026-11-20" ? theirs - ours == 8820 : theirs == ours, "tokens \(date)")
            // Cost: the same where both know the price.
            let unknown = number(ref.days[date]?["unknownPriceResponses"])
            if unknown == 0 && date != "2026-11-20" {
                #expect(abs(number(day["costUSD"]) - number(ref.days[date]?["cost"])) < 1e-9, "cost \(date)")
            }
        }
        // The cache written: the same, taken out of the input by both.
        let totals = try #require(json["totals"] as? [String: Any])
        #expect(number(totals["cacheCreationTokens"]) == number(ref.tokens["cacheWrite"]))
    }

    // MARK: [unit] Copies count once: archive, compressed copy, fork; a subagent's own requests count

    @Test func copiesCountOnceAndOwnRequestsCount() async throws {
        let ws = try Workspace(copyFixtures: false)
        let home = try ws.copyCodex()
        let engine = ws.codexEngine(home)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let stored = try await engine.writer.allResponses()
        let bySession = Dictionary(grouping: stored, by: \.sessionID).mapValues(\.count)
        // 1: five requests, readings repeated, also in archived_sessions.
        // 2: also compressed in archived_sessions. 6: only compressed.
        // 7: plain and compressed side by side. 3 and 4: a parent and its fork.
        #expect(bySession[sid(1)] == 5 && bySession[sid(2)] == 3 && bySession[sid(6)] == 3 && bySession[sid(7)] == 1)
        #expect(bySession[sid(3)] == 4 && bySession[sid(4)] == 3)
        // The fork copied its parent's history under its own date: the
        // copied requests keep the parent's day.
        let forkDay = try #require(ISO8601DateFormatter().date(from: "2026-11-12T00:00:00Z"))
        #expect(stored.filter { $0.sessionID == sid(3) }.allSatisfy { $0.timestamp < forkDay })
        #expect(stored.filter { $0.sessionID == sid(4) }.allSatisfy { $0.timestamp > forkDay })
        // A subagent: its own requests, marked as a subagent's.
        let sub = stored.filter { $0.sessionID == sid(5) }
        #expect(sub.count == 2 && sub.allSatisfy(\.isSubagent))
        #expect(stored.filter { $0.sessionID != sid(5) }.allSatisfy { !$0.isSubagent })
        // Lines kept for each response: the copies point to the same response.
        let lines = try await engine.writer.scalar("SELECT COUNT(*) FROM lines")
        #expect(lines > Int64(stored.count))
        // Session 1: three readings of its five are written twice, and the whole journal has an archived copy.
        let first = try await engine.writer.scalar("""
        SELECT COUNT(*) FROM lines l JOIN responses r ON r.id = l.response_id WHERE r.session = '\(sid(1))'
        """)
        #expect(first == 16)
        engine.stop()
    }

    // MARK: P-025: a reading written again is one more line of its response, and changes nothing of it

    @Test func aRepeatedReadingIsCountedAsALine() throws {
        let one = ["input_tokens": 100, "output_tokens": 10, "total_tokens": 110]
        let two = ["input_tokens": 200, "output_tokens": 20, "total_tokens": 220]
        let full = ["total_tokens": 5000]
        var memory = CodexReader.Memory()
        func read(_ last: [String: Any]?, _ total: [String: Any]?) -> String {
            switch CodexReader.parse(reading("2026-11-18T10:00:00.000Z", last: last, total: total), session: "s", memory: &memory) {
            case .response(let r): "response \(r.key)"
            case .repeated(let key): "repeated \(key)"
            case .skipped: "skipped"
            case .unrecognized: "unrecognized"
            }
        }
        let first = read(one, one)
        #expect(first.hasPrefix("response"))
        let again = first.replacingOccurrences(of: "response ", with: "repeated ")
        #expect(read(one, one) == again && read(one, one) == again)
        // The reader stops and starts again between the two.
        memory = try JSONDecoder().decode(CodexReader.Memory.self, from: JSONEncoder().encode(memory))
        #expect(read(one, one) == again)
        // The same total with another usage is an estimate of the context, not a repetition.
        #expect(read(["total_tokens": 900], one) == "skipped")
        #expect(read(one, one) == again)
        // The same usage with a total that moved is a new response.
        let second = read(one, two)
        #expect(second.hasPrefix("response") && second != first)
        // A full context bills nothing, and neither does its repetition.
        #expect(read(full, full) == "skipped" && read(full, full) == "skipped")
    }

    @Test func aForkReadBeforeItsParentGivesItBackItsResponses() async throws {
        let ws = try Workspace(copyFixtures: false)
        let home = try ws.copyCodex()
        let parent = home.appendingPathComponent("sessions/2026/11/10/rollout-2026-11-10T08-00-00-\(sid(3)).jsonl")
        let aside = ws.root.appendingPathComponent("parent.jsonl")
        try FileManager.default.moveItem(at: parent, to: aside)
        let engine = ws.codexEngine(home)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        func count(_ session: String) async throws -> Int {
            try await engine.writer.allResponses().filter { $0.sessionID == session }.count
        }
        #expect(try await count(sid(4)) == 7)                     // alone, the fork holds its parent's history
        let spans = try await engine.usageSnapshot().sessions.count
        try FileManager.default.moveItem(at: aside, to: parent)
        #expect(await log.wait(seconds: 10) { $0.filter { $0 == .updated }.count >= 1 })
        await engine.refresh()
        let parentCount = try await count(sid(3)), forkCount = try await count(sid(4))
        #expect(parentCount == 4 && forkCount == 3)                // the parent, older, takes its own back
        #expect(try await engine.usageSnapshot().sessions.count == spans + 1)
        let ref = try Reference(agent: "codex")
        #expect(try await engine.writer.allResponses().count == ref.int("responses"))
        engine.stop()
    }

    @Test func aCopyWithoutItsParentsSettingsGetsThemBack() async throws {
        // The parent ran in fast mode; its copy, read first, lost that line.
        let ws = try Workspace(copyFixtures: false)
        let home = ws.root.appendingPathComponent("codex")
        let day = home.appendingPathComponent("sessions/2026/11/30")
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
        let u = usage(20000, cached: 5000, output: 400)
        func file(_ lines: [Data]) -> Data { lines.reduce(into: Data()) { $0.append($1); $0.append(10) } }
        let parent = file([
            line("2026-11-30T09:00:00.000Z", "session_meta", ["id": sid(30), "cwd": "/Users/demo/Projets/api"]),
            line("2026-11-30T09:00:01.000Z", "turn_context", ["model": "gpt-5.6-luna"]),
            line("2026-11-30T09:00:02.000Z", "event_msg", ["type": "thread_settings_applied", "thread_settings": ["service_tier": "priority"]]),
            reading("2026-11-30T09:00:30.000Z", last: u, total: u)])
        let copy = file([
            line("2026-11-30T10:00:00.000Z", "session_meta", ["id": sid(31), "cwd": "/Users/demo/Projets/api"]),
            line("2026-11-30T10:00:00.000Z", "turn_context", ["model": "gpt-5.6-luna"]),
            reading("2026-11-30T10:00:00.000Z", last: u, total: u)])
        try copy.write(to: day.appendingPathComponent("rollout-2026-11-30T10-00-00-\(sid(31)).jsonl"))
        let engine = ws.codexEngine(home)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.writer.allResponses().first?.mode == nil)
        try parent.write(to: day.appendingPathComponent("rollout-2026-11-30T09-00-00-\(sid(30)).jsonl"))
        _ = await log.wait(seconds: 10) { $0.contains(.updated) }
        await engine.refresh()
        let all = try await engine.writer.allResponses()
        #expect(all.count == 1 && all.first?.mode == "fast" && all.first?.sessionID == sid(30))
        engine.stop()
    }

    /// P-025: Codex archives a journal, then compresses it: its lines are still the same lines.
    @Test func aMovedJournalMakesNoDuplicates() async throws {
        let ws = try Workspace(copyFixtures: false)
        let home = ws.root.appendingPathComponent("codex")
        let day = home.appendingPathComponent("sessions/2026/11/30"), archive = home.appendingPathComponent("archived_sessions")
        for folder in [day, archive] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let one = usage(20000, cached: 5000, output: 400)
        let data = [line("2026-11-30T09:00:00.000Z", "session_meta", ["id": sid(30), "cwd": "/Users/demo/Projets/api"]),
                    line("2026-11-30T09:00:01.000Z", "turn_context", ["model": "gpt-5.6-luna"]),
                    reading("2026-11-30T09:00:30.000Z", last: one, total: one),
                    reading("2026-11-30T09:00:31.000Z", last: one, total: one)]
            .reduce(into: Data()) { $0.append($1); $0.append(10) }
        let name = "rollout-2026-11-30T09-00-00-\(sid(30)).jsonl"
        let first = day.appendingPathComponent(name), second = archive.appendingPathComponent(name)
        try data.write(to: first)
        let engine = ws.codexEngine(home)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        func duplicates() async throws -> Int {
            let origin = try await engine.origin(of: AmountScope(.period(.all, today: DayKey(year: 2026, month: 12, day: 1))))
            #expect(origin.totals.responses == 1)
            return origin.duplicates
        }
        #expect(try await duplicates() == 1)
        try FileManager.default.moveItem(at: first, to: second)
        await engine.refresh()
        #expect(try await duplicates() == 1)
        try rawZstd(data).write(to: URL(fileURLWithPath: second.path + ".zst"))
        try FileManager.default.removeItem(at: second)
        await engine.refresh()
        #expect(try await duplicates() == 1)
        engine.stop()
    }

    @Test func aJournalCompressedAfterItWasReadCountsItsLinesOnce() async throws {
        let ws = try Workspace(copyFixtures: false)
        let home = try ws.copyCodex()
        let ref = try Reference(agent: "codex")
        let engine = ws.codexEngine(home)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        func codex() async throws -> AgentStatus? { try await engine.agents().first { $0.info.id == .codex } }
        #expect(try await codex()?.unrecognizedLines == ref.int("unrecognizedLines"))
        // Codex compresses the journal with the broken lines: the plain one goes.
        let plain = home.appendingPathComponent("sessions/2026/11/20/rollout-2026-11-20T12-00-00-\(sid(12)).jsonl")
        try rawZstd(try Data(contentsOf: plain)).write(to: URL(fileURLWithPath: plain.path + ".zst"))
        try FileManager.default.removeItem(at: plain)
        _ = await log.wait(seconds: 10) { $0.filter { $0 == .updated }.count >= 1 }
        await engine.refresh()
        #expect(try await engine.writer.allResponses().count == ref.int("responses"))
        #expect(try await codex()?.unrecognizedLines == ref.int("unrecognizedLines"))
        engine.stop()
    }

    // MARK: [unit] Where the reader looks, and which files it takes

    @Test func codexHomeReplacesTheUsualFolder() {
        let home = URL(fileURLWithPath: "/Users/demo", isDirectory: true)
        #expect(CodexReader.folders(environment: [:], home: home).map(\.path)
                == ["/Users/demo/.codex/sessions", "/Users/demo/.codex/archived_sessions"])
        #expect(CodexReader.folders(environment: ["CODEX_HOME": " /work/codex , ~/other,"], home: home).map(\.path)
                == ["/work/codex/sessions", "/work/codex/archived_sessions",
                    "/Users/demo/other/sessions", "/Users/demo/other/archived_sessions"])
        #expect(CodexReader.folders(environment: ["CODEX_HOME": ""], home: home).count == 2)
        #expect(CodexReader.sessionID(stem: "rollout-2026-03-31T17-58-37-C0DE0001-0000-4000-8000-000000000001")
                == "c0de0001-0000-4000-8000-000000000001")
        #expect(CodexReader.sessionID(stem: "notes") == "notes")
    }

    @Test func aCompressedCopyIsReadOnlyWithoutItsPlainOne() throws {
        let ws = try Workspace(copyFixtures: false)
        let home = try ws.copyCodex()
        let reader = ws.codexReader(home)
        let found = reader.discover().map(\.relative)
        #expect(found.count == 17)                                  // 18 files, one compressed copy left out
        #expect(found.contains { $0.contains(sid(6)) && $0.hasSuffix(".zst") })
        #expect(!found.contains { $0.contains(sid(7)) && $0.hasSuffix(".zst") })
        #expect(found.contains { $0.hasPrefix("2026/11/02/") } && found.contains { !$0.contains("/") && $0.contains(sid(1)) })

        // The plain copy goes away: its compressed copy is the one to read.
        let sessions = home.appendingPathComponent("sessions")
        let plain = "2026/11/14/rollout-2026-11-14T13-00-00-\(sid(7)).jsonl"
        try FileManager.default.removeItem(at: sessions.appendingPathComponent(plain))
        let discovery = reader.discover(changes: [plain], under: sessions)
        #expect(discovery.missing == [sessions.path + "/" + plain])
        #expect(discovery.files.map(\.relative) == [plain + ".zst"])
        #expect(reader.discover().map(\.relative).contains(plain + ".zst"))
    }

    // MARK: [unit] What one request counts

    @Test func repeatedReadingsCountOnce() {
        let total1 = usage(1000, cached: 400, output: 50)
        let r = responses([
            line("2026-11-02T08:00:00.000Z", "turn_context", ["model": "gpt-5.6-luna", "cwd": "/Users/demo/x"]),
            reading("2026-11-02T08:00:01.000Z", last: total1, total: total1),
            reading("2026-11-02T08:00:01.150Z", last: total1, total: total1),            // the same, written again
            line("2026-11-02T08:00:02.000Z", "event_msg", ["type": "token_count", "info": NSNull()]),  // rate limits only
            reading("2026-11-02T08:00:05.000Z", last: total1, total: usage(2000, cached: 800, output: 100)),  // same request size, new total
        ])
        #expect(r.responses.count == 2 && r.unrecognized == 0)
        #expect(r.memory.readings == 3)
        #expect(r.responses[0].key != r.responses[1].key)
        #expect(r.responses.allSatisfy { $0.model == "gpt-5.6-luna" && $0.cwd == "/Users/demo/x" })
    }

    @Test func aFullContextReadingIsNotARequest() {
        // Codex fills the window: only `total_tokens` moves, nothing is billed.
        let u = usage(1000, output: 50)
        let r = responses([
            reading("2026-11-02T08:00:01.000Z", last: u, total: u),
            reading("2026-11-02T08:00:09.000Z", last: ["total_tokens": 271000], total: ["total_tokens": 272000]),
        ])
        #expect(r.responses.count == 1 && r.unrecognized == 0)
    }

    @Test func theCacheComesOutOfTheInputAndReasoningIsNotAdded() {
        let u = usage(26000, cached: 15000, write: 9000, output: 1200, reasoning: 700)
        let r = responses([reading("2026-11-03T10:03:40.000Z", last: u, total: u)])
        let t = r.responses[0].tokens
        #expect(t.input == 2000 && t.cacheRead == 15000 && t.cacheWrite5m == 9000 && t.cacheWrite1h == 0)
        #expect(t.output == 1200 && t.reasoning == 700)
        #expect(t.total == 26000 + 1200)
        // The older name of the written cache, and a cache larger than the input.
        var old = usage(100, cached: 30, output: 5)
        old["cache_write_input_tokens"] = nil
        old["cache_creation_input_tokens"] = 20
        let o = responses([reading("2026-11-03T10:00:00.000Z", last: old, total: old)]).responses[0].tokens
        #expect(o.input == 50 && o.cacheRead == 30 && o.cacheWrite5m == 20)
        let big = usage(100, cached: 400, output: 5)
        let b = responses([reading("2026-11-03T10:00:00.000Z", last: big, total: big)]).responses[0].tokens
        #expect(b.input == 0 && b.cacheRead == 100 && b.total == 105)
    }

    @Test func aReadingWithOnlyTheTotalCountsTheDifference() {
        let first = usage(1000, cached: 200, output: 30)
        let second = usage(1800, cached: 900, output: 70)
        let r = responses([
            reading("2026-11-20T12:00:00.000Z", last: first, total: first),
            reading("2026-11-20T12:01:00.000Z", last: nil, total: second),
        ])
        #expect(r.responses.count == 2)
        let t = r.responses[1].tokens
        #expect(t.input == 100 && t.cacheRead == 700 && t.output == 40)
    }

    @Test func aJournalWithNoModelHasAnUnknownModel() {
        let u = usage(500, output: 20)
        let r = responses([reading("2025-09-10T09:00:30.000Z", last: u, total: u)])
        #expect(r.responses[0].model == ModelName.unknown)
        #expect(ModelName.display(ModelName.unknown, lang: Langs.fr) == "Modèle inconnu")
        #expect(ModelName.display(ModelName.unknown, lang: Langs.enUS) == "Unknown model")
        #expect(PriceTable.standard.cost(of: r.responses[0]) == nil)
    }

    @Test func theServiceTierChangesThePrice() {
        func settings(_ at: String, _ tier: String?) -> Data {
            line(at, "event_msg", ["type": "thread_settings_applied",
                                   "thread_settings": tier.map { ["service_tier": $0] } ?? [String: Any]()])
        }
        var total = [String: Any]()
        var lines = [line("2026-11-18T10:00:00.000Z", "turn_context", ["model": "gpt-5.6-luna"])]
        for (i, tier) in ["priority", "fast", "flex", "default", "standard", "turbo", nil, "ultrafast"].enumerated() {
            let at = String(format: "2026-11-18T10:%02d:00.000Z", i + 1)
            lines.append(settings(at, tier))
            let u = usage(1000 * (i + 1), output: 10)
            total = usage(number(total["input_tokens"]) < 0 ? 1000 * (i + 1) : Int(number(total["input_tokens"])) + 1000 * (i + 1),
                          output: (Int(max(0, number(total["output_tokens"])))) + 10)
            lines.append(reading(String(format: "2026-11-18T10:%02d:30.000Z", i + 1), last: u, total: total))
        }
        let r = responses(lines)
        #expect(r.responses.map(\.mode) == ["fast", "fast", "flex", nil, nil, "turbo", "turbo", "ultrafast"])
        let prices = PriceTable.standard
        let standard = prices.cost(of: r.responses[3])
        #expect(standard != nil && prices.cost(of: r.responses[0]) != nil && prices.cost(of: r.responses[2]) != nil)
        // Per token, fast costs more and flex less than the standard price.
        func perToken(_ i: Int) -> Double { prices.cost(of: r.responses[i])! / Double(r.responses[i].tokens.total) }
        #expect(perToken(0) > perToken(3) && perToken(2) < perToken(3))
        #expect(prices.cost(of: r.responses[5]) == nil)            // a tier the app does not know: « Prix inconnu »
    }

    @Test func aSessionWithNoReadingIsIncomplete() throws {
        let ws = try Workspace(copyFixtures: false)
        let home = try ws.copyCodex()
        let reader = ws.codexReader(home)
        let files = reader.discover()
        let empty = try #require(files.first { $0.session == sid(9) })
        let write = try reader.read(empty, state: nil)
        #expect(write.responses.isEmpty && write.knowsSessionPrecision && write.sessionPrecision == .incomplete)
        let full = try #require(files.first { $0.session == sid(1) && $0.relative.contains("/") })
        let w = try reader.read(full, state: nil)
        #expect(w.responses.count == 5 && w.knowsSessionPrecision && w.sessionPrecision == nil)  // 5 requests, repeats left out
    }

    // MARK: [unit] Compressed journals

    @Test func zstandardFilesAreReadInPieces() throws {
        let ws = try Workspace(copyFixtures: false)
        let home = try ws.copyCodex()
        let folder = home.appendingPathComponent("sessions/2026/11/14")
        let plain = folder.appendingPathComponent("rollout-2026-11-14T13-00-00-\(sid(7)).jsonl")
        #expect(try Zstd.decompress(plain.path + ".zst") == Data(contentsOf: plain))

        // Many blocks, lines across blocks, a last line with no newline.
        var text = Data()
        for i in 0..<40_000 { text.append(Data("{\"n\":\(i),\"pad\":\"\(String(repeating: "x", count: i % 97))\"}\n".utf8)) }
        text.append(Data("{\"last\":true}".utf8))
        let big = ws.root.appendingPathComponent("big.jsonl.zst")
        try rawZstd(text, block: 65_521).write(to: big)
        var lines = 0, offsets: [Int] = []
        let fd = open(big.path, O_RDONLY)
        defer { close(fd) }
        var read = 0
        try Zstd.lines(of: fd, path: big.path, compressedRead: { read += $0 }) { l, offset in
            lines += 1
            if lines <= 2 || l.first == UInt8(ascii: "{") && l.count == 13 { offsets.append(offset) }
        }
        #expect(lines == 40_001)
        #expect(read == (try FileManager.default.attributesOfItem(atPath: big.path)[.size] as? Int))
        #expect(offsets.last == text.count - 13)

        // A cut file is an error, never half a journal.
        let whole = try Data(contentsOf: big)
        let cut = ws.root.appendingPathComponent("cut.jsonl.zst")
        try whole.prefix(whole.count / 2).write(to: cut)
        #expect(throws: Zstd.DecodeError.self) { _ = try Zstd.decompress(cut.path) }
        try Data("not zstd\n".utf8).write(to: cut)
        #expect(throws: Zstd.DecodeError.self) { _ = try Zstd.decompress(cut.path) }
    }

    @Test func aCutCompressedJournalIsReportedAndTheOthersAreRead() async throws {
        let ws = try Workspace(copyFixtures: false)
        let home = try ws.copyCodex()
        let zst = home.appendingPathComponent("archived_sessions/rollout-2026-10-14T15-30-00-\(sid(6)).jsonl.zst")
        let whole = try Data(contentsOf: zst)
        try whole.prefix(whole.count - 9).write(to: zst)
        let engine = ws.codexEngine(home)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(log.finished?.unreadable == [zst.path])
        let ref = try Reference(agent: "codex")
        #expect(try await engine.writer.allResponses().count == ref.int("responses") - 3)
        engine.stop()
    }

    // MARK: [unit] A journal read in pieces keeps what it learned above

    @Test func aJournalReadInPiecesGivesTheSameResponses() async throws {
        let ws = try Workspace(copyFixtures: false)
        let home = try ws.copyCodex()
        let file = home.appendingPathComponent("sessions/2026/11/18/rollout-2026-11-18T10-00-00-\(sid(10)).jsonl")
        let whole = try Data(contentsOf: file)
        // Cut just after the first reading: the model, the tier and the
        // running total are above the cut.
        let firstReading = try #require(whole.range(of: Data("\"token_count\"".utf8)))
        let cutAt = try #require(whole[firstReading.upperBound...].firstIndex(of: 10)) + 1
        try whole.prefix(cutAt).write(to: file)

        let engine = ws.codexEngine(home)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.writer.allResponses().filter { $0.sessionID == sid(10) }.count == 1)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM journals WHERE path LIKE '%\(sid(10))%' AND cursor LIKE '%\"mode\":\"fast\"%'") == 1)

        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: whole.suffix(from: cutAt))
        try handle.close()
        await engine.refresh()
        let session = try await engine.writer.allResponses().filter { $0.sessionID == sid(10) }.sorted { $0.timestamp < $1.timestamp }
        #expect(session.map(\.mode) == ["fast", "fast", "flex", nil, "turbo", "turbo"])
        #expect(session.allSatisfy { $0.model == "gpt-5.6-luna" })
        let ref = try Reference(agent: "codex")
        let days = try await engine.dailyUsage()
        let day = try #require(days.first { $0.key.description == "2026-11-18" }?.value)
        #expect(Double(day.tokens) == number(ref.days["2026-11-18"]?["tokens"]))

        // A memory this version cannot read back: the journal is read again whole, nothing twice.
        let db = try SQLiteFile(path: ws.database.path, readOnly: false)
        try db.exec("UPDATE journals SET cursor='{broken' WHERE path LIKE '%\(sid(10))%'")
        db.close()
        let more = usage(1000, cached: 500, output: 10)
        let total = usage(65000 + 1000, cached: 51000 + 500, output: 2250 + 10)
        let extra = reading("2026-11-18T10:07:00.000Z", last: more, total: total)
        let h2 = try FileHandle(forWritingTo: file)
        try h2.seekToEnd()
        try h2.write(contentsOf: extra + Data([10]))
        try h2.close()
        await engine.refresh()
        let after = try await engine.writer.allResponses().filter { $0.sessionID == sid(10) }
        #expect(after.count == 7)
        #expect(after.filter { $0.timestamp > ISO8601DateFormatter().date(from: "2026-11-18T10:06:59Z")! }.first?.mode == "turbo")
        engine.stop()
    }

    // MARK: [unit] A new reader in a database that already has Claude Code

    @Test func codexArrivesWithoutReadingClaudeCodeAgain() async throws {
        let ws = try Workspace()
        let home = try ws.copyCodex()
        let claude = LogEngine(logsFolder: ws.logs, databaseURL: ws.database, timeZone: paris)
        let log = EventLog(claude.start())
        #expect(await log.waitForFinished())
        let before = try await claude.writer.allResponses()
        let journals = try await claude.writer.scalar("SELECT COUNT(*) FROM journals")
        claude.stop()
        await claude.close()

        // The database as the previous version left it: format 3.
        let old = ws.root.appendingPathComponent("format3/TokenMeter.sqlite")
        let three = Database(url: old, readOnly: false, upTo: 3)
        try await three.open()
        await three.close()
        let file = try SQLiteFile(path: old.path, readOnly: false)
        try file.exec("ATTACH DATABASE '\(ws.database.path)' AS new")
        for table in ["agents", "journals", "sessions", "responses", "lines", "unrecognized", "meta", "imports", "machines"] {
            let columns = try file.rows("SELECT name FROM pragma_table_info('\(table)', 'main')").compactMap { $0.first ?? nil }
            let list = columns.joined(separator: ",")
            try file.exec("INSERT INTO main.\(table)(\(list)) SELECT \(list) FROM new.\(table)")
        }
        try file.exec("DETACH DATABASE new")
        #expect(try file.int("PRAGMA user_version") == 3)
        file.close()

        let both = LogEngine(logsFolder: ws.logs, codexHome: home, databaseURL: old, timeZone: paris)
        let log2 = EventLog(both.start())
        #expect(await log2.waitForFinished())
        #expect(try await both.writer.userVersionValue() == Database.schemaVersion)
        let backup = old.deletingLastPathComponent().appendingPathComponent("Backups/TokenMeter-before-format4.sqlite")
        #expect(FileManager.default.fileExists(atPath: backup.path))
        // Claude Code: not one byte read again, not one response changed.
        let claudeReader = try #require(both.readers.first { $0.info.id == .claudeCode })
        #expect(claudeReader.bytesRead == 0)
        let after = try await both.writer.allResponses()
        let claudeAfter = after.filter { $0.agent == .claudeCode }
        #expect(claudeAfter.count == before.count)
        let byKey = Dictionary(uniqueKeysWithValues: before.map { ($0.key, $0) })
        #expect(claudeAfter.allSatisfy { byKey[$0.key] == $0 })
        #expect(try await both.writer.scalar("SELECT COUNT(*) FROM journals WHERE agent='claude-code'") == journals)
        // Codex: everything, next to it.
        let ref = try Reference(agent: "codex")
        #expect(after.filter { $0.agent == .codex }.count == ref.int("responses"))
        #expect(try await both.agents().map(\.info.id) == [.claudeCode, .codex])
        both.stop()
    }

    // MARK: [unit] A project both agents worked in adds them up

    @Test func aProjectOfBothAgentsAddsThemUp() async throws {
        let ws = try Workspace()
        let home = try ws.copyCodex()
        let claudeRef = try Reference()
        let codexRef = try Reference(agent: "codex")
        let engine = LogEngine(logsFolder: ws.logs, codexHome: home, databaseURL: ws.database, timeZone: paris)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let agenda = "/Users/demo/Documents/Claude_Code/Agenda"
        let claude = number(claudeRef.projects[agenda]?["responses"]), codex = number(codexRef.projects[agenda]?["responses"])
        #expect(claude > 0 && codex > 0)
        let rows = try await engine.usageSnapshot().rows.filter { $0.project == agenda }
        #expect(Double(rows.reduce(0) { $0 + $1.responses }) == claude + codex)
        #expect(Set(rows.map(\.model)).contains("gpt-5.6-luna") && rows.contains { $0.model.hasPrefix("claude-") })
        #expect(abs(try await engine.dailyUsage().values.reduce(0) { $0 + $1.cost } - claudeRef.knownCost - codexRef.knownCost) < 1e-6)
        engine.stop()
    }

    // MARK: [unit] A new Codex session is seen while the app runs

    @Test func aNewSessionIsSeenWhileRunning() async throws {
        let ws = try Workspace(copyFixtures: false)
        let home = try ws.copyCodex()
        let engine = ws.codexEngine(home)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let before = try await engine.writer.allResponses().count
        let folder = home.appendingPathComponent("sessions/2026/12/01")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let u = usage(4000, cached: 1000, output: 100)
        var data = line("2026-12-01T08:00:00.000Z", "session_meta", ["id": sid(99), "cwd": "/Users/demo/Projets/api"])
        data.append(10)
        data.append(line("2026-12-01T08:00:01.000Z", "turn_context", ["model": "gpt-5.6-luna"])); data.append(10)
        data.append(reading("2026-12-01T08:00:30.000Z", last: u, total: u)); data.append(10)
        try data.write(to: folder.appendingPathComponent("rollout-2026-12-01T08-00-00-\(sid(99)).jsonl"))
        #expect(await log.wait(seconds: 10) { $0.contains(.updated) })
        #expect(try await engine.writer.allResponses().count == before + 1)
        engine.stop()
    }
}

/// Codex arrives in a real database: `TOKENMETER_REAL_COPY` names a copy in
/// /tmp of a database the previous version filled from the real journals.
/// Read only on the journals; prints counts only, never what they say.
@Test(.enabled(if: ProcessInfo.processInfo.environment["TOKENMETER_REAL_COPY"] != nil))
func codexArrivesInACopyOfARealDatabase() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["TOKENMETER_REAL_COPY"])
    try #require(path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/"), "TOKENMETER_REAL_COPY must be in /tmp")
    let before: (version: Int64, claude: [String: [String?]], journals: [String: [Int64]])
    do {
        let file = try SQLiteFile(path: path, readOnly: true)
        defer { file.close() }
        let version = try file.int("PRAGMA user_version")
        var claude: [String: [String?]] = [:], journals: [String: [Int64]] = [:]
        if version >= 2 {
            for row in try file.rows("SELECT key, input, output, cache_write_5m, cache_write_1h, cache_read, CAST(ts AS INTEGER), session FROM responses WHERE agent = 'claude-code'") {
                claude[row[0] ?? ""] = Array(row.dropFirst())
            }
            for row in try file.rows("SELECT path, position, size FROM journals WHERE agent = 'claude-code'") {
                journals[row[0] ?? ""] = [Int64(row[1] ?? "") ?? -1, Int64(row[2] ?? "") ?? -1]
            }
        }
        before = (version, claude, journals)
    }
    let engine = LogEngine.standard(databaseURL: URL(fileURLWithPath: path))
    let log = EventLog(engine.start())
    #expect(await log.waitForFinished(seconds: 900))
    let claudeBytes = engine.readers.first { $0.info.id == .claudeCode }?.bytesRead ?? -1
    let agents = try await engine.agents()
    engine.stop()
    await engine.close()

    let file = try SQLiteFile(path: path, readOnly: true)
    defer { file.close() }
    #expect(try file.int("PRAGMA user_version") == Int64(Database.schemaVersion))
    var changed = 0, missing = 0
    for row in try file.rows("SELECT key, input, output, cache_write_5m, cache_write_1h, cache_read, CAST(ts AS INTEGER), session FROM responses WHERE agent = 'claude-code'") {
        guard let old = before.claude[row[0] ?? ""] else { continue }
        if Array(row.dropFirst()) != old { changed += 1 }
    }
    let keys = Set(try file.rows("SELECT key FROM responses WHERE agent = 'claude-code'").map { $0[0] ?? "" })
    missing = before.claude.keys.filter { !keys.contains($0) }.count
    var rewound = 0
    for row in try file.rows("SELECT path, position FROM journals WHERE agent = 'claude-code'") {
        if let old = before.journals[row[0] ?? ""], (Int64(row[1] ?? "") ?? -1) < old[0] { rewound += 1 }
    }
    let codex = agents.first { $0.info.id == .codex }
    let journalBytes = before.journals.values.reduce(Int64(0)) { $0 + $1[1] }
    print("REALCOPY format \(before.version) -> \(try file.int("PRAGMA user_version")), claude responses before \(before.claude.count), changed \(changed), missing \(missing), journals rewound \(rewound), claude bytes read \(claudeBytes) of \(journalBytes) known, codex sessions \(codex?.sessions ?? -1), incomplete \(codex?.incompleteSessions ?? -1), codex responses \(codex?.responses ?? -1)")
    if before.version >= 2 {
        #expect(changed == 0 && missing == 0 && rewound == 0)
    }
    #expect(codex != nil && codex?.incompleteSessions == codex?.sessions)
}
