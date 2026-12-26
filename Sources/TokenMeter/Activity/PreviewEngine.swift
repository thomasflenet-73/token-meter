import TokenMeterKit
import Foundation
import os

/// A stand-in for the real engine (lot `lecture`): invents one year of usage,
/// the same on every run (fixed seed, today = the day it is given). It has
/// empty days, a streak of 12 days, a few peaks, and a few days of responses
/// with unknown prices. The chef swaps it for `LogEngine` at integration: see
/// the single line in `AppModel` (Models.swift).
///
/// `APP_PREVIEW_READING=1` plays a first read (0 to 1 512 sessions in about
/// 6 seconds), with the map filling in as it goes.
nonisolated final class PreviewEngine: UsageEngine, Sendable {
    static let sessionCount = 1_512

    private let days: [(DayKey, DayUsage)]
    private let playsReading: Bool
    /// Share of the year already "read", from 0 to 1.
    private let progress = OSAllocatedUnfairLock(initialState: 1.0)

    init(today: Date, playsReading: Bool = ProcessInfo.processInfo.environment["APP_PREVIEW_READING"] == "1") {
        self.playsReading = playsReading
        days = Self.year(today: today)
        if playsReading { progress.withLock { $0 = 0 } }
    }

    func start() -> AsyncStream<EngineEvent> {
        AsyncStream { continuation in
            guard playsReading else {
                continuation.yield(.finished(sessions: Self.sessionCount, unreadable: []))
                return
            }
            let task = Task {
                let steps = 60
                continuation.yield(.reading(done: 0, total: Self.sessionCount))
                for step in 1...steps {
                    try? await Task.sleep(for: .milliseconds(100))
                    progress.withLock { $0 = Double(step) / Double(steps) }
                    continuation.yield(.reading(done: Self.sessionCount * step / steps, total: Self.sessionCount))
                }
                continuation.yield(.finished(sessions: Self.sessionCount, unreadable: []))
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func dailyUsage() async throws -> [DayKey: DayUsage] {
        let share = progress.withLock { $0 }
        let count = Int((Double(days.count) * share).rounded())
        return Dictionary(uniqueKeysWithValues: days.prefix(count).map { ($0.0, $0.1) })
    }

    // MARK: The invented year

    /// Small deterministic generator (SplitMix64).
    private struct Generator {
        var state: UInt64
        mutating func next() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53)
        }
    }

    private static func year(today: Date) -> [(DayKey, DayUsage)] {
        let calendar = Calendar.current
        var random = Generator(state: 2026_1201)
        var result: [(DayKey, DayUsage)] = []
        // 365 days, oldest first. The first 9 are before the "first journal".
        for offset in stride(from: -364, through: 0, by: 1) {
            let date = calendar.date(byAdding: .day, value: offset, to: today)!
            let day = DayKey(date, calendar: calendar)
            let index = offset + 364
            let weekday = (calendar.component(.weekday, from: date) + 5) % 7   // 0 = Monday
            let inStreak = (200..<212).contains(index)
            var chance = weekday >= 5 ? 0.45 : 0.82
            if inStreak || [40, 100, 120, 180, 240, 300, 340, 362, 363, 364].contains(index) { chance = 1 }
            if index < 9 { chance = 0 }
            let roll = random.next()
            let size = random.next()
            guard roll < chance else { continue }
            var responses = Int(6 + 150 * size * size)
            if [90, 150, 261, 330].contains(index) { responses = 600 + Int(size * 300) }   // peaks
            let perResponse = 18_000 + size * 40_000
            var usage = DayUsage(responses: responses, tokens: Int(Double(responses) * perResponse),
                                 cost: Double(responses) * (0.05 + 0.12 * size))
            if [40, 120, 180, 240, 300, 340].contains(index) {
                usage.unknownPriceResponses = 2 + index % 5
                usage.cost *= 0.8
            }
            if index == 100 {   // a day where no response has a price
                usage = DayUsage(responses: 5, tokens: 90_000, cost: 0, unknownPriceResponses: 5)
            }
            result.append((day, usage))
        }
        return result
    }
}
