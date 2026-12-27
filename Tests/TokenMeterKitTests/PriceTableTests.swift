import Foundation
import Synchronization
import Testing
@testable import TokenMeterKit

/// P-014: prices that ship with the app, are dated, refresh once a day, refuse
/// an abnormal table, and can be corrected by hand. Every table comes from
/// `Fixtures/prices/` (recorded copies of models.dev and LiteLLM): the tests
/// never go on the network.
@Suite struct PriceTableTests {
    static let paris = TimeZone(identifier: "Europe/Paris")!

    static func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: Workspace.fixtures.appending(path: "prices/\(name)"))
    }

    /// The recorded models.dev table, as a JSON object to change.
    static func modelsDevObject() throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: fixture("models-dev.json")) as! [String: Any]
    }

    static func data(_ object: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: object) }

    /// The recorded models.dev table with one model's costs changed (or added).
    static func modelsDev(setting changes: [String: (provider: String, cost: [String: Any])]) throws -> Data {
        var root = try modelsDevObject()
        for (id, change) in changes {
            var provider = root[change.provider] as! [String: Any]
            var models = provider["models"] as! [String: Any]
            var model = models[id] as? [String: Any] ?? ["id": id, "name": id]
            model["cost"] = change.cost
            models[id] = model
            provider["models"] = models
            root[change.provider] = provider
        }
        return try data(root)
    }

    /// A table as the app would ship it, made from the recorded models.dev only.
    static func base() throws -> PriceTable {
        var table = PriceTable(models: [:], rules: PriceTable.standard.rules)
        table.merge(try PriceSources.modelsDev(fixture("models-dev.json")), source: "models.dev", day: .distantPast)
        return table
    }

    static func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    /// What the fake network was asked, and what it answers.
    final class FakeNetwork: Sendable {
        let asked = Mutex<[URL]>([])
        let answers: Mutex<[String: Result<Data, URLError>]>
        init(modelsDev: Result<Data, URLError>, liteLLM: Result<Data, URLError> = .failure(URLError(.notConnectedToInternet))) {
            answers = Mutex([PriceSources.modelsDevURL.absoluteString: modelsDev, PriceSources.liteLLMURL.absoluteString: liteLLM])
        }
        var fetch: PriceUpdater.Fetch {
            { [self] url in
                asked.withLock { $0.append(url) }
                let answer = answers.withLock { $0[url.absoluteString] } ?? .failure(URLError(.badURL))
                return try answer.get()
            }
        }
    }

    final class Clock: Sendable {
        let now: Mutex<Date>
        init(_ text: String) { now = Mutex(PriceTableTests.date(text)) }
        func advance(hours: Double) { now.withLock { $0 = $0.addingTimeInterval(hours * 3600) } }
        var read: @Sendable () -> Date { { [self] in now.withLock { $0 } } }
    }

    static func folder() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "tokenmeter-prices-\(UUID().uuidString)")
    }

    static func updater(_ folder: URL, network: FakeNetwork, clock: Clock, enabled: Bool = true) throws -> PriceUpdater {
        PriceUpdater(folder: folder, bundled: try base(), bundleBuilt: "2026-12-20", fetch: network.fetch, now: clock.read,
                     timeZone: paris, isEnabled: { enabled })
    }

    // MARK: [unit] Sans connexion, la table livrée ; avec, la plus récente.

    @Test func withoutAConnectionTheBundledTableIsUsed() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let network = FakeNetwork(modelsDev: .failure(URLError(.notConnectedToInternet)))
        let updater = try Self.updater(folder, network: network, clock: Clock("2026-12-27T11:00:00Z"))
        #expect(await updater.refresh() == .failed)
        let table = await updater.table()
        let base = try Self.base()
        #expect(table.models == base.models)
        #expect(table.pricing(for: "claude-opus-5-6")?.price.input == 4)
        #expect(await updater.status().lastRefusal == nil)
        // The app without any updater: the bundled table, made from models.dev, LiteLLM and the official pages.
        #expect(PriceTable.standard.source == "bundled")
        #expect(PriceTable.standard.pricing(for: "claude-opus-5-6")?.price == Price(input: 4, cacheWrite5m: 5, cacheWrite1h: 8, cacheRead: 0.2, output: 20))
    }

    @Test func withAConnectionTheNewestTableIsTaken() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let newer = try Self.modelsDev(setting: [
            "claude-opus-5-6": ("anthropic", ["input": 3, "output": 15, "cache_read": 0.15, "cache_write": 3.75]),
            "claude-opus-7": ("anthropic", ["input": 6, "output": 30, "cache_read": 0.3, "cache_write": 7.5]),
        ])
        let clock = Clock("2026-12-27T11:00:00Z")
        let updater = try Self.updater(folder, network: FakeNetwork(modelsDev: .success(newer)), clock: clock)
        #expect(await updater.refresh() == .updated(source: "models.dev", changed: ["claude-opus-5-6"], added: ["claude-opus-7"]))
        let table = await updater.table()
        #expect(table.source == "models.dev")
        #expect(table.pricing(for: "claude-opus-5-6", at: Self.date("2026-12-27T08:00:00Z"))?.price.input == 3)
        #expect(table.pricing(for: "claude-opus-5-6", at: Self.date("2026-12-26T22:00:00Z"))?.price.input == 4)
        // Midnight of the Mac (Paris), not of UTC: 23:30 UTC on the 26th is already the 27th in Paris.
        #expect(table.pricing(for: "claude-opus-5-6", at: Self.date("2026-12-26T23:30:00Z"))?.price.input == 3)
        #expect(table.pricing(for: "claude-opus-5-6", at: Self.date("2026-12-26T22:59:00Z"))?.price.input == 4)
        // Our rule on top: the 1-hour cache write is twice the input.
        #expect(table.pricing(for: "claude-opus-5-6", at: clock.read())?.price.cacheWrite1h == 6)
        // A model that had no price gets this one for its past days too.
        #expect(table.pricing(for: "claude-opus-7", at: Self.date("2025-01-01T00:00:00Z"))?.price.input == 6)

        // The next launch, with no connection, keeps what was taken.
        let offline = try Self.updater(folder, network: FakeNetwork(modelsDev: .failure(URLError(.timedOut))), clock: clock)
        let again = await offline.table()
        #expect(again.pricing(for: "claude-opus-5-6", at: Self.date("2026-12-27T08:00:00Z"))?.price.input == 3)
        #expect(again.pricing(for: "claude-opus-5-6", at: Self.date("2026-12-26T08:00:00Z"))?.price.input == 4)
    }

    @Test func aSourceThatSaysTheSameAgainChangesNothing() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let clock = Clock("2026-12-27T11:00:00Z")
        let updater = try Self.updater(folder, network: FakeNetwork(modelsDev: .success(try Self.fixture("models-dev.json"))), clock: clock)
        #expect(await updater.refresh() == .unchanged(source: "models.dev"))
        #expect(await updater.table().models == (try Self.base()).models)
    }

    // MARK: [unit] Un prix qui change aujourd'hui ne modifie pas le coût d'hier.

    @Test func aPriceThatChangesTodayLeavesYesterdayAlone() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("-Users-demo-p/s.jsonl", [
            TestLines.assistant(id: "m1", request: "r1", model: "claude-opus-5-6", input: 1_000_000, output: 0,
                                timestamp: "2026-12-26T15:00:00.000Z"),
            TestLines.assistant(id: "m2", request: "r2", model: "claude-opus-5-6", input: 1_000_000, output: 0,
                                timestamp: "2026-12-27T09:00:00.000Z"),
        ])
        var table = try Self.base()
        let engine = ws.engine(prices: table)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let before = try await engine.dailyUsage()
        let yesterday = DayKey(year: 2026, month: 12, day: 26), today = DayKey(year: 2026, month: 12, day: 27)
        #expect(abs((before[yesterday]?.cost ?? 0) - 4) < 1e-9)
        #expect(abs((before[today]?.cost ?? 0) - 4) < 1e-9)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.paris
        let midnight = calendar.startOfDay(for: Self.date("2026-12-27T11:00:00Z"))
        let newer = try PriceSources.modelsDev(try Self.modelsDev(setting: [
            "claude-opus-5-6": ("anthropic", ["input": 2, "output": 10, "cache_read": 0.1, "cache_write": 2.5]),
        ]))
        #expect(table.merge(newer, source: "models.dev", day: midnight).changed == ["claude-opus-5-6"])
        await engine.setPrices(table)
        #expect(await log.wait { $0.contains(.updated) })
        let after = try await engine.dailyUsage()
        #expect(abs((after[yesterday]?.cost ?? 0) - 4) < 1e-9)
        #expect(abs((after[today]?.cost ?? 0) - 2) < 1e-9)
        // Projets and Modèles too: each row at the price of its own day.
        let rows = try await engine.usageSnapshot().rows
        #expect(abs(rows.filter { $0.day == yesterday }.reduce(0) { $0 + $1.cost } - 4) < 1e-9)
        #expect(abs(rows.filter { $0.day == today }.reduce(0) { $0 + $1.cost } - 2) < 1e-9)
        // The last 24 hours price each response at its own moment too.
        let last = try await engine.totals(since: Self.date("2026-12-26T00:00:00Z"))
        #expect(abs(last.cost - 6) < 1e-9)
        engine.stop()
    }

    @Test func aLongPromptTierThatStartsTodayLeavesYesterdayAlone() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("-Users-demo-p/s.jsonl", [
            TestLines.assistant(id: "m1", request: "r1", model: "claude-opus-5-6", input: 300_000, output: 0,
                                timestamp: "2026-12-26T15:00:00.000Z"),
            TestLines.assistant(id: "m2", request: "r2", model: "claude-opus-5-6", input: 300_000, output: 0,
                                timestamp: "2026-12-27T09:00:00.000Z"),
        ])
        var table = try Self.base()
        let engine = ws.engine(prices: table)
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        let newer = try PriceSources.modelsDev(try Self.modelsDev(setting: [
            "claude-opus-5-6": ("anthropic", ["input": 4, "output": 20, "cache_read": 0.2, "cache_write": 5,
                                              "tiers": [["input": 8, "output": 30, "cache_read": 0.4, "cache_write": 10,
                                                         "tier": ["type": "context", "size": 200_000]]]]),
        ]))
        // Totals asked once before the change: the new prices must not hide behind kept totals.
        let first = try await engine.dailyUsage()
        _ = try await engine.usageSnapshot()
        #expect(abs((first[DayKey(year: 2026, month: 12, day: 27)]?.cost ?? 0) - 1.2) < 1e-9)
        table.merge(newer, source: "models.dev", day: Self.date("2026-12-26T23:00:00Z"))
        await engine.setPrices(table)
        let rows = try await engine.usageSnapshot().rows
        #expect(abs(rows.filter { $0.day == DayKey(year: 2026, month: 12, day: 26) }.reduce(0) { $0 + $1.cost } - 1.2) < 1e-9)
        #expect(abs(rows.filter { $0.day == DayKey(year: 2026, month: 12, day: 27) }.reduce(0) { $0 + $1.cost } - 2.4) < 1e-9)
        let days = try await engine.dailyUsage()
        #expect(abs((days[DayKey(year: 2026, month: 12, day: 26)]?.cost ?? 0) - 1.2) < 1e-9)   // 300 000 × 4 $
        #expect(abs((days[DayKey(year: 2026, month: 12, day: 27)]?.cost ?? 0) - 2.4) < 1e-9)   // 300 000 × 8 $, the whole request
        engine.stop()
    }

    // MARK: [unit] Une table anormale est refusée et l'ancienne reste.

    enum Abnormal: String, CaseIterable, Sendable {
        case notJSON, empty, negative, tenTimes, tenTimesLess, noOpenAI, truncated, cacheReadTimesThousand, longTierTimesThousand
    }

    static func abnormal(_ kind: Abnormal) throws -> Data {
        switch kind {
        case .notJSON: return Data("<html>Service unavailable</html>".utf8)
        case .empty: return Data("{}".utf8)
        case .negative:
            return try modelsDev(setting: ["claude-haiku-5-5": ("anthropic", ["input": -0.1, "output": 0.5])])
        case .tenTimes:
            return try modelsDev(setting: ["claude-opus-5-6": ("anthropic", ["input": 4000, "output": 20000, "cache_read": 200])])
        case .tenTimesLess:
            return try modelsDev(setting: ["claude-opus-5-6": ("anthropic", ["input": 0.000004, "output": 0.00002])])
        case .cacheReadTimesThousand:
            return try modelsDev(setting: ["claude-opus-5-6": ("anthropic", ["input": 4, "output": 20, "cache_read": 200, "cache_write": 5])])
        case .longTierTimesThousand:
            return try modelsDev(setting: ["claude-opus-5-6": ("anthropic", ["input": 4, "output": 20, "cache_read": 0.2, "cache_write": 5,
                                                                             "tiers": [["input": 4000, "output": 20000, "cache_read": 200, "cache_write": 5000,
                                                                                        "tier": ["type": "context", "size": 200_000]]]])])
        case .noOpenAI:
            var root = try modelsDevObject()
            root["openai"] = nil
            return try data(root)
        case .truncated:
            var root = try modelsDevObject()
            for name in ["anthropic", "openai"] {
                var provider = root[name] as! [String: Any]
                let models = provider["models"] as! [String: Any]
                let kept = models.keys.sorted().prefix(2)
                provider["models"] = models.filter { kept.contains($0.key) }
                root[name] = provider
            }
            root["deepseek"] = nil
            return try data(root)
        }
    }

    @Test(arguments: Abnormal.allCases)
    func anAbnormalTableIsRefusedAndTheOldOneStays(kind: Abnormal) async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let bad = try Self.abnormal(kind)
        let network = FakeNetwork(modelsDev: .success(bad), liteLLM: .success(bad))
        let updater = try Self.updater(folder, network: network, clock: Clock("2026-12-27T11:00:00Z"))
        let result = await updater.refresh()
        if kind == .notJSON {
            #expect(result == .failed)
        } else {
            guard case .refused(let refusals) = result else { Issue.record("\(result)"); return }
            #expect(refusals.map(\.source) == ["models.dev", "litellm"] || refusals.map(\.source) == ["models.dev"])
            #expect(await updater.status().lastRefusal != nil)
            switch kind {
            case .negative: #expect(refusals.first?.reason == .invalidPrice(model: "claude-haiku-5-5"))
            case .tenTimes: #expect(refusals.first?.reason == .priceJump(model: "claude-opus-5-6", factor: 1000))
            case .tenTimesLess:
                if case .priceJump(let model, let factor) = refusals.first?.reason {
                    #expect(model == "claude-opus-5-6" && factor < 0.1)
                } else { Issue.record("\(refusals)") }
            case .cacheReadTimesThousand, .longTierTimesThousand:
                if case .priceJump(let model, let factor) = refusals.first?.reason {
                    #expect(model == "claude-opus-5-6" && factor >= 100)
                } else { Issue.record("\(refusals)") }
            case .noOpenAI: #expect(refusals.first?.reason == .missingProvider("openai"))
            case .truncated:
                if case .tooFewModels = refusals.first?.reason {} else { Issue.record("\(refusals)") }
            case .empty: #expect(refusals.first?.reason == .unreadable)
            case .notJSON: break
            }
        }
        #expect(await updater.table().models == (try Self.base()).models)
    }

    @Test func whenModelsDevFailsLiteLLMIsAsked() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let network = FakeNetwork(modelsDev: .success(try Self.abnormal(.tenTimes)), liteLLM: .success(try Self.fixture("litellm.json")))
        let updater = try Self.updater(folder, network: network, clock: Clock("2026-12-27T11:00:00Z"))
        guard case .updated(let source, let changed, let added) = await updater.refresh() else { Issue.record("not updated"); return }
        #expect(source == "litellm")
        #expect(changed.isEmpty)                       // a source seen for the first time never moves a price
        #expect(added.contains("gpt-5.1-codex-mini"))  // but brings the models models.dev no longer lists
        let table = await updater.table()
        #expect(table.pricing(for: "gpt-5.1-codex-mini")?.price.input == 0.25)
        #expect(table.pricing(for: "claude-opus-5-6")?.price.input == 4)
        #expect(network.asked.withLock { $0 } == [PriceSources.modelsDevURL, PriceSources.liteLLMURL])
        #expect(await updater.status().lastRefusal == nil)
    }

    // MARK: Once a day, and a switch to turn it off

    @Test func theConnectionCanBeTurnedOff() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let network = FakeNetwork(modelsDev: .success(try Self.fixture("models-dev.json")))
        let updater = try Self.updater(folder, network: network, clock: Clock("2026-12-27T11:00:00Z"), enabled: false)
        #expect(await updater.refreshIfDue() == nil)
        #expect(await updater.refresh() == .disabled)
        #expect(network.asked.withLock { $0 }.isEmpty)
    }

    @Test func aRefreshIsDueOnceADay() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let network = FakeNetwork(modelsDev: .success(try Self.fixture("models-dev.json")))
        let clock = Clock("2026-12-27T11:00:00Z")
        let updater = try Self.updater(folder, network: network, clock: clock)
        #expect(await updater.refreshIfDue() == .unchanged(source: "models.dev"))
        clock.advance(hours: 23)
        #expect(await updater.refreshIfDue() == nil)
        clock.advance(hours: 1)
        #expect(await updater.refreshIfDue() == .unchanged(source: "models.dev"))
        #expect(network.asked.withLock { $0.count } == 2)
        // After a failure, an hour before trying again.
        network.answers.withLock { $0[PriceSources.modelsDevURL.absoluteString] = .failure(URLError(.timedOut)) }
        clock.advance(hours: 24)
        #expect(await updater.refreshIfDue() == .failed)
        clock.advance(hours: 0.5)
        #expect(await updater.refreshIfDue() == nil)
        clock.advance(hours: 0.5)
        #expect(await updater.refreshIfDue() == .failed)
    }

    @Test func requestsCarryNothingAboutThePerson() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let network = FakeNetwork(modelsDev: .failure(URLError(.timedOut)), liteLLM: .failure(URLError(.timedOut)))
        let updater = try Self.updater(folder, network: network, clock: Clock("2026-12-27T11:00:00Z"))
        _ = await updater.refresh()
        let asked = network.asked.withLock { $0 }
        #expect(asked.map(\.absoluteString) == ["https://models.dev/api.json",
                                                "https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json"])
        #expect(asked.allSatisfy { $0.query == nil && $0.fragment == nil && $0.user == nil })
    }

    // MARK: Corrections by hand

    @Test func aCorrectionComesBeforeEverythingAndCanBeUndone() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let clock = Clock("2026-12-27T11:00:00Z")
        let newer = try Self.modelsDev(setting: ["claude-opus-5-6": ("anthropic", ["input": 3, "output": 15, "cache_read": 0.15, "cache_write": 3.75])])
        let updater = try Self.updater(folder, network: FakeNetwork(modelsDev: .success(newer)), clock: clock)
        let mine = Pricing(price: Price(input: 1, cacheWrite5m: 1, cacheWrite1h: 1, cacheRead: 1, output: 1))
        try await updater.setCorrection(mine, for: "claude-opus-5-6")
        #expect(await updater.refresh() == .updated(source: "models.dev", changed: ["claude-opus-5-6"], added: []))
        let table = await updater.table()
        for day in ["2025-01-01T00:00:00Z", "2026-12-26T12:00:00Z", "2026-12-27T12:00:00Z"] {
            #expect(table.pricing(for: "claude-opus-5-6", at: Self.date(day)) == mine)
        }
        #expect(table.cost(TokenCounts(input: 1_000_000), model: "claude-opus-5-6", mode: nil, inferenceGeo: nil, longPrompt: false) == 1)
        // A model with no price at all can be given one.
        try await updater.setCorrection(mine, for: "claude-made-up-1")
        #expect(await updater.table().pricing(for: "claude-made-up-1") == mine)
        // Kept for the next launch, then removed: back to the table.
        let later = try Self.updater(folder, network: FakeNetwork(modelsDev: .failure(URLError(.timedOut))), clock: clock)
        #expect(await later.table().pricing(for: "claude-opus-5-6") == mine)
        try await later.removeCorrection(for: "claude-opus-5-6")
        #expect(await later.table().pricing(for: "claude-opus-5-6", at: Self.date("2026-12-27T12:00:00Z"))?.price.input == 3)
        #expect(await later.table().pricing(for: "claude-opus-5-6", at: Self.date("2026-12-26T12:00:00Z"))?.price.input == 4)
    }

    @Test func anUnreadablePricesFileStartsAgainFromTheBundledTable() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: folder.appending(path: "prices.json"))
        let updater = try Self.updater(folder, network: FakeNetwork(modelsDev: .failure(URLError(.timedOut))), clock: Clock("2026-12-27T11:00:00Z"))
        #expect(await updater.table().models == (try Self.base()).models)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "prices.json.damaged").path))
    }

    @Test func aNewerBundledTableBringsItsPricesFromTheDayItArrives() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let clock = Clock("2026-12-27T11:00:00Z")
        let first = try Self.updater(folder, network: FakeNetwork(modelsDev: .failure(URLError(.timedOut))), clock: clock)
        _ = await first.table()
        // A later version of the app: its table says Opus 5.6 costs less, and knows a new model.
        var newer = try Self.base()
        newer.merge(try PriceSources.modelsDev(try Self.modelsDev(setting: [
            "claude-opus-5-6": ("anthropic", ["input": 2, "output": 10]),
            "claude-opus-7": ("anthropic", ["input": 6, "output": 30]),
        ])), source: "models.dev", day: Self.date("2027-01-10T00:00:00Z"))
        for id in newer.models.keys { newer.models[id]!.seen["bundled"] = newer.models[id]!.point(at: .distantFuture)!.pricing }
        clock.advance(hours: 24 * 20)
        let updated = PriceUpdater(folder: folder, bundled: newer, bundleBuilt: "2027-01-10", fetch: FakeNetwork(modelsDev: .failure(URLError(.timedOut))).fetch,
                                   now: clock.read, timeZone: Self.paris, isEnabled: { true })
        let table = await updated.table()
        #expect(table.pricing(for: "claude-opus-5-6", at: Self.date("2026-12-27T12:00:00Z"))?.price.input == 4)
        #expect(table.pricing(for: "claude-opus-5-6", at: clock.read())?.price.input == 2)
        #expect(table.pricing(for: "claude-opus-7", at: Self.date("2026-01-01T12:00:00Z"))?.price.input == 6)
    }

    // MARK: [unit] Nos règles : cache d'une heure, modes, paliers, région, heures

    static let million = 1_000_000

    @Test func theOneHourCacheCostsTwiceTheInput() throws {
        // models.dev gives only the 5-minute write: the 1-hour one is ours.
        let source = try PriceSources.modelsDev(Self.fixture("models-dev.json"))
        for (id, model) in source where model.provider == "anthropic" {
            #expect(model.pricing.price.cacheWrite1h == 2 * model.pricing.price.input, "\(id)")
        }
        let table = PriceTable.standard
        for id in ["claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-4-5", "claude-opus-4-1", "claude-fable-5-2"] {
            let price = try #require(table.pricing(for: id)?.price)
            #expect(price.cacheWrite1h == 2 * price.input, "\(id)")
            #expect(table.cost(TokenCounts(cacheWrite1h: Self.million), model: id, mode: nil, inferenceGeo: nil, longPrompt: false)
                    == 2 * price.input, "\(id)")
        }
    }

    @Test func fastModesFollowThePublishedPrices() throws {
        let table = PriceTable.standard
        let t = TokenCounts(input: Self.million, output: Self.million)
        func cost(_ model: String, _ mode: String?, long: Bool = false, at: Date = Date()) -> Double? {
            table.cost(t, model: model, mode: mode, inferenceGeo: nil, longPrompt: long, at: at)
        }
        // Claude: fast mode is twice the price on the models Anthropic lists.
        #expect(cost("claude-opus-5-6", "fast") == 48.0)
        #expect(cost("claude-fable-5-2", "fast") == 96.0)
        #expect(cost("claude-opus-5", "fast") == 60.0)
        // On another Claude model the speed changes nothing (Claude Code's rule since Compteur).
        #expect(cost("claude-sonnet-5-6", "fast") == cost("claude-sonnet-5-6", nil))
        // GPT: fast and economical (flex), as the pricing page gives them.
        #expect(cost("gpt-5.6-luna", nil) == 1.4)
        #expect(abs(cost("gpt-5.6-luna", "fast")! - 2.8) < 1e-9)
        #expect(abs(cost("gpt-5.6-luna", "flex")! - 0.7) < 1e-9)
        #expect(abs(cost("gpt-5.5", "fast")! - 2.5 * 35) < 1e-9)
        #expect(cost("gpt-5.5", "fast", long: true) == nil)      // no published price for long prompts in fast mode
        #expect(cost("gpt-5.1-codex-mini", "flex") == nil)      // a mode without a price: unknown, never a guess
        #expect(cost("gpt-5.6-luna", "priority") == nil)
        // A dated mode price: the Ultrafast promotion ends on 1 March 2027.
        #expect(cost("gpt-6.2-sol", "ultrafast", at: Self.date("2027-02-28T12:00:00Z")) == 36.0)
        #expect(cost("gpt-6.2-sol", "ultrafast", at: Self.date("2027-03-01T12:00:00Z")) == 72.0)
    }

    @Test func aLongPromptTakesTheHigherPriceForTheWholeRequest() throws {
        let table = PriceTable.standard
        // Claude Haiku 5.5: over 100 000 tokens of prompt, cache reads and writes included.
        #expect(table.isLongPrompt(model: "claude-haiku-5-5", promptLength: 100_000) == false)
        #expect(table.isLongPrompt(model: "claude-haiku-5-5", promptLength: 100_001))
        let haiku = TokenCounts(input: 1, output: Self.million, cacheRead: 100_000)
        let long = try #require(table.cost(haiku, model: "claude-haiku-5-5", mode: nil, inferenceGeo: nil, longPrompt: true))
        #expect(abs(long - (0.0000005 + 2.5 + 0.005)) < 1e-9)   // every token at the higher price, output too
        // GPT: over 272 000 input tokens, cached input included.
        #expect(table.isLongPrompt(model: "gpt-5.6-luna", promptLength: 272_000) == false)
        #expect(table.isLongPrompt(model: "gpt-5.6-luna", promptLength: 272_001))
        let gpt = TokenCounts(input: Self.million, output: Self.million)
        #expect(abs(table.cost(gpt, model: "gpt-5.6-luna", mode: nil, inferenceGeo: nil, longPrompt: true)! - (0.4 + 1.8)) < 1e-9)
        // Claude 4.6 and later (but Haiku 5.5) have one price over the whole window.
        #expect(table.longPromptThreshold(for: "claude-opus-5-6") == nil)
        #expect(table.longPromptThreshold(for: "claude-sonnet-4-6") == nil)
    }

    @Test func theRegionSurchargeFollowsThePublisher() {
        let table = PriceTable.standard
        let t = TokenCounts(input: Self.million)
        func us(_ model: String) -> Double? { table.cost(t, model: model, mode: nil, inferenceGeo: "us", longPrompt: false) }
        func global(_ model: String) -> Double? { table.cost(t, model: model, mode: nil, inferenceGeo: nil, longPrompt: false) }
        for model in ["claude-opus-5-6", "claude-opus-4-6", "claude-sonnet-4-6", "claude-haiku-5-5"] {
            #expect(abs(us(model)! - 1.1 * global(model)!) < 1e-9, "\(model)")
        }
        for model in ["claude-opus-4-5", "claude-sonnet-4-5-20250929", "claude-haiku-4-5-20251001", "claude-opus-4-1-20250805"] {
            #expect(us(model) == global(model), "\(model)")
        }
    }

    @Test func deepSeekCostsMoreAtPeakHours() {
        let table = PriceTable.standard
        let t = TokenCounts(input: Self.million, output: Self.million)
        func cost(_ when: String) -> Double? {
            table.cost(t, model: "deepseek-v4-pro", mode: nil, inferenceGeo: nil, longPrompt: false, at: Self.date(when))
        }
        let offPeak = 0.66 + 1.98
        #expect(abs(cost("2026-12-28T02:00:00Z")! - 2 * offPeak) < 1e-9)   // Monday, 01:00-04:00 UTC
        #expect(abs(cost("2026-12-28T09:45:00Z")! - 2 * offPeak) < 1e-9)   // Monday, 06:00-10:00 UTC
        #expect(abs(cost("2026-12-28T04:00:00Z")! - offPeak) < 1e-9)       // Monday, between the two
        #expect(abs(cost("2026-12-26T02:00:00Z")! - offPeak) < 1e-9)       // Saturday
    }

    @Test func webSearchesHaveThePriceOfTheirProvider() {
        let table = PriceTable.standard
        let searches = TokenCounts(webSearches: 3)
        #expect(table.cost(searches, model: "claude-opus-5-6", mode: nil, inferenceGeo: nil, longPrompt: false) == 0.03)
        #expect(table.cost(searches, model: "gpt-5.6-luna", mode: nil, inferenceGeo: nil, longPrompt: false) == 0.03)
        // A provider whose search price is not known: unknown, never 0.
        #expect(table.cost(searches, model: "deepseek-v4-pro", mode: nil, inferenceGeo: nil, longPrompt: false) == nil)
    }

    // MARK: [unit] Claude 4 à 5.6 et les GPT des journaux Codex ont un prix.

    static let claudeModels = [
        "claude-opus-4-20250514", "claude-sonnet-4-20250514", "claude-opus-4-1-20250805", "claude-opus-4-1",
        "claude-sonnet-4-5", "claude-sonnet-4-5-20250929", "claude-haiku-4-5", "claude-haiku-4-5-20251001",
        "claude-opus-4-5", "claude-opus-4-5-20251101", "claude-opus-4-6", "claude-sonnet-4-6", "claude-opus-4-7",
        "claude-opus-4-8", "claude-opus-5", "claude-sonnet-5", "claude-fable-5", "claude-mythos-5", "claude-fable-5-1",
        "claude-mythos-5-1", "claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-fable-5-2",
        "claude-mythos-5-2", "claude-opus-5-6", "claude-sonnet-5-6",
    ]
    /// Read in the Codex sessions of the Mac this was built on (2026-12-27): only these two models.
    static let codexModels = ["gpt-5.1-codex-mini", "gpt-5.6-luna"]

    @Test(arguments: claudeModels + codexModels)
    func everyClaudeFrom4To56AndEveryGPTOfCodexHasAConfirmedPrice(model: String) throws {
        let table = PriceTable.standard
        let point = try #require(table.point(for: model), "\(model)")
        let check = try #require(point.checked, "\(model) not confirmed on the publisher's page")
        #expect(check.url.hasPrefix("https://platform.claude.com/") || check.url.hasPrefix("https://developers.openai.com/"))
        #expect(check.date == "2026-12-27")
        #expect(point.origin == "official")
        #expect(table.cost(TokenCounts(input: 1000, output: 1000), model: model, mode: nil, inferenceGeo: nil, longPrompt: false) != nil)
    }

    @Test func theOfficialPricesOfClaude() {
        let table = PriceTable.standard
        func p(_ id: String) -> Price? { table.pricing(for: id)?.price }
        #expect(p("claude-opus-4-1") == Price(input: 15, cacheWrite5m: 18.75, cacheWrite1h: 30, cacheRead: 1.5, output: 75))
        #expect(p("claude-sonnet-4-5") == Price(input: 3, cacheWrite5m: 3.75, cacheWrite1h: 6, cacheRead: 0.3, output: 15))
        #expect(p("claude-opus-4-6") == Price(input: 5, cacheWrite5m: 6.25, cacheWrite1h: 10, cacheRead: 0.5, output: 25))
        #expect(p("claude-sonnet-5-6") == Price(input: 2, cacheWrite5m: 2.5, cacheWrite1h: 4, cacheRead: 0.1, output: 10))
        #expect(p("gpt-5.1-codex-mini") == Price(input: 0.25, cacheWrite5m: 0.25, cacheWrite1h: 0.25, cacheRead: 0.025, output: 2))
        #expect(p("gpt-5.6-luna") == Price(input: 0.2, cacheWrite5m: 0.25, cacheWrite1h: 0.5, cacheRead: 0.02, output: 1.2))
        #expect(table.unpriced(["claude-opus-5-6", "claude-nova-1", "claude-opus-5-6-20261221"]) == ["claude-nova-1"])
    }

    // MARK: Found by the verifier

    static func price(_ input: Double, _ output: Double) -> Pricing {
        Pricing(price: Price(input: input, cacheWrite5m: input, cacheWrite1h: input, cacheRead: input / 10, output: output))
    }

    @Test func theOfficialPriceOfANewVersionTakesOverAPriceLearnedByARefresh() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let clock = Clock("2026-12-27T11:00:00Z")
        let learned = try Self.modelsDev(setting: ["claude-opus-7": ("anthropic", ["input": 6, "output": 30])])
        let first = try Self.updater(folder, network: FakeNetwork(modelsDev: .success(learned)), clock: clock)
        _ = await first.refresh()
        #expect(await first.table().pricing(for: "claude-opus-7")?.price.input == 6)
        var newer = try Self.base()
        newer.models["claude-opus-7"] = ModelPrices(provider: "anthropic", released: nil,
                                                    points: [PricePoint(since: nil, pricing: Self.price(7, 35), origin: "official", checked: nil)], seen: [:])
        for id in newer.models.keys { newer.models[id]!.seen["bundled"] = newer.models[id]!.points[0].pricing }
        clock.advance(hours: 24 * 14)
        let updated = PriceUpdater(folder: folder, bundled: newer, bundleBuilt: "2027-01-10", fetch: FakeNetwork(modelsDev: .failure(URLError(.timedOut))).fetch,
                                   now: clock.read, timeZone: Self.paris, isEnabled: { true })
        let table = await updated.table()
        #expect(table.pricing(for: "claude-opus-7", at: Self.date("2026-12-28T12:00:00Z"))?.price.input == 6)
        #expect(table.pricing(for: "claude-opus-7", at: clock.read())?.price.input == 7)
    }

    @Test func twoTablesMadeTheSameDayAreBothTaken() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let clock = Clock("2026-12-20T12:00:00Z")
        let offline = FakeNetwork(modelsDev: .failure(URLError(.timedOut)))
        let first = PriceUpdater(folder: folder, bundled: try Self.base(), bundleBuilt: "2026-12-20T08:00:00Z", fetch: offline.fetch,
                                 now: clock.read, timeZone: Self.paris, isEnabled: { true })
        _ = await first.table()
        var again = try Self.base()
        again.models["claude-opus-5-6"]!.points = [PricePoint(since: nil, pricing: Self.price(2, 10), origin: "official", checked: nil)]
        for id in again.models.keys { again.models[id]!.seen["bundled"] = again.models[id]!.points[0].pricing }
        clock.advance(hours: 2)
        let second = PriceUpdater(folder: folder, bundled: again, bundleBuilt: "2026-12-20T09:30:00Z", fetch: offline.fetch,
                                  now: clock.read, timeZone: Self.paris, isEnabled: { true })
        #expect(await second.table().pricing(for: "claude-opus-5-6", at: clock.read())?.price.input == 2)
    }

    @Test func aDatedIdNewToTheTableKeepsThePastOfItsModel() {
        var table = PriceTable(models: ["gpt-4o": ModelPrices(provider: "openai", released: "2024-05-13",
                                                              points: [PricePoint(since: nil, pricing: Self.price(2.5, 10), origin: "official", checked: nil)],
                                                              seen: [:])])
        #expect(table.pricing(for: "gpt-4o-2024-05-13", at: Self.date("2026-01-01T12:00:00Z"))?.price.input == 2.5)
        let day = Self.date("2026-12-26T23:00:00Z")
        table.merge(["gpt-4o-2024-05-13": SourceModel(provider: "openai", released: nil, pricing: Self.price(5, 15))], source: "litellm", day: day)
        #expect(table.pricing(for: "gpt-4o-2024-05-13", at: Self.date("2026-01-01T12:00:00Z"))?.price.input == 2.5)
        #expect(table.pricing(for: "gpt-4o-2024-05-13", at: Self.date("2026-12-27T12:00:00Z"))?.price.input == 5)
        #expect(table.pricing(for: "gpt-4o", at: Self.date("2026-12-27T12:00:00Z"))?.price.input == 2.5)
    }

    @Test func aCorrectionOfAModelHoldsForItsDatedId() async throws {
        let folder = Self.folder(); defer { try? FileManager.default.removeItem(at: folder) }
        let updater = PriceUpdater(folder: folder, fetch: FakeNetwork(modelsDev: .failure(URLError(.timedOut))).fetch, isEnabled: { true })
        try await updater.setCorrection(Self.price(9, 9), for: "claude-haiku-4-5")
        #expect(await updater.table().pricing(for: "claude-haiku-4-5-20251001")?.price.input == 9)
    }

    @Test func anOpenAIModelWithoutAReleaseDayPaysNoRegionSurcharge() {
        let table = PriceTable.standard
        let t = TokenCounts(input: Self.million)
        for model in ["gpt-5", "gpt-5.1-codex-mini"] {
            #expect(table.cost(t, model: model, mode: nil, inferenceGeo: "us", longPrompt: false)
                    == table.cost(t, model: model, mode: nil, inferenceGeo: nil, longPrompt: false), "\(model)")
        }
    }

    @Test func anAliasHasThePricesOfTheModelItRoutesTo() throws {
        let table = PriceTable.standard
        #expect(table.pricing(for: "gpt-5.6") == table.pricing(for: "gpt-5.6-sol"))
        #expect(table.pricing(for: "gpt-5.6")?.price.cacheWrite1h == 12.5)
        let t = TokenCounts(input: Self.million)
        #expect(table.cost(t, model: "gpt-5.6", mode: "fast", inferenceGeo: nil, longPrompt: false) == 10.0)
    }

    /// The real download, against a server on this Mac: the only headers are
    /// fixed ones, the same for everyone (no language, no cookie, no identifier).
    @Test func theRealDownloadSendsNothingAboutThePerson() async throws {
        let server = try LocalServer()
        defer { server.stop() }
        let data = try await PriceUpdater.download(URL(string: "http://127.0.0.1:\(try await server.port())/api.json")!)
        #expect(String(decoding: data, as: UTF8.self) == "{}")
        let request = try #require(await server.request())
        let lines = request.split(separator: "\r\n").map(String.init)
        #expect(lines.first == "GET /api.json HTTP/1.1")
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        #expect(headers["user-agent"] == "TokenMeter")
        #expect(headers["accept-language"] == "en")
        #expect(headers["cookie"] == nil && headers["authorization"] == nil)
        let allowed: Set = ["host", "user-agent", "accept-language", "accept", "accept-encoding", "connection"]
        #expect(Set(headers.keys).subtracting(allowed).isEmpty, "\(headers.keys.sorted())")
        #expect(headers["accept-encoding"].map { Set($0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
            .isSubset(of: ["gzip", "deflate", "br", "zstd"]) } ?? true)
    }
}
