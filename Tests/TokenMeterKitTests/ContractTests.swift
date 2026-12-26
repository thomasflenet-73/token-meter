import Foundation
import Testing
@testable import TokenMeterKit

@Test func tokenTotalsAddUp() {
    let a = TokenCounts(input: 1, output: 2, cacheWrite5m: 3, cacheWrite1h: 4, cacheRead: 5, webSearches: 1)
    #expect(a.total == 15)
    #expect(a.promptLength == 13)
    #expect((a + a).total == 30)
}

@Test func dayKeysSortByDate() {
    #expect(DayKey(year: 2026, month: 1, day: 31) < DayKey(year: 2026, month: 2, day: 1))
    #expect(DayKey(year: 2026, month: 12, day: 1).description == "2026-12-01")
}
