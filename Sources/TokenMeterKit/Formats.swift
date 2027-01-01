import Foundation

/// Every number and date shown goes through here (glossary, « Formats »).
/// Apple's formats, in the region of `lang`: "$1,234.56" for an American,
/// "1 234,56 $" for a French person. Words come from the catalog in the
/// language of `lang`. Nothing is written by hand.
public enum Formats {
    /// The separator of a list of figures: "12.3K tokens · 84 responses". The
    /// same in every language.
    public static let separator = " · "

    /// "$12.40", "12,40 $": dollars with cents, the narrow "$" sign. Rounded
    /// by `Cents`, so an amount and the panel that explains it never differ by a cent.
    public static func dollars(_ value: Double, lang: Lang = .current) -> String {
        dollars(cents: Cents.of(value), lang: lang)
    }

    /// The same, from whole cents.
    public static func dollars(cents: Int, lang: Lang = .current) -> String {
        (Double(cents) / 100).formatted(.currency(code: "USD").presentation(.narrow).locale(lang.locale))
    }

    /// "$117", "117 $" from 10 dollars, with cents below ("$1.45"): the desktop
    /// widgets, read from afar.
    public static func roundDollars(_ value: Double, lang: Lang = .current) -> String {
        guard value >= 10 else { return dollars(value, lang: lang) }
        return value.formatted(.currency(code: "USD").presentation(.narrow).precision(.fractionLength(0)).locale(lang.locale))
    }

    /// "8,450 tokens" up to 9,999, then "12.3K tokens", "1.2M tokens"
    /// (French: "8 450 tokens", "12,3 k tokens", "1,2 M tokens").
    public static func tokens(_ count: Int, lang: Lang = .current) -> String {
        let n = max(count, 0)
        if n < 10_000 { return lang.text("\(n) tokens", comment: "A count of tokens, up to 9,999") }
        let short = compact(n, lang: lang)
        return lang.text("\(short) tokens", comment: "A rounded count of tokens: 12.3K tokens, 1.2M tokens")
    }

    /// The number of tokens without the word, for a column titled Tokens:
    /// "8,450", "12.3K", "1.2M".
    public static func tokenCount(_ count: Int, lang: Lang = .current) -> String {
        let n = max(count, 0)
        return n < 10_000 ? integer(n, lang: lang) : compact(n, lang: lang)
    }

    /// "1,512"
    public static func integer(_ value: Int, lang: Lang = .current) -> String {
        value.formatted(.number.locale(lang.locale))
    }

    /// A share from 0 to 1: "42%", "4.2%", "< 0.1%", "0%" (French: "42 %", "4,2 %").
    public static func percent(_ share: Double, lang: Lang = .current) -> String {
        let value = max(share, 0)
        if value == 0 { return value.formatted(.percent.precision(.fractionLength(0)).locale(lang.locale)) }
        if value < 0.0005 {
            let least = 0.001.formatted(.percent.precision(.fractionLength(1)).locale(lang.locale))
            return lang.text("< \(least)", comment: "A share too small to show: less than 0.1%")
        }
        let digits = value < 0.0995 ? 1 : 0
        return value.formatted(.percent.precision(.fractionLength(digits)).locale(lang.locale))
    }

    /// "+12%", "−8%": a change against the span before, with its sign.
    public static func change(_ ratio: Double, lang: Lang = .current) -> String {
        ratio.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always()).locale(lang.locale))
    }

    /// "1 réponse", "84 réponses", "1 response", "84 responses"
    public static func responses(_ count: Int, lang: Lang = .current) -> String {
        lang.text("\(count) responses", comment: "A count of responses")
    }

    /// "Nov 3, 2026", "3 nov. 2026"
    public static func shortDate(_ day: DayKey, lang: Lang = .current) -> String {
        date(day, lang).formatted(style(lang).day().month(.abbreviated).year())
    }

    /// "Tuesday, November 3, 2026", "mardi 3 novembre 2026"
    public static func longDate(_ day: DayKey, lang: Lang = .current) -> String {
        date(day, lang).formatted(style(lang).weekday(.wide).day().month(.wide).year())
    }

    /// "Nov 3", "3 nov.": under a bar.
    public static func shortDayMonth(_ day: DayKey, lang: Lang = .current) -> String {
        date(day, lang).formatted(style(lang).day().month(.abbreviated))
    }

    /// "September 2", "2 septembre"
    public static func dayMonth(_ day: DayKey, lang: Lang = .current) -> String {
        date(day, lang).formatted(style(lang).day().month(.wide))
    }

    /// "September 2, 2026", "2 septembre 2026"
    public static func dayMonthYear(_ day: DayKey, lang: Lang = .current) -> String {
        date(day, lang).formatted(style(lang).day().month(.wide).year())
    }

    /// "9:05 AM", "09:05": the time of `date` on the clock of `lang`.
    public static func clock(_ date: Date, lang: Lang = .current) -> String {
        date.formatted(style(lang).hour().minute())
    }

    /// 0 to 23, an hour of the clock as the region writes it alone:
    /// "12 AM", "2 PM" (American), "0 h", "14 h" (French). A region that
    /// writes a bare number ("14" in Britain) gets the minutes too, "14:00",
    /// so the number reads as an hour.
    public static func hour(_ hour: Int, lang: Lang = .current) -> String {
        let parts = DateComponents(year: 2026, month: 1, day: 15, hour: min(max(hour, 0), 23))
        let date = lang.calendar.date(from: parts) ?? .now
        let formatter = DateFormatter()
        formatter.locale = lang.locale
        formatter.calendar = lang.calendar
        formatter.timeZone = lang.calendar.timeZone
        let alone = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: lang.locale) ?? "H"
        if alone.contains(where: { !"Hhk K".contains($0) }) {
            // "HH 'h'" -> "H 'h'": "9 h", not "09 h".
            formatter.dateFormat = alone.replacingOccurrences(of: "HH", with: "H")
        } else {
            formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: lang.locale) ?? "HH:mm"
        }
        return formatter.string(from: date)
    }

    /// 1 to 12: "Jan" … "Dec", "janv." … "déc."
    public static func monthShort(_ month: Int, lang: Lang = .current) -> String {
        lang.calendar.shortStandaloneMonthSymbols[min(max(month, 1), 12) - 1]
    }

    /// 1 = Monday to 7 = Sunday: "Mon" … "Sun", "lun." … "dim."
    public static func weekdayShort(_ weekday: Int, lang: Lang = .current) -> String {
        lang.calendar.shortStandaloneWeekdaySymbols[min(max(weekday, 1), 7) % 7]
    }

    /// 1 = Monday to 7 = Sunday: "Monday", "lundi"
    public static func weekdayName(_ weekday: Int, lang: Lang = .current) -> String {
        lang.calendar.standaloneWeekdaySymbols[min(max(weekday, 1), 7) % 7]
    }

    /// "mardi 3 novembre" -> "Mardi 3 novembre": a sentence starts with a capital.
    public static func capitalized(_ text: String, lang: Lang = .current) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased(with: lang.locale) + text.dropFirst()
    }

    // MARK: Helpers

    /// 12,345 -> "12.3K", 1,234,567 -> "1.2M" (French "12,3 k", "1,2 M").
    /// A file size: "46.2 MB", "46,2 Mo".
    public static func bytes(_ count: Int64, lang: Lang = .current) -> String {
        count.formatted(.byteCount(style: .file).locale(lang.locale))
    }

    /// A price per million tokens, to the cent or finer when it needs it:
    /// "$15.00", "$0.075" ("15,00 $", "0,075 $").
    public static func pricePerMillion(_ value: Double, lang: Lang = .current) -> String {
        value.formatted(.currency(code: "USD").presentation(.narrow).precision(.fractionLength(2...4)).locale(lang.locale))
    }

    /// A date and its time: "27 déc. 2026 à 09:05", "Dec 27, 2026 at 9:05 AM".
    public static func dateAndTime(_ date: Date, lang: Lang = .current) -> String {
        date.formatted(style(lang).year().month(.abbreviated).day().hour().minute())
    }

    private static func compact(_ n: Int, lang: Lang) -> String {
        n.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)).locale(lang.locale))
    }

    private static func style(_ lang: Lang) -> Date.FormatStyle {
        Date.FormatStyle(locale: lang.locale, calendar: lang.calendar, timeZone: lang.calendar.timeZone)
    }

    /// Noon of the day on the clock of `lang`: no time zone moves it to another day.
    private static func date(_ day: DayKey, _ lang: Lang) -> Date {
        day.date(calendar: lang.calendar)
    }
}
