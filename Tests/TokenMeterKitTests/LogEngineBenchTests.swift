import Darwin
import Foundation
import Testing
@testable import TokenMeterKit

/// First read, second start and totals on the real journals. Read only:
/// the journals are opened for reading, the database is in /tmp, nothing
/// from the conversations is printed (counts, sizes and timings only).
/// Runs only with TOKENMETER_BENCH=1.
@Test(.enabled(if: ProcessInfo.processInfo.environment["TOKENMETER_BENCH"] == "1"))
func readTheRealJournals() async throws {
    let logs = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    let dir = URL(fileURLWithPath: "/tmp/tokenmeter-bench-\(getpid())")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let database = dir.appendingPathComponent("TokenMeter.sqlite")

    let before = fileFingerprints(logs)
    let clock = ContinuousClock()
    func seconds(_ d: Duration) -> String { String(format: "%.2f s", Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18) }
    func peakMemoryMB() -> Int { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Int(u.ru_maxrss) / 1_048_576 }

    let engine = LogEngine(logsFolder: logs, databaseURL: database)
    let start = clock.now
    let log = EventLog(engine.start())
    #expect(await log.waitForFinished(seconds: 900))
    let firstRead = clock.now - start
    let finished = try #require(log.finished)
    let t = clock.now
    let days = try await engine.dailyUsage()
    let ask = clock.now - t
    let askAgain = clock.now
    _ = try await engine.dailyUsage()
    let askCached = clock.now - askAgain
    let raw = try await engine.rawTotals()
    let journals = try await engine.writer.scalar("SELECT COUNT(*) FROM journals")
    let bytes = engine.bytesRead
    let dbSize = await engine.writer.fileSizeOnDisk()
    let unknown = days.values.reduce(0) { $0 + $1.unknownPriceResponses }
    let models = try await engine.writer.scalar("SELECT COUNT(DISTINCT model) FROM responses")
    // M2: the snapshot, then what the pages compute from it (counts and timings only).
    let t3 = clock.now
    let snapshot = try await engine.usageSnapshot()
    let snapshotFirst = clock.now - t3
    let t4 = clock.now
    _ = try await engine.usageSnapshot()
    let snapshotCached = clock.now - t4
    let t5 = clock.now
    let report = UsageReport(snapshot: snapshot, today: DayKey(.now), lang: Langs.fr)
    let overview = report.overview(last24h: try await engine.totals(since: Date.now.addingTimeInterval(-86_400)))
    let projects = report.projects(.all), modelRows = report.models(.all), weekly = report.modelSeries(.months12)
    let pages = clock.now - t5
    let t6 = clock.now
    for p in projects.prefix(10) { _ = report.series(project: p.id, period: .all); _ = report.models(project: p.id, period: .all) }
    let details = clock.now - t6
    for period in Period.allCases {
        let priced = report.models(period).filter { $0.cost > 0 }
        print("BENCH models \(period.title): \(priced.map { "\($0.name) \(Formats.percent($0.share ?? 0))" }.joined(separator: ", "))")
    }
    let memoryAfterFirst = peakMemoryMB()
    engine.stop()
    try await Task.sleep(for: .milliseconds(300))

    // Models without a price (names of models only).
    let unknownModels = Set(try await engine.writer.allResponses().map(\.model)).filter { PriceTable.standard.price(for: $0, longPrompt: false) == nil }

    let second = LogEngine(logsFolder: logs, databaseURL: database)
    let s2 = clock.now
    let log2 = EventLog(second.start())
    #expect(await log2.waitForFinished(seconds: 120))
    let secondStart = clock.now - s2
    let t2 = clock.now
    _ = try await second.dailyUsage()
    let ask2 = clock.now - t2
    second.stop()

    // Claude Code keeps writing to the journals of running sessions while the
    // bench runs: those may have grown. Nothing may have shrunk or vanished,
    // and every other file must be byte for byte as before (size and date).
    let after = fileFingerprints(logs)
    let differing = before.filter { $0.key.hasSuffix(".jsonl") && after[$0.key] != $0.value }
    let shrunk = differing.filter { key, old in
        guard let new = after[key], let a = Int(old.split(separator: "|")[0]), let b = Int(new.split(separator: "|")[0]) else { return true }
        return b < a
    }
    print("""
    BENCH journals=\(journals) sessions=\(finished.sessions) unreadable=\(finished.unreadable.count) \
    responses=\(raw.responses) unknownPrice=\(unknown) models=\(models) unknownModels=\(unknownModels.sorted())
    BENCH first read \(seconds(firstRead)) (\(bytes / 1_000_000) MB parsed), reading events \(log.readingCount), \
    db \(dbSize / 1_000_000) MB, peak memory \(memoryAfterFirst) MB (whole test process)
    BENCH dailyUsage first \(seconds(ask)) cached \(seconds(askCached)); second start \(seconds(secondStart)) \
    (reading events \(log2.readingCount), bytes parsed \(second.bytesRead)), dailyUsage after second start \(seconds(ask2)), days \(days.count)
    BENCH usageSnapshot first \(seconds(snapshotFirst)) cached \(seconds(snapshotCached)), rows \(snapshot.rows.count), \
    sessions \(snapshot.sessions.count); report + overview + projects + models + weekly bars \(seconds(pages)) \
    (\(projects.count) projects, \(modelRows.count) models, \(weekly.count) bars, top 3 \(overview.topProjects.count)); \
    10 project details \(seconds(details))
    BENCH \(before.count) files compared before and after, \(differing.count) differ (sessions running right now append to their journals), \
    files that shrank or disappeared: \(shrunk.count)
    """)
    #expect(shrunk.isEmpty)
    #expect(log2.readingCount == 0)
}

/// Reads the real journals, in every folder the app would read, into the
/// database at `TOKENMETER_REAL_STORE` (in /tmp only), for a comparison with
/// another tool's totals. Read only; prints counts only.
@Test(.enabled(if: ProcessInfo.processInfo.environment["TOKENMETER_REAL_STORE"] != nil))
func storeTheRealJournals() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["TOKENMETER_REAL_STORE"])
    try #require(path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/"), "TOKENMETER_REAL_STORE must be in /tmp")
    for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) }
    let engine = LogEngine.standard(databaseURL: URL(fileURLWithPath: path))
    let log = EventLog(engine.start())
    #expect(await log.waitForFinished(seconds: 900))
    let folders = engine.readers.flatMap(\.roots).map { FileManager.default.fileExists(atPath: $0.path) ? "found" : "absent" }
    let agents = try await engine.agents()
    engine.stop()
    try await Task.sleep(for: .milliseconds(300))
    print("REAL folders \(folders), responses \(agents.map(\.responses)), unrecognized \(agents.map(\.unrecognizedLines)), unreadable \(log.finished?.unreadable.count ?? -1)")
}
