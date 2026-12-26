import Foundation
import Testing
@testable import TokenMeterKit

private func day(_ text: String) -> DayKey {
    let p = text.split(separator: "-").map { Int($0)! }
    return DayKey(year: p[0], month: p[1], day: p[2])
}

private func row(_ d: String, _ project: String?, _ model: String = "claude-opus-5-5", responses: Int = 1,
                 tokens: Int = 100, cost: Double = 1, unknown: Int = 0) -> UsageRow {
    UsageRow(day: day(d), project: project, model: model, responses: responses,
             tokens: TokenCounts(input: tokens), cost: cost, unknownPriceResponses: unknown)
}

private func span(_ project: String?, _ first: String, _ last: String) -> SessionSpan {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    return SessionSpan(project: project, first: day(first).date(calendar: calendar), last: day(last).date(calendar: calendar),
                       firstDay: day(first), lastDay: day(last))
}

@Suite struct UsageReportTests {
    // MARK: Days and periods (S-015)

    @Test func civilDayMath() {
        #expect(day("2026-12-01").weekday == 2)             // a Tuesday
        #expect(day("2026-12-01").weekStart == day("2026-11-30"))
        #expect(day("2026-11-30").weekStart == day("2026-11-30"))
        #expect(day("2026-12-06").weekStart == day("2026-11-30"))   // Sunday belongs to the week before
        #expect(day("2026-12-01").monthStart == day("2026-12-01"))
        #expect(day("2026-03-29").adding(days: 1) == day("2026-03-30"))   // clock change in Paris
        #expect(day("2026-10-25").adding(days: -1) == day("2026-10-24"))
        #expect(day("2026-01-01").adding(days: -1) == day("2025-12-31"))
        #expect(day("2025-12-02").days(to: day("2026-12-01")) == 364)
    }

    @Test func periodsEndTodayAndCountToday() {
        let today = day("2026-12-01")
        #expect(Period.days7.firstDay(today: today) == day("2026-11-25"))
        #expect(Period.days30.firstDay(today: today) == day("2026-11-02"))
        #expect(Period.months12.firstDay(today: today) == day("2025-12-02"))
        #expect(Period.all.firstDay(today: today) == nil)
        #expect(Period.standard == .days30)
        #expect(Period.allCases.map(\.title) == ["7 jours", "30 jours", "12 mois", "Tout"])
        #expect(Period.days30.bucket == .day && Period.months12.bucket == .week)
    }

    @Test func periodTotalsSkipDaysBeforeTheFirstAndAfterToday() {
        let snapshot = UsageSnapshot(rows: [
            row("2026-11-24", "/p/a", cost: 100),   // the day before « 7 jours »
            row("2026-11-25", "/p/a", cost: 2),
            row("2026-12-01", "/p/a", cost: 3),
            row("2026-12-02", "/p/a", cost: 50),    // after today: never counted
        ], sessions: [])
        let report = UsageReport(snapshot: snapshot, today: day("2026-12-01"), home: "/home")
        #expect(report.totals(.days7).cost == 5)
        #expect(report.totals(.days30).cost == 105)
        #expect(report.totals(.all).cost == 105)
        #expect(report.firstDay(of: .all) == day("2026-11-24"))
    }

    // MARK: Vue d'ensemble (S-011)

    @Test func overviewRollingPeriods() {
        // Rolling: 7 days from 25 November, 30 days from 2 November, whatever the weekday or the month.
        let snapshot = UsageSnapshot(rows: [
            row("2026-11-01", "/p/z", cost: 100),                     // 31 days ago: out of both
            row("2026-11-02", "/p/a", cost: 10),                      // first day of the 30
            row("2026-11-24", "/p/b", cost: 20),                      // the day before the 7
            row("2026-11-25", "/p/a", cost: 2),                       // first day of the 7
            row("2026-11-30", "/p/b", "claude-nova-1", cost: 0, unknown: 4),
            row("2026-12-01", "/p/a", responses: 3, tokens: 30, cost: 1),
            row("2026-12-01", "/p/c", cost: 0.5),
            row("2026-12-01", "/p/d", cost: 0.25),
        ], sessions: [])
        let last24h = Totals(responses: 3, tokens: TokenCounts(input: 30), cost: 1)
        let o = UsageReport(snapshot: snapshot, today: day("2026-12-01"), home: "/home").overview(last24h: last24h)
        #expect(o.last24h == last24h)
        #expect(o.last7Days.cost == 3.75 && o.last7Days.responses == 7)
        #expect(o.last30Days.cost == 33.75)
        #expect(o.topProjects.map(\.name) == ["b", "a", "c", "d"])
        #expect(o.unknownPriceResponses == 4)
    }

    @Test func last24HoursToTheSecond() async throws {
        let ws = try Workspace(copyFixtures: false)
        let lines = [
            TestLines.assistant(id: "m1", request: "r1", timestamp: "2026-11-30T16:59:59.000Z"),   // 24 h + 1 s before
            TestLines.assistant(id: "m2", request: "r2", timestamp: "2026-11-30T17:00:00.000Z"),   // exactly 24 h before
            TestLines.assistant(id: "m3", request: "r3", timestamp: "2026-12-01T16:30:00.000Z"),
            TestLines.assistant(id: "m4", request: "r4", model: "claude-nova-1", timestamp: "2026-12-01T16:45:00.000Z"),
        ]
        try ws.write("-Users-demo-proj/s1.jsonl", lines)
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let now = ISO8601DateFormatter().date(from: "2026-12-01T17:00:00Z")!
        let totals = try await engine.totals(since: now.addingTimeInterval(-24 * 3600))
        #expect(totals.responses == 3)
        #expect(totals.unknownPriceResponses == 1)
        #expect(abs(totals.cost - 2 * (10 * 4 + 20 * 20) / 1_000_000) < 1e-12)
        #expect(totals.tokens.total == 3 * 30)
        engine.stop()
    }

    // MARK: Projets (S-012, S-013)

    @Test func projectsSortedByCostWithSessionsAndDates() {
        let snapshot = UsageSnapshot(rows: [
            row("2026-11-01", "/Users/demo/Projets/api", cost: 1),
            row("2026-11-20", "/Users/demo/Projets/api", cost: 2),
            row("2026-11-21", "/Users/demo/Documents/Clients/api", cost: 10),
            row("2026-11-21", "/Users/demo/Site", cost: 0.5),
            row("2026-11-21", nil, cost: 0.1),
        ], sessions: [
            span("/Users/demo/Projets/api", "2026-10-30", "2026-11-01"),   // ends before « 30 jours »
            span("/Users/demo/Projets/api", "2026-11-19", "2026-11-20"),
            span("/Users/demo/Documents/Clients/api", "2026-11-21", "2026-11-21"),
            span("/Users/demo/Site", "2026-11-21", "2026-11-21"),
        ])
        let report = UsageReport(snapshot: snapshot, today: day("2026-12-01"), home: "/Users/demo")
        let projects = report.projects(.days30)
        #expect(projects.map(\.name) == ["api", "api", "Site", "Projet inconnu"])
        #expect(projects.map(\.parent) == ["~/Documents/Clients", "~/Projets", nil, nil])
        #expect(projects[1].cost == 2 && projects[1].sessions == 1)
        let all = report.projects(.all)
        let projets = try! #require(all.first { $0.path == "/Users/demo/Projets/api" })
        #expect(projets.cost == 3 && projets.sessions == 2)
        #expect(projets.firstUsed.map { DayKey($0, calendar: Self.paris) } == day("2026-10-30"))
        #expect(projets.lastUsed.map { DayKey($0, calendar: Self.paris) } == day("2026-11-20"))
        #expect(report.project("/Users/demo/Projets/api", period: .days7) == nil)
    }

    @Test func projectSeriesAndModelSplit() {
        let snapshot = UsageSnapshot(rows: [
            row("2026-11-30", "/p/a", "claude-opus-5-5", cost: 3),
            row("2026-11-30", "/p/a", "claude-haiku-5-5", cost: 1),
            row("2026-12-01", "/p/a", "claude-opus-5-5", cost: 2),
            row("2026-12-01", "/p/b", "claude-opus-5-5", cost: 50),
            row("2026-11-16", "/p/a", "claude-opus-5-5", cost: 7),
        ], sessions: [])
        let report = UsageReport(snapshot: snapshot, today: day("2026-12-01"), home: "/home")
        let daily = report.series(project: "/p/a", period: .days7)
        #expect(daily.map(\.start) == [day("2026-11-30"), day("2026-12-01")])
        #expect(daily.map(\.totals.cost) == [4, 2])
        let weekly = report.series(project: "/p/a", period: .months12)
        #expect(weekly.map(\.start) == [day("2026-11-16"), day("2026-11-30")])
        #expect(weekly.map(\.totals.cost) == [7, 6])
        let split = report.models(project: "/p/a", period: .days7)
        #expect(split.map(\.name) == ["Opus 5.5", "Haiku 5.5"])
        #expect(abs((split[0].share ?? 0) - 5.0 / 6) < 1e-12 && abs((split[1].share ?? 0) - 1.0 / 6) < 1e-12)
    }

    // MARK: Modèles (S-014)

    @Test func modelsWithUnknownPriceLastAndNoShare() {
        let snapshot = UsageSnapshot(rows: [
            row("2026-12-01", "/p/a", "claude-opus-5-5", tokens: 10, cost: 3),
            row("2026-12-01", "/p/a", "claude-nova-1", tokens: 1_000, cost: 0, unknown: 1),
            row("2026-12-01", "/p/a", "claude-sonnet-5-5", tokens: 10, cost: 1),
        ], sessions: [])
        let models = UsageReport(snapshot: snapshot, today: day("2026-12-01"), home: "/home").models(.days7)
        #expect(models.map(\.name) == ["Opus 5.5", "Sonnet 5.5", "Nova 1"])
        #expect(models.map(\.hasPrice) == [true, true, false])
        #expect(models.map(\.share) == [0.75, 0.25, nil])
    }

    @Test func modelNames() {
        #expect(ModelName.key("claude-haiku-4-5-20251001") == "claude-haiku-4-5")
        #expect(ModelName.key("claude-opus-5-5") == "claude-opus-5-5")
        #expect(ModelName.key("claude-nova-1") == "claude-nova-1")
        #expect(ModelName.display("claude-opus-5-5") == "Opus 5.5")
        #expect(ModelName.display("claude-haiku-4-5") == "Haiku 4.5")
        #expect(ModelName.display("claude-nova-1") == "Nova 1")
        #expect(ModelName.display("claude-opus") == "Opus")
        #expect(ModelName.display("claude-3-5-sonnet") == "claude-3-5-sonnet")
        #expect(ModelName.display("gpt-x") == "gpt-x")
        #expect(ModelName.family("claude-fable-5-2") == "fable")
        #expect(ModelName.family("claude-nova-1") == nil)
    }

    @Test func newFormats() {
        let n = "\u{00A0}"
        #expect(Formats.tokenCount(8_450) == "8\u{202F}450")
        #expect(Formats.tokenCount(12_345) == "12,3\(n)k")
        #expect(Formats.tokenCount(1_234_567) == "1,2\(n)M")
        #expect(Formats.tokenCount(1) == "1")
        #expect(Formats.percent(0.42) == "42\(n)%")
        #expect(Formats.percent(0.042) == "4,2\(n)%")
        #expect(Formats.percent(0.0003) == "<\(n)0,1\(n)%")
        #expect(Formats.percent(0) == "0\(n)%")
        #expect(Formats.percent(1) == "100\(n)%")
        #expect(Formats.shortDate(day("2026-12-01")) == "1er\(n)déc.\(n)2026")
        #expect(Formats.shortDate(day("2026-11-03")) == "3\(n)nov.\(n)2026")
        #expect(Formats.integer(1512) == "1\u{202F}512")
    }

    // MARK: The engine on the fake logs: per project and per model, as reference.json

    @Test func engineSnapshotMatchesReferenceProjectsAndModels() async throws {
        let ws = try Workspace()
        let ref = try Reference()
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let snapshot = try await engine.usageSnapshot()
        let report = UsageReport(snapshot: snapshot, today: day("2026-12-01"), home: "/Users/demo")

        // Everything: the same totals as the days of the map.
        let all = report.totals(.all)
        #expect(all.responses == ref.int("responses"))
        #expect(all.unknownPriceResponses == ref.int("unknownPriceResponses"))
        #expect(abs(all.cost - ref.knownCost) < 1e-5)

        // Per project (reference.json groups on the full path).
        let projects = report.projects(.all)
        #expect(projects.count == ref.projects.count)
        for p in projects {
            let expected = try #require(ref.projects[p.path ?? ""], "unexpected project \(p.id)")
            #expect(p.responses == (expected["responses"] as? NSNumber)?.intValue, "\(p.name)")
            #expect(p.tokenTotal == (expected["tokens"] as? NSNumber)?.intValue, "\(p.name)")
            #expect(abs(p.cost - ((expected["cost"] as? NSNumber)?.doubleValue ?? -1)) < 1e-5, "\(p.name)")
            #expect(p.totals.unknownPriceResponses == (expected["unknownPriceResponses"] as? NSNumber)?.intValue, "\(p.name)")
        }
        #expect(projects.filter { $0.name == "api" }.compactMap(\.parent).sorted() == ["~/Documents/Clients", "~/Projets"])
        #expect(projects.reduce(0) { $0 + $1.sessions } <= ref.int("sessions"))

        // Per model: reference.json keeps dated ids apart, the page folds them into their model.
        var expectedModels: [String: (responses: Int, tokens: Int, cost: Double)] = [:]
        for (id, value) in ref.json["models"] as? [String: [String: Any]] ?? [:] {
            let key = ModelName.key(id)
            var sums = expectedModels[key] ?? (0, 0, 0)
            sums.responses += (value["responses"] as? NSNumber)?.intValue ?? 0
            sums.tokens += (value["tokens"] as? NSNumber)?.intValue ?? 0
            sums.cost += (value["cost"] as? NSNumber)?.doubleValue ?? 0
            expectedModels[key] = sums
        }
        let models = report.models(.all)
        #expect(Set(models.map(\.id)) == Set(expectedModels.keys))
        for m in models {
            let expected = try #require(expectedModels[m.id])
            #expect(m.totals.responses == expected.responses, "\(m.id)")
            #expect(m.tokenTotal == expected.tokens, "\(m.id)")
            #expect(abs(m.cost - expected.cost) < 1e-5, "\(m.id)")
        }
        #expect(models.last?.id == "claude-nova-1" && models.last?.hasPrice == false)
        let shares = models.compactMap(\.share).reduce(0, +)
        #expect(abs(shares - 1) < 1e-9)

        // Periods: the sum of reference.json's days in the range.
        let today = day("2026-12-01")
        for period in [Period.days7, .days30, .months12] {
            let first = try #require(period.firstDay(today: today))
            var responses = 0, cost = 0.0
            for (key, value) in ref.days where key >= first.description && key <= today.description {
                responses += (value["responses"] as? NSNumber)?.intValue ?? 0
                cost += (value["cost"] as? NSNumber)?.doubleValue ?? 0
            }
            let totals = report.totals(period)
            #expect(totals.responses == responses, "\(period)")
            #expect(abs(totals.cost - cost) < 1e-5, "\(period)")
            #expect(report.projects(period).reduce(0) { $0 + $1.responses } == responses, "\(period)")
            #expect(report.models(period).reduce(0) { $0 + $1.totals.responses } == responses, "\(period)")
            #expect(report.modelSeries(period).reduce(0) { $0 + $1.totals.responses } == responses, "\(period)")
        }
        engine.stop()
    }

    static let paris: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()
}
