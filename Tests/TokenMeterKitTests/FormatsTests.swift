import Foundation
import Testing
@testable import TokenMeterKit

private let nb = "\u{00A0}"
private let th = "\u{202F}"

@Test func dollarsUseCommaAndNoBreakSpace() {
    #expect(Formats.dollars(12.4) == "12,40\(nb)$")
    #expect(Formats.dollars(0) == "0,00\(nb)$")
    #expect(Formats.dollars(1234.56) == "1\(th)234,56\(nb)$")
    #expect(Formats.dollars(1_234_567.891) == "1\(th)234\(th)567,89\(nb)$")
    #expect(Formats.dollars(0.005) == "0,01\(nb)$")
    #expect(Formats.dollars(0.004) == "0,00\(nb)$")
    #expect(Formats.dollars(999.999) == "1\(th)000,00\(nb)$")
}

@Test func tokensExactThenKThenM() {
    #expect(Formats.tokens(8450) == "8\(th)450\(nb)tokens")
    #expect(Formats.tokens(9999) == "9\(th)999\(nb)tokens")
    #expect(Formats.tokens(10_000) == "10,0\(nb)k\(nb)tokens")
    #expect(Formats.tokens(12_345) == "12,3\(nb)k\(nb)tokens")
    #expect(Formats.tokens(999_949) == "999,9\(nb)k\(nb)tokens")
    #expect(Formats.tokens(999_950) == "1,0\(nb)M\(nb)tokens")
    #expect(Formats.tokens(1_000_000) == "1,0\(nb)M\(nb)tokens")
    #expect(Formats.tokens(1_234_567) == "1,2\(nb)M\(nb)tokens")
    #expect(Formats.tokens(4_200_000_000) == "4\(th)200,0\(nb)M\(nb)tokens")
    #expect(Formats.tokens(1) == "1\(nb)token")
    #expect(Formats.tokens(0) == "0\(nb)token")
}

@Test func responsesAgreeInNumber() {
    #expect(Formats.responses(0) == "0\(nb)réponse")
    #expect(Formats.responses(1) == "1\(nb)réponse")
    #expect(Formats.responses(2) == "2\(nb)réponses")
    #expect(Formats.responses(84) == "84\(nb)réponses")
    #expect(Formats.responses(12_345) == "12\(th)345\(nb)réponses")
}

@Test func longDateInFrench() {
    #expect(Formats.longDate(DayKey(year: 2026, month: 11, day: 3)) == "mardi 3 novembre 2026")
    #expect(Formats.longDate(DayKey(year: 2026, month: 12, day: 1)) == "mardi 1er décembre 2026")
    #expect(Formats.longDate(DayKey(year: 2026, month: 2, day: 28)) == "samedi 28 février 2026")
    #expect(Formats.longDate(DayKey(year: 2026, month: 11, day: 29)) == "dimanche 29 novembre 2026")
    #expect(Formats.longDate(DayKey(year: 2026, month: 11, day: 30)) == "lundi 30 novembre 2026")
}

@Test func shortMonthsAndWeekdays() {
    #expect((1...12).map(Formats.monthShort) == ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."])
    #expect((1...7).map(Formats.weekdayShort) == ["lun.", "mar.", "mer.", "jeu.", "ven.", "sam.", "dim."])
}
