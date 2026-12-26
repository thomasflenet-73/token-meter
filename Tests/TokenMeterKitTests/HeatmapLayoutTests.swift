import Foundation
import Testing
@testable import TokenMeterKit

/// The Paris clock; weeks from Monday unless told otherwise (1 = Sunday, 2 = Monday, as `Calendar` counts).
private func paris(firstWeekday: Int = 2) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    calendar.firstWeekday = firstWeekday
    return calendar
}

private let today = DayKey(year: 2026, month: 12, day: 1)   // a Tuesday

@Test func gridHas53ColumnsWithTodayInTheLastOne() {
    let layout = HeatmapLayout(today: today, calendar: paris())
    #expect(layout.todayRow == 1)
    let position = layout.place(of: today)
    #expect(position?.column == 52 && position?.row == 1)
    // Monday of the last column, then the days after today are absent.
    #expect(layout.day(column: 52, row: 0) == DayKey(year: 2026, month: 11, day: 30))
    #expect(layout.day(column: 52, row: 2) == nil)
    #expect(layout.day(column: 52, row: 6) == nil)
    // The first column starts on a Monday, 52 weeks earlier.
    #expect(layout.day(column: 0, row: 0) == DayKey(year: 2025, month: 12, day: 1))
    #expect(layout.days.count == 52 * 7 + 2)
    #expect(layout.days == layout.days.sorted())
    #expect(layout.day(column: 53, row: 0) == nil)
}

@Test func weekStartsOnTheFirstDayOfTheRegion() {
    // Monday (a French Mac): the first column starts on Monday 2025-12-01.
    let monday = HeatmapLayout(today: today, calendar: paris(firstWeekday: 2))
    #expect(monday.firstWeekday == 1 && monday.weekday(ofRow: 0) == 1 && monday.weekday(ofRow: 6) == 7)
    #expect(monday.day(column: 0, row: 0) == DayKey(year: 2025, month: 12, day: 1))
    #expect(monday.todayRow == 1)
    // Sunday (an American Mac): rows start on Sunday, today (a Tuesday) is row 2.
    let sunday = HeatmapLayout(today: today, calendar: paris(firstWeekday: 1))
    #expect(sunday.firstWeekday == 7 && sunday.weekday(ofRow: 0) == 7 && sunday.weekday(ofRow: 1) == 1)
    #expect(sunday.day(column: 0, row: 0) == DayKey(year: 2025, month: 11, day: 30))
    #expect(sunday.todayRow == 2 && sunday.place(of: today)?.row == 2)
    #expect(sunday.day(column: 52, row: 0) == DayKey(year: 2026, month: 11, day: 29))
    // Saturday (some regions start there too).
    let saturday = HeatmapLayout(today: today, calendar: paris(firstWeekday: 7))
    #expect(saturday.weekday(ofRow: 0) == 6 && saturday.todayRow == 3)
    // The region's languages give the same first day.
    #expect(HeatmapLayout(today: today, calendar: Langs.fr.calendar).firstWeekday == 1)
    #expect(HeatmapLayout(today: today, calendar: Langs.enUS.calendar).firstWeekday == 7)
    #expect(HeatmapLayout(today: today, calendar: Langs.enFR.calendar).firstWeekday == 1)
    // Today the last day of the week: the last column is complete.
    let lastDay = DayKey(year: 2026, month: 11, day: 29)   // a Sunday
    let full = HeatmapLayout(today: lastDay, calendar: paris(firstWeekday: 2))
    #expect(full.todayRow == 6 && full.days.count == 371 && full.day(column: 52, row: 6) == lastDay)
    // Today the first day of the week: the last column holds only today.
    let single = HeatmapLayout(today: DayKey(year: 2026, month: 11, day: 30), calendar: paris(firstWeekday: 2))
    #expect(single.todayRow == 0 && single.days.count == 52 * 7 + 1)
}

@Test func windowIsTodayAnd364DaysBefore() {
    let layout = HeatmapLayout(today: today, calendar: paris())
    #expect(layout.windowStart == DayKey(year: 2025, month: 12, day: 2))
    #expect(layout.isInWindow(today))
    #expect(layout.isInWindow(layout.windowStart))
    #expect(!layout.isInWindow(DayKey(year: 2025, month: 12, day: 1)))
    #expect(layout.days.filter(layout.isInWindow).count == 365)
}

@Test func daysAcrossDaylightSavingAreConsecutive() {
    let layout = HeatmapLayout(today: today, calendar: paris())
    let days = layout.days
    let calendar = paris()
    for (a, b) in zip(days, days.dropFirst()) {
        let next = calendar.date(byAdding: .day, value: 1, to: a.date(calendar: calendar))!
        #expect(DayKey(next, calendar: calendar) == b)
    }
}

@Test func monthLabelsSitOnTheColumnOfTheFirst() {
    let layout = HeatmapLayout(today: today, calendar: paris())
    let labels = layout.monthLabels
    for label in labels {
        let column = label.column
        let hasFirst = (0..<7).contains { layout.day(column: column, row: $0)?.day == 1 && layout.day(column: column, row: $0)?.month == label.month }
        #expect(hasFirst)
    }
    #expect(labels.first == .init(month: 12, column: 0))
    #expect(labels.last == .init(month: 12, column: 52))
    #expect(labels.count == 13)
    #expect(zip(labels, labels.dropFirst()).allSatisfy { $1.column - $0.column >= 3 })
    // First column in the middle of a month, next label right behind: no label for it.
    let narrow = HeatmapLayout(today: DayKey(year: 2026, month: 12, day: 22), calendar: paris())
    #expect(narrow.day(column: 0, row: 0) == DayKey(year: 2025, month: 12, day: 22))
    #expect(narrow.monthLabels.first == .init(month: 1, column: 1))
}

@Test func quartilesSplitTheActiveDays() {
    let scale = HeatmapScale(values: [0, 0, 1, 2, 3, 4, 5, 6, 7, 8])
    #expect(scale.thresholds == [2, 4, 6])
    #expect(scale.level(0) == 0)
    #expect(scale.level(1) == 1 && scale.level(2) == 1)
    #expect(scale.level(3) == 2 && scale.level(4) == 2)
    #expect(scale.level(5) == 3 && scale.level(6) == 3)
    #expect(scale.level(7) == 4 && scale.level(8) == 4)
}

@Test func aHugeDayStaysInTheDarkestLevelWithoutCrushingTheOthers() {
    var values = (1...20).map(Double.init)
    let before = HeatmapScale(values: values)
    values.append(1_000_000)
    let scale = HeatmapScale(values: values)
    #expect(scale.level(1_000_000) == 4)
    #expect(scale.level(1) == 1 && scale.level(20) == 4 || scale.level(20) == 3)
    #expect(Set((1...20).map { scale.level(Double($0)) }).count == 4)
    #expect(before.thresholds.count == 3)
}

@Test func noActivityMeansNoThresholdsAndLevelZero() {
    let scale = HeatmapScale(values: [0, 0, 0])
    #expect(scale.thresholds.isEmpty)
    #expect(scale.level(0) == 0)
    let single = HeatmapScale(values: [5])
    #expect(single.level(5) == 1)
}

private func sampleUsage() -> [DayKey: DayUsage] {
    [
        DayKey(year: 2026, month: 12, day: 1): DayUsage(responses: 84, tokens: 1_200_000, cost: 12.4),
        DayKey(year: 2026, month: 11, day: 3): DayUsage(responses: 10, tokens: 5000, cost: 3, unknownPriceResponses: 4),
        DayKey(year: 2026, month: 11, day: 4): DayUsage(responses: 3, tokens: 900, cost: 0, unknownPriceResponses: 3),
        // Before the window: drawn, never counted.
        DayKey(year: 2025, month: 12, day: 1): DayUsage(responses: 1000, tokens: 9_000_000, cost: 500),
    ]
}

@Test func totalCountsTheWindowOnly() {
    let fr = Langs.fr
    let layout = HeatmapLayout(today: today, calendar: paris())
    let data = HeatmapData(layout: layout, usage: sampleUsage(), measure: .dollars)
    #expect(data.total == 15.4)
    #expect(data.totalText(lang: fr) == "\(Formats.dollars(15.4, lang: fr)) sur les 365 derniers jours")
    #expect(data.totalText(lang: Langs.enUS) == "$15.40 over the last 365 days")
    #expect(data.level(of: DayKey(year: 2025, month: 12, day: 1)) != 0)   // still drawn
    #expect(data.level(of: DayKey(year: 2026, month: 11, day: 5)) == 0)
    #expect(data.level(of: DayKey(year: 2026, month: 12, day: 2)) == nil)   // after today
    #expect(data.level(column: 52, row: 2) == nil)
    let tokens = HeatmapData(layout: layout, usage: sampleUsage(), measure: .tokens)
    #expect(tokens.totalText(lang: fr) == "\(Formats.tokens(1_205_900, lang: fr)) sur les 365 derniers jours")
    let responses = HeatmapData(layout: layout, usage: sampleUsage(), measure: .responses)
    #expect(responses.totalText(lang: fr) == "\(Formats.responses(97, lang: fr)) sur les 365 derniers jours")
}

@Test func emptyMeasureSaysSo() {
    let fr = Langs.fr
    let layout = HeatmapLayout(today: today, calendar: paris())
    let unknown = [DayKey(year: 2026, month: 11, day: 4): DayUsage(responses: 3, tokens: 900, cost: 0, unknownPriceResponses: 3)]
    let dollars = HeatmapData(layout: layout, usage: unknown, measure: .dollars)
    #expect(!dollars.hasData)
    #expect(dollars.totalText(lang: fr) == "Aucun coût connu sur les 365 derniers jours")
    #expect(dollars.totalText(lang: Langs.enUS) == "No known cost over the last 365 days")
    #expect(layout.days.allSatisfy { dollars.level(of: $0) == 0 })
    #expect(HeatmapData(layout: layout, usage: unknown, measure: .tokens).hasData)
    #expect(HeatmapData(layout: layout, usage: [:], measure: .responses).totalText(lang: fr) == "Aucune réponse sur les 365 derniers jours")
}

@Test func sentencesFollowTheMeasure() {
    let fr = Langs.fr
    let day = DayKey(year: 2026, month: 11, day: 3)
    let date = Formats.longDate(day, lang: fr)
    #expect(date == "mardi 3 novembre 2026")
    let usage = DayUsage(responses: 84, tokens: 1_234_567, cost: 12.4, unknownPriceResponses: 4)
    #expect(HeatmapText.sentence(day: day, usage: usage, measure: .dollars, lang: fr)
            == "\(Formats.dollars(12.4, lang: fr)) le \(date), plus 4 réponses au prix inconnu")
    #expect(HeatmapText.sentence(day: day, usage: usage, measure: .tokens, lang: fr) == "\(Formats.tokens(1_234_567, lang: fr)) le \(date)")
    #expect(HeatmapText.sentence(day: day, usage: usage, measure: .responses, lang: fr) == "\(Formats.responses(84, lang: fr)) le \(date)")
    #expect(HeatmapText.sentence(day: day, usage: nil, measure: .dollars, lang: fr) == "Aucune activité le \(date)")
    #expect(HeatmapText.sentence(day: day, usage: DayUsage(), measure: .tokens, lang: fr) == "Aucune activité le \(date)")
    let allUnknown = DayUsage(responses: 2, tokens: 10, cost: 0, unknownPriceResponses: 2)
    #expect(HeatmapText.sentence(day: day, usage: allUnknown, measure: .dollars, lang: fr)
            == "Aucun coût connu le \(date), plus 2 réponses au prix inconnu")
    let one = DayUsage(responses: 2, tokens: 10, cost: 1, unknownPriceResponses: 1)
    #expect(HeatmapText.sentence(day: day, usage: one, measure: .dollars, lang: fr)
            == "\(Formats.dollars(1, lang: fr)) le \(date), plus 1 réponse au prix inconnu")
    // English: the same sentences, whole, with the American date.
    let en = Langs.enUS
    #expect(HeatmapText.sentence(day: day, usage: usage, measure: .dollars, lang: en)
            == "$12.40 on Tuesday, November 3, 2026, plus 4 responses with an unknown price")
    #expect(HeatmapText.sentence(day: day, usage: one, measure: .dollars, lang: en)
            == "$1.00 on Tuesday, November 3, 2026, plus 1 response with an unknown price")
    #expect(HeatmapText.sentence(day: day, usage: nil, measure: .dollars, lang: en) == "No activity on Tuesday, November 3, 2026")
}

@Test func readingWords() {
    let fr = Langs.fr, en = Langs.enUS
    let th = "\u{202F}"
    #expect(HeatmapText.readingTitle(done: 412, total: 1512, lang: fr) == "Lecture des journaux\u{00A0}: 412 sur 1\(th)512 sessions")
    #expect(HeatmapText.readingTitle(done: 412, total: 1512, lang: en) == "Reading logs: 412 of 1,512 sessions")
    #expect(HeatmapText.readingDone(sessions: 1512, lang: fr) == "1\(th)512 sessions lues")
    #expect(HeatmapText.readingDone(sessions: 1, lang: fr) == "1 session lue")
    #expect(HeatmapText.readingDone(sessions: 1, lang: en) == "1 session read")
    #expect(HeatmapText.unreadable(count: 0, lang: fr) == nil)
    #expect(HeatmapText.unreadable(count: 1, lang: fr) == "1 journal illisible a été ignoré.")
    #expect(HeatmapText.unreadable(count: 3, lang: fr) == "3 journaux illisibles ont été ignorés.")
    #expect(HeatmapText.unreadable(count: 1, lang: en) == "1 unreadable log was skipped.")
    #expect(HeatmapText.percent(done: 412, total: 1512, lang: fr) == "27\u{00A0}%")
    #expect(HeatmapText.percent(done: 412, total: 1512, lang: en) == "27%")
    #expect(HeatmapText.percent(done: 0, total: 0, lang: fr) == "0\u{00A0}%")
}
