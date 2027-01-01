import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import TokenMeterKit

// Ticket 07: Réglages > Données and Agents, and the discreet mode.

private let paris = TimeZone(identifier: "Europe/Paris")!

/// Noon in Paris on a day of December 2026.
private func december(_ day: Int) -> Date {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = paris
    return c.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 12))!
}

private func sha256(_ url: URL) throws -> String {
    SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
}

/// Every file under a folder with its content's hash: a log never changes.
private func contentHashes(_ folder: URL) throws -> [String: String] {
    var out: [String: String] = [:]
    guard let e = FileManager.default.enumerator(atPath: folder.path) else { return out }
    for case let p as String in e {
        let url = folder.appendingPathComponent(p)
        var directory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &directory), !directory.boolValue {
            out[p] = try sha256(url)
        }
    }
    return out
}

@Suite(.serialized)
struct DataControlTests {

    // MARK: The guard: no test ever changes a database outside a temporary folder

    @Test func theGuardRefusesEveryDatabaseOutsideATemporaryFolder() {
        let real = URL.homeDirectory.appending(path: "Library/Application Support/Token Meter/TokenMeter.sqlite")
        #expect(TestSafety.isTestRun)
        #expect(!TestSafety.allows(real))
        #expect(!TestSafety.allows(URL(fileURLWithPath: "/Users/demo/TokenMeter.sqlite")))
        #expect(!TestSafety.allows(URL(fileURLWithPath: "/tmp/../Users/demo/TokenMeter.sqlite")))
        #expect(TestSafety.allows(URL(fileURLWithPath: "/tmp/TokenMeter-07-x.store/TokenMeter.sqlite")))
        #expect(TestSafety.allows(FileManager.default.temporaryDirectory.appendingPathComponent("a/TokenMeter.sqlite")))
        // Outside a test the app works on the real database.
        #expect(TestSafety.allows(real, inTest: false))
    }

    @Test func anEngineOnADatabaseOutsideATemporaryFolderChangesNothing() async throws {
        let database = URL(fileURLWithPath: "/var/empty/TokenMeter-test/TokenMeter.sqlite")
        let engine = LogEngine(databaseURL: database, timeZone: paris, makeReaders: { [] })
        let refused = DataControlError.notATestDatabase(database.path)
        await #expect(throws: refused) { try await engine.eraseEverything() }
        await #expect(throws: refused) { try await engine.backUpNow() }
        await #expect(throws: refused) { try await engine.restore(from: database) }
        await #expect(throws: refused) { try await engine.importCompteur(from: database) }
        await #expect(throws: refused) { try await engine.erasePreview() }
        #expect(!FileManager.default.fileExists(atPath: database.deletingLastPathComponent().path))
    }

    // MARK: A restart (a folder changed, a restore, an erase) keeps watching

    @Test func anEngineStartedTwiceStillWatchesTheLogs() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/a.jsonl", [answerLine("a1")])
        let engine = ws.engine()
        let first = EventLog(engine.start())
        #expect(await first.waitForFinished())
        let second = EventLog(engine.start())
        #expect(await second.waitForFinished())
        // A new answer is counted by watching alone, without any refresh.
        try ws.write("proj/b.jsonl", [answerLine("b1")])
        #expect(await second.wait(seconds: 20) { $0.contains(.updated) })
        #expect(try await engine.rawTotals().responses == 2)
        // A request to the engine is still answered.
        try await engine.setAgent(.claudeCode, enabled: true)
        await engine.refresh()
        engine.stop()
    }

    // MARK: Restaurer, and undoing it

    @Test func restoringPutsABackupBackAndTheCopyBeforeUndoesIt() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/a.jsonl", [answerLine("a1", timestamp: "2026-12-01T09:00:00.000Z")])
        let engine = ws.engine()
        engine.setClock { december(1) }
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let day1 = try #require(try await engine.backUpToday())
        #expect(Backups.healthyResponses(day1) == 1)

        // Two more answers, then a journal deleted by the agent: the database keeps them all.
        try ws.write("proj/b.jsonl", [answerLine("b1", timestamp: "2026-12-02T09:00:00.000Z"),
                                      answerLine("b2", timestamp: "2026-12-02T09:05:00.000Z")])
        await engine.refresh()
        try FileManager.default.removeItem(at: ws.logs.appendingPathComponent("proj/b.jsonl"))
        await engine.refresh()
        #expect(try await engine.rawTotals().responses == 3)
        let logsBefore = try contentHashes(ws.logs)

        engine.setClock { december(2) }
        let undo = try await engine.restore(from: day1)
        #expect(undo.lastPathComponent.hasPrefix("TokenMeter-before-restore-"))
        #expect(Backups.healthyResponses(undo) == 3)
        #expect(engine.backups().contains { $0.kind == .beforeRestore })
        // The restored database: the copy's one answer, then the logs read again (b.jsonl is gone).
        let log2 = EventLog(engine.start())
        #expect(await log2.waitForFinished())
        #expect(try await engine.rawTotals().responses == 1)
        // Today's copy is the restored database.
        #expect(Backups.healthyResponses(ws.backups.appendingPathComponent("TokenMeter-2026-12-02.sqlite")) == 1)

        // Restoring the copy made before undoes it: the three answers are back.
        try await engine.restore(from: undo)
        let log3 = EventLog(engine.start())
        #expect(await log3.waitForFinished())
        #expect(try await engine.rawTotals().responses == 3)
        // No log was touched, and nothing is left half made.
        #expect(try contentHashes(ws.logs) == logsBefore)
        let left = try FileManager.default.contentsOfDirectory(atPath: ws.database.deletingLastPathComponent().path)
        #expect(!left.contains { $0.hasSuffix(".restoring") || $0.hasSuffix(".erasing") })
        engine.stop()
    }

    @Test func aDamagedBackupIsRefusedAndTheDatabaseStays() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/a.jsonl", [answerLine("a1")])
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let bad = ws.root.appendingPathComponent("bad.sqlite")
        try Data(repeating: 0x55, count: 8192).write(to: bad)
        await #expect(throws: DataControlError.unusableBackup) { try await engine.restore(from: bad) }
        #expect(try await engine.rawTotals().responses == 1)
        engine.stop()
    }

    @Test func aDatabaseThatCannotBeCopiedFirstIsNeverReplaced() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/a.jsonl", [answerLine("a1", timestamp: "2026-12-01T09:00:00.000Z")])
        let engine = ws.engine()
        engine.setClock { december(1) }
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let day1 = try #require(try await engine.backUpToday())
        try ws.write("proj/b.jsonl", [answerLine("b1", timestamp: "2026-12-02T09:00:00.000Z")])
        await engine.refresh()
        // The backups' folder cannot be written (a full disk would do the same): no copy « before ».
        chmod(ws.backups.path, 0o555)
        defer { chmod(ws.backups.path, 0o755) }
        await #expect(throws: DataControlError.cannotKeepCurrent) { try await engine.restore(from: day1) }
        // Nothing moved: the database is whole, nothing was set aside, and the engine starts again.
        #expect(!FileManager.default.fileExists(atPath: ws.database.path + ".damaged"))
        #expect(!FileManager.default.fileExists(atPath: ws.database.path + ".restoring"))
        let log2 = EventLog(engine.start())
        #expect(await log2.waitForFinished())
        #expect(try await engine.rawTotals().responses == 2)
        engine.stop()
    }

    @Test func aSecondRestoreKeepsTheCopyMadeBeforeTheFirst() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/a.jsonl", [answerLine("a1", timestamp: "2026-12-01T09:00:00.000Z")])
        let engine = ws.engine()
        engine.setClock { december(1) }
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let day1 = try #require(try await engine.backUpToday())
        // Two answers more, then their journal deleted by the agent: only the database has them.
        try ws.write("proj/b.jsonl", [answerLine("b1", timestamp: "2026-12-02T09:00:00.000Z"),
                                      answerLine("b2", timestamp: "2026-12-02T09:05:00.000Z")])
        await engine.refresh()
        try FileManager.default.removeItem(at: ws.logs.appendingPathComponent("proj/b.jsonl"))
        await engine.refresh()
        #expect(try await engine.rawTotals().responses == 3)
        // Restore day 1, then day 1 again: the copy made before the first restore stays.
        var second = 0
        engine.setClock { december(2) }
        try await engine.restore(from: day1)
        engine.setClock { december(2).addingTimeInterval(60) }
        try await engine.restore(from: day1)
        let before = engine.backups().filter { $0.kind == .beforeRestore }
        #expect(before.count == 2)
        let original = try #require(before.first { Backups.healthyResponses($0.url) == 3 })
        try await engine.restore(from: original.url)
        let log2 = EventLog(engine.start())
        #expect(await log2.waitForFinished())
        second = try await engine.rawTotals().responses
        #expect(second == 3)
        // Four restores in a row: the three newest copies stay, and the fullest,
        // the database the person started from.
        for minute in 2...5 {
            engine.setClock { december(2).addingTimeInterval(Double(minute) * 60) }
            try await engine.restore(from: day1)
        }
        let kept = engine.backups().filter { $0.kind == .beforeRestore }
        #expect(kept.count == 4)
        #expect(kept.contains { Backups.healthyResponses($0.url) == 3 })
        engine.stop()
    }

    /// The daily copy can be made again while a restore checks it: the check
    /// must not call it unusable because its file was replaced meanwhile.
    @Test func aBackupReplacedWhileItIsCheckedStaysUsable() async throws {
        let ws = try Workspace()
        let engine = ws.engine()
        engine.setClock { december(1) }
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let day1 = try #require(try await engine.backUpToday())
        engine.stop()
        let expected = try #require(Backups.healthyResponses(day1))
        let replacing = Task.detached {
            for n in 0..<40 {
                let next = day1.path + ".next\(n)"
                try FileManager.default.copyItem(atPath: day1.path, toPath: next)
                try Backups.moveInPlace(next, day1.path)
                try await Task.sleep(for: .milliseconds(40))
            }
        }
        var checks = 0, unusable = 0
        let end = ContinuousClock.now + .seconds(1.5)
        while ContinuousClock.now < end {
            checks += 1
            if Backups.healthyResponses(day1) != expected { unusable += 1 }
        }
        try await replacing.value
        #expect(unusable == 0, "\(unusable) of \(checks)")
    }

    @Test func aDatabaseOfANewerFormatIsNeverSetAsideByARestore() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/a.jsonl", [answerLine("a1", timestamp: "2026-12-01T09:00:00.000Z")])
        let engine = ws.engine()
        engine.setClock { december(1) }
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let day1 = try #require(try await engine.backUpToday())
        engine.stop()
        // A newer Token Meter wrote this database: it cannot be copied, but it is healthy.
        let newer = Int64(Database.schemaVersion + 1)
        do {
            let file = try SQLiteFile(path: ws.database.path, readOnly: false)
            try file.exec("PRAGMA user_version = \(newer)")
            file.close()
        }
        await #expect(throws: DataControlError.cannotKeepCurrent) { try await engine.restore(from: day1) }
        #expect(!FileManager.default.fileExists(atPath: ws.database.path + ".damaged"))
        let file = try SQLiteFile(path: ws.database.path, readOnly: true)
        defer { file.close() }
        #expect(try file.int("PRAGMA user_version") == newer)
    }

    // MARK: Tout effacer

    @Test func erasingDeletesWhatTokenMeterKeepsAndNoLog() async throws {
        let ws = try Workspace()
        let engine = ws.engine()
        engine.setClock { december(1) }
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let before = try await engine.rawTotals()
        #expect(try await engine.backUpToday() != nil)
        // A file of prices to delete with it, and a file of another app next to the database.
        let prices = ws.database.deletingLastPathComponent().appendingPathComponent("Prices/prices.json")
        try FileManager.default.createDirectory(at: prices.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: prices)
        let other = ws.database.deletingLastPathComponent().appendingPathComponent("Compteur.sqlite")
        try Data("other".utf8).write(to: other)
        // The files a repair, a restore or an old format leave: a `.restoring` left behind would bring the database back.
        let leftovers = [".damaged", ".restoring", ".repair-notice", ".format1"].map { URL(fileURLWithPath: ws.database.path + $0) }
        for file in leftovers { try Data("x".utf8).write(to: file) }
        let logsBefore = try contentHashes(ws.logs)

        // Every journal is still there: nothing would be lost for good.
        let preview = try await engine.erasePreview()
        #expect(preview.lostDays == 0 && preview.lostResponses == 0)
        #expect(preview.responses == before.responses)
        #expect(preview.backups == 1)

        try await engine.eraseEverything(alsoFiles: [prices])
        let fm = FileManager.default
        #expect(!fm.fileExists(atPath: ws.database.path))
        #expect(!fm.fileExists(atPath: ws.database.path + "-wal"))
        #expect(!fm.fileExists(atPath: ws.backups.path))
        #expect(!fm.fileExists(atPath: prices.deletingLastPathComponent().path))
        #expect(!fm.fileExists(atPath: ws.database.path + ".erasing"))
        #expect(leftovers.allSatisfy { !fm.fileExists(atPath: $0.path) })
        // What is not Token Meter's stays: the logs, byte for byte, and the other app's file.
        #expect(try contentHashes(ws.logs) == logsBefore)
        #expect(fm.fileExists(atPath: other.path))

        // Started again: the logs are read like a first launch, to the same totals.
        let log2 = EventLog(engine.start())
        #expect(await log2.waitForFinished())
        let after = try await engine.rawTotals()
        #expect(after.responses == before.responses)
        #expect(after.tokens == before.tokens)
        engine.stop()
    }

    @Test func thePreviewCountsTheDaysNoLogGivesAnyMore() async throws {
        let ws = try Workspace()
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let reference = try Reference()
        // Every journal deleted by the agent: every day of the history would be lost.
        try FileManager.default.removeItem(at: ws.logs)
        try FileManager.default.createDirectory(at: ws.logs, withIntermediateDirectories: true)
        await engine.refresh()
        let preview = try await engine.erasePreview()
        #expect(preview.lostDays == reference.days.count)
        #expect(preview.lostResponses == preview.responses)
        engine.stop()
    }

    @Test func oneDeletedJournalLosesOnlyItsOwnDays() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/kept.jsonl", [answerLine("k1", timestamp: "2026-11-02T10:00:00.000Z")])
        try ws.write("proj/gone.jsonl", [answerLine("g1", timestamp: "2026-11-03T10:00:00.000Z"),
                                         answerLine("g2", timestamp: "2026-11-04T10:00:00.000Z")])
        // The same answer copied in a journal that stays: that day is not lost.
        try ws.write("proj/copy.jsonl", [answerLine("g1", timestamp: "2026-11-03T10:00:00.000Z")])
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        try FileManager.default.removeItem(at: ws.logs.appendingPathComponent("proj/gone.jsonl"))
        await engine.refresh()
        let preview = try await engine.erasePreview()
        #expect(preview.lostDays == 1)
        #expect(preview.lostResponses == 1)
        #expect(preview.responses == 3)
        engine.stop()
    }

    @Test func anEraseCutByACrashIsFinishedAtTheNextLaunch() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/a.jsonl", [answerLine("a1")])
        let engine = ws.engine()
        engine.setClock { december(1) }
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.backUpToday() != nil)
        await engine.close()
        // The marker written, then the app stopped before deleting anything.
        let prices = ws.root.appendingPathComponent("store/Prices/prices.json")
        try FileManager.default.createDirectory(at: prices.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: prices)
        try Erase.begin(ws.database, alsoFiles: [prices])
        // The next launch finishes the erase before anything opens, then reads the logs again.
        let again = ws.engine()
        let log2 = EventLog(again.start())
        #expect(await log2.waitForFinished())
        #expect(!FileManager.default.fileExists(atPath: ws.database.path + ".erasing"))
        #expect(!FileManager.default.fileExists(atPath: prices.path))
        #expect(!FileManager.default.fileExists(atPath: ws.backups.appendingPathComponent("TokenMeter-2026-12-01.sqlite").path))
        #expect(try await again.rawTotals().responses == 1)
        again.stop()
    }

    @Test func aCutAgentStaysCutAfterAnEraseARestoreAndAnEraseFinishedAtLaunch() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/a.jsonl", [answerLine("a1", timestamp: "2026-12-01T09:00:00.000Z")])
        let engine = ws.engine()
        engine.setClock { december(1) }
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        // A copy made while Claude Code was read, then Claude Code cut.
        let old = try #require(try await engine.backUpToday())
        try await engine.setAgent(.claudeCode, enabled: false)
        func cut(_ e: LogEngine) async throws -> Bool {
            try await e.agents().first { $0.info.id == .claudeCode }?.enabled == false
        }
        // The old copy still reads it: restored, the agent stays cut.
        engine.setClock { december(2) }
        try await engine.restore(from: old)
        #expect(try await cut(engine))
        // « Tout effacer »: a new database, and the agent still cut, so nothing of it is counted.
        try await engine.eraseEverything()
        let log2 = EventLog(engine.start())
        #expect(await log2.waitForFinished())
        #expect(try await cut(engine))
        #expect(try await engine.rawTotals().responses == 0)
        await engine.close()
        // An erase cut by a crash, finished at the next launch: still cut.
        try Erase.begin(ws.database, alsoFiles: [])
        let again = ws.engine()
        let log3 = EventLog(again.start())
        #expect(await log3.waitForFinished())
        #expect(try await cut(again))
        // Brought back, it is read again.
        try await again.setAgent(.claudeCode, enabled: true)
        #expect(try await again.rawTotals().responses == 1)
        again.stop()
    }

    @Test func anEraseThatCannotStartErasesNothingAndSaysSo() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/a.jsonl", [answerLine("a1")])
        let engine = ws.engine()
        engine.setClock { december(1) }
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.backUpToday() != nil)
        // The database's folder cannot be written (a full disk would do the same): no marker.
        let folder = ws.database.deletingLastPathComponent()
        chmod(folder.path, 0o555)
        await #expect(throws: DataControlError.eraseNotStarted) { try await engine.eraseEverything() }
        chmod(folder.path, 0o755)
        #expect(engine.unfinishedErase().isEmpty)
        #expect(engine.backups().count == 1)
        let log2 = EventLog(engine.start())
        #expect(await log2.waitForFinished())
        #expect(try await engine.rawTotals().responses == 1)
        engine.stop()
    }

    @Test func aFileThatCannotBeDeletedIsNamedUntilItGoes() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/a.jsonl", [answerLine("a1")])
        let engine = ws.engine()
        engine.setClock { december(1) }
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let copy = try #require(try await engine.backUpToday())
        // The backups' folder cannot be written: its copy cannot be deleted.
        chmod(ws.backups.path, 0o555)
        do {
            try await engine.eraseEverything()
            Issue.record("the erase should say what it could not delete")
        } catch DataControlError.eraseIncomplete(let left) {
            #expect(left.contains(copy.path))
        }
        // Each opening tries again, and the file stays named while it is there.
        #expect(engine.unfinishedErase().contains(copy.path))
        await #expect(throws: DataControlError.self) { try await engine.agents() }
        #expect(engine.unfinishedErase().contains(copy.path))
        // Unblocked: the next opening finishes, and nothing is named any more.
        chmod(ws.backups.path, 0o755)
        _ = try await engine.agents()
        #expect(engine.unfinishedErase().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        engine.stop()
    }

    @Test func anEraseCutByACrashIsFinishedEvenWithoutAnyLog() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/a.jsonl", [answerLine("a1")])
        let engine = ws.engine()
        engine.setClock { december(1) }
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        #expect(try await engine.backUpToday() != nil)
        await engine.close()
        try Erase.begin(ws.database, alsoFiles: [])
        // The journals gone too: the next launch finds no log at all.
        try FileManager.default.removeItem(at: ws.logs)
        let again = ws.engine()
        let log2 = EventLog(again.start())
        #expect(await log2.wait(seconds: 30) { $0.contains { if case .noLogs = $0 { true } else { false } } })
        // The run finished the erase by itself: the pages, asked again, read an empty database.
        #expect(!FileManager.default.fileExists(atPath: ws.database.path + ".erasing"))
        #expect(again.backups().isEmpty)
        #expect(try await again.dailyUsage().isEmpty)
        again.stop()
    }

    @Test func theAgentsAreKnownBeforeTheFirstRead() async throws {
        let ws = try Workspace(copyFixtures: false)
        let logs = ws.logs
        let engine = LogEngine(databaseURL: ws.database) { [ClaudeCodeReader(roots: [logs])] }
        // Never started: the settings may open before the first read has begun.
        let agents = try await engine.agents()
        #expect(agents.contains { $0.info.id == .claudeCode })
        engine.stop()
    }

    // MARK: Changer de dossier

    @Test func choosingAnotherFolderCountsNothingTwiceAndLosesNothing() async throws {
        let ws = try Workspace()
        let codex = ws.root.appendingPathComponent("codex", isDirectory: true)
        try FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        let box = Box()
        let engine = LogEngine.fixed(claudeLogs: ws.logs, codexHome: codex, databaseURL: ws.database, timeZone: paris,
                                     chosen: { id in id == .claudeCode ? box.value : nil })
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let found = try await engine.rawTotals()

        // The same journals in another folder (a copy of `~/.claude`): nothing counts twice.
        let copy = ws.root.appendingPathComponent("other-claude", isDirectory: true)
        try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: ws.logs, to: copy.appendingPathComponent("projects"))
        #expect(AgentFolders.roots(for: .claudeCode, chosen: copy) == [copy.appending(path: "projects", directoryHint: .isDirectory)])
        box.value = copy
        let log2 = EventLog(engine.start())
        #expect(await log2.waitForFinished())
        #expect(try await engine.rawTotals().responses == found.responses)
        #expect(try await engine.rawTotals().tokens == found.tokens)

        // An empty folder: the history stays.
        let empty = ws.root.appendingPathComponent("empty", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        box.value = empty
        // No log at all for any agent: the engine says so (`.noLogs`), and the history stays.
        let log3 = EventLog(engine.start())
        #expect(await log3.wait(seconds: 30) { $0.contains { if case .noLogs = $0 { return true } else { return false } } })
        #expect(try await engine.rawTotals().responses == found.responses)

        // Back to the folders found: the same totals again.
        box.value = nil
        let log4 = EventLog(engine.start())
        #expect(await log4.waitForFinished())
        #expect(try await engine.rawTotals().responses == found.responses)
        #expect(try await engine.rawTotals().tokens == found.tokens)
        engine.stop()
    }

    @Test func aChosenFolderGivesTheFoldersEachAgentReads() throws {
        let ws = try Workspace(copyFixtures: false)
        let fm = FileManager.default
        let bare = ws.root.appendingPathComponent("bare", isDirectory: true)
        try fm.createDirectory(at: bare, withIntermediateDirectories: true)
        #expect(AgentFolders.roots(for: .claudeCode, chosen: bare).map(\.path) == [bare.path])
        #expect(AgentFolders.roots(for: .codex, chosen: bare).map(\.path) == [bare.path])
        let home = ws.root.appendingPathComponent("codex-home", isDirectory: true)
        try fm.createDirectory(at: home.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        #expect(AgentFolders.roots(for: .codex, chosen: home).map(\.lastPathComponent) == ["sessions", "archived_sessions"])
    }

    // MARK: Mode discret: numbers by first use, the same whatever the period

    @Test func projectNumbersFollowFirstUseAndNeverChange() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = paris
        func day(_ s: String) -> DayKey {
            let p = s.split(separator: "-").map { Int($0)! }
            return DayKey(year: p[0], month: p[1], day: p[2])
        }
        func session(_ project: String, _ first: String) -> SessionSpan {
            let date = ISO8601DateFormatter().date(from: first)!
            return SessionSpan(project: project, first: date, last: date,
                               firstDay: DayKey(date, calendar: calendar), lastDay: DayKey(date, calendar: calendar))
        }
        func row(_ project: String, _ d: String) -> UsageRow {
            UsageRow(day: day(d), project: project, model: "claude-opus-5-5", responses: 1, tokens: TokenCounts(),
                     cost: 1, unknownPriceResponses: 0)
        }
        // The oldest comes after the other by name: only the first use can put it first.
        let older = "/Users/demo/Documents/Claude_Code/Newsletter"
        let newer = "/Users/demo/Documents/Claude_Code/Agenda"
        let snapshot = UsageSnapshot(rows: [row(newer, "2026-11-30"), row(older, "2026-10-01")],
                                     sessions: [session(newer, "2026-11-30T10:00:00Z"), session(older, "2026-10-01T10:00:00Z")])
        var numbers = ProjectNumbers()
        numbers.extend(with: snapshot)
        #expect(numbers.number(of: older) == 1)
        #expect(numbers.number(of: newer) == 2)
        // A project seen later takes the next number, even an older one; the others keep theirs.
        let later = "/Users/demo/Documents/Clients/api"
        var grown = snapshot
        grown.rows.append(row(later, "2026-09-01"))
        grown.sessions.append(session(later, "2026-09-01T10:00:00Z"))
        numbers.extend(with: grown)
        #expect(numbers.number(of: older) == 1 && numbers.number(of: newer) == 2 && numbers.number(of: later) == 3)

        // The report names each project by its number, the same in every period, in both languages.
        for lang in [Langs.fr, Langs.enUS] {
            let report = UsageReport(snapshot: grown, today: day("2026-12-01"), home: "/Users/demo", lang: lang, numbers: numbers)
            for period in Period.allCases {
                for p in report.projects(period) {
                    let n = try #require(p.number)
                    #expect(n == numbers.number(of: p.path ?? ""))
                    #expect(p.name.contains("\(n)"))
                    #expect(p.parent == nil)
                    for word in ["Agenda", "Newsletter", "api", "Clients", "demo", "Users"] { #expect(!p.name.contains(word)) }
                    #expect(p.shownPath == nil)
                }
            }
        }
    }
}

/// A value a closure reads while the test changes it.
private final class Box: Sendable {
    let mutex = Mutex<URL?>(nil)
    var value: URL? {
        get { mutex.withLock { $0 } }
        set { mutex.withLock { $0 = newValue } }
    }
}
