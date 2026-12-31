import Foundation
import Testing
@testable import TokenMeterKit

private let nb = "\u{00A0}"   // no-break space
private let th = "\u{202F}"   // narrow no-break space, the French thousands separator

/// Numbers, dates, plurals and the first day of the week come from the Mac's
/// settings: words from its language, the rest from its region. Each test
/// names its language and region, so none depends on the Mac it runs on.
@Suite struct FormatsTests {
    private let fr = Langs.fr, us = Langs.enUS, enFR = Langs.enFR
    private let tuesday = DayKey(year: 2026, month: 12, day: 1)

    @Test func dollarsFollowTheRegion() {
        #expect(Formats.dollars(12.4, lang: fr) == "12,40\(nb)$")
        #expect(Formats.dollars(1234.56, lang: fr) == "1\(th)234,56\(nb)$")
        #expect(Formats.dollars(0, lang: fr) == "0,00\(nb)$")
        #expect(Formats.dollars(999.999, lang: fr) == "1\(th)000,00\(nb)$")
        #expect(Formats.dollars(12.4, lang: us) == "$12.40")
        // The large widgets: no cents from 10 dollars.
        #expect(Formats.roundDollars(1234.56, lang: fr) == "1\(th)235\(nb)$")
        #expect(Formats.roundDollars(117.48, lang: us) == "$117")
        #expect(Formats.roundDollars(1.45, lang: us) == "$1.45")
        #expect(Formats.dollars(1_234_567.891, lang: us) == "$1,234,567.89")
        // English words, French region: the French way of writing numbers.
        #expect(Formats.dollars(1234.56, lang: enFR) == "$1\(nb)234,56")
    }

    @Test func tokensExactThenShort() {
        #expect(Formats.tokens(8450, lang: fr) == "8\(th)450 tokens")
        #expect(Formats.tokens(8450, lang: us) == "8,450 tokens")
        #expect(Formats.tokens(9999, lang: us) == "9,999 tokens")
        #expect(Formats.tokens(10_000, lang: fr) == "10\(nb)k tokens")
        #expect(Formats.tokens(10_000, lang: us) == "10K tokens")
        #expect(Formats.tokens(12_345, lang: fr) == "12,3\(nb)k tokens")
        #expect(Formats.tokens(12_345, lang: us) == "12.3K tokens")
        #expect(Formats.tokens(12_345, lang: enFR) == "12,3K tokens")
        #expect(Formats.tokens(999_949, lang: us) == "999.9K tokens")
        #expect(Formats.tokens(1_234_567, lang: fr) == "1,2\(nb)M tokens")
        #expect(Formats.tokens(1_234_567, lang: us) == "1.2M tokens")
        #expect(Formats.tokens(4_200_000_000, lang: us) == "4.2B tokens")
    }

    /// French puts 0 and 1 in the singular, English only 1.
    @Test func pluralsFollowTheLanguage() {
        #expect(Formats.tokens(1, lang: fr) == "1 token")
        #expect(Formats.tokens(0, lang: fr) == "0 token")
        #expect(Formats.tokens(1, lang: us) == "1 token")
        #expect(Formats.tokens(0, lang: us) == "0 tokens")
        #expect(Formats.responses(0, lang: fr) == "0 réponse")
        #expect(Formats.responses(1, lang: fr) == "1 réponse")
        #expect(Formats.responses(2, lang: fr) == "2 réponses")
        #expect(Formats.responses(12_345, lang: fr) == "12\(th)345 réponses")
        #expect(Formats.responses(0, lang: us) == "0 responses")
        #expect(Formats.responses(1, lang: us) == "1 response")
        #expect(Formats.responses(12_345, lang: us) == "12,345 responses")
        #expect(HabitText.days(1, lang: fr) == "1 jour" && HabitText.days(2, lang: fr) == "2 jours")
        #expect(HabitText.days(1, lang: us) == "1 day" && HabitText.days(0, lang: us) == "0 days")
        #expect(HeatmapText.sessions(1, lang: fr) == "1 session" && HeatmapText.sessions(3, lang: us) == "3 sessions")
    }

    @Test func percentsAndChanges() {
        #expect(Formats.percent(0.42, lang: fr) == "42\(nb)%")
        #expect(Formats.percent(0.42, lang: us) == "42%")
        #expect(Formats.percent(0.0001, lang: us) == "< 0.1%")
        #expect(Formats.change(0.12, lang: fr) == "+12\(nb)%")
        #expect(Formats.change(-0.08, lang: us) == "-8%")
    }

    @Test func datesFollowTheRegion() {
        #expect(Formats.longDate(DayKey(year: 2026, month: 11, day: 3), lang: fr) == "mardi 3 novembre 2026")
        #expect(Formats.longDate(tuesday, lang: fr) == "mardi 1 décembre 2026")
        #expect(Formats.longDate(DayKey(year: 2026, month: 2, day: 28), lang: fr) == "samedi 28 février 2026")
        #expect(Formats.longDate(tuesday, lang: us) == "Tuesday, December 1, 2026")
        #expect(Formats.longDate(tuesday, lang: enFR) == "Tuesday 1 December 2026")
        #expect(Formats.shortDate(tuesday, lang: fr) == "1 déc. 2026")
        #expect(Formats.shortDate(tuesday, lang: us) == "Dec 1, 2026")
        #expect(Formats.shortDayMonth(tuesday, lang: fr) == "1 déc.")
        #expect(Formats.shortDayMonth(tuesday, lang: us) == "Dec 1")
        #expect(Formats.dayMonth(tuesday, lang: fr) == "1 décembre")
        #expect(Formats.dayMonthYear(tuesday, lang: us) == "December 1, 2026")
        #expect(Formats.capitalized(Formats.longDate(tuesday, lang: fr), lang: fr) == "Mardi 1 décembre 2026")
    }

    @Test func hoursFollowTheRegionsClock() {
        let morning = ISO8601DateFormatter().date(from: "2026-11-30T08:05:10Z")!   // 9:05 in Paris
        #expect(Formats.clock(morning, lang: fr) == "09:05")
        #expect(Formats.clock(morning, lang: us) == "9:05\(th)AM")
        #expect(Formats.hour(0, lang: fr) == "0 h" && Formats.hour(14, lang: fr) == "14 h")
        #expect(Formats.hour(0, lang: us) == "12\(th)AM" && Formats.hour(14, lang: us) == "2\(th)PM")
        // A region that writes the hour as a bare number gets the minutes.
        #expect(Formats.hour(9, lang: enFR) == "09:00")
    }

    @Test func monthAndWeekdayNames() {
        #expect((1...12).map { Formats.monthShort($0, lang: fr) } == ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."])
        #expect((1...7).map { Formats.weekdayShort($0, lang: fr) } == ["lun.", "mar.", "mer.", "jeu.", "ven.", "sam.", "dim."])
        #expect((1...7).map { Formats.weekdayShort($0, lang: us) } == ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])
        #expect(Formats.weekdayName(7, lang: fr) == "dimanche" && Formats.weekdayName(1, lang: us) == "Monday")
    }

    /// The first day of the week: Monday in France, Sunday in the United States.
    @Test func firstDayOfTheWeekFollowsTheRegion() {
        #expect(fr.firstWeekday == 1 && fr.weekdays == [1, 2, 3, 4, 5, 6, 7])
        #expect(us.firstWeekday == 7 && us.weekdays == [7, 1, 2, 3, 4, 5, 6])
        #expect(enFR.firstWeekday == 1)
        #expect(us.row(of: 7) == 0 && us.row(of: 2) == 2 && fr.row(of: 2) == 1)
        // Chosen apart from the region (System Settings > Language & Region).
        var saturday = fr.calendar
        saturday.firstWeekday = 7
        #expect(Lang(bundle: fr.bundle, locale: fr.locale, calendar: saturday).weekdays.first == 6)
    }

    /// The app's `Lang.current` takes the Mac's language, region and first day.
    @Test func currentFollowsTheMac() {
        let current = Lang.current
        #expect(current.bundle == Bundle.main)
        #expect(current.locale.identifier == Locale.autoupdatingCurrent.identifier)
        #expect(current.calendar.firstWeekday == Calendar.autoupdatingCurrent.firstWeekday)
        #expect(current.calendar.timeZone == TimeZone.autoupdatingCurrent)
        #expect(current.calendar.identifier == .gregorian)
        #expect(Formats.dollars(12.4) == Formats.dollars(12.4, lang: current))
    }

    /// Words come from the language, numbers from the region: the same
    /// sentence in English with an American and a French region.
    @Test func wordsAndNumbersAreTwoSettings() {
        let day = DayKey(year: 2026, month: 11, day: 3)
        let usage = DayUsage(responses: 1, tokens: 12_345, cost: 1234.5)
        #expect(HeatmapText.sentence(day: day, usage: usage, measure: .dollars, lang: us) == "$1,234.50 on Tuesday, November 3, 2026")
        #expect(HeatmapText.sentence(day: day, usage: usage, measure: .dollars, lang: enFR) == "$1\(nb)234,50 on Tuesday 3 November 2026")
        #expect(HeatmapText.sentence(day: day, usage: usage, measure: .dollars, lang: fr) == "1\(th)234,50\(nb)$ le mardi 3 novembre 2026")
    }

    /// An empty period asks for a longer one, except on All, which has none.
    @Test func noLongerPeriodOnAll() {
        #expect(UsageText.noResponses(.days30, lang: us).hasSuffix("Choose a longer period."))
        #expect(!UsageText.noResponses(.all, lang: us).contains("longer"))
        #expect(!UsageText.noResponses(.all, lang: fr).contains("plus longue"))
    }
}
