import Foundation
import Testing
@testable import TokenMeterKit

// P-025 « D'où vient ce chiffre ? » (ticket 12): the panel adds up to the amount clicked.

private let paris = TimeZone(identifier: "Europe/Paris")!
private let today = DayKey(year: 2026, month: 12, day: 1)

/// The panel's figures against the page's, and the cents of its lists against the amount.
private func same(_ origin: AmountOrigin, _ page: Totals, _ label: String) {
    #expect(origin.totals.responses == page.responses, "\(label): responses")
    #expect(origin.totals.tokens == page.tokens, "\(label): tokens")
    #expect(origin.totals.unknownPriceResponses == page.unknownPriceResponses, "\(label): without a price")
    #expect(abs(origin.totals.cost - page.cost) < 1e-7, "\(label): \(origin.totals.cost) and \(page.cost)")
    #expect(Formats.dollars(origin.totals.cost, lang: Langs.fr) == Formats.dollars(page.cost, lang: Langs.fr), "\(label): shown")
    #expect(origin.topCents.reduce(0, +) == Cents.of(page.cost), "\(label): the responses add up")
    #expect(origin.lineCents.reduce(0, +) == Cents.of(page.cost), "\(label): the prices add up")
    for (line, cents) in zip(origin.lines, origin.lineCents) {
        #expect(Cents.split(line.costs, total: cents).reduce(0, +) == cents, "\(label): the kinds of \(line.model) add up")
        // Tokens times price is the cost of each kind, by hand.
        for kind in CostKind.allCases {
            let count = Double(kind.count(line.tokens))
            let price = kind.price(line.applied) ?? 0
            #expect(abs(line.costs[kind.rawValue] - count * price / (kind == .webSearch ? 1 : 1_000_000)) < 1e-6, "\(label): \(kind)")
        }
    }
    #expect(origin.lines.reduce(0) { $0 + $1.responses } + origin.unpriced.reduce(0) { $0 + $1.responses } == page.responses, "\(label): lines")
    #expect(origin.unpriced.reduce(0) { $0 + $1.responses } == page.unknownPriceResponses, "\(label): unpriced lines")
    #expect(origin.top.count == min(page.responses, AmountOrigin.topCount), "\(label): top")
    #expect(origin.others.responses == page.responses - origin.top.count, "\(label): others")
}

@Suite(.serialized)
struct AmountOriginTests {
    private func started(_ engine: LogEngine) async -> LogEngine {
        let log = EventLog(engine.start())
        #expect(await log.waitForFinished())
        return engine
    }

    private func both(_ ws: Workspace) -> LogEngine {
        let codex = Workspace.fixtures.appendingPathComponent("codex/home")
        return LogEngine(readers: [ClaudeCodeReader(roots: [ws.logs]), CodexReader(roots: CodexReader.folders(environment: ["CODEX_HOME": codex.path], home: codex))], databaseURL: ws.database,
                         prices: .standard, timeZone: paris)
    }

    // MARK: [unit] The sum of the panel is the amount clicked, to the cent

    @Test func everyAmountOfEveryPageAddsUp() async throws {
        let ws = try Workspace()
        let engine = await started(both(ws))
        let snapshot = try await engine.usageSnapshot()
        for agent in [nil, AgentID.claudeCode, .codex] {
            let report = UsageReport(snapshot: snapshot.only(agent), today: today, home: "/Users/demo", lang: Langs.fr)
            for period in Period.allCases {
                let scope = AmountScope(.period(period, today: today), agent: agent)
                let name = "\(period.rawValue) \(agent?.rawValue ?? "all")"
                same(try await engine.origin(of: scope), report.totals(period), name)
                for project in report.projects(period) {
                    same(try await engine.origin(of: scope.with(project: project.id)), project.totals, "\(name) project")
                }
                let models = report.models(period)
                for model in models {
                    same(try await engine.origin(of: scope.with(model: model.id)), model.totals, "\(name) \(model.id)")
                }
                for group in ModelGroup.groups(models) {
                    same(try await engine.origin(of: scope.with(provider: group.provider)), group.totals, "\(name) \(group.provider)")
                }
                for hour in report.hours(period) where hour.totals.responses > 0 {
                    same(try await engine.origin(of: scope.with(hour: hour.hour)), hour.totals, "\(name) \(hour.hour) h")
                }
                for day in report.weekdays(period) where day.totals.responses > 0 {
                    let origin = try await engine.origin(of: scope.with(weekday: day.weekday))
                    same(origin, day.totals, "\(name) weekday \(day.weekday)")
                    #expect(origin.activeDays == day.activeDays)
                    #expect(abs((origin.average ?? 0) - day.average(.dollars)) < 1e-9)
                }
                for bar in Dictionary(grouping: report.modelSeries(period), by: \.start) {
                    let totals = bar.value.reduce(into: Totals()) { $0.add($1.totals) }
                    same(try await engine.origin(of: scope.bar(bar.key, period.bucket)), totals, "\(name) bar \(bar.key)")
                }
            }
            // The bars of one project, weeks cut by the start of the period included.
            for period in Period.allCases {
                let scope = AmountScope(.period(period, today: today), agent: agent)
                guard let project = report.projects(period).first else { continue }
                for bar in report.series(project: project.id, period: period) {
                    same(try await engine.origin(of: scope.with(project: project.id).bar(bar.start, period.bucket)), bar.totals,
                         "\(period.rawValue) project bar \(bar.start)")
                }
                for model in report.models(project: project.id, period: period) {
                    same(try await engine.origin(of: scope.with(project: project.id).with(model: model.id)), model.totals, "project model")
                }
            }
        }
    }

    @Test func aDayAndTheLast24HoursAddUp() async throws {
        let ws = try Workspace()
        let engine = await started(both(ws))
        for (agent, days) in try await engine.dailyUsageByAgent() {
            for (day, usage) in days {
                let origin = try await engine.origin(of: AmountScope(.day(day), agent: agent))
                #expect(origin.totals.responses == usage.responses && origin.totals.tokens.total == usage.tokens, "\(day)")
                #expect(Cents.of(origin.totals.cost) == Cents.of(usage.cost), "\(day)")
                #expect(origin.totals.unknownPriceResponses == usage.unknownPriceResponses)
            }
        }
        let since = ISO8601DateFormatter().date(from: "2026-11-30T14:03:00Z")!
        same(try await engine.origin(of: AmountScope(.last24Hours(since: since))), try await engine.totals(since: since), "24 h")
        let year = try await engine.dailyUsage().filter { $0.key > today.adding(days: -365) && $0.key <= today }
        let origin = try await engine.origin(of: AmountScope(.lastDays(365, today: today)))
        #expect(Cents.of(origin.totals.cost) == Cents.of(year.values.reduce(0) { $0 + $1.cost }))
        #expect(origin.activeDays == year.count)
    }

    /// A day of 25 hours, another time zone, and a half-hour offset.
    @Test func daysFollowTheClockOfTheMac() async throws {
        for zone in ["America/New_York", "Asia/Kolkata", "Pacific/Auckland"] {
            let ws = try Workspace()
            let engine = await started(ws.engine(timeZone: zone))
            for (day, usage) in try await engine.dailyUsage() {
                let origin = try await engine.origin(of: AmountScope(.day(day)))
                #expect(origin.totals.responses == usage.responses && Cents.of(origin.totals.cost) == Cents.of(usage.cost), "\(zone) \(day)")
            }
        }
    }

    // MARK: [snap] What was set aside

    @Test func duplicatesAndUnknownPricesAreCounted() async throws {
        let ws = try Workspace()
        let reference = try Reference()
        let engine = await started(ws.engine())
        let origin = try await engine.origin(of: AmountScope(.period(.all, today: today)))
        // Counted apart, from the journals parsed outside the engine.
        let parsed = try parseAllJournals(under: ws.logs)
        #expect(origin.duplicates == parsed.count - reference.int("responses"))
        #expect(origin.duplicates > 0 && origin.duplicatedResponses > 0 && origin.duplicatedResponses <= origin.duplicates)
        #expect(origin.totals.unknownPriceResponses == origin.unpriced.reduce(0) { $0 + $1.responses })
        #expect(origin.imported == 0 && origin.importedAt == nil)
        // Neither Claude Code nor Codex says what a response cost.
        #expect(origin.reported.isEmpty)
        // The list goes from the most expensive to the least.
        let costs = origin.top.map { $0.cost ?? -1 }
        #expect(costs == costs.sorted(by: >))
        let all = try await engine.writer.allResponses().compactMap { PriceTable.standard.cost(of: $0) }.max()
        #expect(abs((costs.first ?? 0) - (all ?? -1)) < 1e-9)
    }

    // MARK: [snap] The cost the agent announces, beside ours

    @Test func announcedCostStaysBesideOurs() async throws {
        let ws = try Workspace()
        let reference = try Reference(agent: "test-agent")
        let engine = await started(ws.twoAgents(try ws.copyTestAgent()))
        let origin = try await engine.origin(of: AmountScope(.period(.all, today: today)))
        let said = try #require(origin.reported.first)
        #expect(origin.reported.count == 1 && said.agent == .testAgent)
        #expect(abs(said.reported - ((reference.json["reportedCost"] as? NSNumber)?.doubleValue ?? -1)) < 1e-9)
        // Ours is what the total holds, not theirs.
        let alone = try await engine.origin(of: AmountScope(.period(.all, today: today), agent: .testAgent))
        #expect(abs(alone.totals.cost - reference.knownCost) < 1e-9)
        #expect(alone.duplicates == reference.int("duplicateLines"))
        #expect(alone.totals.unknownPriceResponses == 3)
        #expect(said.ours <= alone.totals.cost + 1e-9 && said.responses > 0)
        #expect(alone.reported == origin.reported)
    }

    @Test func aCutAgentIsNotInTheAmount() async throws {
        let ws = try Workspace()
        let engine = await started(ws.twoAgents(try ws.copyTestAgent()))
        try await engine.setAgent(.testAgent, enabled: false)
        let origin = try await engine.origin(of: AmountScope(.period(.all, today: today)))
        #expect(origin.totals.responses == (try Reference()).int("responses"))
        #expect(origin.reported.isEmpty)
    }

    // MARK: A response of Compteur's history

    @Test func importedResponsesSaySo() async throws {
        let ws = try Workspace(copyFixtures: false)
        let engine = ws.engine()
        let log = EventLog(engine.start())
        #expect(await log.wait { $0.contains { if case .noLogs = $0 { return true } else { return false } } })
        let source = ws.root.appendingPathComponent("Compteur.sqlite")
        let fixture = try #require(try FileManager.default.contentsOfDirectory(at: Workspace.fixtures.appendingPathComponent("compteur"),
                                                                               includingPropertiesForKeys: nil).first { $0.pathExtension == "sqlite" })
        try FileManager.default.copyItem(at: fixture, to: source)
        let result = try await engine.importCompteur(from: source)
        let origin = try await engine.origin(of: AmountScope(.period(.all, today: today)))
        #expect(origin.imported == result.added && result.added > 0)
        let at = try #require(origin.importedAt)
        #expect(abs(at.timeIntervalSinceNow) < 120)
        #expect(origin.top.allSatisfy { $0.imported == at })
        #expect(origin.duplicates == 0)
    }

    // MARK: Prices

    @Test func thePriceSaysWhereItComesFrom() throws {
        let day = Date(timeIntervalSince1970: 1_790_000_000)
        var table = PriceTable.standard
        let checked = try #require(table.applied(model: "claude-opus-5-5", mode: nil, inferenceGeo: nil, longPrompt: false, at: day))
        guard case let .publisher(url, date) = checked.source else { Issue.record("not checked: \(checked.source)"); return }
        #expect(url.hasPrefix("https://") && date.count == 10)
        let price = Price(input: 1, cacheWrite5m: 2, cacheWrite1h: 3, cacheRead: 4, output: 5)
        table.corrections["claude-opus-5-5"] = PriceCorrection(pricing: Pricing(price: price), made: day)
        let corrected = try #require(table.applied(model: "claude-opus-5-5", mode: nil, inferenceGeo: "us", longPrompt: false, at: day))
        #expect(corrected.source == .byHand(made: day) && corrected.isRegion && corrected.since == nil)
        #expect(abs(corrected.price.input - 1.1) < 1e-12)
        #expect(table.applied(model: "nobody-knows", mode: nil, inferenceGeo: nil, longPrompt: false, at: day) == nil)
        #expect(table.applied(model: "claude-opus-5-5", mode: "flex", inferenceGeo: nil, longPrompt: false, at: day) == nil)
    }

    /// One response with a web search whose price is unknown hides only its own cost.
    @Test func aSearchWithoutAPriceHidesOneResponse() async throws {
        let ws = try Workspace(copyFixtures: false)
        try ws.write("p/s.jsonl", [answerLine("a"), answerLine("b"),
                                   TestLines.assistant(id: "msg_c", request: "req_c", model: "claude-opus-5-5", output: 20,
                                                       searches: 2)])
        var table = PriceTable.standard
        table.rules.webSearch = [:]
        let engine = await started(ws.engine(prices: table))
        let days = try await engine.dailyUsage()
        let day = try #require(days.values.first)
        #expect(day.responses == 3 && day.unknownPriceResponses == 1 && day.cost > 0)
        let report = UsageReport(snapshot: try await engine.usageSnapshot(), today: today, lang: Langs.fr)
        same(try await engine.origin(of: AmountScope(.period(.all, today: today))), report.totals(.all), "search")
    }

    // MARK: Cents

    @Test func centsAddUp() {
        #expect(Cents.split([1.0 / 3, 1.0 / 3, 1.0 / 3], total: 100) == [34, 33, 33])
        #expect(Cents.split([0.004, 0.004, 0.004], total: 1) == [1, 0, 0])
        #expect(Cents.split([], total: 0) == [])
        #expect(Cents.split([0, 0.01], total: 1) == [0, 1])
        #expect(Cents.split([0.5, 0.5], total: 99).reduce(0, +) == 99)
        #expect(Cents.of(0.125) == 12 && Cents.of(0.135) == 14 && Cents.of(0.1 + 0.2) == 30)
        #expect(Cents.of(0.044999999999999) == Cents.of(0.045))
        #expect(Cents.of(.nan) == 0)
        var seed = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            let parts = (0..<Int.random(in: 1...30, using: &seed)).map { _ in Double.random(in: 0...3, using: &seed) }
            let total = Cents.of(parts.reduce(0, +))
            let cents = Cents.split(parts, total: total)
            #expect(cents.reduce(0, +) == total)
            for (part, cent) in zip(parts, cents) { #expect(abs(Double(cent) / 100 - part) < 0.0101) }
        }
    }

    /// Apple's format and ours round alike.
    @Test func centsRoundLikeAppleFormats() {
        for i in stride(from: 0, to: 200_000, by: 7) {
            let value = Double(i) / 1000
            let apple = value.formatted(.currency(code: "USD").presentation(.narrow).locale(Langs.enUS.locale))
            #expect(Formats.dollars(value, lang: Langs.enUS) == apple)
        }
    }

    // MARK: [unit] The words of the panel, in both languages

    @Test func theSentencesFollowTheLanguage() {
        let month = AmountScope(.period(.days30, today: today))
        #expect(OriginText.title(lang: Langs.fr) == "D’où vient ce chiffre ?")
        #expect(OriginText.title(lang: Langs.enUS) == "Where Does This Number Come From?")
        #expect(OriginText.span(month, lang: Langs.fr) == "sur les 30 derniers jours")
        #expect(OriginText.span(AmountScope(.last24Hours(since: .now)), lang: Langs.fr) == "sur les 24 dernières heures")
        #expect(OriginText.span(AmountScope(.day(DayKey(year: 2026, month: 11, day: 3))), lang: Langs.fr) == "le mardi 3 novembre 2026")
        #expect(OriginText.span(AmountScope(.day(DayKey(year: 2026, month: 11, day: 3))), lang: Langs.enUS) == "on Tuesday, November 3, 2026")
        #expect(OriginText.span(month.averaged(), lang: Langs.fr) == "en moyenne par jour actif, sur les 30 derniers jours")
        #expect(OriginText.filters(month.with(agent: .codex).with(model: "gpt-5.6-luna"), lang: Langs.fr) == ["Codex", "GPT-5.6 Luna"])
        #expect(OriginText.filters(month.with(weekday: 2), lang: Langs.fr) == ["chaque mardi"])
        #expect(OriginText.filters(month.with(weekday: 2), lang: Langs.enUS) == ["every Tuesday"])
        #expect(OriginText.filters(month.with(hour: 23), lang: Langs.fr).map(plain) == ["entre 23 h et 0 h"])
        #expect(OriginText.filters(month.with(hour: 14), lang: Langs.enUS).map(plain) == ["between 2 PM and 3 PM"])
    }

    @Test func theNotesCountInTheLanguage() {
        var origin = AmountOrigin()
        #expect(OriginText.duplicates(origin, lang: Langs.fr).hasPrefix("Aucune ligne en double"))
        #expect(OriginText.duplicates(origin, lang: Langs.enUS) == "No repeated log line in this amount.")
        #expect(OriginText.unpriced(origin, lang: Langs.fr) == "Toutes les réponses ont un prix.")
        origin.duplicates = 1
        origin.totals = Totals(responses: 3, cost: 38.52, unknownPriceResponses: 1)
        origin.activeDays = 12
        #expect(plain(OriginText.duplicates(origin, lang: Langs.fr)).hasPrefix("1 ligne de journal en double mise de côté"))
        #expect(plain(OriginText.unpriced(origin, lang: Langs.fr)) == "1 réponse n’a pas de prix connu : elle n’est pas dans ce montant.")
        #expect(OriginText.unpriced(origin, lang: Langs.enUS) == "1 response has no known price: it is not in this amount.")
        #expect(plain(OriginText.average(origin, lang: Langs.fr))
            == "38,52 $ en tout, à diviser par 12 jours actifs. Les réponses ci-dessous font 38,52 $ ensemble.")
        #expect(plain(OriginText.others(1, lang: Langs.fr)) == "1 autre réponse")
        #expect(OriginText.others(1, lang: Langs.enUS) == "1 other response")
        #expect(OriginText.searches(1, lang: Langs.enUS) == "1 web search")
        let cost = ReportedCost(agent: .openCode, responses: 8, reported: 0.07, ours: 0.05)
        #expect(plain(OriginText.reported(cost, lang: Langs.fr))
            == "OpenCode annonce lui-même 0,07 $ pour 8 réponses. Token Meter compte 0,05 $ pour les mêmes, et affiche son propre chiffre.")
        #expect(OriginText.reportedUnknown(cost, lang: Langs.fr) == nil)
        // No price at all: never "Token Meter counts $0.00".
        let none = ReportedCost(agent: .openCode, responses: 8, reported: 0.07, ours: 0, unknownPriceResponses: 8)
        #expect(plain(OriginText.reported(none, lang: Langs.fr))
            == "OpenCode annonce lui-même 0,07 $ pour 8 réponses. Token Meter n’a pas de prix pour cet usage, et ne le met pas dans le montant.")
        #expect(OriginText.reportedUnknown(none, lang: Langs.fr) == nil)
        // Less than half a cent is never shown as nothing.
        #expect(plain(OriginText.amount(0.001, lang: Langs.fr)) == "< 0,01 $")
        #expect(plain(OriginText.amount(0, lang: Langs.fr)) == "0,00 $")
        // What a subtraction leaves is not an amount.
        #expect(plain(OriginText.amount(1e-14, lang: Langs.fr)) == "0,00 $")
    }

    /// A mode without a price hides neither the model's known cost nor its share.
    @Test func aModelWithSomePricesKeepsItsCost() {
        let some = ModelUsage(id: "gpt-5.6-luna", name: "GPT-5.6 Luna", totals: Totals(responses: 5, cost: 0.06, unknownPriceResponses: 2))
        let none = ModelUsage(id: "claude-nova-1", name: "Nova 1", totals: Totals(responses: 2, unknownPriceResponses: 2))
        #expect(some.hasPrice && UsageText.cost(some, lang: Langs.enUS) == "$0.06")
        #expect(!none.hasPrice && UsageText.cost(none, lang: Langs.enUS) == "Unknown price")
    }

    /// Without the no-break spaces.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }
}
