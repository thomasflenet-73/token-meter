import Foundation
import Testing
@testable import TokenMeterKit

/// The desktop widget's file (S-027).
@Suite struct WidgetSnapshotTests {
    private var paris: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        calendar.firstWeekday = 2   // weeks from Monday
        return calendar
    }

    @Test func theMapEndsTodayWithTheYearsColors() {
        let today = DayKey(year: 2026, month: 12, day: 1)   // a Tuesday
        var usage: [DayKey: DayUsage] = [:]
        for back in 0..<300 where back % 3 == 0 {
            usage[today.adding(days: -back)] = DayUsage(responses: 1, tokens: 10, cost: Double(back % 7 + 1))
        }
        let overview = UsageReport.empty.overview(last24h: Totals(cost: 2.5))
        let snapshot = WidgetSnapshot.make(usage: usage, today: today, overview: overview, now: .now, calendar: paris)
        #expect(snapshot.levels.count == WidgetSnapshot.columns * 7)
        #expect(snapshot.today == "2026-12-01")
        #expect(snapshot.last24h == 2.5)
        let last = WidgetSnapshot.columns - 1
        // Tuesday is row 1: today is drawn, Wednesday to Sunday are not.
        #expect(snapshot.level(column: last, row: 1, of: WidgetSnapshot.columns) > 0)
        #expect((2..<7).allSatisfy { snapshot.level(column: last, row: $0, of: WidgetSnapshot.columns) == -1 })
        // Same level as the year's map for the same day.
        let year = HeatmapData(layout: HeatmapLayout(today: today, calendar: paris), usage: usage, measure: .dollars)
        let weeks = HeatmapLayout(today: today, columns: WidgetSnapshot.columns, calendar: paris)
        for column in 0..<WidgetSnapshot.columns {
            for row in 0..<7 {
                let day = weeks.day(column: column, row: row)
                #expect(snapshot.level(column: column, row: row, of: WidgetSnapshot.columns) == (day.flatMap(year.level(of:)) ?? -1))
            }
        }
        // The figure above the map is the sum of the cases it shows, for 13 weeks and for 12.
        for count in [WidgetSnapshot.columns, WidgetSnapshot.mediumColumns] {
            let shown = HeatmapLayout(today: today, columns: count, calendar: paris).days.reduce(0) { $0 + (usage[$1]?.cost ?? 0) }
            #expect(abs(snapshot.cost(ofLastWeeks: count) - shown) < 1e-9 && shown > 0)
        }
        // One cost per day, today last; a day with nothing counts zero.
        #expect(snapshot.days.count == WidgetSnapshot.dayCount)
        for (index, cost) in snapshot.days.enumerated() {
            #expect(cost == usage[today.adding(days: index + 1 - WidgetSnapshot.dayCount)]?.cost ?? 0)
        }
        #expect(snapshot.days.last == 1 && snapshot.days.contains(0))
        // The medium widget's 12 weeks are the last 12 columns.
        #expect(snapshot.level(column: 11, row: 1, of: 12) == snapshot.level(column: last, row: 1, of: WidgetSnapshot.columns))
        #expect(snapshot.level(column: 12, row: 0, of: 12) == -1)
        #expect(snapshot.level(column: 0, row: 7, of: 12) == -1)
    }

    @Test func theFileReadsBackAndOnlyFiguresCount() throws {
        let snapshot = WidgetSnapshot(updatedAt: Date(timeIntervalSince1970: 1_800_000_000), today: "2026-12-01",
                                      last24h: 1.45, last7Days: 6.32, last30Days: 16.03,
                                      topProjects: [.init(name: "Agenda", cost: 9.51)],
                                      levels: Array(repeating: 2, count: WidgetSnapshot.columns * 7),
                                      weeks: Array(repeating: 1, count: WidgetSnapshot.columns),
                                      days: Array(repeating: 0.5, count: WidgetSnapshot.dayCount))
        let url = FileManager.default.temporaryDirectory.appending(path: "widget-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try snapshot.write(to: url)
        #expect(WidgetSnapshot.read(from: url) == snapshot)
        var later = snapshot
        later.updatedAt = snapshot.updatedAt.addingTimeInterval(300)
        #expect(later.sameFigures(as: snapshot))
        later.last24h = 1.46
        #expect(!later.sameFigures(as: snapshot))
        #expect(!snapshot.sameFigures(as: nil))
        #expect(snapshot.todayKey == DayKey(year: 2026, month: 12, day: 1))
    }
}
