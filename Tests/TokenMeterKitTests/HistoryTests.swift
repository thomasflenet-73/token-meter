import CryptoKit
import Foundation
import SQLite3
import Testing
@testable import TokenMeterKit

// P-015 Garder l'historique pour toujours, P-016 Reprendre l'historique de Compteur.

private let paris = TimeZone(identifier: "Europe/Paris")!

/// Noon in Paris on a day of December 2026.
private func december(_ day: Int) -> Date {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = paris
    return c.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 12))!
}

/// Waits until a file exists; false on timeout.
private func waitForFile(_ url: URL, seconds: Double = 20) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(seconds)
    while ContinuousClock.now < deadline {
        if FileManager.default.fileExists(atPath: url.path) { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return FileManager.default.fileExists(atPath: url.path)
}

/// Daily totals equal to a reference's `days`, every day of both.
private func sameDays(_ days: [DayKey: DayUsage], _ reference: [String: [String: Any]], _ label: String) {
    #expect(Set(days.keys.map(\.description)) == Set(reference.keys), "\(label): the same days")
    for (day, usage) in days {
        guard let r = reference[day.description] else { continue }
        #expect(usage.responses == (r["responses"] as? NSNumber)?.intValue, "\(label) responses \(day)")
        #expect(usage.tokens == (r["tokens"] as? NSNumber)?.intValue, "\(label) tokens \(day)")
        #expect(usage.unknownPriceResponses == (r["unknownPriceResponses"] as? NSNumber)?.intValue, "\(label) unknown \(day)")
        #expect(abs(usage.cost - ((r["cost"] as? NSNumber)?.doubleValue ?? -1)) < 1e-6, "\(label) cost \(day)")
    }
}

private func sha256(_ url: URL) throws -> String {
    SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
}

/// Writes `count` bytes of 0x55 at `offset` in a file (a damaged disk, a cut write).
private func scribble(_ url: URL, at offset: Int, count: Int) throws {
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    try handle.seek(toOffset: UInt64(offset))
    try handle.write(contentsOf: Data(repeating: 0x55, count: count))
}

/// Changes the session of a session's rows behind the back of the index on
/// sessions: SQLite's quick check still says ok, but deleting those rows
/// fails as a damaged disk would. Done with Apple's `sqlite3` tool, which can
/// turn off the guard on the schema.
private func damageSessionIndex(_ url: URL, session: String) throws {
    func run(_ script: String) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        p.arguments = [url.path]
        let input = Pipe()
        p.standardInput = input
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        input.fileHandleForWriting.write(Data(script.utf8))
        try input.fileHandleForWriting.close()
        p.waitUntilExit()
    }
    let file = try SQLiteFile(path: url.path, readOnly: true)
    let root = try file.int("SELECT rootpage FROM sqlite_master WHERE name = 'responses_session'")
    file.close()
    let quoted = session.replacingOccurrences(of: "'", with: "''")
    try run(".dbconfig defensive off\nPRAGMA writable_schema=ON;\nDELETE FROM sqlite_master WHERE name='responses_session';\n")
    try run("UPDATE responses SET session = session || '-x' WHERE session = '\(quoted)';\n")
    try run(".dbconfig defensive off\nPRAGMA writable_schema=ON;\nINSERT INTO sqlite_master VALUES('index','responses_session','responses',\(root),'CREATE INDEX responses_session ON responses(agent, session)');\n")
}

extension Workspace {
    /// A copy of the fake Compteur database, in this workspace.
    func compteurCopy(name: String = "Compteur.sqlite") throws -> URL {
        let folder = root.appendingPathComponent("compteur", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try FileManager.default.copyItem(at: Self.fixtures.appendingPathComponent("compteur/Compteur.sqlite"), to: url)
        return url
    }

    var backups: URL { database.deletingLastPathComponent().appendingPathComponent("Backups") }

    func engineAt(_ day: Int) -> LogEngine {
        let engine = engine()
        engine.setClock { december(day) }
        return engine
    }
}

/// Closes both connections of a stopped engine: everything is in the main file.
private func closeAll(_ engine: LogEngine) async {
    await engine.close()
}

@Suite(.serialized)
struct HistoryTests {

    // MARK: P-015 [unit] Une réponse dont le journal a disparu reste dans les totaux.
    // Also: LogEngineTests.deletedJournalsKeepTheirResponses (40 journals, and after a restart).

    @Test func aResponseWhoseJournalIsGoneStaysThroughABackupAndARepair() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/old.jsonl", [answerLine("old1", timestamp: "2026-11-02T10:00:00.000Z"),
                                        answerLine("old2", timestamp: "2026-11-02T10:05:00.000Z")])
        try ws.write("proj/new.jsonl", [answerLine("new1", timestamp: "2026-11-03T10:00:00.000Z")])
        let engine = ws.engineAt(20)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        try FileManager.default.removeItem(at: ws.logs.appendingPathComponent("proj/old.jsonl"))
        await engine.refresh()
        #expect(try await engine.rawTotals().responses == 3)
        // The backup of the next day keeps them too; a damaged database is replaced by it.
        engine.setClock { december(21) }
        #expect(try await engine.backUpToday() != nil)
        await closeAll(engine)
        try scribble(ws.database, at: 0, count: 100)
        let again = ws.engineAt(22)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        #expect(try await again.rawTotals().responses == 3)
        #expect(await again.repairNotice()?.backupDay == "2026-12-21")
        again.stop()
    }

    // MARK: P-015 [unit] Une sauvegarde de la base se fait chaque jour ; les sept dernières sont gardées.

    @Test func aBackupIsMadeEveryDayAndTheSevenLastAreKept() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        // The engine makes the day's copy by itself after its read.
        let first = ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite")
        #expect(await waitForFile(first))
        let responses = try await engine.rawTotals().responses
        #expect(Backups.healthyResponses(first) == Int64(responses))

        // One copy a day, made once: asking again the same day changes nothing.
        let made = try FileManager.default.attributesOfItem(atPath: first.path)[.modificationDate] as? Date
        #expect(try await engine.backUpToday() == first)
        #expect(try FileManager.default.attributesOfItem(atPath: first.path)[.modificationDate] as? Date == made)

        // Ten more days of reading: the engine copies once a day, the seven newest stay.
        // The day's answer is read before the clock turns: the watcher also starts a
        // pass of its own, a little after each write, and one landing between the
        // turn of the day and the write would copy the day without its answer.
        for day in 2...11 {
            try ws.write("proj/day\(day).jsonl", [answerLine("d\(day)", timestamp: "2026-12-\(String(format: "%02d", day))T09:00:00.000Z")])
            await engine.refresh()
            engine.setClock { december(day) }
            await engine.refresh()
            #expect(await waitForFile(ws.backups.appendingPathComponent("TokenMeter-2026-12-\(String(format: "%02d", day)).sqlite")))
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: ws.backups.path).filter { $0.hasSuffix(".sqlite") }.sorted()
        #expect(names == (5...11).map { "TokenMeter-2026-12-\(String(format: "%02d", $0)).sqlite" })
        // Each copy is whole and holds what the database held that day.
        for (i, day) in (5...11).enumerated() {
            let url = ws.backups.appendingPathComponent(names[i])
            #expect(Backups.healthyResponses(url) == Int64(responses + day - 1), "copy of day \(day)")
        }
        // Nothing else in the folder: no copy left half made, no file of SQLite beside a copy.
        #expect(try FileManager.default.contentsOfDirectory(atPath: ws.backups.path).sorted() == names)
        engine.stop()
    }

    @Test func aReadHeldOpenOrABackupUnderWayDoesNotStopReadingOrWriting() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let before = try await engine.rawTotals().responses
        // A read transaction held on another connection, as long as a copy takes:
        // the engine still writes new answers, and totals are still read.
        let holder = try SQLiteFile(path: ws.database.path, readOnly: true)
        try holder.exec("BEGIN")
        _ = try holder.int("SELECT COUNT(*) FROM responses")
        try ws.write("proj/during.jsonl", [answerLine("during")])
        await engine.refresh()
        #expect(try await engine.rawTotals().responses == before + 1)
        #expect(try await engine.dailyUsage().values.reduce(0) { $0 + $1.responses } == before + 1)
        try holder.exec("COMMIT")
        holder.close()
        // A real copy while answers keep coming.
        engine.setClock { december(2) }
        async let copy = engine.backUpToday()
        for i in 0..<5 {
            try ws.write("proj/while\(i).jsonl", [answerLine("while\(i)")])
            await engine.refresh()
        }
        let url = try #require(try await copy)
        let kept = try #require(Backups.healthyResponses(url))
        #expect(kept >= Int64(before + 1) && kept <= Int64(before + 6))
        #expect(try await engine.rawTotals().responses == before + 6)
        engine.stop()
    }

    @Test func aDatabaseFarSmallerThanItsLastBackupDoesNotPushTheCopiesOut() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(await waitForFile(ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite")))
        // Most responses vanish (a bug, a wrong file): no copy, none removed.
        _ = try await engine.writer.scalar("DELETE FROM responses WHERE id % 4 <> 0")
        engine.setClock { december(2) }
        #expect(try await engine.backUpToday() == nil)
        #expect(!FileManager.default.fileExists(atPath: ws.backups.appendingPathComponent("TokenMeter-2026-12-02.sqlite").path))
        engine.stop()
    }

    // MARK: P-015 [unit] Une base abîmée est remplacée par la dernière sauvegarde, puis complétée par les journaux, et l'app le dit.

    @Test(arguments: ["header", "pages"])
    func aDamagedDatabaseIsReplacedByTheLastBackupThenCompleted(damage: String) async throws {
        let ws = try Workspace()
        let reference = try Reference()
        // Day 1: a read, and its copy.
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(await waitForFile(ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite")))
        // After the copy: a journal Claude Code deleted (its answers are only in the copy)…
        let victim = try #require(ClaudeCodeReader(roots: [ws.logs]).discover().first { !$0.isSubagent && $0.size > 0 })
        try FileManager.default.removeItem(atPath: victim.path)
        await engine.refresh()
        // …and new answers, written after the copy.
        try ws.write("-Users-demo-Projets-api/after-backup.jsonl",
                     [answerLine("after1", timestamp: "2026-12-01T15:00:00.000Z"), answerLine("after2", timestamp: "2026-12-01T15:01:00.000Z")])
        await engine.refresh()
        let expected = try await engine.dailyUsage()
        await closeAll(engine)

        // The disk damages the database.
        let size = try #require(try FileManager.default.attributesOfItem(atPath: ws.database.path)[.size] as? Int)
        if damage == "header" {
            try scribble(ws.database, at: 0, count: 100)              // SQLite no longer knows it
        } else {
            try scribble(ws.database, at: size / 2, count: 64 * 1024)  // its pages no longer hold together
        }

        // Next launch: the copy takes its place, the logs complete it, the app says so.
        let again = ws.engineAt(2)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        let days = try await again.dailyUsage()
        #expect(days == expected)
        sameDays(days.filter { $0.key.description != "2026-12-01" }, reference.days.filter { $0.key != "2026-12-01" }, damage)
        #expect(try await again.writer.quickCheck())
        let notice = try #require(await again.repairNotice())
        #expect(notice.backupDay == "2026-12-01")
        #expect(notice.message(lang: Langs.fr) == "La base de Token Meter était abîmée. Elle a été remplacée par la sauvegarde du 1 décembre 2026, puis complétée avec les journaux des agents.")
        #expect(notice.message(lang: Langs.enUS) == "Token Meter’s database was damaged. It was replaced with the backup of December 1, 2026, then completed from the agents’ logs.")
        // The damaged file is kept aside, not deleted.
        #expect(FileManager.default.fileExists(atPath: ws.database.path + ".damaged"))
        // Said once: after the person closes it, it is gone, also after a restart.
        await again.dismissRepairNotice()
        #expect(await again.repairNotice() == nil)
        again.stop()
        let third = ws.engineAt(3)
        let log3 = EventLog(third.start())
        #expect(await log3.waitForFinished())
        #expect(await third.repairNotice() == nil)
        #expect(try await third.dailyUsage() == expected)
        third.stop()
    }

    @Test func aDamagedBackupIsSkippedForTheOneBefore() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(await waitForFile(ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite")))
        engine.setClock { december(2) }
        let newest = try #require(try await engine.backUpToday())
        let expected = try await engine.dailyUsage()
        await closeAll(engine)
        try scribble(newest, at: 0, count: 100)
        try scribble(ws.database, at: 0, count: 100)
        let again = ws.engineAt(3)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        #expect(await again.repairNotice()?.backupDay == "2026-12-01")
        #expect(try await again.dailyUsage() == expected)
        again.stop()
    }

    @Test func withoutABackupTheLogsRebuildItAndTheAppSaysWhatIsMissing() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let expected = try await engine.dailyUsage()
        await closeAll(engine)
        try FileManager.default.removeItem(at: ws.backups)
        try scribble(ws.database, at: 0, count: 100)
        let again = ws.engineAt(2)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        #expect(try await again.dailyUsage() == expected)
        let notice = try #require(await again.repairNotice())
        #expect(notice.backupDay == nil)
        #expect(notice.message(lang: Langs.fr) == "La base de Token Meter était abîmée et aucune sauvegarde n’a pu servir. Elle a été refaite avec les journaux des agents : les jours qu’ils avaient déjà effacés manquent.")
        #expect(notice.message(lang: Langs.enUS) == "Token Meter’s database was damaged and no backup could be used. It was rebuilt from the agents’ logs: days they had already deleted are missing.")
        again.stop()
    }

    @Test(arguments: ["empty", "missing", "empty, its -wal kept", "missing, its -wal kept"])
    func anEmptiedOrMissingDatabaseIsRestoredFromTheBackup(how: String) async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(await waitForFile(ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite")))
        // After the copy, Claude Code deletes a journal: its answers are only in the copy now.
        let victim = try #require(ClaudeCodeReader(roots: [ws.logs]).discover().first { !$0.isSubagent && $0.size > 0 })
        try FileManager.default.removeItem(atPath: victim.path)
        await engine.refresh()
        var expected = try await engine.dailyUsage()
        // The app never closes its database when it quits: its -wal stays, not empty.
        let wal = URL(fileURLWithPath: ws.database.path + "-wal")
        let keptWal = ws.root.appendingPathComponent("kept-wal")
        if how.hasSuffix("kept") {
            try ws.write("proj/after-copy.jsonl", [answerLine("after-copy")])
            await engine.refresh()
            expected = try await engine.dailyUsage()
            try FileManager.default.copyItem(at: wal, to: keptWal)
            #expect(((try FileManager.default.attributesOfItem(atPath: keptWal.path)[.size] as? Int) ?? 0) > 0)
        }
        await closeAll(engine)
        // SQLite would take an empty or absent file for a new database.
        if how.hasPrefix("empty") {
            try Data().write(to: ws.database)
        } else {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: ws.database.path + suffix) }
        }
        if how.hasSuffix("kept") {
            try? FileManager.default.removeItem(at: wal)
            try FileManager.default.copyItem(at: keptWal, to: wal)
        }
        let again = ws.engineAt(2)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        #expect(try await again.dailyUsage() == expected, "the deleted journal's answers come back from the copy")
        #expect(await again.repairNotice()?.backupDay == "2026-12-01")
        again.stop()
    }

    @Test(arguments: [Int64(0), Int64(0x55555555)])
    func aWipedFormatNumberIsRepaired(version: Int64) async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(await waitForFile(ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite")))
        let expected = try await engine.dailyUsage()
        await closeAll(engine)
        let file = try SQLiteFile(path: ws.database.path, readOnly: false)
        try file.exec("PRAGMA user_version = \(version)")
        file.close()
        let again = ws.engineAt(2)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        #expect(try await again.dailyUsage() == expected)
        #expect(await again.repairNotice()?.backupDay == "2026-12-01")
        again.stop()
    }

    @Test func withoutABackupACutBeforeTheNewDatabaseStillTellsThePerson() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let expected = try await engine.dailyUsage()
        await closeAll(engine)
        try FileManager.default.removeItem(at: ws.backups)
        try scribble(ws.database, at: 0, count: 100)
        // The replacement stops right after the damaged file went aside: no database at all.
        try Repair.replace(ws.database, now: december(2))
        #expect(!FileManager.default.fileExists(atPath: ws.database.path))
        let again = ws.engineAt(2)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        #expect(try await again.dailyUsage() == expected)
        #expect(await again.repairNotice()?.backupDay == nil)
        #expect(await again.repairNotice() != nil)
        #expect(!FileManager.default.fileExists(atPath: Repair.pendingNoticeURL(ws.database).path))
        again.stop()
    }

    @Test func aDamagedIndexCarriedByTheBackupIsRepairedOnceNotInALoop() async throws {
        // What the same rewrite gives on an undamaged database.
        let twin = try Workspace()
        let control = twin.engineAt(1)
        let controlLog = EventLog(control.start())
        #expect(await controlLog.waitForFinished())
        let journal = try #require(ClaudeCodeReader(roots: [twin.logs]).discover().first { !$0.isSubagent && $0.size > 2000 })
        let relative = String(journal.path.dropFirst(twin.logs.path.count + 1))
        try twin.write(relative, [answerLine("rewritten", timestamp: "2026-12-01T16:00:00.000Z")])
        await control.refresh()
        let expected = try await control.dailyUsage()
        control.stop()

        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let backup = ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite")
        #expect(await waitForFile(backup))
        await closeAll(engine)
        // The same damaged index in the database and in its copy, which SQLite's quick check misses.
        try damageSessionIndex(ws.database, session: journal.session)
        try damageSessionIndex(backup, session: journal.session)
        #expect(Backups.healthyResponses(backup) != nil)
        let again = ws.engineAt(1)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        // The rewrite has to delete the damaged rows: the read fails, the copy is put in place with its indexes rebuilt.
        try ws.write(relative, [answerLine("rewritten", timestamp: "2026-12-01T16:00:00.000Z")])
        await again.refresh()
        await again.refresh()
        #expect(try await again.dailyUsage() == expected)
        #expect(await again.repairNotice()?.backupDay == "2026-12-01")
        // Then nothing more: the file stays the same one.
        let inode = { (try? FileManager.default.attributesOfItem(atPath: ws.database.path)[.systemFileNumber] as? Int) ?? -1 }
        let settled = inode()
        try? await Task.sleep(for: .seconds(2))
        #expect(inode() == settled, "no repair after repair")
        #expect(try await again.writer.scalar("SELECT COUNT(*) FROM pragma_integrity_check WHERE integrity_check <> 'ok'") == 0)
        again.stop()
    }

    @Test func pagesAskingDuringARepairAtLaunchWaitForIt() async throws {
        for attempt in 0..<12 {
            let ws = try Workspace()
            let engine = ws.engineAt(1)
            let log = EventLog(engine.start())
            #expect(await log.waitForFinished())
            #expect(await waitForFile(ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite")))
            let expected = try await engine.dailyUsage()
            await closeAll(engine)
            let size = try #require(try FileManager.default.attributesOfItem(atPath: ws.database.path)[.size] as? Int)
            try scribble(ws.database, at: size / 2, count: 64 * 1024)
            // As the app does at launch: the run opens the database while the
            // pages ask for totals and the banner asks for its notice.
            let again = ws.engineAt(2)
            let log2 = EventLog(again.start())
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(attempt * 3)) }
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<3 {
                    group.addTask { _ = try? await again.dailyUsage() }
                    group.addTask { _ = try? await again.rawTotals() }
                    group.addTask { _ = await again.repairNotice() }
                }
            }
            #expect(await log2.waitForFinished())
            #expect(try await again.dailyUsage() == expected, "attempt \(attempt)")
            #expect(await again.repairNotice()?.backupDay == "2026-12-01", "attempt \(attempt)")
            // The engine still writes what comes next, and the pages see it.
            let before = try await again.rawTotals().responses
            try ws.write("proj/after-repair.jsonl", [answerLine("after-repair-\(attempt)")])
            await again.refresh()
            #expect(try await again.rawTotals().responses == before + 1, "attempt \(attempt)")
            #expect(try await again.writer.quickCheck())
            again.stop()
        }
    }

    @Test func totalsKeptFromAFileThatWasReplacedAreNeverShown() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        await closeAll(engine)
        let older = ws.root.appendingPathComponent("older.sqlite")
        try FileManager.default.copyItem(at: ws.database, to: older)
        let more = ws.engineAt(1)
        let log2 = EventLog(more.start())
        #expect(await log2.waitForFinished())
        try ws.write("proj/one-more.jsonl", [answerLine("one-more")])
        await more.refresh()
        await closeAll(more)
        // One reading connection, closed and opened again on another file
        // (what a repair does): its totals are those of the new file.
        let reader = ws.engineAt(1).readerDB
        try await reader.open()
        let first = try await reader.usageGroups().reduce(0) { $0 + $1.responses }
        await reader.close()
        try FileManager.default.removeItem(at: ws.database)
        try FileManager.default.copyItem(at: older, to: ws.database)
        try await reader.open()
        let second = try await reader.usageGroups().reduce(0) { $0 + $1.responses }
        await reader.close()
        #expect(second == first - 1)
    }

    @Test func copiesCutByACrashAreCleanedUp() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(await waitForFile(ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite")))
        // What a forced quit leaves: a copy and its journal, an hour old; and one under way.
        let fm = FileManager.default
        let old = ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite.OLD.partial")
        let oldJournal = ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite.OLD.partial-journal")
        let fresh = ws.backups.appendingPathComponent("TokenMeter-2026-12-02.sqlite.NEW.partial")
        for url in [old, oldJournal, fresh] { try Data(repeating: 1, count: 4096).write(to: url) }
        for url in [old, oldJournal] {
            try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: url.path)
        }
        engine.setClock { december(2) }
        #expect(try await engine.backUpToday() != nil)
        #expect(!fm.fileExists(atPath: old.path) && !fm.fileExists(atPath: oldJournal.path))
        #expect(fm.fileExists(atPath: fresh.path), "a copy under way is left alone")
        #expect(engine.backups().count == 2)
        engine.stop()
    }

    @Test func aReplacementCutBetweenItsTwoMovesIsFinished() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let expected = try await engine.dailyUsage()
        await closeAll(engine)
        // Cut after the damaged file went aside, before the copy took its place.
        let restoring = Repair.restoringURL(ws.database)
        try FileManager.default.moveItem(at: ws.database, to: restoring)
        let again = ws.engineAt(1)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        #expect(log2.readingCount == 0)          // the copy was put back, nothing read again
        #expect(try await again.dailyUsage() == expected)
        #expect(!FileManager.default.fileExists(atPath: restoring.path))
        await closeAll(again)
        // Cut before the damaged file went aside: the stale copy is dropped.
        try FileManager.default.copyItem(at: ws.database, to: restoring)
        let third = ws.engineAt(1)
        let log3 = EventLog(third.start())
        #expect(await log3.waitForFinished())
        #expect(!FileManager.default.fileExists(atPath: restoring.path))
        #expect(try await third.dailyUsage() == expected)
        third.stop()
    }

    @Test func aWriteThatFailsBeforeItsEndLeavesNothingHalfDone() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let before = try await engine.dailyUsage()
        // A write that stops before its end, then a launch: the half-write is not there.
        await engine.writer.failWrites(1)
        try ws.write("proj/cut.jsonl", [answerLine("cut1"), answerLine("cut2")])
        await engine.refresh()
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM responses WHERE key LIKE 'msg_cut%'") == 0)
        #expect(try await engine.dailyUsage() == before)
        #expect(try await engine.writer.quickCheck())
        engine.stop()
    }

    // MARK: P-015 [unit] Passer d'un format de base au suivant garde tous les totaux.

    /// A database of format 2 holding what `source` (format 3) holds.
    private func formatTwoCopy(of source: URL, at url: URL) async throws {
        let old = Database(url: url, readOnly: false, upTo: 2)
        try await old.open()
        #expect(try await old.userVersionValue() == 2)
        await old.close()
        let file = try SQLiteFile(path: url.path, readOnly: false)
        defer { file.close() }
        try file.exec("ATTACH DATABASE '\(source.path)' AS new")
        for table in ["agents", "journals", "sessions", "responses", "lines", "unrecognized", "meta"] {
            let columns = try file.rows("SELECT name FROM pragma_table_info('\(table)')").compactMap { $0.first ?? nil }
            let list = columns.joined(separator: ",")
            try file.exec("INSERT INTO main.\(table)(\(list)) SELECT \(list) FROM new.\(table)")
        }
        try file.exec("DETACH DATABASE new")
        #expect(try file.int("PRAGMA user_version") == 2)
        #expect(try file.int("SELECT COUNT(*) FROM pragma_table_info('responses') WHERE name = 'import_id'") == 0)
    }

    @Test func movingFromFormatTwoToThreeKeepsEveryTotal() async throws {
        let ws = try Workspace()
        let reference = try Reference()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let expected = try await engine.dailyUsage()
        let snapshot = try await engine.usageSnapshot()
        let raw = try await engine.rawTotals()
        let keys = Set(try await engine.writer.allResponses().map(\.key))
        await closeAll(engine)
        let formatTwo = ws.root.appendingPathComponent("format2/TokenMeter.sqlite")
        try await formatTwoCopy(of: ws.database, at: formatTwo)

        let migrated = LogEngine(logsFolder: ws.logs, databaseURL: formatTwo, timeZone: paris)
        migrated.setClock { december(1) }
        let log2 = EventLog(migrated.start())
        #expect(await log2.waitForFinished())
        #expect(log2.readingCount == 0)                       // the journals' places came along: nothing read again
        #expect(try await migrated.writer.userVersionValue() == Database.schemaVersion)
        #expect(try await migrated.dailyUsage() == expected)
        sameDays(try await migrated.dailyUsage(), reference.days, "format 3")
        // The same rows, sessions and hours (SQL gives no order: compared as sets).
        let snap2 = try await migrated.usageSnapshot()
        #expect(Set(snap2.rows.map { "\($0)" }) == Set(snapshot.rows.map { "\($0)" }) && snap2.rows.count == snapshot.rows.count)
        #expect(Set(snap2.sessions.map { "\($0)" }) == Set(snapshot.sessions.map { "\($0)" }) && snap2.sessions.count == snapshot.sessions.count)
        #expect(Set(snap2.hours.map { "\($0)" }) == Set(snapshot.hours.map { "\($0)" }) && snap2.hours.count == snapshot.hours.count)
        let after = try await migrated.rawTotals()
        #expect(after.responses == raw.responses && after.tokens == raw.tokens)
        #expect(Set(try await migrated.writer.allResponses().map(\.key)) == keys)
        // The copy made before the change is a whole database of format 2.
        let before = formatTwo.deletingLastPathComponent().appendingPathComponent("Backups/TokenMeter-before-format\(Database.schemaVersion).sqlite")
        let file = try SQLiteFile(path: before.path, readOnly: true)
        #expect(try file.int("PRAGMA user_version") == 2)
        #expect(try file.int("SELECT COUNT(*) FROM responses") == Int64(raw.responses))
        file.close()
        migrated.stop()
    }

    @Test func aChangeOfFormatCutInTheMiddleChangesNothing() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let expected = try await engine.dailyUsage()
        await closeAll(engine)
        let formatTwo = ws.root.appendingPathComponent("format2/TokenMeter.sqlite")
        try await formatTwoCopy(of: ws.database, at: formatTwo)

        let cut = Database(url: formatTwo, readOnly: false)
        await cut.failMigrations(1)
        await #expect(throws: DatabaseError.self) { try await cut.open() }
        await cut.close()
        let file = try SQLiteFile(path: formatTwo.path, readOnly: true)
        #expect(try file.int("PRAGMA user_version") == 2)
        #expect(try file.int("SELECT COUNT(*) FROM sqlite_master WHERE name IN ('imports','machines')") == 0)
        file.close()
        // The next launch makes the change, whole.
        let again = LogEngine(logsFolder: ws.logs, databaseURL: formatTwo, timeZone: paris)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        #expect(try await again.writer.userVersionValue() == Database.schemaVersion)
        #expect(try await again.dailyUsage() == expected)
        again.stop()
    }

    @Test func aDatabaseOfTheFirstFormatKeepsItsHistory() async throws {
        // The first format is Compteur's: one put where Token Meter keeps its
        // database is set aside and imported, its deleted days included.
        let ws = try Workspace()
        try FileManager.default.createDirectory(at: ws.database.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Workspace.fixtures.appendingPathComponent("compteur/Compteur.sqlite"), to: ws.database)
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        sameDays(try await engine.dailyUsage(), try Reference(agent: "compteur").days, "first format")
        #expect(FileManager.default.fileExists(atPath: ws.database.path + ".format1"))
        #expect(try await engine.writer.wasImported(source: ws.database.path + ".format1"))
        engine.stop()
    }

    // MARK: P-015 [unit] Un journal réécrit qui partage des réponses avec un autre n'en perd aucune.
    // MultiAgentTests.aRewrittenJournalKeepsTheResponsesAnotherJournalGives, and for imported ones:

    @Test func aRewrittenJournalNeverTakesAwayAnImportedResponse() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        try await engine.importCompteur(from: try ws.compteurCopy())
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let before = try await engine.dailyUsage()
        // A journal Compteur also had is rewritten without its answers.
        let journal = try #require(ClaudeCodeReader(roots: [ws.logs]).discover().first { !$0.isSubagent && $0.size > 2000 })
        try ws.write(String(journal.path.dropFirst(ws.logs.path.count + 1)), [answerLine("rewritten", timestamp: "2026-12-01T16:00:00.000Z")])
        await engine.refresh()
        let after = try await engine.dailyUsage()
        #expect(after.values.reduce(0) { $0 + $1.responses } == before.values.reduce(0) { $0 + $1.responses } + 1)
        engine.stop()
    }

    // MARK: P-016 [self] La base de Compteur s'importe en lecture seule, y compris les jours que Claude Code a déjà effacés, et les totaux par jour sont les mêmes.

    @Test func compteursDatabaseIsImportedReadOnlyWithItsDeletedDays() async throws {
        let ws = try Workspace()
        let reference = try Reference(agent: "compteur")
        let source = try ws.compteurCopy()
        // Read only, down to the file system: the file and its folder refuse writes.
        chmod(source.path, 0o444)
        chmod(source.deletingLastPathComponent().path, 0o555)
        let fingerprint = try sha256(source)
        let modified = try FileManager.default.attributesOfItem(atPath: source.path)[.modificationDate] as? Date

        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let result = try await engine.importCompteur(from: source)
        #expect(result.read == reference.int("responses"))
        #expect(result.added == reference.int("onlyHere"))
        #expect(result.alreadyThere == reference.int("fromLogs"))
        #expect(result.server == reference.int("serverResponses"))
        #expect(try sha256(source) == fingerprint)
        #expect(try FileManager.default.attributesOfItem(atPath: source.path)[.modificationDate] as? Date == modified)
        #expect(try FileManager.default.contentsOfDirectory(atPath: source.deletingLastPathComponent().path) == ["Compteur.sqlite"])

        // Every day is Compteur's, the days only Compteur has included.
        let days = try await engine.dailyUsage()
        sameDays(days, reference.days, "after import")
        let onlyHere = try #require(reference.json["daysOnlyHere"] as? [String])
        #expect(!onlyHere.isEmpty)
        for day in onlyHere { #expect(days.keys.contains { $0.description == day }, "deleted day \(day)") }

        // The server: its own machine, named « Serveur », its projects with `serveur:` and the -2 grouped.
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM responses WHERE machine = 'serveur'") == Int64(result.server))
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM machines WHERE id = 'serveur' AND name = 'Serveur'") == 1)
        let expectedProjects = try #require(reference.json["serverProjects"] as? [String: Int])
        let snapshot = try await engine.usageSnapshot()
        var serverProjects: [String: Int] = [:]
        for row in snapshot.rows where row.project?.hasPrefix("serveur:") == true { serverProjects[row.project!, default: 0] += row.responses }
        #expect(serverProjects == expectedProjects)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions WHERE machine = 'serveur' AND project NOT LIKE 'serveur:%'") == 0)
        // What the app says, in both languages.
        #expect(result.sentences(lang: Langs.fr) == ["\(Formats.integer(result.added, lang: Langs.fr)) réponses ajoutées depuis Compteur.",
                                                    "\(Formats.integer(result.alreadyThere, lang: Langs.fr)) réponses étaient déjà comptées."])
        #expect(result.sentences(lang: Langs.enUS) == ["\(Formats.integer(result.added, lang: Langs.enUS)) responses added from Compteur.",
                                                      "\(Formats.integer(result.alreadyThere, lang: Langs.enUS)) responses were already counted."])
        #expect(CompteurImportResult(read: 1, added: 1, server: 0).sentences(lang: Langs.fr)
                == ["1 réponse ajoutée depuis Compteur.", "0 réponse était déjà comptée."])
        engine.stop()
    }

    @Test func todaysBackupHoldsAnImportMadeAfterIt() async throws {
        // A database damaged the day of an import keeps the imported days.
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let today = ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite")
        #expect(await waitForFile(today))
        let result = try await engine.importCompteur(from: try ws.compteurCopy())
        #expect(Backups.healthyResponses(today) == Int64(result.read))
        await closeAll(engine)
        try scribble(ws.database, at: 0, count: 100)
        let again = ws.engineAt(1)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        sameDays(try await again.dailyUsage(), try Reference(agent: "compteur").days, "after the repair")
        again.stop()
    }

    @Test func importingBeforeReadingTheLogsGivesTheSameDays() async throws {
        // The keys of answers without ids (`line:` + journal + place) are the same on both sides.
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let result = try await engine.importCompteur(from: try ws.compteurCopy())
        #expect(result.added == result.read)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        sameDays(try await engine.dailyUsage(), try Reference(agent: "compteur").days, "import first")
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM responses WHERE key LIKE 'line:%' AND machine = 'local'")
                == Int64(30 + 4))    // the 30 of the fake logs, and the 4 of the deleted journals
        engine.stop()
    }

    // MARK: P-016 [unit] Importer deux fois ne compte rien en double.

    @Test func importingTwiceCountsNothingTwice() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let source = try ws.compteurCopy()
        let first = try await engine.importCompteur(from: source)
        let days = try await engine.dailyUsage()
        let rows = try await engine.writer.scalar("SELECT COUNT(*) FROM responses")
        let sessions = try await engine.writer.scalar("SELECT COUNT(*) FROM sessions")
        let second = try await engine.importCompteur(from: source)
        #expect(second.read == first.read)
        #expect(second.added == 0)
        #expect(try await engine.dailyUsage() == days)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM responses") == rows)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM sessions") == sessions)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM imports") == 2)
        // And once more after a restart.
        engine.stop()
        let again = ws.engineAt(2)
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        #expect(try await again.importCompteur(from: source).added == 0)
        #expect(try await again.dailyUsage() == days)
        again.stop()
    }

    @Test func anImportCutInTheMiddleAddsNothing() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let days = try await engine.dailyUsage()
        await engine.writer.failWrites(1)
        await #expect(throws: DatabaseError.self) { try await engine.importCompteur(from: try ws.compteurCopy()) }
        #expect(try await engine.dailyUsage() == days)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM imports") == 0)
        #expect(try await engine.writer.scalar("SELECT COUNT(*) FROM machines") == 0)
        // Tried again, it goes through whole.
        sameDays(try await { try await engine.importCompteur(from: try ws.compteurCopy(name: "again.sqlite")); return try await engine.dailyUsage() }(),
                 try Reference(agent: "compteur").days, "after the retry")
        engine.stop()
    }

    @Test func compteurClosedInWALModeIsImportedFromACopyOfItsFiles() async throws {
        // A database in WAL mode whose app is closed cannot be opened read-only:
        // its files are copied, the -wal with them, and nothing is written to them.
        let ws = try Workspace()
        let source = try ws.compteurCopy()
        let file = try SQLiteFile(path: source.path, readOnly: false)
        try file.exec("PRAGMA journal_mode=WAL")
        try file.exec("UPDATE meta SET value = '1'")
        file.close()
        let names = try FileManager.default.contentsOfDirectory(atPath: source.deletingLastPathComponent().path).sorted()
        let fingerprints = try names.map { try sha256(source.deletingLastPathComponent().appendingPathComponent($0)) }
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let result = try await engine.importCompteur(from: source)
        #expect(result.read == (try Reference(agent: "compteur")).int("responses"))
        sameDays(try await engine.dailyUsage(), try Reference(agent: "compteur").days, "closed WAL")
        #expect(try FileManager.default.contentsOfDirectory(atPath: source.deletingLastPathComponent().path).sorted() == names)
        #expect(try names.map { try sha256(source.deletingLastPathComponent().appendingPathComponent($0)) } == fingerprints)
        engine.stop()
    }

    @Test func aFileThatIsNotCompteursIsRefused() async throws {
        let ws = try Workspace()
        let engine = ws.engineAt(1)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let own = ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite")
        #expect(await waitForFile(own))
        await closeAll(engine)
        // Token Meter's own database is not Compteur's.
        let again = ws.engineAt(1)
        await #expect(throws: CompteurImportError.notCompteur) { try await again.importCompteur(from: own) }
        let text = ws.root.appendingPathComponent("notes.sqlite")
        try Data("not a database".utf8).write(to: text)
        await #expect(throws: (any Error).self) { try await again.importCompteur(from: text) }
        #expect(try await again.writer.scalar("SELECT COUNT(*) FROM imports") == 0)
    }

    @Test func aServerProjectIsNamedAsCompteurNamesIt() {
        #expect(CompteurImport.serverProject("serveur:/home/demo/projets/agenda-2") == "serveur:/home/demo/projets/agenda")
        #expect(CompteurImport.serverProject("serveur:/home/demo/projets/agenda-12") == "serveur:/home/demo/projets/agenda")
        #expect(CompteurImport.serverProject("serveur:/home/demo/projets/agenda-1") == "serveur:/home/demo/projets/agenda-1")
        #expect(CompteurImport.serverProject("serveur:/home/demo/projets/agenda-123") == "serveur:/home/demo/projets/agenda-123")
        #expect(CompteurImport.serverProject("serveur:/home/demo/projets/agenda-v2") == "serveur:/home/demo/projets/agenda-v2")
        #expect(CompteurImport.serverProject("/home/demo/projets/meteo-3") == "serveur:/home/demo/projets/meteo")
        #expect(CompteurImport.serverProject("serveur:/home/demo/projets/-2") == "serveur:/home/demo/projets/-2")
    }
}
