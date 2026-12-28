import Foundation
import Testing
@testable import TokenMeterKit

private func december(_ day: Int) -> Date {
    Date(timeIntervalSince1970: LogLine.parseTimestamp(String(format: "2026-12-%02dT10:00:00Z", day))!.timeIntervalSince1970)
}

/// Ticket 09 (P-017): lines not understood counted apart, the threshold of
/// the banner, and the journals of an older reader read again by themselves.
@Suite struct FormatWatchTests {
    let paris = TimeZone(identifier: "Europe/Paris")!

    // MARK: Helpers

    /// A turn of the test agent, in the form version 1 reads (`tokens`) or the new one (`usage`).
    static func turn(_ id: String, at: String, output: Int = 30, newForm: Bool = false, web: Int? = nil) -> Data {
        let field = newForm ? "usage" : "tokens"
        let webPart = web.map { #","web":\#($0)"# } ?? ""
        return Data(#"{"kind":"turn","id":"\#(id)","at":"\#(at)","model":"claude-sonnet-4-5","cwd":"/Users/demo/p","\#(field)":{"input":100,"cached":20,"output":\#(output)}\#(webPart)}"#.utf8)
    }

    /// A folder for the test agent's journals, beside the workspace.
    static func agentFolder(_ ws: Workspace) throws -> URL {
        let folder = ws.root.appendingPathComponent("agent", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func write(_ folder: URL, _ name: String, _ lines: [Data]) throws {
        var data = Data()
        for line in lines { data.append(line); data.append(10) }
        try data.write(to: folder.appendingPathComponent(name))
    }

    func engine(_ ws: Workspace, claude: Int = 1, agent: Int = 1, agentFolder: URL) -> LogEngine {
        let logs = ws.logs
        return LogEngine(databaseURL: ws.database, timeZone: paris) {
            [ClaudeCodeReader(roots: [logs], version: claude), TestAgentReader(root: agentFolder, version: agent)]
        }
    }

    func read(_ engine: LogEngine) async {
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
    }

    static func seconds(_ text: String) -> Double { LogLine.parseTimestamp(text)!.timeIntervalSince1970 }

    // MARK: [unit] Lines with tokens the reader does not understand are counted apart

    @Test func linesNotUnderstoodAreCountedApartWithTheirDate() async throws {
        let ws = try Workspace(copyFixtures: false)
        let folder = try Self.agentFolder(ws)
        try Self.write(folder, "s1.jsonl", [
            Self.turn("a", at: "2026-12-10T09:00:00Z"),
            Self.turn("b", at: "2026-12-12T10:00:00Z", newForm: true),
            Self.turn("c", at: "2026-12-12T11:30:00Z", newForm: true),
        ])
        let engine = engine(ws, agentFolder: folder)
        await read(engine)
        let agent = try #require(try await engine.agents().first { $0.info.id == .testAgent })
        #expect(agent.responses == 1)
        #expect(agent.unrecognizedLines == 2)
        #expect(agent.lastUnrecognized == Date(timeIntervalSince1970: Self.seconds("2026-12-12T11:30:00Z")))
        // Two lines are below the threshold: no banner.
        #expect(try await engine.formatAlerts().isEmpty)
        engine.stop()
    }

    // MARK: [snap] logic: the threshold

    func slots(_ agent: AgentID, at: String, count: Int) -> FormatWatch.UnrecognizedSlot {
        let s = Self.seconds(at)
        return .init(agent: agent, slot: Int(s / Database.slotSeconds), count: count, first: s)
    }

    func responses(_ agent: AgentID, at: String, count: Int) -> FormatWatch.ResponseSlot {
        .init(agent: agent, slot: Int(Self.seconds(at) / Database.slotSeconds), count: count)
    }

    @Test func tenLinesAndTwoPercentOfADayWarn() {
        func alerts(lines: Int, responses count: Int) -> [FormatAlert] {
            FormatWatch.alerts(unrecognized: [slots(.codex, at: "2026-12-12T15:00:00Z", count: lines)],
                               responses: [responses(.codex, at: "2026-12-12T09:00:00Z", count: count)],
                               sessions: [], cut: [], timeZone: paris)
        }
        // Nine lines never warn, even alone.
        #expect(alerts(lines: 9, responses: 0).isEmpty)
        // Ten lines on a day of 400 answers: 2.4 %.
        #expect(alerts(lines: 10, responses: 400) == [FormatAlert(agent: .codex, since: DayKey(year: 2026, month: 12, day: 12), unrecognizedLines: 10)])
        // Ten lines on a day of 600 answers: 1.6 %, a few cut lines on a busy day.
        #expect(alerts(lines: 10, responses: 600).isEmpty)
        // The answers of another day do not dilute it.
        let other = FormatWatch.alerts(unrecognized: [slots(.codex, at: "2026-12-12T15:00:00Z", count: 10)],
                                       responses: [responses(.codex, at: "2026-12-11T09:00:00Z", count: 5000)],
                                       sessions: [], cut: [], timeZone: paris)
        #expect(other.count == 1)
    }

    @Test func theDateGoesBackToTheFirstDayOfTheChange() {
        // A change late on the 11th (Paris), touching the 12th fully; a stray line on the 5th stays apart.
        let alerts = FormatWatch.alerts(
            unrecognized: [slots(.codex, at: "2026-12-05T10:00:00Z", count: 1),
                           slots(.codex, at: "2026-12-11T22:30:00Z", count: 3),
                           slots(.codex, at: "2026-12-12T09:00:00Z", count: 40)],
            responses: [responses(.codex, at: "2026-12-11T10:00:00Z", count: 300)],
            sessions: [], cut: [], timeZone: paris)
        #expect(alerts.count == 1)
        #expect(alerts.first?.since == DayKey(year: 2026, month: 12, day: 11))
        #expect(alerts.first?.unrecognizedLines == 44)
    }

    @Test func aCutAgentNeverWarnsAndEachAgentHasItsSentence() {
        let both = FormatWatch.alerts(
            unrecognized: [slots(.codex, at: "2026-12-12T09:00:00Z", count: 20), slots(.claudeCode, at: "2026-12-14T09:00:00Z", count: 20)],
            responses: [], sessions: [], cut: [], timeZone: paris)
        #expect(both.map(\.agent) == [.claudeCode, .codex])
        let cut = FormatWatch.alerts(
            unrecognized: [slots(.codex, at: "2026-12-12T09:00:00Z", count: 20), slots(.claudeCode, at: "2026-12-14T09:00:00Z", count: 20)],
            responses: [], sessions: [], cut: [.codex], timeZone: paris)
        #expect(cut.map(\.agent) == [.claudeCode])
    }

    @Test func theSentenceNamesTheAgentAndTheDayInBothLanguages() {
        let alert = FormatAlert(agent: .codex, since: DayKey(year: 2026, month: 12, day: 12), unrecognizedLines: 40)
        let today = DayKey(year: 2026, month: 12, day: 20)
        #expect(alert.message(today: today, lang: Langs.fr)
                == "Codex a changé la forme de ses journaux. Ses chiffres sont sans doute trop bas depuis le 12 décembre.")
        #expect(alert.message(today: today, lang: Langs.enUS)
                == "Codex changed the format of its logs. Its figures have probably been too low since December 12.")
        // Another year shows its year.
        #expect(alert.message(today: DayKey(year: 2027, month: 1, day: 3), lang: Langs.fr).hasSuffix("depuis le 12 décembre 2026."))
    }

    // MARK: Readings gone, with no line left to count

    func session(_ incomplete: Bool, responses: Bool, at day: Int) -> FormatWatch.SessionRow {
        .init(agent: .codex, incomplete: incomplete, hasResponses: responses,
              changed: Self.seconds(String(format: "2026-12-%02dT12:00:00Z", day)))
    }

    @Test func fiveSilentSessionsAfterReadingsWarn() {
        var rows = (1...5).map { session(false, responses: true, at: $0) }
        rows += (6...9).map { session(true, responses: false, at: $0) }
        // Four silent sessions: not yet.
        #expect(FormatWatch.alerts(unrecognized: [], responses: [], sessions: rows, cut: [], timeZone: paris).isEmpty)
        rows.append(session(true, responses: false, at: 10))
        let alerts = FormatWatch.alerts(unrecognized: [], responses: [], sessions: rows, cut: [], timeZone: paris)
        #expect(alerts == [FormatAlert(agent: .codex, since: DayKey(year: 2026, month: 12, day: 6), unrecognizedLines: 0, silentSessions: 5)])
        // A session with readings after them: the readings are back.
        rows.append(session(false, responses: true, at: 11))
        #expect(FormatWatch.alerts(unrecognized: [], responses: [], sessions: rows, cut: [], timeZone: paris).isEmpty)
    }

    @Test func anAgentThatNeverHadAReadingNeverWarns() {
        // The 68 `codex exec` sessions of the Mac of departure: none ever had a reading.
        let rows = (1...68).map { session(true, responses: false, at: 1 + $0 % 28) }
        #expect(FormatWatch.alerts(unrecognized: [], responses: [], sessions: rows, cut: [], timeZone: paris).isEmpty)
    }

    @Test func silentCodexSessionsWarnThroughTheEngine() async throws {
        let ws = try Workspace(copyFixtures: false)
        let home = ws.root.appendingPathComponent("codex", isDirectory: true)
        let sessions = home.appendingPathComponent("sessions/2026/12/01", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        func meta(_ id: String) -> String {
            #"{"timestamp":"2026-12-01T09:00:00.000Z","type":"session_meta","payload":{"id":"\#(id)","cwd":"/Users/demo/p","originator":"codex_cli_rs"}}"#
        }
        func reading(_ total: Int, at: String) -> String {
            #"{"timestamp":"\#(at)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(total),"cached_input_tokens":0,"output_tokens":10,"reasoning_output_tokens":0,"total_tokens":\#(total + 10)},"last_token_usage":{"input_tokens":\#(total),"cached_input_tokens":0,"output_tokens":10,"reasoning_output_tokens":0,"total_tokens":\#(total + 10)}}}}"#
        }
        let model = #"{"timestamp":"2026-12-01T09:00:01.000Z","type":"turn_context","payload":{"model":"gpt-5"}}"#
        var day = 0.0
        func session(_ n: Int, lines: [String]) throws {
            let url = sessions.appendingPathComponent(String(format: "rollout-2026-12-01T09-00-%02d-%08d-0000-4000-8000-000000000000.jsonl", n, n))
            try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
            day += 1
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Self.seconds("2026-12-01T12:00:00Z") + day * 86_400)], ofItemAtPath: url.path)
        }
        // Five sessions with readings, then five without.
        for n in 1...5 { try session(n, lines: [meta("s\(n)"), model, reading(100 * n, at: "2026-12-01T09:01:00.000Z")]) }
        for n in 6...10 { try session(n, lines: [meta("s\(n)"), model]) }
        let engine = LogEngine(logsFolder: ws.logs, codexHome: home, databaseURL: ws.database, timeZone: paris)
        await read(engine)
        let alerts = try await engine.formatAlerts()
        #expect(alerts.map(\.agent) == [.codex])
        #expect(alerts.first?.silentSessions == 5)
        #expect(alerts.first?.since == DayKey(year: 2026, month: 12, day: 7))
        engine.stop()
    }

    // MARK: [unit] After an update of the reader, the journals concerned are read again by themselves

    /// A change of form: the version 1 reader counts the new lines apart and
    /// the banner shows; the version 2 reader reads the journals again at the
    /// next launch, without anyone asking, and the banner goes.
    @Test func aNewReaderReadsTheChangedJournalsAgainAndTheBannerGoes() async throws {
        let ws = try Workspace(copyFixtures: false)
        let folder = try Self.agentFolder(ws)
        var lines = [Self.turn("old", at: "2026-12-10T09:00:00Z")]
        lines += (0..<12).map { Self.turn("n\($0)", at: String(format: "2026-12-12T10:%02d:00Z", $0), newForm: true) }
        try Self.write(folder, "s1.jsonl", lines)
        let one = engine(ws, agentFolder: folder)
        await read(one)
        #expect(try await one.formatAlerts() == [FormatAlert(agent: .testAgent, since: DayKey(year: 2026, month: 12, day: 12), unrecognizedLines: 12)])
        #expect(try await one.rawTotals().responses == 1)
        one.stop()
        await one.close()

        let two = engine(ws, agent: 2, agentFolder: folder)
        await read(two)
        #expect(try await two.rawTotals().responses == 13)
        #expect(try await two.formatAlerts().isEmpty)
        #expect(try await two.agents().first { $0.info.id == .testAgent }?.unrecognizedLines == 0)
        #expect(try await two.writer.scalar("SELECT COUNT(*) FROM journals WHERE agent='test-agent' AND reader_version=2") == 1)
        #expect(try await two.writer.scalar("SELECT COUNT(*) FROM responses WHERE agent='test-agent' AND reader_version<>2") == 0)
        two.stop()
    }

    /// Only the journals an older version read: Claude Code's are not touched
    /// (not one byte read), and a third launch reads nothing again.
    @Test func onlyTheJournalsOfAnOlderVersionAreReadAgainAndOnce() async throws {
        let ws = try Workspace()
        let folder = try Self.agentFolder(ws)
        try Self.write(folder, "s1.jsonl", [Self.turn("a", at: "2026-11-30T09:00:00Z", web: 2)])
        try Self.write(folder, "s2.jsonl", [Self.turn("b", at: "2026-11-30T10:00:00Z")])
        let one = engine(ws, agentFolder: folder)
        await read(one)
        let claudeBefore = try await one.writer.allResponses().filter { $0.agent == .claudeCode }
        // Version 1 leaves web searches at 0.
        #expect(try await one.writer.allResponses().first { $0.key.hasSuffix(":a") }?.tokens.webSearches == 0)
        one.stop()
        await one.close()

        let two = engine(ws, agent: 2, agentFolder: folder)
        await read(two)
        let claude = try #require(two.readers.first { $0.info.id == .claudeCode })
        let agent = try #require(two.readers.first { $0.info.id == .testAgent })
        #expect(claude.bytesRead == 0)
        let size = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .reduce(0) { $0 + (GrowingLog.regularFile(folder.appendingPathComponent($1).path)?.size ?? 0) }
        #expect(agent.bytesRead == size)
        // The same responses, with what version 2 reads better: the old row gave way.
        let after = try await two.writer.allResponses()
        #expect(after.first { $0.key.hasSuffix(":a") }?.tokens.webSearches == 2)
        #expect(after.filter { $0.agent == .testAgent }.count == 2)
        #expect(after.filter { $0.agent == .claudeCode } == claudeBefore)
        two.stop()
        await two.close()

        let three = engine(ws, agent: 2, agentFolder: folder)
        await read(three)
        #expect(three.readers.reduce(0) { $0 + $1.bytesRead } == 0)
        three.stop()
    }

    /// What cannot be read again stays: a journal deleted, the history
    /// imported from Compteur (version 0, no line). Claude Code's journals
    /// still on disk are read again with the new version, and the totals do
    /// not move.
    @Test func whatCannotBeReadAgainStays() async throws {
        let ws = try Workspace()
        let folder = try Self.agentFolder(ws)
        let one = engine(ws, agentFolder: folder)
        try await one.importCompteur(from: try ws.compteurCopy())
        await read(one)
        let before = try await one.dailyUsage()
        let imported = try await one.writer.scalar("SELECT COUNT(*) FROM responses WHERE import_id IS NOT NULL")
        #expect(imported > 0)
        // The agent deletes a journal: its responses stay in the history.
        let gone = try #require(ClaudeCodeReader(roots: [ws.logs]).discover().first { !$0.isSubagent && $0.size > 2000 })
        let goneResponses = try await one.writer.scalar("SELECT COUNT(DISTINCT l.response_id) FROM lines l JOIN journals j ON j.id = l.journal_id WHERE j.path = '\(gone.path)'")
        #expect(goneResponses > 0)
        try FileManager.default.removeItem(atPath: gone.path)
        await one.refresh()
        one.stop()
        await one.close()

        let two = engine(ws, claude: 2, agentFolder: folder)
        await read(two)
        #expect(try await two.dailyUsage() == before)
        #expect(try await two.writer.scalar("SELECT COUNT(*) FROM responses WHERE import_id IS NOT NULL") == imported)
        #expect(try await two.writer.scalar("SELECT COUNT(*) FROM responses WHERE import_id IS NOT NULL AND reader_version = 0") == imported)
        #expect(try await two.writer.scalar("SELECT COUNT(*) FROM journals WHERE agent='claude-code' AND absent=0 AND reader_version<>2") == 0)
        #expect(try await two.writer.scalar("SELECT reader_version FROM journals WHERE path = '\(gone.path)'") == 1)
        two.stop()
    }

    /// A read again cut in the middle (a failed write, a quit) goes on at the
    /// next launch: nothing lost, nothing counted twice.
    @Test func aReadAgainCutInTheMiddleGoesOnAtTheNextLaunch() async throws {
        let ws = try Workspace()
        let folder = try Self.agentFolder(ws)
        let one = engine(ws, agentFolder: folder)
        await read(one)
        let before = try await one.dailyUsage()
        let journals = try await one.writer.scalar("SELECT COUNT(*) FROM journals WHERE absent=0")
        one.stop()
        await one.close()

        // Version 2 of Claude Code: the 40th session's write fails, the pass stops there.
        let two = engine(ws, claude: 2, agentFolder: folder)
        await two.writer.failWrites(after: 40)
        await read(two)
        let done = try await two.writer.scalar("SELECT COUNT(*) FROM journals WHERE reader_version=2")
        #expect(done > 0 && done < journals)
        #expect(try await two.dailyUsage() == before)
        two.stop()
        await two.close()

        // The next launch reads the rest, once.
        let three = engine(ws, claude: 2, agentFolder: folder)
        await read(three)
        #expect(try await three.writer.scalar("SELECT COUNT(*) FROM journals WHERE reader_version<>2 AND absent=0") == 0)
        #expect(try await three.dailyUsage() == before)
        let claude = try #require(three.readers.first { $0.info.id == .claudeCode })
        let sizes = try await three.writer.scalar("SELECT SUM(size) FROM journals WHERE agent='claude-code'")
        #expect(claude.bytesRead < Int(sizes))
        three.stop()
    }

    /// A stop in the middle of the pass (the app quits): the same.
    @Test func aQuitInTheMiddleOfAReadAgainLosesNothing() async throws {
        let ws = try Workspace()
        let folder = try Self.agentFolder(ws)
        let one = engine(ws, agentFolder: folder)
        await read(one)
        let before = try await one.dailyUsage()
        one.stop()
        await one.close()

        let two = engine(ws, claude: 2, agentFolder: folder)
        _ = two.start()
        // Stopped as soon as some journals are read again.
        for _ in 0..<2000 {
            if (try? await two.writer.scalar("SELECT COUNT(*) FROM journals WHERE reader_version=2")) ?? 0 > 0 { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        await two.close()

        let three = engine(ws, claude: 2, agentFolder: folder)
        await read(three)
        #expect(try await three.writer.scalar("SELECT COUNT(*) FROM journals WHERE reader_version<>2 AND absent=0") == 0)
        #expect(try await three.dailyUsage() == before)
        three.stop()
    }

    /// A restored backup made by the older version: its journals are read
    /// again, and what it alone remembers (a journal deleted since) stays.
    @Test func aRestoredBackupIsReadAgainAndKeepsWhatItAloneHas() async throws {
        let ws = try Workspace()
        let folder = try Self.agentFolder(ws)
        let one = engine(ws, agentFolder: folder)
        one.setClock { december(1) }
        await read(one)
        let before = try await one.dailyUsage()
        let backup = try #require(try await one.backUpToday())
        let gone = try #require(ClaudeCodeReader(roots: [ws.logs]).discover().first { !$0.isSubagent && $0.size > 2000 })
        try FileManager.default.removeItem(atPath: gone.path)
        one.stop()
        await one.close()

        let two = engine(ws, claude: 2, agentFolder: folder)
        two.setClock { december(2) }
        try await two.restore(from: backup)
        await read(two)
        #expect(try await two.dailyUsage() == before)
        #expect(try await two.writer.scalar("SELECT COUNT(*) FROM journals WHERE agent='claude-code' AND absent=0 AND reader_version<>2") == 0)
        two.stop()
    }

    /// A database of the format before (3) opens, takes the new format, and
    /// reads again only what an older reader read.
    @Test func aDatabaseOfAnOlderFormatOpensAndIsReadAgainWithoutLoss() async throws {
        let ws = try Workspace()
        let folder = try Self.agentFolder(ws)
        let one = engine(ws, agentFolder: folder)
        await read(one)
        let before = try await one.dailyUsage()
        one.stop()
        await one.close()
        // The same data in a database of format 3, as an older Token Meter left it.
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
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: ws.database.path + suffix) }
        try FileManager.default.moveItem(at: old, to: ws.database)

        let two = engine(ws, claude: 2, agentFolder: folder)
        await read(two)
        #expect(try await two.writer.userVersionValue() == Database.schemaVersion)
        #expect(try await two.dailyUsage() == before)
        #expect(try await two.writer.scalar("SELECT COUNT(*) FROM journals WHERE reader_version<>2 AND agent='claude-code' AND absent=0") == 0)
        two.stop()
    }
}
