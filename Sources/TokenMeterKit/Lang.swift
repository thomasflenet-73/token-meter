import Foundation

/// The language and the habits every text is written with.
///
/// Words follow the Mac's language, numbers, dates and the first day of the
/// week follow its region: two settings, which can differ (English words with
/// a French region gives "Tuesday 1 December 2026" and "$1 234,50").
///
/// The words live in one catalog, `Localization/Localizable.xcstrings`
/// (English is the base language, French the first translation). `build.sh`
/// compiles it into the app's `en.lproj` and `fr.lproj`. Every sentence is
/// written whole, with holes, never put together from pieces: see
/// `docs/LANGUES.md`.
///
/// The app uses `Lang.current`. Tests build one for a fixed language and
/// region, so they never depend on the Mac they run on.
public struct Lang: @unchecked Sendable {
    /// Where the words are: `Bundle.main` in the app (it picks the language),
    /// one language's `.lproj` folder in tests.
    public let bundle: Bundle
    /// Numbers, dates, plural rules.
    public let locale: Locale
    /// Gregorian, with the region's first day of the week and the Mac's time zone.
    public let calendar: Calendar

    public init(bundle: Bundle, locale: Locale, calendar: Calendar? = nil) {
        self.bundle = bundle
        self.locale = locale
        if let calendar {
            self.calendar = calendar
        } else {
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.locale = locale
            gregorian.timeZone = .autoupdatingCurrent
            self.calendar = gregorian
        }
    }

    /// The Mac's language, region, first day of the week and time zone, as
    /// System Settings > General > Language & Region sets them.
    public static var current: Lang {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .autoupdatingCurrent
        calendar.timeZone = .autoupdatingCurrent
        // The first day of the week can be chosen apart from the region.
        calendar.firstWeekday = Calendar.autoupdatingCurrent.firstWeekday
        calendar.minimumDaysInFirstWeek = Calendar.autoupdatingCurrent.minimumDaysInFirstWeek
        return Lang(bundle: .main, locale: .autoupdatingCurrent, calendar: calendar)
    }

    /// The same language and region on another clock (a fixed day for tests).
    public func with(timeZone: TimeZone) -> Lang {
        var calendar = calendar
        calendar.timeZone = timeZone
        return Lang(bundle: bundle, locale: locale, calendar: calendar)
    }

    /// A sentence from the catalog, its holes filled with this region's numbers.
    public func text(_ value: String.LocalizationValue, comment: StaticString? = nil) -> String {
        String(localized: value, table: nil, bundle: bundle, locale: locale, comment: comment)
    }

    /// The first day of the week, 1 = Monday … 7 = Sunday (the numbering of `DayKey.weekday`).
    public var firstWeekday: Int { (calendar.firstWeekday + 5) % 7 + 1 }

    /// The seven days of a week in the region's order, 1 = Monday … 7 = Sunday.
    public var weekdays: [Int] { (0..<7).map { (firstWeekday - 1 + $0) % 7 + 1 } }

    /// The row of a weekday on the map, 0 for the first day of the week.
    public func row(of weekday: Int) -> Int { (weekday - firstWeekday + 7) % 7 }
}
