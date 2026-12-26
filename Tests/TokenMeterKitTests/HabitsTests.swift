import Foundation
import Testing
@testable import TokenMeterKit

private func day(_ text: String) -> DayKey {
    let p = text.split(separator: "-").map { Int($0)! }
    return DayKey(year: p[0], month: p[1], day: p[2])
}

private func row(_ d: String, _ project: String? = "/p/a", _ model: String = "claude-opus-5-5", responses: Int = 1,
                 tokens: Int = 100, cost: Double = 1, unknown: Int = 0) -> UsageRow {
    UsageRow(day: day(d), project: project, model: model, responses: responses,
             tokens: TokenCounts(input: tokens), cost: cost, unknownPriceResponses: unknown)
}

private let paris = TimeZone(identifier: "Europe/Paris")!

private func instant(_ text: String) -> Date {
    ISO8601DateFormatter().date(from: text)!
}

private func hourRow(_ d: String, _ hour: Int, responses: Int = 1, cost: Double = 1, tokens: Int = 100,
                     first: String, last: String? = nil) -> HourRow {
    HourRow(day: day(d), hour: hour, totals: Totals(responses: responses, tokens: TokenCounts(input: tokens), cost: cost),
            first: instant(first), last: instant(last ?? first))
}

@Suite struct HabitsTests {
    // MARK: S-018 Streaks

    @Test func aDayWithoutResponseBreaksTheStreak() {
        let today = day("2026-12-01")
        let active = ["2026-11-27", "2026-11-28", "2026-11-30", "2026-12-01"].map(day)
        let streaks = Streaks(activeDays: active, today: today)
        #expect(streaks.current == 2)
        #expect(streaks.longest == Streak(first: day("2026-11-30"), last: day("2026-12-01"), length: 2))
    }

    @Test func todayWithoutResponseYetDoesNotBreakTheStreak() {
        let today = day("2026-12-01")
        let active = ["2026-11-28", "2026-11-29", "2026-11-30"].map(day)
        #expect(Streaks(activeDays: active, today: today).current == 3)
        // The day after, with nothing yesterday nor today: it is over.
        #expect(Streaks(activeDays: active, today: day("2026-12-02")).current == 0)
    }

    @Test func noResponseAtAll() {
        let streaks = Streaks(activeDays: [DayKey](), today: day("2026-12-01"))
        #expect(streaks.current == 0 && streaks.longest == nil)
        #expect(HabitText.current(streaks) == "Série en cours\u{00A0}: aucune")
        #expect(HabitText.longest(streaks) == nil)
    }

    @Test func theLongestStreakCrossesMonthsYearsAndClockChanges() {
        var active: [DayKey] = []
        var d = day("2025-12-20")
        while d <= day("2026-01-05") { active.append(d); d = d.adding(days: 1) }   // 17 days over the new year
        d = day("2026-03-25")
        while d <= day("2026-04-02") { active.append(d); d = d.adding(days: 1) }   // 9 days over the clock change
        let streaks = Streaks(activeDays: active, today: day("2026-12-01"))
        #expect(streaks.longest == Streak(first: day("2025-12-20"), last: day("2026-01-05"), length: 17))
        #expect(streaks.current == 0)
        #expect(HabitText.longest(streaks) == "Plus longue série\u{00A0}: \(HabitText.days(17)), du 20 décembre 2025 au 5 janvier 2026")
    }

    @Test func twoLongestStreaksOfTheSameLengthGiveTheMostRecent() {
        let active = ["2026-10-01", "2026-10-02", "2026-11-10", "2026-11-11"].map(day)
        let streaks = Streaks(activeDays: active, today: day("2026-12-01"))
        #expect(streaks.longest?.first == day("2026-11-10"))
    }

    @Test func daysAfterTodayAreLeftOut() {
        let active = ["2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03"].map(day)
        let streaks = Streaks(activeDays: active, today: day("2026-12-01"))
        #expect(streaks.current == 2 && streaks.longest?.length == 2)
    }

    @Test func streakWords() {
        #expect(HabitText.current(Streaks(current: 12, longest: nil)) == "Série en cours\u{00A0}: 12\u{00A0}jours")
        #expect(HabitText.current(Streaks(current: 1, longest: nil)) == "Série en cours\u{00A0}: 1\u{00A0}jour")
        #expect(HabitText.range(day("2026-09-02"), day("2026-10-02")) == "du 2 septembre au 2 octobre 2026")
        #expect(HabitText.range(day("2026-09-01"), day("2026-09-14")) == "du 1er au 14 septembre 2026")
        #expect(HabitText.range(day("2026-09-02"), day("2026-09-02")) == "le 2 septembre 2026")
        let one = Streaks(current: 0, longest: Streak(first: day("2026-10-01"), last: day("2026-10-01"), length: 1))
        #expect(HabitText.longest(one) == "Plus longue série\u{00A0}: 1\u{00A0}jour, le 1er octobre 2026")
    }

    // MARK: S-016 Hours

    @Test func hoursAddUpOverThePeriodAndSkipOtherDays() {
        let snapshot = UsageSnapshot(rows: [], sessions: [], hours: [
            hourRow("2026-11-01", 9, cost: 100, first: "2026-11-01T08:10:00Z"),   // before « 30 jours »
            hourRow("2026-11-02", 9, cost: 2, first: "2026-11-02T08:10:00Z"),
            hourRow("2026-12-01", 9, cost: 3, first: "2026-12-01T08:10:00Z"),
            hourRow("2026-12-01", 23, responses: 4, cost: 5, first: "2026-12-01T22:10:00Z"),
            hourRow("2026-12-02", 23, cost: 50, first: "2026-12-02T22:10:00Z"),   // after today
        ])
        let report = UsageReport(snapshot: snapshot, today: day("2026-12-01"))
        let hours = report.hours(.days30)
        #expect(hours.count == 24 && hours.map(\.hour) == Array(0..<24))
        #expect(hours[9].totals.cost == 5 && hours[23].totals.cost == 5 && hours[23].totals.responses == 4)
        #expect(hours.filter { $0.hour != 9 && $0.hour != 23 }.allSatisfy { $0.totals.responses == 0 })
        #expect(report.hours(.all)[9].totals.cost == 105)
        #expect(report.hours(.days7)[9].totals.cost == 3)
    }

    @Test func hourWords() {
        let usage = HourUsage(hour: 14, totals: Totals(responses: 84, tokens: TokenCounts(input: 12_345), cost: 12.4))
        #expect(HabitText.hour(usage, .dollars) == "\(Formats.dollars(12.4)) de 14\u{00A0}h à 15\u{00A0}h")
        #expect(HabitText.hour(usage, .tokens) == "\(Formats.tokens(12_345)) de 14\u{00A0}h à 15\u{00A0}h")
        #expect(HabitText.hour(usage, .responses) == "\(Formats.responses(84)) de 14\u{00A0}h à 15\u{00A0}h")
        #expect(HabitText.hour(HourUsage(hour: 23, totals: Totals()), .dollars) == "Aucune réponse de 23\u{00A0}h à minuit")
        let unknown = HourUsage(hour: 3, totals: Totals(responses: 2, unknownPriceResponses: 2))
        #expect(HabitText.hour(unknown, .dollars) == "Aucun coût connu de 3\u{00A0}h à 4\u{00A0}h")
        #expect(HabitText.hoursSubtitle(.dollars, .days30) == "Coût par heure, sur les 30 derniers jours")
    }

    /// The engine puts each response in the hour of the Mac's clock: 23 h 59
    /// in Paris is in the bar 23 h, and 0 h 30 in Paris (still the day
    /// before in UTC) in the bar 0 h of the Paris day.
    @Test(arguments: [
        ("Europe/Paris", "2026-11-30T22:59:30.000Z", "2026-11-30", 23),
        ("Europe/Paris", "2026-11-30T23:30:00.000Z", "2026-12-01", 0),
        ("America/New_York", "2026-12-01T04:59:30.000Z", "2026-11-30", 23),   // 23 h 59 in New York, the next day in UTC
        ("Asia/Kolkata", "2026-11-30T18:29:00.000Z", "2026-11-30", 23),       // half-hour offset
        ("Asia/Kathmandu", "2026-11-30T18:14:00.000Z", "2026-11-30", 23),     // quarter-hour offset
    ])
    func theEnginePutsAResponseInTheHourOfTheMacsClock(zone: String, timestamp: String, expectedDay: String, expectedHour: Int) async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("proj/s1.jsonl", [answerLine("a", timestamp: timestamp)])
        let engine = ws.engine(timeZone: zone)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let snapshot = try await engine.usageSnapshot()
        #expect(snapshot.hours.count == 1)
        #expect(snapshot.hours.first?.day == day(expectedDay))
        #expect(snapshot.hours.first?.hour == expectedHour)
        #expect(snapshot.hours.first?.first == instant(String(timestamp.prefix(19)) + "Z"))   // every timestamp here ends in .000
        engine.stop()
    }

    /// On the fake journals, in several time zones: the hours of each day add
    /// up to that day, and each hour equals a count made from the responses.
    @Test(arguments: ["Europe/Paris", "America/New_York", "Asia/Kolkata", "UTC"])
    func hoursOfTheFakeJournalsMatchTheResponses(zone: String) async throws {
        let ws = try Workspace()
        let engine = ws.engine(timeZone: zone)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let snapshot = try await engine.usageSnapshot()
        let days = try await engine.dailyUsage()

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        struct Key: Hashable { var day: DayKey; var hour: Int }
        var expected: [Key: (responses: Int, tokens: Int, cost: Double, first: Date, last: Date)] = [:]
        for r in Dedup.unique(try parseAllJournals(under: ws.logs)) {
            let key = Key(day: DayKey(r.timestamp, calendar: calendar), hour: calendar.component(.hour, from: r.timestamp))
            var e = expected[key] ?? (0, 0, 0, r.timestamp, r.timestamp)
            e.responses += 1
            e.tokens += r.tokens.total
            e.cost += PriceTable.standard.cost(of: r) ?? 0
            e.first = min(e.first, r.timestamp)
            e.last = max(e.last, r.timestamp)
            expected[key] = e
        }
        #expect(snapshot.hours.count == expected.count)
        for h in snapshot.hours {
            guard let e = expected[Key(day: h.day, hour: h.hour)] else {
                Issue.record("unexpected hour \(h.day) \(h.hour)")
                continue
            }
            #expect(h.totals.responses == e.responses && h.totals.tokens.total == e.tokens, "\(h.day) \(h.hour)")
            #expect(abs(h.totals.cost - e.cost) < 1e-6, "\(h.day) \(h.hour)")
            #expect(abs(h.first.timeIntervalSince(e.first)) < 0.001 && abs(h.last.timeIntervalSince(e.last)) < 0.001, "\(h.day) \(h.hour)")
        }
        var perDay: [DayKey: Int] = [:]
        for h in snapshot.hours { perDay[h.day, default: 0] += h.totals.responses }
        #expect(perDay == days.mapValues(\.responses))
        engine.stop()
    }

    // MARK: S-017 Days of the week

    @Test func weekdaysAverageOverActiveDays() {
        // 2026-11-30 and 2026-11-23 are Mondays; 2026-12-01 a Tuesday.
        let snapshot = UsageSnapshot(rows: [
            row("2026-11-23", cost: 10),
            row("2026-11-23", "/p/b", cost: 2),
            row("2026-11-30", cost: 6),
            row("2026-12-01", responses: 3, cost: 4),
            row("2026-11-02", cost: 1000),   // a Monday out of « 7 jours »
        ], sessions: [])
        let report = UsageReport(snapshot: snapshot, today: day("2026-12-01"))
        let week = report.weekdays(.days30)
        #expect(week.map(\.weekday) == Array(1...7))
        #expect(week[0].activeDays == 3 && week[0].totals.cost == 1018)
        #expect(abs(week[0].average(.dollars) - 1018.0 / 3) < 1e-9)
        #expect(week[1].activeDays == 1 && week[1].average(.responses) == 3)
        #expect(week[2].activeDays == 0 && week[2].average(.dollars) == 0)
        let days7 = report.weekdays(.days7)
        #expect(days7[0].activeDays == 1 && days7[0].average(.dollars) == 6)
    }

    @Test func weekdayWords() {
        let monday = WeekdayUsage(weekday: 1, totals: Totals(responses: 8, cost: 49.6), activeDays: 4)
        #expect(HabitText.weekday(monday, .dollars) == "En moyenne \(Formats.dollars(12.4)) le lundi, sur 4 lundis actifs")
        #expect(HabitText.weekday(monday, .responses) == "En moyenne \(Formats.responses(2)) le lundi, sur 4 lundis actifs")
        #expect(HabitText.weekday(WeekdayUsage(weekday: 7, totals: Totals(), activeDays: 0), .dollars) == "Aucun dimanche actif")
        let one = WeekdayUsage(weekday: 3, totals: Totals(responses: 1, cost: 2), activeDays: 1)
        #expect(HabitText.weekday(one, .dollars) == "En moyenne \(Formats.dollars(2)) le mercredi, sur 1 mercredi actif")
    }

    // MARK: S-019 The detail of a day

    @Test func theDetailOfADay() {
        let snapshot = UsageSnapshot(rows: [
            row("2026-11-30", "/p/a", "claude-opus-5-5", responses: 2, cost: 5),
            row("2026-11-30", "/p/b", "claude-opus-5-5", responses: 1, cost: 1),
            row("2026-11-30", "/p/b", "claude-sonnet-5-5", responses: 3, cost: 2),
            row("2026-11-30", "/p/b", "claude-nova-1", responses: 1, cost: 0, unknown: 1),
            row("2026-12-01", "/p/c", responses: 9, cost: 90),
        ], sessions: [], hours: [
            hourRow("2026-11-30", 9, first: "2026-11-30T08:05:10Z", last: "2026-11-30T08:40:00Z"),
            hourRow("2026-11-30", 22, first: "2026-11-30T21:00:00Z", last: "2026-11-30T21:40:59Z"),
            hourRow("2026-12-01", 10, first: "2026-12-01T09:00:00Z"),
        ])
        let report = UsageReport(snapshot: snapshot, today: day("2026-12-01"), home: "/home")
        let detail = report.dayDetail(day("2026-11-30"))
        #expect(detail.totals.responses == 7 && detail.totals.cost == 8 && detail.totals.unknownPriceResponses == 1)
        #expect(detail.projects.map(\.name) == ["a", "b"])
        #expect(detail.projects.map(\.cost) == [5, 3])
        #expect(detail.models.map(\.id) == ["claude-opus-5-5", "claude-sonnet-5-5", "claude-nova-1"])
        #expect(detail.models.first?.cost == 6)
        #expect(HabitText.activeHours(detail, timeZone: paris) == "Activité de 9\u{00A0}h\u{00A0}05 à 22\u{00A0}h\u{00A0}40")
        let empty = report.dayDetail(day("2026-11-29"))
        #expect(empty.isEmpty && empty.projects.isEmpty && empty.models.isEmpty && HabitText.activeHours(empty, timeZone: paris) == nil)
        let single = report.dayDetail(day("2026-12-01"))
        #expect(HabitText.activeHours(single, timeZone: paris) == "Activité à 10\u{00A0}h\u{00A0}00")
    }

    @Test func clockAndDayWords() {
        #expect(Formats.clock(instant("2026-11-30T08:05:10Z"), timeZone: paris) == "9\u{00A0}h\u{00A0}05")
        #expect(Formats.clock(instant("2026-11-30T22:59:59Z"), timeZone: paris) == "23\u{00A0}h\u{00A0}59")
        #expect(Formats.hour(0) == "0\u{00A0}h")
        #expect(Formats.dayMonth(day("2026-10-01")) == "1er octobre")
        #expect(Formats.dayMonthYear(day("2026-09-02")) == "2 septembre 2026")
    }
}
