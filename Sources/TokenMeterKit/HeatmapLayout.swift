import Foundation

// The carte de chaleur, without any drawing (S-004, S-005, S-006, S-003 words):
// where each day sits, how dark it is, and the sentences that go with it.

/// The grid of the carte de chaleur: 53 columns of 7 days, weeks start on
/// the first day of the week of the Mac's region (Monday in France, Sunday in
/// the United States), today is in the last column and the days after today
/// are absent. Row 0 is that first day.
///
/// The "365 last days" are today and the 364 days before. The grid is a bit
/// larger (up to 6 days before that window, in the first column): those
/// cases are drawn, but never counted in the total or in the quartiles.
public struct HeatmapLayout: Sendable, Equatable {
    public static let columnCount = 53
    public static let rowCount = 7
    /// Length of the window the total and the quartiles look at.
    public static let windowLength = 365

    public struct MonthLabel: Sendable, Equatable {
        /// 1 to 12
        public var month: Int
        public var column: Int
    }

    public let today: DayKey
    /// Columns of this grid: 53 for the year, fewer for a smaller map
    /// (Vue d'ensemble shows 12 weeks).
    public let columns: Int
    /// Row of today, 0 = the first day of the week.
    public let todayRow: Int
    /// The first day of the week, 1 = Monday … 7 = Sunday (`DayKey.weekday`).
    public let firstWeekday: Int
    /// The first day of the 365-day window (today minus 364 days).
    public let windowStart: DayKey
    /// Column-major: index = column * 7 + row. nil after today.
    private let grid: [DayKey?]

    /// `calendar`: its `firstWeekday` gives the first row (`Lang.calendar`).
    public init(today: DayKey, columns: Int = HeatmapLayout.columnCount, calendar: Calendar = Lang.current.calendar) {
        self.today = today
        self.columns = max(columns, 1)
        let noon = today.date(calendar: calendar)
        let row = (calendar.component(.weekday, from: noon) - calendar.firstWeekday + 7) % 7
        todayRow = row
        firstWeekday = (calendar.firstWeekday + 5) % 7 + 1
        func shifted(_ days: Int) -> DayKey {
            DayKey(calendar.date(byAdding: .day, value: days, to: noon)!, calendar: calendar)
        }
        windowStart = shifted(-(Self.windowLength - 1))
        let first = -(row + (self.columns - 1) * Self.rowCount)
        grid = (0..<(self.columns * Self.rowCount)).map { index in
            let offset = first + index
            return offset > 0 ? nil : shifted(offset)
        }
    }

    public func day(column: Int, row: Int) -> DayKey? {
        guard (0..<columns).contains(column), (0..<Self.rowCount).contains(row) else { return nil }
        return grid[column * Self.rowCount + row]
    }

    /// Every day of the grid, oldest first.
    public var days: [DayKey] { grid.compactMap { $0 } }

    public func place(of day: DayKey) -> (column: Int, row: Int)? {
        guard let index = grid.firstIndex(of: day) else { return nil }
        return (index / Self.rowCount, index % Self.rowCount)
    }

    /// The weekday of a row, 1 = Monday … 7 = Sunday.
    public func weekday(ofRow row: Int) -> Int { (firstWeekday - 1 + row) % 7 + 1 }

    /// True for today and the 364 days before.
    public func isInWindow(_ day: DayKey) -> Bool {
        day >= windowStart && day <= today
    }

    /// One label per month, above the column where the 1st of the month sits.
    /// The month of the first column is labelled too when it is not cut short
    /// by the next label (less than 3 columns away).
    public var monthLabels: [MonthLabel] {
        var labels: [MonthLabel] = []
        for column in 0..<columns {
            for row in 0..<Self.rowCount {
                if let day = day(column: column, row: row), day.day == 1 {
                    labels.append(MonthLabel(month: day.month, column: column))
                }
            }
        }
        if let first = day(column: 0, row: 0), first.day != 1,
           labels.first.map({ $0.column >= 3 }) ?? true {
            labels.insert(MonthLabel(month: first.month, column: 0), at: 0)
        }
        return labels
    }
}

/// The four cut points between the five levels, by quartiles of the days that
/// have activity (value above 0) in the 365-day window. A huge day lands in
/// the darkest level and does not stretch the others.
public struct HeatmapScale: Sendable, Equatable {
    /// 0 to 3 cut points, ascending: the 25th, 50th and 75th percentile
    /// (nearest rank) of the non-empty values. Empty when no day has activity.
    public let thresholds: [Double]

    public init(values: [Double]) {
        let sorted = values.filter { $0 > 0 }.sorted()
        guard !sorted.isEmpty else { thresholds = []; return }
        thresholds = [0.25, 0.5, 0.75].map { share in
            sorted[max(Int((share * Double(sorted.count)).rounded(.up)) - 1, 0)]
        }
    }

    /// 0 = no activity, 1 to 4 = palest to darkest.
    public func level(_ value: Double) -> Int {
        guard value > 0 else { return 0 }
        return 1 + thresholds.filter { value > $0 }.count
    }
}

/// What the map shows for one measure: the level of every case, and the total.
public struct HeatmapData: Sendable, Equatable {
    public let layout: HeatmapLayout
    public let measure: Measure
    public let scale: HeatmapScale
    /// Total of the measure over the 365 last days.
    public let total: Double
    /// False when no day of the window has a value above 0.
    public let hasData: Bool
    public let usage: [DayKey: DayUsage]
    private let levels: [Int?]

    /// `scale`: the cut points to use instead of this grid's own (the 12 weeks
    /// of Vue d'ensemble use the year's, so a day has the same color on both pages).
    public init(layout: HeatmapLayout, usage: [DayKey: DayUsage], measure: Measure, scale: HeatmapScale? = nil) {
        self.layout = layout
        self.measure = measure
        self.usage = usage
        func value(_ day: DayKey) -> Double { usage[day]?.value(measure) ?? 0 }
        let window = layout.days.filter(layout.isInWindow)
        let values = window.map(value)
        let scale = scale ?? HeatmapScale(values: values)
        self.scale = scale
        total = values.reduce(0, +)
        hasData = values.contains { $0 > 0 }
        self.levels = (0..<(layout.columns * HeatmapLayout.rowCount)).map { index in
            layout.day(column: index / HeatmapLayout.rowCount, row: index % HeatmapLayout.rowCount)
                .map { scale.level(value($0)) }
        }
    }

    /// nil for a case after today.
    public func level(column: Int, row: Int) -> Int? {
        guard (0..<layout.columns).contains(column), (0..<HeatmapLayout.rowCount).contains(row) else { return nil }
        return levels[column * HeatmapLayout.rowCount + row]
    }

    /// Days of the window with at least one response.
    public var activeDays: Int {
        layout.days.count { layout.isInWindow($0) && (usage[$0]?.responses ?? 0) > 0 }
    }

    public func level(of day: DayKey) -> Int? {
        layout.place(of: day).flatMap { level(column: $0.column, row: $0.row) }
    }

    /// The sentence of a case, the same for the bubble and for VoiceOver.
    public func sentence(for day: DayKey, lang: Lang = .current) -> String {
        HeatmapText.sentence(day: day, usage: usage[day], measure: measure, lang: lang)
    }

    /// "$1,234.56 over the last 365 days", or the empty-measure sentence.
    public func totalText(lang: Lang = .current) -> String {
        HeatmapText.total(self, lang: lang)
    }
}

/// The words of the Activité page that depend on numbers. Every figure and
/// date goes through `Formats`, every sentence through the catalog.
public enum HeatmapText {
    /// "$12.40 on Tuesday, November 3, 2026", "No activity on …", or with
    /// prices missing (dollars only): "$12.40 on …, plus 4 responses with an unknown price".
    public static func sentence(day: DayKey, usage: DayUsage?, measure: Measure, lang: Lang = .current) -> String {
        let date = Formats.longDate(day, lang: lang)
        guard let usage, usage.responses > 0 || usage.unknownPriceResponses > 0 else {
            return lang.text("No activity on \(date)", comment: "Bubble of a day on the heatmap; the hole is a long date")
        }
        let unknown = measure == .dollars ? usage.unknownPriceResponses : 0
        switch measure {
        case .dollars:
            // Every response of the day has an unknown price: there is no cost to show.
            if usage.cost <= 0 {
                return unknown > 0
                    ? lang.text("No known cost on \(date), plus \(unknown) responses with an unknown price",
                                comment: "Bubble of a day: a long date, then a count of responses")
                    : lang.text("No known cost on \(date)", comment: "Bubble of a day; the hole is a long date")
            }
            let amount = Formats.dollars(usage.cost, lang: lang)
            return unknown > 0
                ? lang.text("\(amount) on \(date), plus \(unknown) responses with an unknown price",
                            comment: "Bubble of a day: an amount, a long date, then a count of responses")
                : lang.text("\(amount) on \(date)", comment: "Bubble of a day or a bar: an amount, then a long date")
        case .tokens:
            let amount = Formats.tokens(usage.tokens, lang: lang)
            return lang.text("\(amount) on \(date)", comment: "Bubble of a day or a bar: an amount, then a long date")
        case .responses:
            let amount = Formats.responses(usage.responses, lang: lang)
            return lang.text("\(amount) on \(date)", comment: "Bubble of a day or a bar: an amount, then a long date")
        }
    }

    /// "$1,234.56 over the last 365 days". With nothing to count:
    /// "No known cost over the last 365 days" (and its tokens and responses forms).
    public static func total(_ data: HeatmapData, lang: Lang = .current) -> String {
        let value = totalValue(data, lang: lang), when = span(lang: lang)
        return lang.text("\(value) \(when)", comment: "The total of the heatmap: an amount, then: over the last 365 days")
    }

    /// "over the last 365 days"
    public static func span(lang: Lang = .current) -> String {
        UsageText.lastDays(HeatmapLayout.windowLength, lang: lang)
    }

    /// The first part of `total`, the figure alone: "$1,234.56", "No known cost".
    public static func totalValue(_ data: HeatmapData, lang: Lang = .current) -> String {
        guard data.hasData else {
            return switch data.measure {
            case .dollars: lang.text("No known cost")
            case .tokens: lang.text("No tokens")
            case .responses: lang.text("No responses")
            }
        }
        return switch data.measure {
        case .dollars: Formats.dollars(data.total, lang: lang)
        case .tokens: Formats.tokens(Int(data.total.rounded()), lang: lang)
        case .responses: Formats.responses(Int(data.total.rounded()), lang: lang)
        }
    }

    // MARK: Lecture des journaux (S-003)

    /// "Reading logs: 412 of 1,512 sessions"
    public static func readingTitle(done: Int, total: Int, lang: Lang = .current) -> String {
        lang.text("Reading logs: \(done) of \(total) sessions", comment: "The banner while the logs are read")
    }

    /// "1,512 sessions read"
    public static func readingDone(sessions count: Int, lang: Lang = .current) -> String {
        lang.text("\(count) sessions read", comment: "The banner when the logs have been read")
    }

    /// "3 unreadable logs were skipped." (nil when there are none)
    public static func unreadable(count: Int, lang: Lang = .current) -> String? {
        count > 0 ? lang.text("\(count) unreadable logs were skipped.", comment: "The banner after a read") : nil
    }

    /// What VoiceOver reads as the value of the progress bar: "27%".
    public static func percent(done: Int, total: Int, lang: Lang = .current) -> String {
        let share = total > 0 ? Double(min(max(done * 100 / total, 0), 100)) / 100 : 0
        return share.formatted(.percent.precision(.fractionLength(0)).locale(lang.locale))
    }

    /// "412 sessions", "1 session"
    public static func sessions(_ count: Int, lang: Lang = .current) -> String {
        lang.text("\(count) sessions", comment: "A count of sessions")
    }
}
