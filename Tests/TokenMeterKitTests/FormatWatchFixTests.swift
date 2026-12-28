import Foundation
import Testing
@testable import TokenMeterKit

/// Ticket 09: the defects the independent check found, each one now a test.
@Suite(.serialized) struct FormatWatchFixTests {
    let paris = TimeZone(identifier: "Europe/Paris")!
    let base = FormatWatchTests()

    func claude(_ id: String, out: Int, stop: Bool, at: String) -> Data {
        Data(#"{"type":"assistant","timestamp":"\#(at)","requestId":"r\#(id)","sessionId":"x","cwd":"/Users/demo/p","message":{"id":"m\#(id)","role":"assistant","model":"claude-sonnet-4-5","stop_reason":\#(stop ? "\"end_turn\"" : "null"),"usage":{"input_tokens":10,"output_tokens":\#(out)}}}"#.utf8)
    }

    func slot(_ agent: AgentID, _ at: String, _ count: Int) -> FormatWatch.UnrecognizedSlot {
        let t = FormatWatchTests.seconds(at)
        return .init(agent: agent, slot: Int(t / Database.slotSeconds), count: count, first: t)
    }

    func answers(_ agent: AgentID, _ at: String, _ count: Int) -> FormatWatch.ResponseSlot {
        .init(agent: agent, slot: Int(FormatWatchTests.seconds(at) / Database.slotSeconds), count: count)
    }

    // MARK: Renamed counters are lines not understood, not answers of 0 tokens

    @Test func renamedCountersAreNotUnderstood() {
        let claudeLine = Data(#"{"type":"assistant","timestamp":"2026-12-10T09:00:00Z","requestId":"r","message":{"id":"m","model":"claude-sonnet-4-5","usage":{"inputTokens":10,"outputTokens":99}}}"#.utf8)
        guard case .unrecognized(let reason, let at) = LogLine.classify(claudeLine, journal: "j", offset: 0, sessionID: "s", isSubagent: false) else {
            Issue.record("a Claude Code usage with renamed counters must not count")
            return
        }
        #expect(reason == "unknown usage" && at != nil)

        var memory = CodexReader.Memory()
        let codex = Data(#"{"timestamp":"2026-12-01T09:01:00.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input":100,"output":10},"last_token_usage":{"input":100,"output":10}}}}"#.utf8)
        guard case .unrecognized = CodexReader.parse(codex, session: "s", memory: &memory) else {
            Issue.record("a Codex reading with renamed counters must not count")
            return
        }
        #expect(memory.readings == 0)
        // A reading with only its total stays one: Codex writes it when its context is full.
        var full = CodexReader.Memory()
        let total = Data(#"{"timestamp":"2026-12-01T09:01:00.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":1000}}}}"#.utf8)
        if case .unrecognized = CodexReader.parse(total, session: "s", memory: &full) { Issue.record("a total alone is a reading") }
        #expect(full.readings == 1)
    }

    // MARK: A newer reader keeps the final copy and the oldest date

    @Test func aNewerReaderKeepsTheFinalCopyOfADeletedJournal() async throws {
        let ws = try Workspace(copyFixtures: false)
        let folder = try FormatWatchTests.agentFolder(ws)
        let p = ws.logs.appendingPathComponent("-p", isDirectory: true)
        try FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
        try FormatWatchTests.write(p, "aaaa.jsonl", [claude("1", out: 5, stop: false, at: "2026-12-10T09:00:00Z")])
        try FormatWatchTests.write(p, "bbbb.jsonl", [claude("1", out: 500, stop: true, at: "2026-12-10T09:00:00Z")])
        let one = base.engine(ws, agentFolder: folder)
        await base.read(one)
        #expect(try await one.rawTotals().tokens.output == 500)
        try FileManager.default.removeItem(at: p.appendingPathComponent("bbbb.jsonl"))
        await one.refresh(); one.stop(); await one.close()
        let two = base.engine(ws, claude: 2, agentFolder: folder)
        await base.read(two)
        let after = try await two.rawTotals()
        #expect(after.responses == 1 && after.tokens.output == 500)
        two.stop()
    }

    @Test func aNewerReaderNeverMovesAnAnswerToALaterCopy() async throws {
        let ws = try Workspace(copyFixtures: false)
        let home = ws.root.appendingPathComponent("codex", isDirectory: true)
        let dir = home.appendingPathComponent("sessions/2026/12/01", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func text(_ day: String) -> String {
            [#"{"timestamp":"\#(day)T09:00:00.000Z","type":"session_meta","payload":{"id":"s","cwd":"/Users/demo/p"}}"#,
             #"{"timestamp":"\#(day)T09:01:00.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":100,"output_tokens":10,"total_tokens":110},"last_token_usage":{"input_tokens":100,"output_tokens":10,"total_tokens":110}}}}"#].joined(separator: "\n") + "\n"
        }
        let parent = dir.appendingPathComponent("rollout-2026-12-01T09-00-01-00000001-0000-4000-8000-000000000000.jsonl")
        let child = dir.appendingPathComponent("rollout-2026-12-01T09-00-02-00000002-0000-4000-8000-000000000000.jsonl")
        try text("2026-12-01").write(to: parent, atomically: true, encoding: .utf8)
        try text("2026-12-09").write(to: child, atomically: true, encoding: .utf8)
        let one = LogEngine(logsFolder: ws.logs, codexHome: home, databaseURL: ws.database, timeZone: paris)
        await base.read(one)
        let before = try await one.dailyUsage().keys.sorted()
        try FileManager.default.removeItem(at: parent)
        await one.refresh(); one.stop(); await one.close()
        // As if Codex's reader got a new version: everything was read by an older one.
        let file = try SQLiteFile(path: ws.database.path, readOnly: false)
        try file.exec("UPDATE journals SET reader_version=0; UPDATE responses SET reader_version=0")
        file.close()
        let two = LogEngine(logsFolder: ws.logs, codexHome: home, databaseURL: ws.database, timeZone: paris)
        await base.read(two)
        #expect(before == [DayKey(year: 2026, month: 12, day: 1)])
        #expect(try await two.dailyUsage().keys.sorted() == before)
        two.stop()
    }

    // MARK: The banner speaks of a change still going on

    @Test func aBadDayFollowedByGoodOnesWarnsNoMore() {
        let good = answers(.codex, "2026-12-27T10:00:00Z", 5000)
        #expect(FormatWatch.alerts(unrecognized: [slot(.codex, "2026-12-02T10:00:00Z", 10)], responses: [good],
                                   sessions: [], cut: [], timeZone: paris).isEmpty)
        #expect(FormatWatch.alerts(unrecognized: [slot(.codex, "2026-12-02T10:00:00Z", 10), slot(.codex, "2026-12-20T10:00:00Z", 100)],
                                   responses: [good], sessions: [], cut: [], timeZone: paris).isEmpty)
        // Still going on: the last active days all have lines not understood; the date is the start of that run.
        let now = FormatWatch.alerts(unrecognized: [slot(.codex, "2026-12-02T10:00:00Z", 10), slot(.codex, "2026-12-26T10:00:00Z", 3),
                                                    slot(.codex, "2026-12-27T11:00:00Z", 200)],
                                     responses: [answers(.codex, "2026-12-15T10:00:00Z", 100), good], sessions: [], cut: [], timeZone: paris)
        #expect(now.map(\.since) == [DayKey(year: 2026, month: 12, day: 26)])
    }

    @Test func sessionsWithoutReadingsAfterAMixedHabitDoNotWarn() {
        func row(_ silent: Bool, _ day: Int) -> FormatWatch.SessionRow {
            .init(agent: .codex, incomplete: silent, hasResponses: !silent,
                  changed: FormatWatchTests.seconds(String(format: "2026-12-%02dT10:00:00Z", day)))
        }
        // 68 `codex exec` sessions without readings, one with, then 5 without again.
        let exec = (1...68).map { row(true, 1 + $0 % 5) } + [row(false, 10)] + (11...15).map { row(true, $0) }
        #expect(FormatWatch.alerts(unrecognized: [], responses: [], sessions: exec, cut: [], timeZone: paris).isEmpty)
        // Five sessions with readings, then five without: the readings are gone.
        let gone = (1...5).map { row(false, $0) } + (11...15).map { row(true, $0) }
        let alerts = FormatWatch.alerts(unrecognized: [], responses: [], sessions: gone, cut: [], timeZone: paris)
        #expect(alerts.map(\.since) == [DayKey(year: 2026, month: 12, day: 11)] && alerts.first?.silentSessions == 5)
    }

    // MARK: Lines not understood alone tell the pages

    @Test func linesNotUnderstoodAloneSendAnUpdate() async throws {
        let ws = try Workspace(copyFixtures: false)
        let folder = try FormatWatchTests.agentFolder(ws)
        try FormatWatchTests.write(folder, "s1.jsonl", [FormatWatchTests.turn("a", at: "2026-12-10T09:00:00Z")])
        let engine = base.engine(ws, agentFolder: folder)
        let stream = engine.start()
        let got = Task { () -> Bool in
            for await event in stream where event == .updated { return true }
            return false
        }
        try await Task.sleep(for: .seconds(1))
        var lines = [FormatWatchTests.turn("a", at: "2026-12-10T09:00:00Z")]
        lines += (0..<30).map { FormatWatchTests.turn("n\($0)", at: "2026-12-12T10:00:00Z", newForm: true) }
        try FormatWatchTests.write(folder, "s1.jsonl", lines)
        await engine.refresh()
        try await Task.sleep(for: .seconds(1))
        #expect(try await engine.formatAlerts().count == 1)
        engine.stop()
        #expect(await got.value)
    }

    // MARK: The undated id of a model, read by hand

    @Test func undatedModelIds() {
        #expect(PriceRules.undated("claude-haiku-4-5-20251001") == "claude-haiku-4-5")
        #expect(PriceRules.undated("gpt-4o-2024-08-06") == "gpt-4o")
        #expect(PriceRules.undated("claude-opus-5-5") == "claude-opus-5-5")
        #expect(PriceRules.undated("-20251001") == "-20251001")
        #expect(PriceRules.undated("model-2025100") == "model-2025100")
        #expect(PriceRules.undated("gpt-4o-2024-08-0x") == "gpt-4o-2024-08-0x")
    }
}
