import Foundation
import Testing
@testable import TokenMeterKit

private func paris(firstWeekday: Int = 1) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
    calendar.firstWeekday = firstWeekday   // Sunday: the layout must ignore it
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

@Test func weekStartsOnMondayWhateverTheCalendarSays() {
    for first in [1, 2, 7] {
        let layout = HeatmapLayout(today: today, calendar: paris(firstWeekday: first))
        #expect(layout.day(column: 0, row: 0) == DayKey(year: 2025, month: 12, day: 1))
    }
    // Today a Sunday: it is row 6 and the last column is complete.
    let sunday = DayKey(year: 2026, month: 11, day: 29)
    let layout = HeatmapLayout(today: sunday, calendar: paris())
    #expect(layout.todayRow == 6)
    #expect(layout.days.count == 371)
    #expect(layout.day(column: 52, row: 6) == sunday)
    // Today a Monday: the last column holds only today.
    let monday = DayKey(year: 2026, month: 11, day: 30)
    let single = HeatmapLayout(today: monday, calendar: paris())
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
    let layout = HeatmapLayout(today: today, calendar: paris())
    let data = HeatmapData(layout: layout, usage: sampleUsage(), measure: .dollars)
    #expect(data.total == 15.4)
    #expect(data.totalText == "\(Formats.dollars(15.4)) sur les 365 derniers jours")
    #expect(data.level(of: DayKey(year: 2025, month: 12, day: 1)) != 0)   // still drawn
    #expect(data.level(of: DayKey(year: 2026, month: 11, day: 5)) == 0)
    #expect(data.level(of: DayKey(year: 2026, month: 12, day: 2)) == nil)   // after today
    #expect(data.level(column: 52, row: 2) == nil)
    let tokens = HeatmapData(layout: layout, usage: sampleUsage(), measure: .tokens)
    #expect(tokens.totalText == "\(Formats.tokens(1_205_900)) sur les 365 derniers jours")
    let responses = HeatmapData(layout: layout, usage: sampleUsage(), measure: .responses)
    #expect(responses.totalText == "\(Formats.responses(97)) sur les 365 derniers jours")
}

@Test func emptyMeasureSaysSo() {
    let layout = HeatmapLayout(today: today, calendar: paris())
    let unknown = [DayKey(year: 2026, month: 11, day: 4): DayUsage(responses: 3, tokens: 900, cost: 0, unknownPriceResponses: 3)]
    let dollars = HeatmapData(layout: layout, usage: unknown, measure: .dollars)
    #expect(!dollars.hasData)
    #expect(dollars.totalText == "Aucun coût connu sur les 365 derniers jours")
    #expect(layout.days.allSatisfy { dollars.level(of: $0) == 0 })
    #expect(HeatmapData(layout: layout, usage: unknown, measure: .tokens).hasData)
    #expect(HeatmapData(layout: layout, usage: [:], measure: .responses).totalText == "Aucune réponse sur les 365 derniers jours")
}

@Test func sentencesFollowTheMeasure() {
    let day = DayKey(year: 2026, month: 11, day: 3)
    let date = Formats.longDate(day)
    #expect(date == "mardi 3 novembre 2026")
    let usage = DayUsage(responses: 84, tokens: 1_234_567, cost: 12.4, unknownPriceResponses: 4)
    #expect(HeatmapText.sentence(day: day, usage: usage, measure: .dollars)
            == "\(Formats.dollars(12.4)) le \(date), plus \(Formats.responses(4)) au prix inconnu")
    #expect(HeatmapText.sentence(day: day, usage: usage, measure: .tokens) == "\(Formats.tokens(1_234_567)) le \(date)")
    #expect(HeatmapText.sentence(day: day, usage: usage, measure: .responses) == "\(Formats.responses(84)) le \(date)")
    #expect(HeatmapText.sentence(day: day, usage: nil, measure: .dollars) == "Aucune activité le \(date)")
    #expect(HeatmapText.sentence(day: day, usage: DayUsage(), measure: .tokens) == "Aucune activité le \(date)")
    let allUnknown = DayUsage(responses: 2, tokens: 10, cost: 0, unknownPriceResponses: 2)
    #expect(HeatmapText.sentence(day: day, usage: allUnknown, measure: .dollars)
            == "Aucun coût connu le \(date), plus \(Formats.responses(2)) au prix inconnu")
    let first = DayKey(year: 2026, month: 12, day: 1)
    #expect(HeatmapText.sentence(day: first, usage: nil, measure: .dollars) == "Aucune activité le mardi 1er décembre 2026")
}

@Test func readingWords() {
    let nb = "\u{00A0}", th = "\u{202F}"
    #expect(HeatmapText.readingTitle(done: 412, total: 1512) == "Lecture des journaux : 412\(nb)sessions sur 1\(th)512")
    #expect(HeatmapText.readingDone(sessions: 1512) == "1\(th)512\(nb)sessions lues")
    #expect(HeatmapText.readingDone(sessions: 1) == "1\(nb)session lue")
    #expect(HeatmapText.unreadable(count: 0) == nil)
    #expect(HeatmapText.unreadable(count: 1) == "1 journal illisible a été ignoré.")
    #expect(HeatmapText.unreadable(count: 3) == "3 journaux illisibles ont été ignorés.")
    #expect(HeatmapText.percent(done: 412, total: 1512) == "27\(nb)%")
    #expect(HeatmapText.percent(done: 0, total: 0) == "0\(nb)%")
}
