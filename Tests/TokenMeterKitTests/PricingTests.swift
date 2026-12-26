import Foundation
import Testing
@testable import TokenMeterKit

// S-002: what a response is worth in dollars.

private let million = 1_000_000
private let table = PriceTable.standard

private func cost(_ t: TokenCounts, _ model: String, fast: Bool = false, geo: String? = nil, long: Bool = false) -> Double? {
    table.cost(t, model: model, isFast: fast, inferenceGeo: geo, longPrompt: long)
}

private func close(_ a: Double?, _ b: Double) -> Bool {
    guard let a else { return false }
    return abs(a - b) < 1e-9
}

@Test func oneMillionInputOrOutputOnOpus55() {
    #expect(close(cost(TokenCounts(input: million), "claude-opus-5-5"), 4))
    #expect(close(cost(TokenCounts(output: million), "claude-opus-5-5"), 20))
}

@Test func cacheWritesAndReads() {
    #expect(close(cost(TokenCounts(cacheWrite1h: million), "claude-opus-5-5"), 8))
    #expect(close(cost(TokenCounts(cacheWrite5m: million), "claude-opus-5-5"), 5))
    #expect(close(cost(TokenCounts(cacheRead: million), "claude-fable-5-2"), 0.20))
}

@Test func haikuTierSwitchesAbove100000() {
    func haiku(prompt: Int) -> TokenCounts { TokenCounts(input: prompt, output: 1000) }
    let atLimit = haiku(prompt: 100_000)
    let above = haiku(prompt: 100_001)
    #expect(atLimit.promptLength == 100_000)
    #expect(close(table.cost(of: response(atLimit, "claude-haiku-5-5")), 100_000 * 0.10 / 1e6 + 1000 * 0.50 / 1e6))
    #expect(close(table.cost(of: response(above, "claude-haiku-5-5")), 100_001 * 0.50 / 1e6 + 1000 * 2.50 / 1e6))
    // output does not count toward the prompt; cache does
    #expect(close(table.cost(of: response(TokenCounts(input: 1, output: 500_000), "claude-haiku-5-5")), 1 * 0.10 / 1e6 + 500_000 * 0.50 / 1e6))
    let cached = TokenCounts(input: 40_000, cacheWrite5m: 30_000, cacheWrite1h: 20_000, cacheRead: 10_001)
    #expect(cached.promptLength == 100_001)
    #expect(close(table.cost(of: response(cached, "claude-haiku-5-5")),
                  (40_000 * 0.50 + 30_000 * 0.625 + 20_000 * 1 + 10_001 * 0.05) / 1e6))
    #expect(PriceTable.longPromptThreshold == 100_000)
}

@Test func haikuPricesByTier() {
    #expect(table.price(for: "claude-haiku-5-5", longPrompt: false) == Price(input: 0.10, cacheWrite5m: 0.125, cacheWrite1h: 0.20, cacheRead: 0.01, output: 0.50))
    #expect(table.price(for: "claude-haiku-5-5", longPrompt: true) == Price(input: 0.50, cacheWrite5m: 0.625, cacheWrite1h: 1, cacheRead: 0.05, output: 2.50))
    // other models have one tier only
    #expect(table.price(for: "claude-opus-5-5", longPrompt: true) == table.price(for: "claude-opus-5-5", longPrompt: false))
}

@Test func fastModeDoublesEveryPriceOnTheModelsThatHaveIt() {
    let all = TokenCounts(input: million, output: million, cacheWrite5m: million, cacheWrite1h: million, cacheRead: million)
    for model in ["claude-opus-5-5", "claude-opus-5", "claude-fable-5-2"] {
        let normal = cost(all, model)!
        #expect(close(cost(all, model, fast: true), normal * 2), "\(model)")
    }
}

@Test func fastModeDoesNothingOnAModelWithoutIt() {
    let t = TokenCounts(input: million, output: million, cacheRead: million)
    for model in ["claude-sonnet-5-5", "claude-haiku-5-5", "claude-opus-4-8", "claude-fable-5-1", "claude-haiku-4-5-20251001"] {
        #expect(cost(t, model, fast: true) == cost(t, model), "\(model)")
    }
}

@Test func webSearchesCostOneCentEachAndIgnoreSpeedAndGeo() {
    let t = TokenCounts(webSearches: 3)
    #expect(close(cost(t, "claude-opus-5-5"), 0.03))
    #expect(close(cost(t, "claude-opus-5-5", fast: true, geo: "us"), 0.03))
    #expect(PriceTable.webSearchPrice == 0.01)
}

@Test func usGeoMultipliesBy1_1ExceptOnHaiku45() {
    let t = TokenCounts(input: million, output: million)
    #expect(close(cost(t, "claude-opus-5-5", geo: "us"), 24 * 1.1))
    #expect(close(cost(t, "claude-opus-5-5", fast: true, geo: "us"), 24 * 2 * 1.1))
    #expect(close(cost(t, "claude-sonnet-5-5", geo: "us"), 12 * 1.1))
    #expect(close(cost(t, "claude-haiku-4-5-20251001", geo: "us"), 6))
    #expect(close(cost(t, "claude-opus-5-5", geo: "not_available"), 24))
    #expect(close(cost(t, "claude-opus-5-5", geo: nil), 24))
    #expect(close(cost(t, "claude-opus-5-5", geo: "eu"), 24))
}

@Test func tableCoversTheTenModelsOfTheLogs() {
    let expected: [String: [Double]] = [  // input, 5m, 1h, read, output
        "claude-opus-5-5": [4, 5, 8, 0.20, 20],
        "claude-opus-5": [5, 6.25, 10, 0.50, 25],
        "claude-opus-4-8": [5, 6.25, 10, 0.50, 25],
        "claude-fable-5-2": [8, 10, 16, 0.20, 40],
        "claude-fable-5-1": [10, 12.5, 20, 0.25, 50],
        "claude-fable-5": [10, 12.5, 20, 1, 50],
        "claude-sonnet-5-5": [2, 2.5, 4, 0.10, 10],
        "claude-sonnet-5": [2, 2.5, 4, 0.20, 10],
        "claude-haiku-5-5": [0.10, 0.125, 0.20, 0.01, 0.50],
        "claude-haiku-4-5-20251001": [1, 1.25, 2, 0.10, 5],
    ]
    for (model, v) in expected {
        let p = table.price(for: model, longPrompt: false)
        #expect(p == Price(input: v[0], cacheWrite5m: v[1], cacheWrite1h: v[2], cacheRead: v[3], output: v[4]), "\(model)")
    }
}

@Test func datedIdIsFoundWithoutItsDate() {
    #expect(table.price(for: "claude-haiku-4-5-20251001", longPrompt: false) == table.price(for: "claude-haiku-4-5", longPrompt: false))
    #expect(table.price(for: "claude-haiku-4-5", longPrompt: false) != nil)
    #expect(table.price(for: "claude-opus-5-5-20261201", longPrompt: false) == table.price(for: "claude-opus-5-5", longPrompt: false))
    // a date on an unknown model changes nothing
    #expect(table.price(for: "claude-nova-1-20261201", longPrompt: false) == nil)
    // not a date: 7 digits, or letters
    #expect(table.price(for: "claude-opus-5-5-2026120", longPrompt: false) == nil)
    #expect(table.price(for: "claude-opus-5-5-latest", longPrompt: false) == nil)
}

@Test func unknownModelGivesNilNeverZero() {
    #expect(cost(TokenCounts(input: million), "claude-nova-1") == nil)
    #expect(table.cost(of: response(TokenCounts(input: 5), "claude-nova-1")) == nil)
    #expect(table.price(for: "claude-nova-1", longPrompt: false) == nil)
    #expect(cost(TokenCounts(), "") == nil)
}

@Test func changingAPriceChangesTheCostWithoutReadingLogsAgain() {
    let r = response(TokenCounts(input: million), "claude-opus-5-5")
    #expect(close(PriceTable.standard.cost(of: r), 4))
    let cheaper = PriceTable(prices: ["claude-opus-5-5": Price(input: 1, cacheWrite5m: 1, cacheWrite1h: 1, cacheRead: 1, output: 1)])
    #expect(close(cheaper.cost(of: r), 1))
    #expect(r.tokens.input == million) // the response holds tokens only
}

@Test func costOfAResponseUsesItsOwnSpeedGeoAndTier() {
    var r = response(TokenCounts(input: million), "claude-opus-5-5")
    r.isFast = true
    r.inferenceGeo = "us"
    #expect(close(table.cost(of: r), 4 * 2 * 1.1))
}

private func response(_ tokens: TokenCounts, _ model: String) -> Response {
    Response(key: "k", timestamp: Date(timeIntervalSince1970: 0), model: model, sessionID: "s", isSubagent: false,
             cwd: nil, tokens: tokens, isFast: false, inferenceGeo: nil, stopReason: "end_turn")
}
