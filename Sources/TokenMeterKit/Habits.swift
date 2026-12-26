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

    /// Monday to Sunday, each with its sums and its active days in the period.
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
        return (1...7).map { WeekdayUsage(weekday: $0, totals: sums[$0 - 1], activeDays: days[$0 - 1].count) }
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
    mutating func add(_ other: Totals) {
        responses += other.responses
        tokens = tokens + other.tokens
        cost += other.cost
        unknownPriceResponses += other.unknownPriceResponses
    }
}

// MARK: Words

/// The sentences of « Mes habitudes » that depend on numbers.
public enum HabitText {
    private static let nbsp = "\u{00A0}"

    /// A value of the measure: "12,40 $", "12,3 k tokens", "84 réponses".
    /// Averages are rounded to whole tokens and responses.
    public static func value(_ value: Double, _ measure: Measure) -> String {
        switch measure {
        case .dollars: Formats.dollars(value)
        case .tokens: Formats.tokens(Int(value.rounded()))
        case .responses: Formats.responses(Int(value.rounded()))
        }
    }

    /// "Coût par heure, sur les 30 derniers jours"
    public static func hoursSubtitle(_ measure: Measure, _ period: Period) -> String {
        let what = switch measure {
        case .dollars: "Coût par heure"
        case .tokens: "Tokens par heure"
        case .responses: "Réponses par heure"
        }
        return "\(what), \(UsageText.span(period))"
    }

    /// "Coût moyen par jour actif, sur les 30 derniers jours"
    public static func weekdaysSubtitle(_ measure: Measure, _ period: Period) -> String {
        let what = switch measure {
        case .dollars: "Coût moyen par jour actif"
        case .tokens: "Tokens en moyenne par jour actif"
        case .responses: "Réponses en moyenne par jour actif"
        }
        return "\(what), \(UsageText.span(period))"
    }

    /// "de 14 h à 15 h", "de 23 h à minuit"
    public static func hourSpan(_ hour: Int) -> String {
        "de \(Formats.hour(hour)) à \(hour >= 23 ? "minuit" : Formats.hour(hour + 1))"
    }

    /// "12,40 $ de 14 h à 15 h", "Aucune réponse de 3 h à 4 h"
    public static func hour(_ usage: HourUsage, _ measure: Measure) -> String {
        let when = hourSpan(usage.hour)
        guard usage.totals.responses > 0 else { return "Aucune réponse \(when)" }
        if measure == .dollars, usage.totals.cost <= 0 { return "Aucun coût connu \(when)" }
        return "\(value(usage.totals.value(measure), measure)) \(when)"
    }

    /// "lundi" … "dimanche"
    public static func weekdayName(_ weekday: Int) -> String {
        ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"][min(max(weekday, 1), 7) - 1]
    }

    /// "En moyenne 12,40 $ le lundi, sur 4 lundis actifs", "Aucun lundi actif"
    public static func weekday(_ usage: WeekdayUsage, _ measure: Measure) -> String {
        let name = weekdayName(usage.weekday)
        guard usage.activeDays > 0 else { return "Aucun \(name) actif" }
        let count = "sur \(Formats.integer(usage.activeDays)) \(name)\(usage.activeDays > 1 ? "s actifs" : " actif")"
        if measure == .dollars, usage.totals.cost <= 0 { return "Aucun coût connu le \(name), \(count)" }
        return "En moyenne \(value(usage.average(measure), measure)) le \(name), \(count)"
    }

    /// "12 jours", "1 jour"
    public static func days(_ count: Int) -> String {
        "\(Formats.integer(count))\(nbsp)jour\(count > 1 ? "s" : "")"
    }

    /// "Série en cours : 12 jours", "Série en cours : aucune"
    public static func current(_ streaks: Streaks) -> String {
        "Série en cours\(nbsp): \(streaks.current > 0 ? days(streaks.current) : "aucune")"
    }

    /// "Plus longue série : 31 jours, du 2 septembre au 2 octobre 2026", nil without any.
    public static func longest(_ streaks: Streaks) -> String? {
        guard let streak = streaks.longest else { return nil }
        return "Plus longue série\(nbsp): \(days(streak.length)), \(range(streak.first, streak.last))"
    }

    /// "le 2 septembre 2026", "du 2 au 14 septembre 2026",
    /// "du 2 septembre au 2 octobre 2026", "du 28 décembre 2025 au 3 janvier 2026"
    public static func range(_ first: DayKey, _ last: DayKey) -> String {
        if first == last { return "le \(Formats.dayMonthYear(first))" }
        if first.year != last.year { return "du \(Formats.dayMonthYear(first)) au \(Formats.dayMonthYear(last))" }
        if first.month != last.month { return "du \(Formats.dayMonth(first)) au \(Formats.dayMonthYear(last))" }
        return "du \(first.day == 1 ? "1er" : "\(first.day)") au \(Formats.dayMonthYear(last))"
    }

    /// "Activité de 9 h 05 à 23 h 40", "Activité à 9 h 05", nil for a day with no response.
    public static func activeHours(_ detail: DayDetail, timeZone: TimeZone = .autoupdatingCurrent) -> String? {
        guard let first = detail.first, let last = detail.last, detail.totals.responses > 0 else { return nil }
        let start = Formats.clock(first, timeZone: timeZone), end = Formats.clock(last, timeZone: timeZone)
        return start == end ? "Activité à \(start)" : "Activité de \(start) à \(end)"
    }

    /// "12,40 $ · 12,3 k tokens · 84 réponses", with "Aucun coût connu" when nothing has a price.
    public static func dayTotals(_ detail: DayDetail) -> String {
        let cost = detail.totals.cost > 0 ? Formats.dollars(detail.totals.cost) : "Aucun coût connu"
        return "\(cost) · \(UsageText.detail(detail.totals))"
    }
}
