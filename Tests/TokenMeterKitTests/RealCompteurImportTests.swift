import Foundation
import Testing
@testable import TokenMeterKit

/// P-016 on real data: the real logs of this Mac (read only), then a copy of
/// Compteur's real database, into a store in /tmp. Prints only counts and
/// dates, never a word of a conversation. Runs only with
/// TOKENMETER_COMPTEUR_COPY=<a copy of Compteur.sqlite, in /tmp> and
/// TOKENMETER_REAL_STORE=<a new file in /tmp>. The day by day comparison is
/// made outside the app, by a script of its own.
@Test(.enabled(if: ProcessInfo.processInfo.environment["TOKENMETER_COMPTEUR_COPY"] != nil))
func importARealCopyOfCompteur() async throws {
    let env = ProcessInfo.processInfo.environment
    let copy = URL(fileURLWithPath: try #require(env["TOKENMETER_COMPTEUR_COPY"]))
    let store = URL(fileURLWithPath: try #require(env["TOKENMETER_REAL_STORE"]))
    #expect(copy.path.hasPrefix("/tmp") || copy.path.hasPrefix("/private/tmp"))
    #expect(store.path.hasPrefix("/tmp") || store.path.hasPrefix("/private/tmp"))
    let before = try Data(contentsOf: copy)
    let engine = LogEngine.standard(databaseURL: store, timeZone: TimeZone(identifier: "Europe/Paris")!)
    for await event in engine.start() { if case .finished = event { break } }
    let read = try await engine.rawTotals().responses
    let result = try await engine.importCompteur(from: copy)
    let second = try await engine.importCompteur(from: copy)
    let after = try await engine.rawTotals().responses
    print("REAL logs read: \(read) responses; Compteur: \(result.read) read, \(result.added) added, \(result.server) of the server; again: \(second.added) added; total \(after)")
    // P-014: the totals with the prices of the bundled table, each day at its own price.
    let days = try await engine.dailyUsage()
    let cost = days.values.reduce(0) { $0 + $1.cost }
    let unknown = days.values.reduce(0) { $0 + $1.unknownPriceResponses }
    print("REAL days: \(days.count), cost \(String(format: "%.6f", cost)) $, unknown-price responses \(unknown)")
    for (day, usage) in days.sorted(by: { $0.key < $1.key }) {
        print("REAL day \(day) \(usage.responses) \(usage.tokens) \(String(format: "%.6f", usage.cost)) \(usage.unknownPriceResponses)")
    }
    #expect(second.added == 0)
    #expect(after == read + result.added)
    #expect(try Data(contentsOf: copy) == before)
    await engine.close()
}
