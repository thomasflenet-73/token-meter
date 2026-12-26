import Foundation

/// Every number and date shown goes through here (glossary, « Formats »).
/// Hand-written, not `NumberFormatter`, so the output never depends on the
/// Mac's region. Thousands are separated by a narrow no-break space (U+202F,
/// what fr_FR uses); the space before `$` and before a unit is a no-break
/// space (U+00A0).
public enum Formats {
    private static let thousands = "\u{202F}"
    private static let nbsp = "\u{00A0}"

    /// "12,40 $", "1 234,56 $"
    public static func dollars(_ value: Double) -> String {
        let cents = Int((abs(value) * 100).rounded())
        let sign = (cents > 0 && value < 0) ? "-" : ""
        let fraction = cents % 100
        return "\(sign)\(group(cents / 100)),\(fraction < 10 ? "0" : "")\(fraction)\(nbsp)$"
    }

    /// "8 450 tokens" up to 9 999, "12,3 k tokens", then "1,2 M tokens" from a million.
    public static func tokens(_ count: Int) -> String {
        let n = max(count, 0)
        let unit = n <= 1 ? "token" : "tokens"
        if n < 10_000 { return "\(group(n))\(nbsp)\(unit)" }
        let tenthsOfK = (Double(n) / 100).rounded()           // 12 345 -> 123 (12,3 k)
        if n < 1_000_000, tenthsOfK < 10_000 {
            return "\(decimal(Int(tenthsOfK)))\(nbsp)k\(nbsp)\(unit)"
        }
        let tenthsOfM = Int((Double(n) / 100_000).rounded())  // 1 234 567 -> 12 (1,2 M)
        return "\(decimal(tenthsOfM))\(nbsp)M\(nbsp)\(unit)"
    }

    /// The number of "tokens" without the word, for a column titled Tokens:
    /// "8 450", "12,3 k", "1,2 M".
    public static func tokenCount(_ count: Int) -> String {
        let text = tokens(count)
        for suffix in ["\(nbsp)tokens", "\(nbsp)token"] where text.hasSuffix(suffix) {
            return String(text.dropLast(suffix.count))
        }
        return text
    }

    /// "1 512"
    public static func integer(_ value: Int) -> String { group(value) }

    /// A share from 0 to 1: "42 %", "4,2 %", "< 0,1 %", "0 %".
    public static func percent(_ share: Double) -> String {
        let value = max(share, 0) * 100
        if value == 0 { return "0\(nbsp)%" }
        if value < 0.05 { return "<\(nbsp)0,1\(nbsp)%" }
        if value < 9.95 { return "\(decimal(Int((value * 10).rounded())))\(nbsp)%" }
        return "\(group(Int(value.rounded())))\(nbsp)%"
    }

    /// "3 nov. 2026", "1er déc. 2026"
    public static func shortDate(_ day: DayKey) -> String {
        "\(day.day == 1 ? "1er" : "\(day.day)")\(nbsp)\(monthShort(day.month))\(nbsp)\(day.year)"
    }

    /// "0 réponse", "1 réponse", "84 réponses"
    public static func responses(_ count: Int) -> String {
        "\(group(count))\(nbsp)réponse\(count > 1 ? "s" : "")"
    }

    /// "mardi 3 novembre 2026" ("1er décembre 2026" for the first of a month)
    public static func longDate(_ day: DayKey) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let noon = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12))!
        let weekday = (calendar.component(.weekday, from: noon) + 5) % 7 + 1  // Sunday 1 -> 7, Monday 2 -> 1
        let number = day.day == 1 ? "1er" : "\(day.day)"
        return "\(weekdayLong[weekday - 1]) \(number) \(monthLong[day.month - 1]) \(day.year)"
    }

        /// "2 septembre", "1er octobre"
    public static func dayMonth(_ day: DayKey) -> String {
        "\(day.day == 1 ? "1er" : "\(day.day)") \(monthLong[min(max(day.month, 1), 12) - 1])"
    }

    /// "2 septembre 2026", "1er octobre 2026"
    public static func dayMonthYear(_ day: DayKey) -> String {
        "\(dayMonth(day)) \(day.year)"
    }

    /// "9 h 05", "14 h 30": the time of `date` on the clock of `timeZone`.
    public static func clock(_ date: Date, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = parts.minute ?? 0
        return "\(parts.hour ?? 0)\(nbsp)h\(nbsp)\(minute < 10 ? "0" : "")\(minute)"
    }

    /// 0 to 23: "0 h", "14 h"
    public static func hour(_ hour: Int) -> String {
        "\(hour)\(nbsp)h"
    }

    /// 1 to 12: "janv." … "déc."
    public static func monthShort(_ month: Int) -> String {
        monthShortNames[min(max(month, 1), 12) - 1]
    }

    /// 1 = Monday to 7 = Sunday: "lun." … "dim."
    public static func weekdayShort(_ weekday: Int) -> String {
        weekdayShortNames[min(max(weekday, 1), 7) - 1]
    }

    // MARK: Helpers

    private static let monthShortNames = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."]
    private static let monthLong = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]
    private static let weekdayShortNames = ["lun.", "mar.", "mer.", "jeu.", "ven.", "sam.", "dim."]
    private static let weekdayLong = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]

    /// 1234567 -> "1 234 567"
    private static func group(_ n: Int) -> String {
        let digits = String(abs(n))
        var out = ""
        for (i, c) in digits.enumerated() {
            if i > 0, (digits.count - i) % 3 == 0 { out += thousands }
            out.append(c)
        }
        return n < 0 ? "-" + out : out
    }

    /// 123 -> "12,3"
    private static func decimal(_ tenths: Int) -> String {
        "\(group(tenths / 10)),\(tenths % 10)"
    }
}
