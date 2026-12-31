import Darwin
import Foundation
import Testing
@testable import TokenMeterKit

/// Ticket 08: what the pages cost on a copy of the real database, before and
/// after the filter by agent. TOKENMETER_REAL_COPY names the copy (in /tmp
/// only); the real journals of every agent are read on top of it (read only),
/// as the app does at launch. Prints counts and timings only.
@Test(.enabled(if: ProcessInfo.processInfo.environment["TOKENMETER_REAL_COPY"] != nil))
func pagesOnACopyOfTheRealDatabase() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["TOKENMETER_REAL_COPY"])
    try #require(path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/"), "TOKENMETER_REAL_COPY must be in /tmp")
    let clock = ContinuousClock()
    func ms(_ d: Duration) -> String { String(format: "%.0f ms", (Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18) * 1000) }
    func best(_ times: Int = 5, _ work: () -> Void) -> Duration {
        var fastest = Duration.seconds(1000)
        for _ in 0..<times { let t = clock.now; work(); fastest = min(fastest, clock.now - t) }
        return fastest
    }
    let engine = LogEngine.standard(databaseURL: URL(fileURLWithPath: path))
    let start = clock.now
    let log = EventLog(engine.start())
    #expect(await log.waitForFinished(seconds: 900))
    let read = clock.now - start
    let t = clock.now
    let snapshot = try await engine.usageSnapshot()
    let snap = clock.now - t
    let today = DayKey(.now)
    var report = UsageReport(snapshot: snapshot, today: today, lang: Langs.fr)
    let build = best { report = UsageReport(snapshot: snapshot, today: today, lang: Langs.fr) }
    let pagesTime = best { benchPages(report) }
    let agents = try await engine.agents()
    print("BENCH08 rows \(snapshot.rows.count), sessions \(snapshot.sessions.count), responses \(snapshot.rows.reduce(0) { $0 + $1.responses })")
    print("BENCH08 read on top of the copy \(ms(read)), snapshot \(ms(snap)), report \(ms(build)), every page and period \(ms(pagesTime))")
    for a in agents {
        print("BENCH08 agent \(a.info.id): enabled \(a.enabled), responses \(a.responses), sessions \(a.sessions), incomplete \(a.incompleteSessions), unrecognized \(a.unrecognizedLines)")
    }
    // Ticket 12: « D'où vient ce chiffre ? », from the smallest amount to every response.
    for span in [AmountScope.Span.day(today), .period(.days30, today: today), .period(.months12, today: today), .period(.all, today: today)] {
        let t = clock.now
        let origin = try await engine.origin(of: AmountScope(span))
        print("BENCH12 origin of \(origin.totals.responses) responses, \(origin.lines.count) prices: \(ms(clock.now - t))")
        if case .period(.all, _) = span { #expect(abs(origin.totals.cost - report.totals(.all).cost) < 1e-6) }
    }
    extra(engine: engine, report: report, agents: agents, best: best, ms: ms)
    engine.stop()
    try await Task.sleep(for: .milliseconds(300))
}


/// Ticket 08 on top: the Agents page, the share of each agent, and a change
/// of filter (one agent's report, then every page again).
func extra(engine: LogEngine, report: UsageReport, agents: [AgentStatus], best: (Int, () -> Void) -> Duration,
           ms: (Duration) -> String) {
    let page = best(5) { for p in Period.allCases { _ = report.agents(p, statuses: agents) }; _ = report.agentShares(from: Period.days30.firstDay(today: report.today)) }
    var switches: [String] = []
    for id in report.snapshot.agentsWithResponses {
        let t = best(5) { benchPages(report.only(id)) }
        switches.append("\(id) \(ms(t))")
    }
    print("BENCH08 Agents page every period + share \(ms(page)); filter on one agent, every page and period: \(switches.joined(separator: ", "))")
    for line in report.agents(.all, statuses: agents) {
        print("BENCH08 line \(line.id): responses \(line.totals.responses), sessions \(line.sessions)/\(line.allSessions), incomplete \(line.incompleteSessions), precision \(line.precision), verified \(line.verified), figuresUnknown \(line.figuresUnknown), lastDay \(line.lastDay?.description ?? "none"), share \(line.share.map { String(format: "%.3f", $0) } ?? "none")")
    }
}

/// Every page and every period, as the app builds them after a load.
func benchPages(_ r: UsageReport) {
    _ = r.overview(last24h: Totals())
    for period in Period.allCases {
        _ = r.projects(period); _ = r.models(period); _ = r.modelSeries(period)
        _ = r.hours(period); _ = r.weekdays(period); _ = r.totals(period)
    }
    _ = r.streaks
}
