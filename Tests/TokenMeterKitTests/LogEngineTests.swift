import Foundation
import Testing
@testable import TokenMeterKit

private func sameDay(_ day: DayKey, _ usage: DayUsage, _ ref: [String: Any], _ label: String) {
    let r = ref
    #expect(usage.responses == (r["responses"] as? NSNumber)?.intValue, "\(label) responses \(day)")
    #expect(usage.tokens == (r["tokens"] as? NSNumber)?.intValue, "\(label) tokens \(day)")
    #expect(usage.unknownPriceResponses == (r["unknownPriceResponses"] as? NSNumber)?.intValue, "\(label) unknown \(day)")
    #expect(abs(usage.cost - ((r["cost"] as? NSNumber)?.doubleValue ?? -1)) < 1e-6, "\(label) cost \(day)")
}

@Suite(.serialized)
struct LogEngineTests {
    // MARK: S-001 [self], S-003 [self]: the engine's totals are the reference's

    @Test func engineMatchesReferenceJSON() async throws {
        let ws = try Workspace()
        let ref = try Reference()
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())

        let finished = try #require(log.finished)
        #expect(finished.sessions == ref.int("sessions"))
        #expect(finished.unreadable.isEmpty)

        // The first launch tells where it is: .reading up to done == total.
        let reading = log.events.compactMap { e -> (Int, Int)? in if case let .reading(d, t) = e { return (d, t) } else { return nil } }
        #expect(!reading.isEmpty)
        #expect(reading.allSatisfy { $0.1 == ref.int("sessions") })
        #expect(reading.map(\.0) == reading.map(\.0).sorted())
        #expect(reading.last?.0 == reading.last?.1)

        let days = try await engine.dailyUsage()
        #expect(days.count == ref.days.count)
        var responses = 0, tokens = 0, unknown = 0
        var cost = 0.0
        for (key, usage) in days {
            let expected = try #require(ref.days[key.description], "unexpected day \(key)")
            sameDay(key, usage, expected, "reference")
            responses += usage.responses; tokens += usage.tokens; unknown += usage.unknownPriceResponses; cost += usage.cost
        }
        #expect(responses == ref.int("responses"))
        #expect(unknown == ref.int("unknownPriceResponses"))
        #expect(tokens == (ref.tokens["total"] as? NSNumber)?.intValue)
        #expect(abs(cost - ref.knownCost) < 1e-6)

        let raw = try await engine.rawTotals()
        #expect(raw.responses == ref.int("responses"))
        #expect(raw.tokens.input == (ref.tokens["input"] as? NSNumber)?.intValue)
        #expect(raw.tokens.output == (ref.tokens["output"] as? NSNumber)?.intValue)
        #expect(raw.tokens.cacheWrite5m == (ref.tokens["cacheWrite5m"] as? NSNumber)?.intValue)
        #expect(raw.tokens.cacheWrite1h == (ref.tokens["cacheWrite1h"] as? NSNumber)?.intValue)
        #expect(raw.tokens.cacheRead == (ref.tokens["cacheRead"] as? NSNumber)?.intValue)
        #expect(raw.tokens.webSearches == ref.int("webSearches"))

        // Journals and sessions in the database.
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM journals") == Int64(ref.int("journals")))
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions") == Int64(ref.int("sessions")))
        engine.stop()
    }

    @Test func projectIsTheFirstCwdOfTheMainJournal() async throws {
        let ws = try Workspace()
        let ref = try Reference()
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        for (path, expected) in ref.projects {
            let n = try await engine.writer.scalar("""
            SELECT COUNT(*) FROM responses r JOIN sessions s ON s.id = r.session WHERE s.project = '\(path)'
            """)
            #expect(n == Int64((expected["responses"] as? NSNumber)?.intValue ?? -1), "project \(path)")
        }
        // A session whose `cwd` changes keeps its first one (case 5eed0004).
        let projects = try await engine.writer.sessionProjects()
        let moving = try #require(projects.first { $0.key.hasPrefix("5eed0004-") })
        #expect(moving.value?.hasSuffix("/Agenda") == true)
        engine.stop()
    }

    @Test func storedResponsesAreWhatDedupUniqueGives() async throws {
        let ws = try Workspace()
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let expected = Dictionary(uniqueKeysWithValues: Dedup.unique(try parseAllJournals(under: ws.logs)).map { ($0.key, $0) })
        let stored = Dictionary(uniqueKeysWithValues: try await engine.writer.allResponses().map { ($0.key, $0) })
        #expect(Set(stored.keys) == Set(expected.keys))
        for (key, e) in expected {
            guard let s = stored[key] else { continue }
            #expect(s.tokens == e.tokens, "tokens of \(key)")
            #expect(s.stopReason == e.stopReason)
            #expect(s.isFast == e.isFast)
            #expect(s.inferenceGeo == e.inferenceGeo)
            #expect(s.model == e.model)
            #expect(abs(s.timestamp.timeIntervalSince(e.timestamp)) < 0.001)
        }
        engine.stop()
    }

    @Test func schemaAndWAL() async throws {
        let ws = try Workspace()
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.writer.userVersionValue() == Database.schemaVersion)
        #expect(try await engine.writer.pragmaText("journal_mode") == "wal")
        for table in ["responses", "sessions", "journals"] {
            #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM \(table)") > 0)
        }
        engine.stop()
    }

    // MARK: S-003 [self]: journals are never modified

    @Test func journalsAreNeverModified() async throws {
        let ws = try Workspace()
        let before = fileFingerprints(ws.logs)
        let fixturesBefore = fileFingerprints(Workspace.fixtures)
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        engine.stop()
        #expect(fileFingerprints(ws.logs) == before)
        #expect(fileFingerprints(Workspace.fixtures) == fixturesBefore)
    }

    @Test func onlyJournalsInTheRightPlacesAreRead() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/s1.jsonl", [answerLine("main")])
        try ws.write("proj/s1/subagents/agent-a.jsonl", [answerLine("sub")])
        try ws.write("proj/s1/subagents/agent-a.meta.json", [Data("{}".utf8)])
        try ws.write("proj/memory/stray.jsonl", [answerLine("memory")])
        try ws.write("proj/s1/other/stray.jsonl", [answerLine("other")])
        try ws.write("proj/s1/subagents/deeper/stray.jsonl", [answerLine("deeper")])
        try ws.write("stray-at-root.jsonl", [answerLine("root")])
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let raw = try await engine.rawTotals()
        #expect(raw.responses == 3)                               // main, sub-agent, and the one in subagents/deeper/
        let projects = try await engine.writer.sessionProjects()
        #expect(projects.keys.sorted() == ["s1"])
        engine.stop()
    }

    @Test func layoutRules() {
        #expect(ClaudeCodeReader.layout(of: ["p", "s.jsonl"])?.isSubagent == false)
        #expect(ClaudeCodeReader.layout(of: ["p", "s", "subagents", "agent-1.jsonl"])?.session == "s")
        #expect(ClaudeCodeReader.layout(of: ["p", "s", "subagents", "agent-1.jsonl"])?.isSubagent == true)
        #expect(ClaudeCodeReader.layout(of: ["p", "s.meta.json"]) == nil)
        #expect(ClaudeCodeReader.layout(of: ["p", "s", "x.jsonl"]) == nil)
        let workflow = ClaudeCodeReader.layout(of: ["p", "s", "subagents", "workflows", "w1", "agent-1.jsonl"])
        #expect(workflow?.session == "s" && workflow?.isSubagent == true)
        #expect(ClaudeCodeReader.layout(of: ["s.jsonl"]) == nil)
    }

    @Test func unreadableJournalIsSkippedAndListed() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/ok.jsonl", [answerLine("a")])
        let bad = try ws.write("proj/locked.jsonl", [answerLine("b")])
        chmod(bad.path, 0)
        defer { chmod(bad.path, 0o644) }
        try #require(access(bad.path, R_OK) != 0, "running as a user that ignores permissions")
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let finished = try #require(log.finished)
        #expect(finished.unreadable.count == 1)
        #expect(finished.unreadable.first?.hasSuffix("proj/locked.jsonl") == true)
        #expect(try await engine.rawTotals().responses == 1)
        engine.stop()
    }

    // MARK: S-003 [unit]: an incomplete last line waits

    @Test func incompleteLastLineCountsOnlyOnceCompleted() async throws {
        let ws = try Workspace(copyFixtures: false)
        let second = answerLine("two")
        let cut = second.count / 2
        try ws.write("proj/s1.jsonl", [answerLine("one")])
        try ws.append("proj/s1.jsonl", second[0..<cut])           // cut JSON, no newline
        try ws.write("proj/s2.jsonl", [answerLine("three"), answerLine("four")], endWithNewline: false) // whole JSON, no newline
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.rawTotals().responses == 2)      // one and three

        try ws.append("proj/s1.jsonl", second[cut...] + Data([10]))
        try ws.append("proj/s2.jsonl", Data([10]))
        await engine.refresh()
        #expect(try await engine.rawTotals().responses == 4)
        let again = try await engine.writer.allResponses().filter { $0.key.hasPrefix("msg_two") || $0.key.hasPrefix("msg_four") }
        #expect(again.count == 2)
        engine.stop()
    }

    // MARK: S-007 [self]/[unit]: only what is new is read

    @Test func grownJournalIsReadFromItsPosition() async throws {
        let ws = try Workspace(copyFixtures: false)
        let lines = (0..<300).map { answerLine("n\($0)") }
        let url = try ws.write("proj/s1.jsonl", lines)
        try ws.write("proj/s2.jsonl", [answerLine("other")])
        let size = try #require(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int)
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let other = try FileManager.default.attributesOfItem(atPath: ws.logs.appendingPathComponent("proj/s2.jsonl").path)[.size] as! Int
        #expect(engine.bytesRead == size + other)                 // the first read reads everything, once

        let extra = answerLine("added") + Data([10])
        try ws.append("proj/s1.jsonl", extra)
        let before = engine.bytesRead
        await engine.refresh()
        #expect(engine.bytesRead - before == extra.count)         // only the new bytes, s2 not opened for parsing
        #expect(try await engine.rawTotals().responses == 302)

        // Nothing changed: nothing read.
        let before2 = engine.bytesRead
        await engine.refresh()
        #expect(engine.bytesRead == before2)
        engine.stop()
    }

    @Test func rewrittenJournalReplacesItsResponses() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/short.jsonl", [answerLine("a"), answerLine("b"), answerLine("c")])
        try ws.write("proj/same.jsonl", [answerLine("x1"), answerLine("x2")])
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.rawTotals().responses == 5)

        // Shorter than before.
        try ws.write("proj/short.jsonl", [answerLine("a"), answerLine("d")].prefix(2).map { $0 })
        // Same size, different beginning.
        let original = try Data(contentsOf: ws.logs.appendingPathComponent("proj/same.jsonl"))
        var changed = original
        changed.replaceSubrange(0..<5, with: Data("{\"zz\"".utf8))
        try changed.write(to: ws.logs.appendingPathComponent("proj/same.jsonl"))
        let before = engine.bytesRead
        await engine.refresh()
        let keys = Set(try await engine.writer.allResponses().map(\.key))
        #expect(!keys.contains("msg_b|req_b") && !keys.contains("msg_c|req_c"))
        #expect(keys.contains("msg_a|req_a") && keys.contains("msg_d|req_d"))
        // The head change broke the first line of the second journal: its first answer is gone.
        #expect(!keys.contains("msg_x1|req_x1") && keys.contains("msg_x2|req_x2"))
        #expect(keys.count == 3)
        // Both were read whole again.
        let shortSize = try FileManager.default.attributesOfItem(atPath: ws.logs.appendingPathComponent("proj/short.jsonl").path)[.size] as! Int
        #expect(engine.bytesRead - before == shortSize + changed.count)
        engine.stop()
    }

    @Test func rewriteOfTheMiddleKeepingSizeAndHeadIsSeen() async throws {
        let ws = try Workspace(copyFixtures: false)
        let url = try ws.write("proj/s.jsonl", (0..<5).map { answerLine("m\($0)") })
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        // Same length, same beginning, different last line (id m4 becomes q4).
        var data = try Data(contentsOf: url)
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "msg_m4", with: "msg_q4").replacingOccurrences(of: "req_m4", with: "req_q4")
        data = Data(text.utf8)
        try data.write(to: url)
        await engine.refresh()
        let keys = Set(try await engine.writer.allResponses().map(\.key))
        #expect(keys.contains("msg_q4|req_q4") && !keys.contains("msg_m4|req_m4"))
        #expect(keys.count == 5)
        engine.stop()
    }

    @Test func emptyJournalThenGrows() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/empty.jsonl", [])
        try ws.write("proj/other.jsonl", [answerLine("o")])
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.rawTotals().responses == 1)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions") == 2)
        try ws.append("proj/empty.jsonl", answerLine("e") + Data([10]))
        await engine.refresh()
        #expect(try await engine.rawTotals().responses == 2)
        engine.stop()
    }

    @Test func secondLaunchIsSilentAndFast() async throws {
        let ws = try Workspace()
        let ref = try Reference()
        let first = ws.engine()
        let firstLog = EventLog(first.start())
        #expect(await firstLog.waitForFinished())
        let expected = try await first.dailyUsage()
        first.stop()
        #expect(firstLog.readingCount > 0)

        let second = ws.engine()
        let clock = ContinuousClock()
        let start = clock.now
        let log = EventLog(second.start())
        #expect(await log.waitForFinished())
        let catchUp = clock.now - start
        let askStart = clock.now
        let days = try await second.dailyUsage()
        let ask = clock.now - askStart
        #expect(log.readingCount == 0)
        #expect(log.finished?.sessions == ref.int("sessions"))
        #expect(second.bytesRead == 0)                            // nothing parsed again
        #expect(days == expected)
        #expect(catchUp < .seconds(1), "catch-up took \(catchUp)")
        #expect(ask < .seconds(1), "dailyUsage took \(ask)")
        second.stop()
    }

    @Test func interruptedFirstReadResumesWhereItStopped() async throws {
        let ws = try Workspace()
        let ref = try Reference()
        // Hide half of the project folders for a first, partial read.
        let hidden = ws.root.appendingPathComponent("hidden")
        try FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: true)
        let projects = try FileManager.default.contentsOfDirectory(atPath: ws.logs.path).sorted()
        let moved = projects.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
        for p in moved { try FileManager.default.moveItem(at: ws.logs.appendingPathComponent(p), to: hidden.appendingPathComponent(p)) }
        let first = ws.engine()
        let firstLog = EventLog(first.start())
        #expect(await firstLog.waitForFinished())
        first.stop()
        let partial = try #require(firstLog.finished).sessions
        #expect(partial < ref.int("sessions"))
        // As if the app had been quit before the end of the first read.
        let db = Database(url: ws.database, readOnly: false)
        try await db.open()
        try await db.setMeta("initial_read_complete", nil)
        await db.close()
        for p in moved { try FileManager.default.moveItem(at: hidden.appendingPathComponent(p), to: ws.logs.appendingPathComponent(p)) }

        let second = ws.engine()
        let log = EventLog(second.start())
        #expect(await log.waitForFinished())
        let reading = log.events.compactMap { e -> (Int, Int)? in if case let .reading(d, t) = e { return (d, t) } else { return nil } }
        #expect(reading.first?.0 == partial)                       // starts from what was already read
        #expect(reading.first?.1 == ref.int("sessions"))
        #expect(reading.last?.0 == ref.int("sessions"))
        let raw = try await second.rawTotals()
        #expect(raw.responses == ref.int("responses"))
        second.stop()
    }

    // MARK: S-008 [self]: new answers arrive while the app runs

    @Test func newAnswerArrivesWithinFiveSeconds() async throws {
        let ws = try Workspace()
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let base = try await engine.rawTotals().responses
        let clock = ContinuousClock()

        // 1. An answer added to an existing journal.
        let journal = try #require(ClaudeCodeReader(roots: [ws.logs]).discover().first { !$0.isSubagent })
        let t1 = clock.now
        try ws.append(journal.relative, answerLine("live1", timestamp: "2026-12-01T08:00:00.000Z") + Data([10]))
        #expect(await log.wait(seconds: 5) { $0.contains(.updated) })
        let latency1 = clock.now - t1
        #expect(try await engine.rawTotals().responses == base + 1)

        // 2. A new session in a new project folder, with a sub-agent.
        let updates = log.updatedCount
        let t2 = clock.now
        try ws.write("-Users-demo-Project/new-session.jsonl", [answerLine("live2", timestamp: "2026-12-01T08:01:00.000Z", cwd: "/Users/demo/Project")])
        try ws.write("-Users-demo-Project/new-session/subagents/agent-z.jsonl", [answerLine("live3", timestamp: "2026-12-01T08:01:05.000Z")])
        #expect(await log.wait(seconds: 5) { $0.filter { $0 == .updated }.count > updates })
        // The sub-agent may come in a second batch: wait for both within the limit.
        var total = try await engine.rawTotals().responses
        let deadline = clock.now + .seconds(5)
        while total < base + 3, clock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
            total = try await engine.rawTotals().responses
        }
        let latency2 = clock.now - t2
        #expect(total == base + 3)
        #expect(latency2 < .seconds(5))
        let projects = try await engine.writer.sessionProjects()
        #expect(projects["new-session"] == "/Users/demo/Project")
        print("LATENCY existing journal \(latency1), new project and session \(latency2)")
        engine.stop()
    }

    // MARK: S-009 [unit]: a deleted journal removes nothing

    @Test func deletedJournalsKeepTheirResponses() async throws {
        let ws = try Workspace()
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let before = try await engine.dailyUsage()
        let rawBefore = try await engine.rawTotals()

        let refs = ClaudeCodeReader(roots: [ws.logs]).discover()
        let victims = refs.filter { $0.path.hasSuffix(".jsonl") }.prefix(40)
        #expect(victims.contains { $0.isSubagent })
        for v in victims { try FileManager.default.removeItem(atPath: v.path) }
        await engine.refresh()
        #expect(try await engine.dailyUsage() == before)
        #expect(try await engine.rawTotals().responses == rawBefore.responses)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM journals WHERE absent = 1") == Int64(victims.count))
        engine.stop()

        // And after a restart of the app.
        let again = ws.engine()
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        #expect(log2.readingCount == 0)
        #expect(try await again.dailyUsage() == before)
        again.stop()
    }

    // MARK: S-002 [unit]: cost is computed at the question

    @Test func changingAPriceChangesTotalsWithoutReading() async throws {
        let ws = try Workspace()
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let standard = try await engine.dailyUsage()
        engine.stop()

        let cheap = PriceTable(prices: ["claude-opus-5-5": Price(input: 1, cacheWrite5m: 1, cacheWrite1h: 1, cacheRead: 1, output: 1)])
        let other = ws.engine(prices: cheap)                      // never started: no journal is read
        let changed = try await other.dailyUsage()
        #expect(other.bytesRead == 0)
        #expect(changed.values.reduce(0) { $0 + $1.cost } != standard.values.reduce(0) { $0 + $1.cost })
        #expect(changed.values.reduce(0) { $0 + $1.unknownPriceResponses } > standard.values.reduce(0) { $0 + $1.unknownPriceResponses })
        #expect(changed.values.reduce(0) { $0 + $1.responses } == standard.values.reduce(0) { $0 + $1.responses })
    }

    // MARK: Days in the Mac's time zone

    @Test(arguments: ["Europe/Paris", "America/New_York", "Asia/Kolkata", "Pacific/Auckland", "UTC"])
    func daysFollowTheTimeZone(zone: String) async throws {
        let ws = try Workspace()
        let engine = ws.engine(timeZone: zone)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let days = try await engine.dailyUsage()

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        var expected: [DayKey: DayUsage] = [:]
        for r in Dedup.unique(try parseAllJournals(under: ws.logs)) {
            let key = DayKey(r.timestamp, calendar: calendar)
            var u = expected[key] ?? DayUsage()
            u.responses += 1
            u.tokens += r.tokens.total
            if let c = PriceTable.standard.cost(of: r) { u.cost += c } else { u.unknownPriceResponses += 1 }
            expected[key] = u
        }
        #expect(Set(days.keys) == Set(expected.keys))
        for (k, e) in expected {
            guard let d = days[k] else { continue }
            #expect(d.responses == e.responses && d.tokens == e.tokens && d.unknownPriceResponses == e.unknownPriceResponses, "\(k)")
            #expect(abs(d.cost - e.cost) < 1e-6, "\(k)")
        }
        engine.stop()
    }

    // MARK: Reading while asking

    @MainActor
    @Test func totalsCanBeAskedFromTheMainActorDuringTheRead() async throws {
        let ws = try Workspace()
        let ref = try Reference()
        let engine = ws.engine()
        let log = EventLog(engine.start())
        var last = 0
        var slowest = Duration.zero
        let clock = ContinuousClock()
        while log.finished == nil {
            let t = clock.now
            let days = try await engine.dailyUsage()
            slowest = max(slowest, clock.now - t)
            let n = days.values.reduce(0) { $0 + $1.responses }
            #expect(n >= last)                                     // totals only grow while reading
            last = n
            try await Task.sleep(for: .milliseconds(20))
        }
        let final = try await engine.dailyUsage().values.reduce(0) { $0 + $1.responses }
        #expect(final == ref.int("responses"))
        #expect(slowest < .seconds(1), "slowest dailyUsage during the read: \(slowest)")
        engine.stop()
    }

    @Test func noJournalMeansNoLogs() async throws {
        let ws = try Workspace(copyFixtures: false)
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.wait(seconds: 10) { $0.contains(.noLogs(folder: ws.logs.path)) })
        let missing = LogEngine(logsFolder: ws.root.appendingPathComponent("absent"), databaseURL: ws.database)
        let log2 = EventLog(missing.start())
        #expect(await log2.wait(seconds: 10) { $0.contains(.noLogs(folder: ws.root.appendingPathComponent("absent").path)) })
        #expect(try await missing.dailyUsage().isEmpty)
    }

    /// P-020: someone installs Token Meter first and uses an agent afterwards.
    /// The folder does not exist yet, nor the one above it.
    @Test func theFirstJournalShowsWithoutANewLaunch() async throws {
        let ws = try Workspace(copyFixtures: false)
        let later = ws.root.appendingPathComponent("later/agent/projects", isDirectory: true)
        let engine = LogEngine(logsFolder: later, databaseURL: ws.database)
        let log = EventLog(engine.start())
        #expect(await log.wait(seconds: 10) { $0.contains(.noLogs(folder: later.path)) })
        #expect(engine.survey().map(\.sessions) == [0])
        try await Task.sleep(for: .milliseconds(500))

        let project = later.appendingPathComponent("proj", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        var line = answerLine("first")
        line.append(10)
        try line.write(to: project.appendingPathComponent("s1.jsonl"))
        #expect(await log.wait(seconds: 10) { $0.contains(.finished(sessions: 1, unreadable: [])) && $0.contains(.updated) })
        #expect(try await engine.rawTotals().responses == 1)
        #expect(engine.survey().map(\.sessions) == [1])
        engine.stop()
    }

    /// An agent turned off before its first journal: this Mac has an agent all
    /// the same, and the screen that says it has none must go.
    @Test func theFirstJournalOfACutAgentEndsTheWaitToo() async throws {
        let ws = try Workspace(copyFixtures: false)
        let later = ws.root.appendingPathComponent("later/agent/projects", isDirectory: true)
        let engine = LogEngine(logsFolder: later, databaseURL: ws.database)
        let log = EventLog(engine.start())
        #expect(await log.wait(seconds: 10) { $0.contains(.noLogs(folder: later.path)) })
        try await engine.setAgent(.claudeCode, enabled: false)
        try await Task.sleep(for: .milliseconds(500))

        let project = later.appendingPathComponent("proj", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        var line = answerLine("first")
        line.append(10)
        try line.write(to: project.appendingPathComponent("s1.jsonl"))
        #expect(await log.wait(seconds: 10) { $0.contains(.finished(sessions: 0, unreadable: [])) })
        #expect(try await engine.rawTotals().responses == 0)
        try await engine.setAgent(.claudeCode, enabled: true)
        #expect(try await engine.rawTotals().responses == 1)
        engine.stop()
    }

    // MARK: Workflow journals (subagents/workflows/<workflow>/agent-*.jsonl)

    @Test func workflowJournalsAreReadAndBelongToTheSession() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/s1.jsonl", [answerLine("main", cwd: "/Users/demo/wf")])
        try ws.write("proj/s1/subagents/agent-a.jsonl", [answerLine("sub")])
        try ws.write("proj/s1/subagents/workflows/wf-1/agent-b.jsonl", [answerLine("wf1"), answerLine("wf1b")])
        try ws.write("proj/s1/subagents/workflows/wf-1/agent-b.meta.json", [Data("{}".utf8)])
        try ws.write("proj/s1/workflows/wf-2/agent-c.jsonl", [answerLine("notunder")])   // not under subagents/
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.rawTotals().responses == 4)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM responses WHERE session = 's1' AND is_subagent = 1") == 3)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions") == 1)

        // A new workflow folder created while the engine runs is seen.
        try ws.write("proj/s1/subagents/workflows/wf-3/agent-d.jsonl", [answerLine("wf3")])
        #expect(await log.wait(seconds: 5) { $0.contains(.updated) })
        #expect(try await engine.rawTotals().responses == 5)
        engine.stop()
    }

    // MARK: A failed write is rolled back and tried again

    @Test func failedWriteIsRolledBackAndRetried() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/s1.jsonl", [answerLine("a")])
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.rawTotals().responses == 1)

        await engine.writer.failWrites(1)
        try ws.append("proj/s1.jsonl", answerLine("b") + Data([10]))
        await engine.refresh()                                     // this pass cannot write
        #expect(try await engine.rawTotals().responses == 1)       // rolled back: nothing half written
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM responses") == 1)

        // The error is gone: the next event or catch-up brings the answer, and
        // the watcher is still running.
        #expect(await log.wait(seconds: 10) { $0.contains(.updated) })
        #expect(try await engine.rawTotals().responses == 2)
        try ws.write("proj/s2.jsonl", [answerLine("c")])
        #expect(await log.wait(seconds: 5) { $0.filter { $0 == .updated }.count >= 2 })
        #expect(try await engine.rawTotals().responses == 3)
        #expect(log.finished?.unreadable.isEmpty == true)
        engine.stop()
    }
}
