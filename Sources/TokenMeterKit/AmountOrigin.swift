import Foundation

// « D'où vient ce chiffre ? » (P-025, ticket 12) without any drawing: which
// responses an amount is made of, their tokens and prices, and what was set
// aside. The rules are in docs/REGLES.md.

// MARK: Which amount

/// One amount shown by the app: its days and its filters. The panel finds the
/// same responses the page added up.
public struct AmountScope: Sendable, Hashable, Identifiable {
    public enum Span: Sendable, Hashable {
        /// To the second, like the first figure of Vue d'ensemble.
        case last24Hours(since: Date)
        case period(Period, today: DayKey)
        /// The map of Activité: the last 365 days, 84 for the small one.
        case lastDays(Int, today: DayKey)
        case day(DayKey)
        /// A bar of a chart by week. The period may start inside the week.
        case week(start: DayKey, from: DayKey?, to: DayKey)
    }

    public enum Project: Sendable, Hashable {
        case any
        /// Responses whose session has no known project.
        case unknown
        case path(String)
    }

    public var span: Span
    public var project = Project.any
    /// A model, as the pages name it (`ModelName.key`).
    public var model: String?
    /// A group of the Modèles page.
    public var provider: ModelProvider?
    public var agent: AgentID?
    /// 0 to 23, a bar of « Heures les plus actives ».
    public var hour: Int?
    /// 1 = Monday … 7 = Sunday, a bar of « Jours les plus actifs ».
    public var weekday: Int?
    /// The amount shown is the average per active day of these responses.
    public var isAverage = false

    public var id: Self { self }

    public init(_ span: Span, agent: AgentID? = nil) {
        self.span = span
        self.agent = agent
    }

    /// The first and last day counted; nil on a side without a limit.
    var days: (first: DayKey?, last: DayKey?) {
        switch span {
        case .last24Hours: (nil, nil)
        case let .period(period, today): (period.firstDay(today: today), today)
        case let .lastDays(count, today): (today.adding(days: 1 - count), today)
        case let .day(day): (day, day)
        case let .week(start, from, to): (max(start, from ?? start), min(start.adding(days: 6), to))
        }
    }

    // Narrower scopes, for the lines and the bars of a page.

    /// `id` is `ProjectUsage.id`: the path, "" when it is not known.
    public func with(project id: String) -> AmountScope { changed { $0.project = id.isEmpty ? .unknown : .path(id) } }
    public func with(model id: String?) -> AmountScope { changed { $0.model = id } }
    public func with(provider: ModelProvider) -> AmountScope { changed { $0.provider = provider } }
    public func with(agent: AgentID?) -> AmountScope { changed { $0.agent = agent } }
    public func with(hour: Int) -> AmountScope { changed { $0.hour = hour } }
    public func with(weekday: Int) -> AmountScope { changed { $0.weekday = weekday; $0.isAverage = true } }
    public func averaged() -> AmountScope { changed { $0.isAverage = true } }

    /// One bar of a chart over this span: a day, or a week cut to the span's days.
    public func bar(_ start: DayKey, _ bucket: Bucket) -> AmountScope {
        let days = days
        return changed { $0.span = bucket == .day ? .day(start) : .week(start: start, from: days.first, to: days.last ?? start.adding(days: 6)) }
    }

    private func changed(_ change: (inout AmountScope) -> Void) -> AmountScope {
        var copy = self
        change(&copy)
        return copy
    }
}

// MARK: What it is made of

/// The parts of a cost, in the order the panel lists them.
public enum CostKind: Int, Sendable, CaseIterable, Hashable {
    case input, output, cacheWriteShort, cacheWriteLong, cacheRead, webSearch

    /// Tokens, or searches for `webSearch`.
    public func count(_ tokens: TokenCounts) -> Int {
        switch self {
        case .input: tokens.input
        case .output: tokens.output
        case .cacheWriteShort: tokens.cacheWrite5m
        case .cacheWriteLong: tokens.cacheWrite1h
        case .cacheRead: tokens.cacheRead
        case .webSearch: tokens.webSearches
        }
    }

    /// Dollars per million tokens, or per search for `webSearch`.
    public func price(_ applied: AppliedPrice) -> Double? {
        switch self {
        case .input: applied.price.input
        case .output: applied.price.output
        case .cacheWriteShort: applied.price.cacheWrite5m
        case .cacheWriteLong: applied.price.cacheWrite1h
        case .cacheRead: applied.price.cacheRead
        case .webSearch: applied.webSearch
        }
    }

    func cost(_ tokens: TokenCounts, _ applied: AppliedPrice) -> Double {
        let count = Double(count(tokens))
        if count == 0 { return 0 }
        return count * (price(applied) ?? 0) / (self == .webSearch ? 1 : 1_000_000)
    }
}

/// One response of the panel. Only what identifies it: never a word of the conversation.
public struct OriginResponse: Sendable, Equatable, Identifiable {
    public var id: Int64
    public var date: Date
    public var model: String
    /// nil when its session has no known project.
    public var project: String?
    public var session: String
    public var agent: AgentID
    public var isSubagent: Bool
    public var tokens: TokenCounts
    /// nil when its price is unknown.
    public var cost: Double?
    public var applied: AppliedPrice?
    /// Lines of the logs that repeat it, counted once.
    public var duplicates: Int
    /// When it came from Compteur's history and no log on this Mac has it: the day of the import.
    public var imported: Date?
    /// What the agent itself says it cost.
    public var reportedCost: Double?
}

/// The responses counted with one price: a model, and the price applied.
public struct PricedLine: Sendable, Equatable, Identifiable {
    public struct ID: Sendable, Hashable {
        public var model: String
        public var applied: AppliedPrice
    }
    public var id: ID
    public var responses: Int
    public var tokens: TokenCounts
    /// Dollars of each kind, by `CostKind.rawValue`.
    public var costs: [Double]

    public var cost: Double { costs.reduce(0, +) }
    public var model: String { id.model }
    public var applied: AppliedPrice { id.applied }
}

/// Responses left out of the amount because their price is unknown.
public struct UnpricedLine: Sendable, Equatable, Identifiable {
    public var id: String { model + "|" + (mode ?? "") }
    public var model: String
    /// Set when the model has a price but not in this service mode.
    public var mode: String?
    public var responses: Int
    public var tokens: Int
}

/// What an agent says its responses cost, and what we count for the same ones.
public struct ReportedCost: Sendable, Equatable, Identifiable {
    public var id: AgentID { agent }
    public var agent: AgentID
    /// Responses the agent gives a cost for.
    public var responses: Int
    public var reported: Double
    /// Our cost for the same responses.
    public var ours: Double
    /// Among them, those with no price of ours.
    public var unknownPriceResponses: Int

    public init(agent: AgentID, responses: Int, reported: Double, ours: Double, unknownPriceResponses: Int = 0) {
        self.agent = agent
        self.responses = responses
        self.reported = reported
        self.ours = ours
        self.unknownPriceResponses = unknownPriceResponses
    }
}

/// Everything the panel « D'où vient ce chiffre ? » shows.
public struct AmountOrigin: Sendable, Equatable {
    /// How many responses are listed one by one.
    public static let topCount = 10

    public var totals = Totals()
    /// Days with at least one response, for an average.
    public var activeDays = 0
    /// The most expensive responses, those without a price last.
    public var top: [OriginResponse] = []
    /// One line per model and applied price, the most expensive first.
    public var lines: [PricedLine] = []
    public var unpriced: [UnpricedLine] = []
    /// Repeated lines of the logs, set aside.
    public var duplicates = 0
    /// The responses that had at least one.
    public var duplicatedResponses = 0
    /// Responses that come from Compteur's history only.
    public var imported = 0
    /// The day of that import (the newest one).
    public var importedAt: Date?
    public var reported: [ReportedCost] = []

    public init() {}

    /// Sums of the responses not listed in `top`.
    public var others: (responses: Int, tokens: TokenCounts, cost: Double) {
        let shown = top.reduce(TokenCounts()) { $0 + $1.tokens }
        let all = totals.tokens
        let left = TokenCounts(input: all.input - shown.input, output: all.output - shown.output,
                               cacheWrite5m: all.cacheWrite5m - shown.cacheWrite5m, cacheWrite1h: all.cacheWrite1h - shown.cacheWrite1h,
                               cacheRead: all.cacheRead - shown.cacheRead, webSearches: all.webSearches - shown.webSearches,
                               reasoning: all.reasoning - shown.reasoning)
        return (totals.responses - top.count, left, max(0, totals.cost - top.reduce(0) { $0 + ($1.cost ?? 0) }))
    }

    /// The average per active day, nil without one.
    public var average: Double? { activeDays > 0 ? totals.cost / Double(activeDays) : nil }

    // Cents that add up to the amount shown.

    /// The amount, in whole cents, as the pages write it.
    public var cents: Int { Cents.of(totals.cost) }
    /// The cents of each response of `top`, then of the others: their sum is `cents`.
    public var topCents: [Int] { Cents.split(top.map { $0.cost ?? 0 } + [others.cost], total: cents) }
    /// The cents of each of `lines`: their sum is `cents`.
    public var lineCents: [Int] { Cents.split(lines.map(\.cost), total: cents) }
}

// MARK: Cents

/// Amounts in whole cents. A list of amounts rounded one by one can miss its
/// total by a cent or more: `split` shares the total's cents instead.
public enum Cents {
    /// The cents of an amount, a half to the even cent as Apple's formats do.
    /// The noise of a long sum (a billionth of a dollar) is erased first, so
    /// the same responses added in another order give the same cents.
    public static func of(_ dollars: Double) -> Int {
        guard dollars.isFinite else { return 0 }
        let billionths = (dollars * 1e9).rounded()
        return Int(clamping: Int64((billionths / 1e7).rounded(.toNearestOrEven).clamped(to: -9e15...9e15)))
    }

    /// Whole cents for each part, whose sum is exactly `total`: every part
    /// is cut to the cent, then the cents left go to the largest remainders.
    public static func split(_ parts: [Double], total: Int) -> [Int] {
        let raw = parts.map { max(0, ($0 * 1e9).rounded() / 1e7) }
        var cents = raw.map { Int($0) }
        var left = total - cents.reduce(0, +)
        guard left != 0, !parts.isEmpty else { return cents }
        let order = raw.indices.sorted { a, b in
            let x = raw[a] - raw[a].rounded(.down), y = raw[b] - raw[b].rounded(.down)
            return x == y ? (raw[a] == raw[b] ? a < b : raw[a] > raw[b]) : x > y
        }
        // Only parts that cost something get a cent.
        let paid = order.filter { raw[$0] > 0 }
        guard !paid.isEmpty else { return cents }
        var i = 0
        while left > 0 { cents[paid[i % paid.count]] += 1; left -= 1; i += 1 }
        i = paid.count - 1
        while left < 0, cents.contains(where: { $0 > 0 }) {
            let k = paid[(i % paid.count + paid.count) % paid.count]
            if cents[k] > 0 { cents[k] -= 1; left += 1 }
            i -= 1
        }
        return cents
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double { min(max(self, range.lowerBound), range.upperBound) }
}

// MARK: Adding up

/// One response as the database gives it to the panel.
struct OriginRow {
    var id: Int64
    var ts: Double
    var slot: Int
    /// The exact id of the log, with its date if it has one.
    var model: String
    var mode: String?
    var geo: String?
    var project: String?
    var session: String
    var agent: AgentID
    var isSubagent: Bool
    var tokens: TokenCounts
    var reportedCost: Double?
    /// Lines of the logs that gave it; 0 for a response of Compteur's history.
    var lines: Int
    var imported: Date?
}

/// Adds up the responses of one amount, one at a time, with the same rules as
/// the pages: the price of the start of the 15-minute slot, the long-prompt
/// price decided response by response.
struct OriginTally {
    let scope: AmountScope
    let prices: PriceTable
    private let calendar: Calendar
    private var origin = AmountOrigin()

    private struct PriceKey: Hashable { var model: String; var mode: String?; var geo: String?; var long: Bool; var slot: Int }
    private var applied: [PriceKey: AppliedPrice?] = [:]
    private var models: [String: (key: String, provider: ModelProvider)] = [:]
    private struct SlotDay { var day: DayKey; var hour: Int; var weekday: Int }
    private var slots: [Int: SlotDay] = [:]
    private var activeDays = Set<DayKey>()
    private var lines: [PricedLine.ID: PricedLine] = [:]
    private var unpriced: [String: UnpricedLine] = [:]
    private var reported: [AgentID: ReportedCost] = [:]

    init(scope: AmountScope, prices: PriceTable, timeZone: TimeZone) {
        self.scope = scope
        self.prices = prices
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
    }

    /// The slots of the scope's days: `first` included, `end` excluded; nil without a limit.
    static func slots(of scope: AmountScope, timeZone: TimeZone) -> (first: Int?, end: Int?) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func start(_ day: DayKey) -> Int {
            Int((calendar.startOfDay(for: day.date(calendar: calendar)).timeIntervalSince1970 / Database.slotSeconds).rounded(.down))
        }
        let days = scope.days
        return (days.first.map(start), days.last.map { start($0.adding(days: 1)) })
    }

    mutating func add(_ row: OriginRow) {
        let model: (key: String, provider: ModelProvider)
        if let known = models[row.model] { model = known } else {
            let key = ModelName.key(row.model)
            model = (key, ModelProvider(model: key))
            models[row.model] = model
        }
        if let wanted = scope.model, model.key != wanted { return }
        if let wanted = scope.provider, model.provider != wanted { return }
        let slot: SlotDay
        if let known = slots[row.slot] { slot = known } else {
            let date = Date(timeIntervalSince1970: Double(row.slot) * Database.slotSeconds)
            let day = DayKey(date, calendar: calendar)
            slot = SlotDay(day: day, hour: calendar.component(.hour, from: date), weekday: day.weekday)
            slots[row.slot] = slot
        }
        if let hour = scope.hour, slot.hour != hour { return }
        if let weekday = scope.weekday, slot.weekday != weekday { return }

        let date = Date(timeIntervalSince1970: Double(row.slot) * Database.slotSeconds)
        let long = prices.isLongPrompt(model: row.model, promptLength: row.tokens.promptLength, at: date)
        let key = PriceKey(model: row.model, mode: row.mode, geo: row.geo, long: long, slot: row.slot)
        var price: AppliedPrice?
        if let known = applied[key] { price = known } else {
            price = prices.applied(model: row.model, mode: row.mode, inferenceGeo: row.geo, longPrompt: long, at: date)
            applied[key] = .some(price)
        }
        // The model has a price, but not in this service mode.
        let unpricedMode = price == nil ? row.mode.flatMap { prices.pricing(for: row.model, at: date) != nil ? $0 : nil } : nil
        // A web search without a price: the whole response has none, as in `PriceTable.cost`.
        if row.tokens.webSearches > 0, price?.webSearch == nil { price = nil }

        activeDays.insert(slot.day)
        origin.totals.responses += 1
        origin.totals.tokens = origin.totals.tokens + row.tokens
        var cost: Double?
        if let price {
            let id = PricedLine.ID(model: model.key, applied: price)
            var line = lines[id] ?? PricedLine(id: id, responses: 0, tokens: TokenCounts(), costs: Array(repeating: 0, count: CostKind.allCases.count))
            line.responses += 1
            line.tokens = line.tokens + row.tokens
            var sum = 0.0
            for kind in CostKind.allCases {
                let part = kind.cost(row.tokens, price)
                line.costs[kind.rawValue] += part
                sum += part
            }
            lines[id] = line
            origin.totals.cost += sum
            cost = sum
        } else {
            origin.totals.unknownPriceResponses += 1
            var line = UnpricedLine(model: model.key, mode: unpricedMode, responses: 0, tokens: 0)
            line = unpriced[line.id] ?? line
            line.responses += 1
            line.tokens += row.tokens.total
            unpriced[line.id] = line
        }
        if row.lines > 1 {
            origin.duplicates += row.lines - 1
            origin.duplicatedResponses += 1
        }
        let imported = row.lines == 0 ? row.imported : nil
        if let imported {
            origin.imported += 1
            origin.importedAt = max(origin.importedAt ?? imported, imported)
        }
        if let announced = row.reportedCost {
            var sums = reported[row.agent] ?? ReportedCost(agent: row.agent, responses: 0, reported: 0, ours: 0, unknownPriceResponses: 0)
            sums.responses += 1
            sums.reported += announced
            if let cost { sums.ours += cost } else { sums.unknownPriceResponses += 1 }
            reported[row.agent] = sums
        }
        rank(row, model: model.key, cost: cost, price: price, imported: imported)
    }

    /// Keeps the ten most expensive; the newest first between equals.
    private mutating func rank(_ row: OriginRow, model: String, cost: Double?, price: AppliedPrice?, imported: Date?) {
        func isBefore(_ other: OriginResponse) -> Bool {
            if (cost ?? -1) != (other.cost ?? -1) { return (cost ?? -1) > (other.cost ?? -1) }
            if row.tokens.total != other.tokens.total { return row.tokens.total > other.tokens.total }
            return row.ts != other.date.timeIntervalSince1970 ? row.ts > other.date.timeIntervalSince1970 : row.id > other.id
        }
        if origin.top.count == AmountOrigin.topCount, let last = origin.top.last, !isBefore(last) { return }
        let place = origin.top.firstIndex(where: isBefore) ?? origin.top.count
        origin.top.insert(OriginResponse(
            id: row.id, date: Date(timeIntervalSince1970: row.ts), model: model, project: row.project, session: row.session,
            agent: row.agent, isSubagent: row.isSubagent, tokens: row.tokens, cost: cost, applied: price,
            duplicates: max(0, row.lines - 1), imported: imported, reportedCost: row.reportedCost), at: place)
        if origin.top.count > AmountOrigin.topCount { origin.top.removeLast() }
    }

    func result() -> AmountOrigin {
        var result = origin
        result.activeDays = activeDays.count
        // Price changes make several lines of one model: the newest price first between equals.
        result.lines = lines.values.sorted { a, b in
            if a.cost != b.cost { return a.cost > b.cost }
            if a.tokens.total != b.tokens.total { return a.tokens.total > b.tokens.total }
            if a.model != b.model { return a.model < b.model }
            return (a.applied.since ?? .distantPast) > (b.applied.since ?? .distantPast)
        }
        result.unpriced = unpriced.values.sorted { ($1.responses, $0.id) < ($0.responses, $1.id) }
        result.reported = AgentOrder.sorted(reported.keys).compactMap { reported[$0] }
        return result
    }
}

// MARK: Words

/// The sentences of the panel that depend on numbers.
public enum OriginText {
    /// « D'où vient ce chiffre ? », the title of the panel and its menu item.
    public static func title(lang: Lang = .current) -> String {
        lang.text("Where Does This Number Come From?", comment: "Title of the panel that explains an amount, and its menu item")
    }

    /// Hover help of every amount.
    public static func help(lang: Lang = .current) -> String {
        lang.text("See where this number comes from", comment: "Hover help of an amount: a click opens the panel that explains it")
    }

    /// The days of the amount, after it: "over the last 30 days", "on Tuesday,
    /// November 3, 2026", "from November 2 to November 8, 2026".
    public static func span(_ scope: AmountScope, lang: Lang = .current) -> String {
        let when: String
        switch scope.span {
        case .last24Hours:
            when = lang.text("over the last \(24) hours", comment: "A period, after a figure: $1.20 over the last 24 hours")
        case let .period(period, _): when = UsageText.span(period, lang: lang)
        case let .lastDays(count, _): when = UsageText.lastDays(count, lang: lang)
        case let .day(day):
            let date = Formats.longDate(day, lang: lang)
            when = lang.text("on \(date)", comment: "A single day of a streak: on September 2, 2026")
        case .week:
            let days = scope.days
            when = HabitText.range(days.first ?? days.last!, days.last!, lang: lang)
        }
        return scope.isAverage
            ? lang.text("on average per active day, \(when)", comment: "After an average amount; the hole is a period, as in: over the last 30 days") : when
    }

    /// The filters of the amount, one word or two each: the agent, the model
    /// or its provider, the hour, the day of the week. The project is not in
    /// it: its name depends on discreet mode (`UsageReport.named`).
    public static func filters(_ scope: AmountScope, lang: Lang = .current) -> [String] {
        var out: [String] = []
        if let agent = scope.agent { out.append(AgentNames.name(agent)) }
        if let model = scope.model { out.append(ModelName.display(model, lang: lang)) }
        if let provider = scope.provider { out.append(provider.name(lang: lang)) }
        if let weekday = scope.weekday {
            let name = Formats.weekdayName(weekday, lang: lang)
            out.append(lang.text("every \(name)", comment: "A filter of the panel that explains an amount; the hole is a day of the week"))
        }
        if let hour = scope.hour {
            let start = Formats.hour(hour, lang: lang), end = Formats.hour((hour + 1) % 24, lang: lang)
            out.append(lang.text("between \(start) and \(end)", comment: "A filter of the panel that explains an amount: two hours of the clock"))
        }
        return out
    }

    /// "$38.52 in all, divided by 12 active days": where an average comes from.
    public static func average(_ origin: AmountOrigin, lang: Lang = .current) -> String {
        let total = Formats.dollars(origin.totals.cost, lang: lang), days = AgentText.activeDays(origin.activeDays, lang: lang)
        return lang.text("\(total) in all, divided by \(days). The responses below add up to \(total).",
                         comment: "Where an average comes from: an amount, a count of active days, then the first amount again")
    }

    /// What was set aside as repeated.
    public static func duplicates(_ origin: AmountOrigin, lang: Lang = .current) -> String {
        origin.duplicates > 0
            ? lang.text("\(origin.duplicates) repeated log lines set aside: a response written several times counts once.",
                        comment: "Panel that explains an amount: the duplicates")
            : lang.text("No repeated log line in this amount.", comment: "Panel that explains an amount: no duplicates")
    }

    /// The responses without a price.
    public static func unpriced(_ origin: AmountOrigin, lang: Lang = .current) -> String {
        origin.totals.unknownPriceResponses > 0
            ? lang.text("\(origin.totals.unknownPriceResponses) responses have no known price: they are not in this amount.",
                        comment: "Panel that explains an amount")
            : lang.text("Every response has a price.", comment: "Panel that explains an amount")
    }

    /// "GPT-9 (3 responses), Opus 5.5, ultrafast mode (1 response)": which models have no price.
    public static func unpricedModels(_ origin: AmountOrigin, lang: Lang = .current) -> String {
        origin.unpriced.map { line in
            let model = ModelName.display(line.model, lang: lang), count = Formats.responses(line.responses, lang: lang)
            if let mode = line.mode {
                let name = self.mode(mode, lang: lang)
                return lang.text("\(model), \(name) (\(count))", comment: "A model without a price in a service mode: model, mode, count of responses")
            }
            return lang.text("\(model) (\(count))", comment: "A model without a price, then its count of responses")
        }
        .formatted(.list(type: .and, width: .narrow).locale(lang.locale))
    }

    /// "Imported from Compteur on Dec 3, 2026: 12 responses"
    public static func imported(_ origin: AmountOrigin, lang: Lang = .current) -> String? {
        guard origin.imported > 0, let at = origin.importedAt else { return nil }
        let day = importDay(at, lang: lang), count = Formats.responses(origin.imported, lang: lang)
        return lang.text("Imported from Compteur on \(day): \(count)", comment: "Panel that explains an amount: a date, then a count of responses")
    }

    /// "Imported from Compteur on Dec 3, 2026", under one response.
    public static func imported(on date: Date, lang: Lang = .current) -> String {
        let day = importDay(date, lang: lang)
        return lang.text("Imported from Compteur on \(day)", comment: "Under a response that comes from Compteur's history")
    }

    private static func importDay(_ date: Date, lang: Lang) -> String {
        Formats.shortDate(DayKey(date, calendar: lang.calendar), lang: lang)
    }

    /// "Codex itself announces $0.07 for 8 responses. Token Meter counts $0.05 for the same ones."
    public static func reported(_ cost: ReportedCost, lang: Lang = .current) -> String {
        let agent = AgentNames.name(cost.agent), count = Formats.responses(cost.responses, lang: lang)
        let theirs = amount(cost.reported, lang: lang), ours = amount(cost.ours, lang: lang)
        if cost.unknownPriceResponses == cost.responses {
            return lang.text("\(agent) itself announces \(theirs) for \(count). Token Meter has no price for this usage, and leaves it out of the amount.",
                             comment: "The cost an agent writes in its logs, when we have no price: agent, amount, count of responses")
        }
        return lang.text("\(agent) itself announces \(theirs) for \(count). Token Meter counts \(ours) for the same ones, and shows its own figure.",
                         comment: "The cost an agent writes in its logs, beside ours: agent, amount, count of responses, amount")
    }

    /// Among them, those Token Meter has no price for: the two amounts do not cover the same responses.
    public static func reportedUnknown(_ cost: ReportedCost, lang: Lang = .current) -> String? {
        guard cost.unknownPriceResponses > 0, cost.unknownPriceResponses < cost.responses else { return nil }
        let count = Formats.responses(cost.unknownPriceResponses, lang: lang)
        return lang.text("Without a known price among them: \(count). They are in the agent’s figure, not in ours.",
                         comment: "Under the cost an agent announces: a count of responses")
    }

    /// An amount that never reads as nothing: "< $0.01" for less than half a cent.
    public static func amount(_ dollars: Double, cents: Int? = nil, lang: Lang = .current) -> String {
        let cents = cents ?? Cents.of(dollars)
        // What is left of a subtraction is not an amount.
        if cents == 0, dollars > 1e-9 {
            let least = Formats.dollars(cents: 1, lang: lang)
            return lang.text("< \(least)", comment: "A share too small to show: less than 0.1%")
        }
        return Formats.dollars(cents: cents, lang: lang)
    }

    /// "and 1,234 other responses"
    public static func others(_ count: Int, lang: Lang = .current) -> String {
        lang.text("\(count) other responses", comment: "Last line of the list of the most expensive responses")
    }

    /// "3 web searches", under a response that made some.
    public static func searches(_ count: Int, lang: Lang = .current) -> String {
        lang.text("\(count) web searches", comment: "Under a response: a count of web searches")
    }

    /// "Codex announces $0.01", under one response.
    public static func announced(_ cost: Double, agent: AgentID, lang: Lang = .current) -> String {
        let name = AgentNames.name(agent), amount = amount(cost, lang: lang)
        return lang.text("\(name) announces \(amount)", comment: "Under a response: the cost its agent writes in its logs")
    }

    /// The session, by the start of its id: enough to find its log.
    public static func session(_ id: String, lang: Lang = .current) -> String {
        let short = String(id.prefix(8))
        return lang.text("session \(short)", comment: "The start of a session's id")
    }

    // Prices.

    public static func kind(_ kind: CostKind, model: String, lang: Lang = .current) -> String {
        // OpenAI keeps its cache 30 minutes or 12 hours, the others 5 minutes or 1 hour (`Price`).
        let openAI = ModelProvider(model: model) == .openai
        return switch kind {
        case .input: lang.text("Input")
        case .output: lang.text("Output")
        case .cacheWriteShort: openAI ? lang.text("Cache Write, 30 Minutes") : lang.text("Cache Write, 5 Minutes")
        case .cacheWriteLong: openAI ? lang.text("Cache Write, 12 Hours") : lang.text("Cache Write, 1 Hour")
        case .cacheRead: lang.text("Cache Read")
        case .webSearch: lang.text("Web Searches", comment: "A line of a response's price")
        }
    }

    /// "Fast mode", "Flex mode", or the mode as the log writes it.
    public static func mode(_ mode: String, lang: Lang = .current) -> String {
        switch mode {
        case "fast": lang.text("fast mode", comment: "A service mode with its own price")
        case "flex": lang.text("flex mode", comment: "A service mode with its own price")
        case "ultrafast": lang.text("ultrafast mode", comment: "A service mode with its own price")
        default: lang.text("\(mode) mode", comment: "A service mode, as the log names it")
        }
    }

    /// What made the price another one than the model's usual price.
    public static func conditions(_ price: AppliedPrice, lang: Lang = .current) -> [String] {
        var out: [String] = []
        if let mode = price.mode { out.append(self.mode(mode, lang: lang)) }
        if let threshold = price.longPromptThreshold {
            let count = Formats.tokens(threshold, lang: lang)
            out.append(lang.text("prompt over \(count)", comment: "The higher price of long prompts applies; the hole is a count of tokens"))
        }
        if price.isRegion { out.append(lang.text("served in the United States", comment: "A price with the surcharge of the US region")) }
        if price.isPeak { out.append(lang.text("peak hours", comment: "A price that is higher at some hours")) }
        return out
    }

    /// Where the price comes from and its date, one sentence.
    public static func source(_ price: AppliedPrice, lang: Lang = .current) -> String {
        switch price.source {
        case let .byHand(made):
            let day = importDay(made, lang: lang)
            return lang.text("Price set by hand on \(day)", comment: "Where a price comes from")
        case let .publisher(_, date):
            let parts = date.split(separator: "-").compactMap { Int($0) }
            let day = parts.count == 3 ? Formats.shortDate(DayKey(year: parts[0], month: parts[1], day: parts[2]), lang: lang) : date
            return lang.text("Price checked on the publisher’s page on \(day)", comment: "Where a price comes from")
        case let .table(name, date):
            let day = importDay(date, lang: lang)
            let table = name == "litellm" ? "LiteLLM" : "models.dev"
            return lang.text("Price from \(table), table of \(day)", comment: "Where a price comes from: the name of a table, then its date")
        }
    }

    /// "in effect since Nov 3, 2026", nil for a model that had one price only.
    public static func since(_ price: AppliedPrice, lang: Lang = .current) -> String? {
        guard let since = price.since else { return nil }
        let day = importDay(since, lang: lang)
        return lang.text("in effect since \(day)", comment: "After where a price comes from: the day it started")
    }
}
