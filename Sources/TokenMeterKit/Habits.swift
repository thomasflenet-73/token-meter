import Foundation

// M3 « Mes habitudes » without any drawing: the busiest hours (S-016), the
// busiest days of the week (S-017), the streaks (S-018) and the detail of
// one day (S-019). Pure functions of a snapshot and "today".

extension Totals {
    /// What the chosen measure counts in these totals.
    public func value(_ measure: Measure) -> Double {
        switch measure {
        case .dollars: cost
        case .tokens: Double(tokens.total)
        case .responses: Double(responses)
        }
    }
}

/// One bar of « Heures les plus actives » (S-016): an hour of the Mac's clock,
/// summed over every day of the period.
public struct HourUsage: Sendable, Equatable, Identifiable {
    public var id: Int { hour }
    /// 0 to 23.
    public var hour: Int
    public var totals: Totals
}

/// One bar of « Jours les plus actifs » (S-017).
public struct WeekdayUsage: Sendable, Equatable, Identifiable {
    public var id: Int { weekday }
    /// 1 = Monday … 7 = Sunday.
    public var weekday: Int
    /// Sums over every day of that weekday in the period.
    public var totals: Totals
    /// Days of that weekday in the period with at least one response.
    public var activeDays: Int

    /// The measure per active day of that weekday, 0 when there is none.
    public func average(_ measure: Measure) -> Double {
        activeDays > 0 ? totals.value(measure) / Double(activeDays) : 0
    }
}

/// Days in a row with at least one response (glossary: « Série »).
public struct Streak: Sendable, Equatable {
    public var first: DayKey
    public var last: DayKey
    public var length: Int

    public init(first: DayKey, last: DayKey, length: Int) {
        self.first = first
        self.last = last
        self.length = length
    }
}

/// The current streak and the longest one (S-018).
public struct Streaks: Sendable, Equatable {
    /// Days in a row up to today. Today without a response yet does not break
    /// it before midnight: the streak then ends yesterday. 0 when yesterday
    /// and today have no response.
    public var current: Int
    /// The longest streak up to today, the most recent one when two are as long.
    /// nil when there is no response at all.
    public var longest: Streak?

    public init(current: Int, longest: Streak?) {
        self.current = current
        self.longest = longest
    }

    /// `activeDays`: the days with at least one response. Days after today
    /// (a clock set back) are left out.
    public init(activeDays: some Sequence<DayKey>, today: DayKey) {
        let days = Set(activeDays.filter { $0 <= today })
        var current = 0
        var cursor = days.contains(today) ? today : today.adding(days: -1)
        while days.contains(cursor) {
            current += 1
            cursor = cursor.adding(days: -1)
        }
        var longest: Streak?
        var run: Streak?
        for day in days.sorted() {
            if let open = run, open.last.adding(days: 1) == day {
                run = Streak(first: open.first, last: day, length: open.length + 1)
            } else {
                run = Streak(first: day, last: day, length: 1)
            }
            if let run, run.length >= (longest?.length ?? 0) { longest = run }
        }
        self.init(current: current, longest: longest)
    }
}

/// What the panel under the map shows for one day (S-019).
public struct DayDetail: Sendable, Equatable {
    public var day: DayKey
    public var totals: Totals
    /// The projects of the day, the most expensive first.
    public var projects: [ProjectUsage]
    /// The models of the day, the most expensive first; models with no price last.
    public var models: [ModelUsage]
    /// The first and the last response of the day; nil without any.
    public var first: Date?
    public var last: Date?

    public var isEmpty: Bool { totals.responses == 0 }
}

extension UsageReport {
    /// The 24 hours of the Mac's clock, each summed over the days of the period.
    public func hours(_ period: Period) -> [HourUsage] {
        let first = period.firstDay(today: today)
        var sums = [Totals](repeating: Totals(), count: 24)
        for row in snapshot.hours where row.day >= (first ?? row.day) && row.day <= today && (0..<24).contains(row.hour) {
            sums[row.hour].add(row.totals)
        }
        return sums.enumerated().map { HourUsage(hour: $0.offset, totals: $0.element) }
    }

    /// The seven days of the week from the region's first day, each with its
    /// sums and its active days in the period.
    public func weekdays(_ period: Period) -> [WeekdayUsage] {
        var sums = [Totals](repeating: Totals(), count: 7)
        var days = [Set<DayKey>](repeating: [], count: 7)
        var weekdayOf: [DayKey: Int] = [:]
        for row in rows(from: firstDay(of: period)) where row.responses > 0 {
            let weekday: Int
            if let known = weekdayOf[row.day] { weekday = known } else {
                weekday = row.day.weekday
                weekdayOf[row.day] = weekday
            }
            sums[weekday - 1].add(row)
            days[weekday - 1].insert(row.day)
        }
        return lang.weekdays.map { WeekdayUsage(weekday: $0, totals: sums[$0 - 1], activeDays: days[$0 - 1].count) }
    }

    /// The days with at least one response, for the streaks.
    public var activeDays: Set<DayKey> {
        Set(snapshot.rows.lazy.filter { $0.responses > 0 }.map(\.day))
    }

    /// The streaks up to today.
    public var streaks: Streaks { Streaks(activeDays: activeDays, today: today) }

    /// Everything about one day: projects and models with their cost, and the
    /// first and last response.
    public func dayDetail(_ day: DayKey) -> DayDetail {
        let rows = snapshot.rows.filter { $0.day == day }
        var totals = Totals()
        for row in rows { totals.add(row) }
        let hours = snapshot.hours.filter { $0.day == day }
        return DayDetail(day: day, totals: totals,
                         projects: projects(rows, from: day, to: day),
                         models: models(rows),
                         first: hours.map(\.first).min(),
                         last: hours.map(\.last).max())
    }
}

extension Totals {
    public mutating func add(_ other: Totals) {
        responses += other.responses
        tokens = tokens + other.tokens
        cost += other.cost
        unknownPriceResponses += other.unknownPriceResponses
    }
}

// MARK: Words

/// The sentences of « Mes habitudes » that depend on numbers. Each one is
/// whole in the catalog, with holes, so a language can put its words in its
/// own order.
public enum HabitText {
    /// A value of the measure: "$12.40", "12.3K tokens", "84 responses".
    /// Averages are rounded to whole tokens and responses.
    public static func value(_ value: Double, _ measure: Measure, lang: Lang = .current) -> String {
        switch measure {
        case .dollars: Formats.dollars(value, lang: lang)
        case .tokens: Formats.tokens(Int(value.rounded()), lang: lang)
        case .responses: Formats.responses(Int(value.rounded()), lang: lang)
        }
    }

    /// "Cost per hour, over the last 30 days"
    public static func hoursSubtitle(_ measure: Measure, _ period: Period, lang: Lang = .current) -> String {
        let span = UsageText.span(period, lang: lang)
        return switch measure {
        case .dollars: lang.text("Cost per hour, \(span)", comment: "Subtitle of the busiest hours chart; the hole is a period, as in: over the last 30 days")
        case .tokens: lang.text("Tokens per hour, \(span)", comment: "Subtitle of the busiest hours chart; the hole is a period, as in: over the last 30 days")
        case .responses: lang.text("Responses per hour, \(span)", comment: "Subtitle of the busiest hours chart; the hole is a period, as in: over the last 30 days")
        }
    }

    /// "Average cost per active day, over the last 30 days"
    public static func weekdaysSubtitle(_ measure: Measure, _ period: Period, lang: Lang = .current) -> String {
        let span = UsageText.span(period, lang: lang)
        return switch measure {
        case .dollars: lang.text("Average cost per active day, \(span)", comment: "Subtitle of the busiest days chart; the hole is a period")
        case .tokens: lang.text("Average tokens per active day, \(span)", comment: "Subtitle of the busiest days chart; the hole is a period")
        case .responses: lang.text("Average responses per active day, \(span)", comment: "Subtitle of the busiest days chart; the hole is a period")
        }
    }

    /// "$12.40 from 2 PM to 3 PM", "No responses from 3 AM to 4 AM"
    public static func hour(_ usage: HourUsage, _ measure: Measure, lang: Lang = .current) -> String {
        let start = Formats.hour(usage.hour, lang: lang), end = Formats.hour((usage.hour + 1) % 24, lang: lang)
        guard usage.totals.responses > 0 else {
            return lang.text("No responses from \(start) to \(end)", comment: "Bubble of an hour bar: two hours of the clock")
        }
        if measure == .dollars, usage.totals.cost <= 0 {
            return lang.text("No known cost from \(start) to \(end)", comment: "Bubble of an hour bar: two hours of the clock")
        }
        let amount = value(usage.totals.value(measure), measure, lang: lang)
        return lang.text("\(amount) from \(start) to \(end)", comment: "Bubble of an hour bar: an amount, then two hours of the clock")
    }

    /// "Monday: $12.40 on average over 4 active days", "Sunday: no active days"
    public static func weekday(_ usage: WeekdayUsage, _ measure: Measure, lang: Lang = .current) -> String {
        let name = Formats.capitalized(Formats.weekdayName(usage.weekday, lang: lang), lang: lang)
        let days = usage.activeDays
        guard days > 0 else { return lang.text("\(name): no active days", comment: "Bubble of a weekday bar; the hole is a day of the week") }
        if measure == .dollars, usage.totals.cost <= 0 {
            return lang.text("\(name): no known cost over \(days) active days", comment: "Bubble of a weekday bar: a day of the week, a count of days")
        }
        let amount = value(usage.average(measure), measure, lang: lang)
        return lang.text("\(name): \(amount) on average over \(days) active days",
                         comment: "Bubble of a weekday bar: a day of the week, an amount, a count of days")
    }

    /// "12 days", "1 day"
    public static func days(_ count: Int, lang: Lang = .current) -> String {
        lang.text("\(count) days", comment: "A count of days")
    }

    /// "Current streak: 12 days", "Current streak: none"
    public static func current(_ streaks: Streaks, lang: Lang = .current) -> String {
        guard streaks.current > 0 else { return lang.text("Current streak: none") }
        let length = days(streaks.current, lang: lang)
        return lang.text("Current streak: \(length)", comment: "The hole is a count of days")
    }

    /// "Longest streak: 31 days, from September 2 to October 2, 2026", nil without any.
    public static func longest(_ streaks: Streaks, lang: Lang = .current) -> String? {
        guard let streak = streaks.longest else { return nil }
        let length = days(streak.length, lang: lang), when = range(streak.first, streak.last, lang: lang)
        return lang.text("Longest streak: \(length), \(when)", comment: "A count of days, then a span of dates such as: from September 2 to October 2, 2026")
    }

    /// "on September 2, 2026", "from September 2 to September 14, 2026",
    /// "from December 28, 2025 to January 3, 2026"
    public static func range(_ first: DayKey, _ last: DayKey, lang: Lang = .current) -> String {
        let end = Formats.dayMonthYear(last, lang: lang)
        if first == last { return lang.text("on \(end)", comment: "A single day of a streak: on September 2, 2026") }
        let start = first.year == last.year ? Formats.dayMonth(first, lang: lang) : Formats.dayMonthYear(first, lang: lang)
        return lang.text("from \(start) to \(end)", comment: "A span of days: from September 2 to October 2, 2026")
    }

    /// "Active from 9:05 AM to 11:40 PM", "Active at 9:05 AM", nil for a day with no response.
    public static func activeHours(_ detail: DayDetail, lang: Lang = .current) -> String? {
        guard let first = detail.first, let last = detail.last, detail.totals.responses > 0 else { return nil }
        let start = Formats.clock(first, lang: lang), end = Formats.clock(last, lang: lang)
        return start == end
            ? lang.text("Active at \(start)", comment: "The time of the only response of a day")
            : lang.text("Active from \(start) to \(end)", comment: "The times of the first and last responses of a day")
    }

    /// The first part of `dayTotals`, the amount alone.
    public static func dayCost(_ detail: DayDetail, lang: Lang = .current) -> String {
        detail.totals.cost > 0 ? Formats.dollars(detail.totals.cost, lang: lang) : lang.text("No known cost")
    }

    /// "$12.40 · 12.3K tokens · 84 responses", with "No known cost" when nothing has a price.
    public static func dayTotals(_ detail: DayDetail, lang: Lang = .current) -> String {
        dayCost(detail, lang: lang) + Formats.separator + UsageText.detail(detail.totals, lang: lang)
    }
}
