import Foundation
import SQLite3
import Testing
@testable import TokenMeterKit

// P-011: several agents in one database (ticket 02).

extension Workspace {
    /// A copy of the test agent's fake journals, next to Claude Code's.
    func copyTestAgent() throws -> URL {
        let folder = root.appendingPathComponent("test-agent")
        try FileManager.default.copyItem(at: Self.fixtures.appendingPathComponent("test-agent/sessions"), to: folder)
        return folder
    }

    /// Claude Code and the test agent, in one engine.
    func twoAgents(_ testAgent: URL, prices: PriceTable = .standard) -> LogEngine {
        LogEngine(readers: [ClaudeCodeReader(roots: [logs]), TestAgentReader(root: testAgent)], databaseURL: database,
                  prices: prices, timeZone: TimeZone(identifier: "Europe/Paris")!)
    }
}

private func number(_ any: Any?) -> Double { (any as? NSNumber)?.doubleValue ?? -1 }

@Suite(.serialized)
struct MultiAgentTests {
    // MARK: [unit] Two readers fill one database without mixing their responses

    @Test func twoReadersFillOneDatabaseWithoutMixing() async throws {
        let ws = try Workspace()
        let testAgent = try ws.copyTestAgent()
        let claudeRef = try Reference()
        let testRef = try Reference(agent: "test-agent")
        let engine = ws.twoAgents(testAgent)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(log.finished?.unreadable.isEmpty == true)
        #expect(log.finished?.sessions == claudeRef.int("sessions") + testRef.int("sessions"))

        // Totals are the sum of both references, day by day.
        let days = try await engine.dailyUsage()
        let dayKeys = Set(claudeRef.days.keys).union(testRef.days.keys)
        #expect(Set(days.keys.map(\.description)) == dayKeys)
        for key in dayKeys {
            let a = claudeRef.days[key] ?? [:], b = testRef.days[key] ?? [:]
            let usage = try #require(days.first { $0.key.description == key }?.value)
            #expect(Double(usage.responses) == max(0, number(a["responses"])) + max(0, number(b["responses"])), "responses \(key)")
            #expect(Double(usage.tokens) == max(0, number(a["tokens"])) + max(0, number(b["tokens"])), "tokens \(key)")
            #expect(Double(usage.unknownPriceResponses)
                    == max(0, number(a["unknownPriceResponses"])) + max(0, number(b["unknownPriceResponses"])), "unknown \(key)")
            #expect(abs(usage.cost - max(0, number(a["cost"])) - max(0, number(b["cost"]))) < 1e-6, "cost \(key)")
        }

        // Each agent's responses are exactly what its reader gives alone.
        let stored = try await engine.writer.allResponses()
        let alone = try await responsesOfOneReader(ClaudeCodeReader(roots: [ws.logs]), in: ws, name: "claude")
            + (try await responsesOfOneReader(TestAgentReader(root: testAgent), in: ws, name: "test"))
        #expect(stored.count == claudeRef.int("responses") + testRef.int("responses"))
        #expect(Dictionary(grouping: stored, by: \.agent).mapValues(\.count)
                == [.claudeCode: claudeRef.int("responses"), .testAgent: testRef.int("responses")])
        let byKey = Dictionary(uniqueKeysWithValues: alone.map { ($0.key, $0) })
        for r in stored {
            let single = try #require(byKey[r.key], "unexpected key \(r.key)")
            // A response copied into a resumed session keeps the session of
            // the first journal read, which depends on the reading order
            // (REGLES.md): it must be one of the journals that give it.
            var sameSession = r.sessionID == single.sessionID
            if !sameSession {
                let key = r.key.replacingOccurrences(of: "'", with: "''")
                sameSession = try await engine.writer.scalar("""
                    SELECT COUNT(*) FROM lines l JOIN journals j ON j.id = l.journal_id JOIN responses x ON x.id = l.response_id
                    WHERE x.key = '\(key)' AND j.session = x.session
                    """) > 0
            }
            #expect(r.agent == single.agent && r.tokens == single.tokens && sameSession
                    && r.model == single.model && r.provider == single.provider && r.mode == single.mode
                    && r.reportedCost == single.reportedCost, "response \(r.key)")
        }
        #expect(stored.filter { $0.agent == .testAgent }.allSatisfy { $0.key.hasPrefix("test-agent:") && $0.provider != nil })
        #expect(stored.filter { $0.agent == .claudeCode }.allSatisfy { !$0.key.hasPrefix("test-agent:") && $0.provider == "anthropic" })
        #expect(stored.allSatisfy { $0.machine == Machine.local && $0.precision == .exact })

        // What the test agent says apart: input without the cache, reasoning
        // kept but never added, its own cost next to ours.
        let test = stored.filter { $0.agent == .testAgent }
        let tokens = testRef.tokens
        let sum = test.reduce(TokenCounts()) { $0 + $1.tokens }
        #expect(Double(sum.input) == number(tokens["input"]) && Double(sum.cacheRead) == number(tokens["cacheRead"]))
        #expect(Double(sum.reasoning) == number(tokens["reasoning"]) && sum.reasoning > 0)
        #expect(Double(sum.total) == number(tokens["total"]))
        #expect(abs(test.compactMap(\.reportedCost).reduce(0, +) - number(testRef.json["reportedCost"])) < 1e-9)
        #expect(test.contains { $0.mode == "flex" })

        // Sessions: the same identifier in both agents stays two sessions,
        // each in its own project.
        let shared = "5eed0003-0000-4000-8000-000000000001"
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions WHERE id = '\(shared)'") == 2)
        #expect(try await engine.writer.sessionProjects()[shared] == "/Users/demo/Documents/Claude_Code/Carnets de route")
        #expect(try await engine.writer.sessionProjects(agent: .testAgent)[shared] == "/Users/demo/Documents/Claude_Code/Agenda")
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions WHERE agent = 'claude-code'") == Int64(claudeRef.int("sessions")))

        // A project both agents worked in adds them up.
        let snapshot = try await engine.usageSnapshot()
        let agenda = "/Users/demo/Documents/Claude_Code/Agenda"
        let agendaResponses = snapshot.rows.filter { $0.project == agenda }.reduce(0) { $0 + $1.responses }
        #expect(Double(agendaResponses) == number(claudeRef.projects[agenda]?["responses"]) + number(testRef.projects[agenda]?["responses"]))

        // Lines set aside as duplicates, and lines not understood, per agent.
        let lines = try await engine.writer.scalar("SELECT COUNT(*) FROM lines")
        let diagnostics = claudeRef.json["diagnostics"] as? [String: Any] ?? [:]
        #expect(Double(lines - Int64(stored.count)) == number(diagnostics["duplicateLinesMerged"]) + number(testRef.json["duplicateLines"]))
        let agents = try await engine.agents()
        #expect(agents.map(\.info.id) == [.claudeCode, .testAgent])
        // The third broken line is plain text, no tokens; the answer without usage counts (ticket 09).
        #expect(Double(agents[0].unrecognizedLines) == number(diagnostics["brokenLines"]) - 1 + 1)
        #expect(Double(agents[1].unrecognizedLines) == number(testRef.json["unrecognizedLines"]))
        #expect(agents[1].lastUnrecognized != nil)                                               // t099 has a date
        #expect(agents.allSatisfy { $0.enabled && $0.info.precision == .exact && $0.info.form == .growingLog })
        #expect(agents[0].responses == claudeRef.int("responses") && agents[1].responses == testRef.int("responses"))
        engine.stop()
    }

    /// Everything one reader gives on its own, in a database of its own.
    private func responsesOfOneReader(_ reader: any AgentReader, in ws: Workspace, name: String) async throws -> [Response] {
        let engine = LogEngine(readers: [reader], databaseURL: ws.root.appendingPathComponent("alone-\(name).sqlite"))
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        engine.stop()
        return try await engine.writer.allResponses()
    }

    @Test func aNewLineGoesToItsOwnAgentOnly() async throws {
        let ws = try Workspace()
        let testAgent = try ws.copyTestAgent()
        let engine = ws.twoAgents(testAgent)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let before = try await engine.agents().map(\.responses)
        let line = #"{"kind":"turn","id":"t500","at":"2026-12-01T08:00:00.000Z","model":"claude-sonnet-5-5","provider":"anthropic","tokens":{"input":10,"output":5}}"#
        let handle = try FileHandle(forWritingTo: testAgent.appendingPathComponent("demo-session-2.jsonl"))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((line + "\n").utf8))
        try handle.close()
        #expect(await log.wait(seconds: 5) { $0.contains(.updated) })
        #expect(try await engine.agents().map(\.responses) == [before[0], before[1] + 1])
        engine.stop()
    }

    // MARK: [unit] Cutting an agent removes it from the totals without erasing its history

    @Test func cuttingAnAgentKeepsItsHistoryAndBringingItBackRestoresIt() async throws {
        let ws = try Workspace()
        let testAgent = try ws.copyTestAgent()
        let claudeRef = try Reference()
        let testRef = try Reference(agent: "test-agent")
        let engine = ws.twoAgents(testAgent)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let both = try await engine.dailyUsage()
        let bothSnapshot = try await engine.usageSnapshot()
        let since = DayKey(year: 2026, month: 11, day: 19).date()
        let bothSince = try await engine.totals(since: since)

        // Cut: the totals are Claude Code's alone, on every question.
        let updates = log.updatedCount
        try await engine.setAgent(.testAgent, enabled: false)
        #expect(await log.wait(seconds: 5) { $0.filter { $0 == .updated }.count > updates })
        let cut = try await engine.dailyUsage()
        #expect(cut.values.reduce(0) { $0 + $1.responses } == claudeRef.int("responses"))
        #expect(abs(cut.values.reduce(0) { $0 + $1.cost } - claudeRef.knownCost) < 1e-6)
        #expect(cut.keys.count == claudeRef.days.count)
        let cutSnapshot = try await engine.usageSnapshot()
        #expect(cutSnapshot.rows.reduce(0) { $0 + $1.responses } == claudeRef.int("responses"))
        #expect(cutSnapshot.sessions.count == bothSnapshot.sessions.count - testRef.int("sessions"))
        let cutSince = try await engine.totals(since: since)
        #expect(cutSince.responses < bothSince.responses)

        // Its history is still there, and it is no longer read.
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM responses WHERE agent = 'test-agent'") == Int64(testRef.int("responses")))
        let status = try #require(try await engine.agents().first { $0.info.id == .testAgent })
        #expect(!status.enabled && status.responses == testRef.int("responses"))
        let bytes = engine.readers[1].bytesRead
        let line = #"{"kind":"turn","id":"t501","at":"2026-12-01T09:00:00.000Z","model":"claude-sonnet-5-5","provider":"anthropic","tokens":{"input":10,"output":5}}"#
        let handle = try FileHandle(forWritingTo: testAgent.appendingPathComponent("demo-session-2.jsonl"))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((line + "\n").utf8))
        try handle.close()
        try FileManager.default.removeItem(at: testAgent.appendingPathComponent("\(String("5eed0003-0000-4000-8000-000000000001")).jsonl"))
        await engine.refresh()
        #expect(engine.readers[1].bytesRead == bytes)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM journals WHERE absent = 1") == 0)
        engine.stop()

        // Still cut after a restart.
        let again = ws.twoAgents(testAgent)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        #expect(try await again.dailyUsage() == cut)

        // Back: its history counts again, and the line written meanwhile is read.
        try await again.setAgent(.testAgent, enabled: true)
        let back = try await again.dailyUsage()
        #expect(back.values.reduce(0) { $0 + $1.responses } == both.values.reduce(0) { $0 + $1.responses } + 1)
        #expect(try await again.agents().allSatisfy(\.enabled))
        // The deleted journal is marked absent now that the agent is read again; its responses stay.
        #expect(try await again.writer.scalar("SELECT COUNT(*) FROM journals WHERE absent = 1") == 1)
        again.stop()
    }

    @Test func cuttingClaudeCodeLeavesTheOtherAgent() async throws {
        let ws = try Workspace()
        let testAgent = try ws.copyTestAgent()
        let testRef = try Reference(agent: "test-agent")
        let engine = ws.twoAgents(testAgent)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        try await engine.setAgent(.claudeCode, enabled: false)
        let days = try await engine.dailyUsage()
        #expect(days.values.reduce(0) { $0 + $1.responses } == testRef.int("responses"))
        #expect(abs(days.values.reduce(0) { $0 + $1.cost } - testRef.knownCost) < 1e-6)
        #expect(days.values.reduce(0) { $0 + $1.unknownPriceResponses } == testRef.int("unknownPriceResponses"))
        engine.stop()
    }

    @Test func cuttingBeforeTheFirstReadReadsNothingOfIt() async throws {
        let ws = try Workspace()
        let testAgent = try ws.copyTestAgent()
        let engine = ws.twoAgents(testAgent)
        try await engine.setAgent(.testAgent, enabled: false)               // engine not started yet
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(engine.readers[1].bytesRead == 0)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM responses WHERE agent = 'test-agent'") == 0)
        engine.stop()
    }

    // MARK: Claude Code's folders: ~/.config/claude, ~/.claude, CLAUDE_CONFIG_DIR

    @Test func claudeCodeFolders() throws {
        let home = URL(fileURLWithPath: "/Users/demo", isDirectory: true)
        let usual = ["/Users/demo/.config/claude/projects", "/Users/demo/.claude/projects"]
        #expect(ClaudeCodeReader.folders(environment: [:], home: home).map(\.path) == usual)
        #expect(ClaudeCodeReader.folders(environment: ["CLAUDE_CONFIG_DIR": ""], home: home).count == 2)
        // CLAUDE_CONFIG_DIR adds its folders; the usual ones stay.
        #expect(ClaudeCodeReader.folders(environment: ["CLAUDE_CONFIG_DIR": "/Volumes/Work/claude, ~/alt ,~/alt,"], home: home).map(\.path)
                == ["/Volumes/Work/claude/projects", "/Users/demo/alt/projects"] + usual)
        #expect(ClaudeCodeReader.folders(environment: ["CLAUDE_CONFIG_DIR": "~"], home: home).map(\.path) == ["/Users/demo/projects"] + usual)
        #expect(ClaudeCodeReader.folders(environment: ["CLAUDE_CONFIG_DIR": "~/.claude"], home: home).map(\.path) == usual.reversed())

        // A folder reached through a symbolic link is read once.
        let ws = try Workspace(copyFixtures: false)
        let link = ws.root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: ws.logs)
        #expect(ClaudeCodeReader(roots: [ws.logs, link, ws.logs]).roots.count == 1)
    }

    @Test func everyClaudeFolderIsReadAndACopiedJournalCountsOnce() async throws {
        let ws = try Workspace(copyFixtures: false)
        let second = ws.root.appendingPathComponent("config/projects")
        try ws.write("proj/s1.jsonl", [answerLine("one"), answerLine("noid-a")])
        // Not created yet: a folder that does not exist is fine.
        let missing = ws.root.appendingPathComponent("nothing/projects")
        func write(_ relative: String, _ lines: [Data]) throws {
            let url = second.appendingPathComponent(relative)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try lines.reduce(Data()) { $0 + $1 + Data([10]) }.write(to: url)
        }
        try write("other/s2.jsonl", [answerLine("two")])
        // The same journal in both folders, with a line that has no ids (a `line:` key).
        let noIDs = TestLines.assistant(id: nil, request: nil, output: 33)
        try ws.write("proj/s3.jsonl", [noIDs])
        try write("proj/s3.jsonl", [noIDs])
        let engine = LogEngine(readers: [ClaudeCodeReader(roots: [missing, ws.logs, second])], databaseURL: ws.database)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.rawTotals().responses == 4)          // one, noid-a, two, and the copied line once
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM journals") == 4)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM responses WHERE key = 'line:proj/s3.jsonl#0'") == 1)

        // A change in the second folder is seen too.
        let handle = try FileHandle(forWritingTo: second.appendingPathComponent("other/s2.jsonl"))
        try handle.seekToEnd()
        try handle.write(contentsOf: answerLine("three") + Data([10]))
        try handle.close()
        #expect(await log.wait(seconds: 5) { $0.contains(.updated) })
        #expect(try await engine.rawTotals().responses == 5)

        // A folder created after the start is watched too.
        let updates = log.updatedCount
        let late = missing.appendingPathComponent("later/s4.jsonl")
        try FileManager.default.createDirectory(at: late.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (answerLine("four") + Data([10])).write(to: late)
        #expect(await log.wait(seconds: 8) { $0.filter { $0 == .updated }.count > updates })
        #expect(try await engine.rawTotals().responses == 6)
        engine.stop()
    }

    @Test func theLoginShellGivesWhatTheFinderDoesNot() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tokenmeter-shell-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // A stand-in for the login shell: prints noise, as startup files do, then runs the command.
        let shell = dir.appendingPathComponent("fake-shell")
        try """
        #!/bin/sh
        echo "Bienvenue"
        export CLAUDE_CONFIG_DIR="/Volumes/Work/claude"
        shift 3
        /bin/sh -c "$1"
        """.write(to: shell, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shell.path)
        let completed = ShellEnvironment.completed(["HOME": "/Users/demo"], names: ["CLAUDE_CONFIG_DIR"], shell: shell.path)
        #expect(completed["CLAUDE_CONFIG_DIR"] == "/Volumes/Work/claude")
        #expect(completed["HOME"] == "/Users/demo")
        // Already set: the shell is not asked.
        #expect(ShellEnvironment.completed(["CLAUDE_CONFIG_DIR": "/a"], names: ["CLAUDE_CONFIG_DIR"], shell: "/nowhere")["CLAUDE_CONFIG_DIR"] == "/a")
        // A shell that hangs is given up.
        let slow = dir.appendingPathComponent("slow-shell")
        try "#!/bin/sh\nsleep 20\n".write(to: slow, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: slow.path)
        let start = Date()
        #expect(ShellEnvironment.completed([:], names: ["CLAUDE_CONFIG_DIR"], shell: slow.path, timeout: 0.5).isEmpty)
        #expect(Date().timeIntervalSince(start) < 3)
        // Startup files that leave a program running, holding the output open: the answer still counts.
        let busy = dir.appendingPathComponent("busy-shell")
        try """
        #!/bin/sh
        sleep 8 &
        export CLAUDE_CONFIG_DIR="/Volumes/Work/claude"
        shift 3
        /bin/sh -c "$1"
        """.write(to: busy, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: busy.path)
        let begin = Date()
        #expect(ShellEnvironment.completed([:], names: ["CLAUDE_CONFIG_DIR"], shell: busy.path)["CLAUDE_CONFIG_DIR"] == "/Volumes/Work/claude")
        #expect(Date().timeIntervalSince(begin) < 3)
        // A shell that ignores the polite stop is stopped for good.
        let stubborn = dir.appendingPathComponent("stubborn-shell")
        try "#!/bin/sh\ntrap '' TERM\necho $$ > \"\(dir.path)/pid\"\nwhile :; do sleep 1; done\n".write(to: stubborn, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stubborn.path)
        // Two seconds: on a busy Mac, half a second could stop the shell before it wrote its number.
        #expect(ShellEnvironment.completed([:], names: ["CLAUDE_CONFIG_DIR"], shell: stubborn.path, timeout: 2).isEmpty)
        let pid = Int32(try String(contentsOf: dir.appendingPathComponent("pid"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        #expect(pid > 0 && kill(pid, 0) != 0)
    }

    // MARK: A source that holds several sessions (a database, ticket 17)

    /// One file, several sessions, as an agent's own database gives them.
    struct ManySessionsReader: AgentReader {
        static let id: AgentID = "many-sessions"
        let file: URL
        var info: AgentInfo { AgentInfo(id: Self.id, name: "Many", form: .database, precision: .exact, readerVersion: 1) }
        var roots: [URL] { [file.deletingLastPathComponent()] }
        var bytesRead: Int { 0 }
        func source() -> SourceFile {
            SourceFile(agent: Self.id, path: file.path, relative: file.lastPathComponent, session: file.lastPathComponent,
                       folder: "db", isSubagent: false, size: 1, mtime: 1)
        }
        func discover() -> [SourceFile] { [source()] }
        func discover(changes: Set<String>, under root: URL) -> Discovery { Discovery(files: [source()]) }
        func read(_ file: SourceFile, state: JournalState?) throws -> JournalWrite {
            func response(_ id: String, session: String, cwd: String?) -> ReadResponse {
                ReadResponse(response: Response(
                    key: "many-sessions:\(id)", timestamp: Date(timeIntervalSince1970: 1_764_500_000), model: "claude-opus-5-5",
                    sessionID: session, isSubagent: false, cwd: cwd, tokens: TokenCounts(input: 10, output: 5), mode: nil,
                    inferenceGeo: nil, stopReason: "end_turn", agent: Self.id, machine: Machine.local, provider: "anthropic",
                    reportedCost: nil, precision: .exact), offset: id.count)
            }
            return JournalWrite(agent: Self.id, readerVersion: 1, path: file.path, session: file.session, folder: file.folder,
                                isSubagent: false, replace: false, setsProject: false, firstCwd: "/Users/demo/one",
                                size: 1, position: 1, mtime: 1, headHash: Data(), tailHash: Data(), cursor: "3",
                                responses: [response("a", session: "s1", cwd: nil), response("bb", session: "s1", cwd: "/Users/demo/one"),
                                            response("ccc", session: "s2", cwd: "/Users/demo/two")],
                                isOneSession: false)
        }
    }

    @Test func aSourceWithSeveralSessionsGivesEachItsRowAndProject() async throws {
        let ws = try Workspace(copyFixtures: false)
        let file = ws.root.appendingPathComponent("many/agent.db")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0]).write(to: file)
        let engine = LogEngine(readers: [ManySessionsReader(file: file)], databaseURL: ws.database)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions WHERE agent = 'many-sessions'") == 2)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions WHERE id = 'agent.db'") == 0)
        #expect(try await engine.writer.scalar("""
            SELECT COUNT(*) FROM sessions WHERE (id = 's1' AND project = '/Users/demo/one') OR (id = 's2' AND project = '/Users/demo/two')
            """) == 2)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions WHERE first_ts IS NULL") == 0)
        // Read again with nothing new: no session named after the file appears.
        let reader = ManySessionsReader(file: file)
        var again = try reader.read(reader.source(), state: nil)
        again.responses = []
        _ = try await engine.writer.apply([again])
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions WHERE agent = 'many-sessions'") == 2)
        engine.stop()
    }

    // MARK: What the reader did not understand

    @Test func linesWithTokensThatCannotBeReadAreCountedApart() throws {
        func outcome(_ text: String) -> String {
            switch LogLine.classify(Data(text.utf8), journal: "p/s.jsonl", offset: 0, sessionID: "s", isSubagent: false) {
            case .response: "response"
            case .skipped: "skipped"
            case .repeated: "repeated"
            case .unrecognized(let reason, _): reason
            }
        }
        let good = String(decoding: TestLines.assistant(), as: UTF8.self)
        #expect(outcome(good) == "response")
        #expect(outcome(String(good.prefix(good.count / 2))) == "broken JSON")
        #expect(outcome(good.replacingOccurrences(of: "\"model\":\"claude-opus-5-5\",", with: "")) == "no model")
        #expect(outcome(good.replacingOccurrences(of: "2026-11-30T14:03:12.345Z", with: "hier")) == "no timestamp")
        #expect(outcome(good.replacingOccurrences(of: "\"input_tokens\":10", with: "\"input_tokens\":\"dix\"")) == "unknown shape")
        #expect(outcome(String(decoding: TestLines.assistant(model: "<synthetic>"), as: UTF8.self)) == "skipped")
        #expect(outcome(#"{"type":"user","message":{"role":"user","content":"\"assistant\" \"usage\""}}"#) == "skipped")
        #expect(outcome(#"{"type":"system","message":"say \"assistant\" and \"usage\""}"#) == "skipped")
        #expect(outcome("ceci n'est pas du JSON {") == "skipped")
    }

    // MARK: The format of the database

    @Test func theDatabaseKeepsWhatTheNextTicketsNeed() async throws {
        let ws = try Workspace()
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        func columns(_ table: String) async throws -> Set<String> {
            var out = Set<String>()
            for name in ["agent", "machine", "provider", "model", "reasoning", "reported_cost", "mode", "geo", "precision",
                         "reader_version", "cursor", "offset", "response_id", "enabled", "reason", "project"] {
                if try await engine.writer.scalar("SELECT COUNT(*) FROM pragma_table_info('\(table)') WHERE name = '\(name)'") == 1 {
                    out.insert(name)
                }
            }
            return out
        }
        #expect(try await columns("responses") == ["agent", "machine", "provider", "model", "reasoning", "reported_cost", "mode",
                                                   "geo", "precision", "reader_version"])
        #expect(try await columns("journals").isSuperset(of: ["agent", "cursor", "reader_version"]))
        #expect(try await columns("sessions").isSuperset(of: ["agent", "machine", "project"]))
        #expect(try await columns("lines") == ["offset", "response_id"])
        #expect(try await columns("unrecognized").isSuperset(of: ["agent", "offset", "reason"]))
        #expect(try await columns("agents") == ["enabled"])
        // No price tier is stored: it is decided when totals are asked.
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM pragma_table_info('responses') WHERE name LIKE '%long%'") == 0)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM responses WHERE reader_version < 1 OR precision != 'exact'") == 0)
        engine.stop()
    }

    @Test func aDatabaseOfTheFirstFormatIsSetAside() async throws {
        let ws = try Workspace()
        try FileManager.default.createDirectory(at: ws.database.deletingLastPathComponent(), withIntermediateDirectories: true)
        let old = Database(url: ws.database, readOnly: false)
        try await old.open()
        await old.close()
        // Make it look like the first format: version 1, the old responses table.
        var handle: OpaquePointer?
        #expect(sqlite3_open(ws.database.path, &handle) == SQLITE_OK)
        sqlite3_exec(handle, "DROP TABLE responses; CREATE TABLE responses(id INTEGER PRIMARY KEY, key TEXT, long_prompt INTEGER); PRAGMA user_version = 1;", nil, nil, nil)
        sqlite3_close(handle)

        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(FileManager.default.fileExists(atPath: ws.database.path + ".format1"))
        #expect(try await engine.writer.userVersionValue() == Database.schemaVersion)
        // A first-format file that cannot be imported (this one is cut short) never stops the reading.
        #expect(try await engine.rawTotals().responses == (try Reference()).int("responses"))
        #expect(try await engine.writer.wasImported(source: ws.database.path + ".format1") == false)
        engine.stop()
    }

    // MARK: The price tier is decided when totals are asked

    @Test func theLongPromptTierFollowsThePriceTableOfTheMoment() async throws {
        let ws = try Workspace(copyFixtures: false)
        // A Haiku 5.5 answer with a 150 000-token prompt.
        try ws.write("proj/s.jsonl", [TestLines.assistant(model: "claude-haiku-5-5", input: 150_000, output: 1_000)])
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let high = try await engine.dailyUsage().values.first?.cost ?? 0
        engine.stop()
        #expect(abs(high - (150_000 * 0.50 + 1_000 * 2.50) / 1_000_000) < 1e-12)

        // Same database, a table whose threshold for that model is higher: the low tier, nothing read again.
        let standard = PriceTable.standard
        let haiku = try #require(standard.price(for: "claude-haiku-5-5", longPrompt: false))
        let haikuHigh = try #require(standard.price(for: "claude-haiku-5-5", longPrompt: true))
        let raised = PriceTable(prices: ["claude-haiku-5-5": haiku], longPrices: ["claude-haiku-5-5": haikuHigh],
                                longPromptThresholds: ["claude-haiku-5-5": 200_000])
        let other = ws.engine(prices: raised)
        let low = try await other.dailyUsage().values.first?.cost ?? 0
        #expect(other.bytesRead == 0)
        #expect(abs(low - (150_000 * 0.10 + 1_000 * 0.50) / 1_000_000) < 1e-12)
        #expect(standard.longPromptThreshold(for: "claude-opus-5-5") == nil)
        #expect(raised.longPromptThreshold(for: "claude-haiku-5-5") == 200_000)
    }

    // MARK: A rewritten journal keeps what another journal also gives (ticket 04's known defect)

    @Test func aRewrittenJournalKeepsTheResponsesAnotherJournalGives() async throws {
        let ws = try Workspace(copyFixtures: false)
        // s2 is a resumed session: it copies s1's answer "shared".
        try ws.write("proj/s1.jsonl", [answerLine("shared"), answerLine("own1")])
        try ws.write("proj/s2.jsonl", [answerLine("shared"), answerLine("own2")])
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.rawTotals().responses == 3)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM lines") == 4)

        // s1 is rewritten shorter, without either answer.
        try ws.write("proj/s1.jsonl", [answerLine("new1")])
        await engine.refresh()
        let keys = Set(try await engine.writer.allResponses().map(\.key))
        #expect(keys == ["msg_shared|req_shared", "msg_own2|req_own2", "msg_new1|req_new1"])   // own1 is gone, shared stays
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM lines") == 3)
        engine.stop()
    }
}
