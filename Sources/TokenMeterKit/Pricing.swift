import Foundation

/// Dollars per million tokens (glossary: « Prix »). For OpenAI, `cacheWrite5m`
/// is the 30-minute cache write and `cacheWrite1h` the 12-hour one.
public struct Price: Sendable, Hashable, Codable {
    public var input, cacheWrite5m, cacheWrite1h, cacheRead, output: Double

    public init(input: Double, cacheWrite5m: Double, cacheWrite1h: Double, cacheRead: Double, output: Double) {
        self.input = input
        self.cacheWrite5m = cacheWrite5m
        self.cacheWrite1h = cacheWrite1h
        self.cacheRead = cacheRead
        self.output = output
    }

    func scaled(by factor: Double) -> Price {
        Price(input: input * factor, cacheWrite5m: cacheWrite5m * factor, cacheWrite1h: cacheWrite1h * factor,
              cacheRead: cacheRead * factor, output: output * factor)
    }

    var all: [Double] { [input, cacheWrite5m, cacheWrite1h, cacheRead, output] }

    /// Same prices, to a billionth.
    func same(as other: Price) -> Bool {
        zip(all, other.all).allSatisfy { a, b in abs(a - b) <= 1e-9 * max(1, abs(a), abs(b)) }
    }
}

/// What a model costs at a given moment: its price, and the higher price of
/// long prompts when it has one. Above `threshold` tokens of prompt (input,
/// cache writes and cache reads), the whole response takes `long`.
public struct Pricing: Sendable, Equatable, Codable {
    public var price: Price
    public var long: Price?
    public var threshold: Int?

    public init(price: Price, long: Price? = nil, threshold: Int? = nil) {
        self.price = price
        self.long = long
        self.threshold = long == nil ? nil : (threshold ?? PriceTable.longPromptThreshold)
    }

    func same(as other: Pricing) -> Bool {
        guard price.same(as: other.price), threshold == other.threshold else { return false }
        switch (long, other.long) {
        case (nil, nil): return true
        case let (a?, b?): return a.same(as: b)
        default: return false
        }
    }
}

/// Where and when a price was read on the publisher's own page.
public struct PriceCheck: Sendable, Equatable, Codable {
    public var url: String
    /// yyyy-MM-dd.
    public var date: String
}

/// One price of a model, from a moment on (`since`), or from always (nil).
public struct PricePoint: Sendable, Equatable, Codable {
    public var since: Date?
    public var pricing: Pricing
    /// Where it comes from: "official", "models.dev", "litellm", "bundled", "test".
    public var origin: String
    /// Set when the price was confirmed on the publisher's page.
    public var checked: PriceCheck?
}

/// Every price a model has had, oldest first. The first one has no date: it
/// covers every day before the next.
public struct ModelPrices: Sendable, Equatable, Codable {
    /// As models.dev names it: "anthropic", "openai"…
    public var provider: String
    /// Release day (yyyy-MM-dd) when a source gives it.
    public var released: String?
    public var points: [PricePoint]
    /// What each source said last time, to see when it changes its mind.
    public var seen: [String: Pricing]

    func point(at date: Date) -> PricePoint? {
        var found: PricePoint?
        for point in points {
            if let since = point.since, since > date { break }
            found = point
        }
        return found ?? points.first
    }
}

/// A price set by hand: it comes before every table, for every day.
public struct PriceCorrection: Sendable, Equatable, Codable {
    public var pricing: Pricing
    public var made: Date

    public init(pricing: Pricing, made: Date) {
        self.pricing = pricing
        self.made = made
    }
}

/// Where an applied price comes from (ticket 12).
public enum PriceOrigin: Sendable, Hashable {
    /// Set by hand in Settings > Prices.
    case byHand(made: Date)
    /// Read on the publisher's own page, on that day (yyyy-MM-dd).
    case publisher(url: String, date: String)
    /// From a price table ("models.dev", "litellm"…) as it was on that date.
    case table(name: String, date: Date)
}

/// The price a response was really counted with: every rule applied (long
/// prompt, mode, region, peak hours), and where the base price comes from.
public struct AppliedPrice: Sendable, Hashable {
    /// Dollars per million tokens.
    public var price: Price
    /// Dollars per web search; nil when the provider's price is not known.
    public var webSearch: Double?
    /// Set when the higher price of long prompts applies: its threshold, in tokens.
    public var longPromptThreshold: Int?
    /// The service mode, when it has its own price: "fast", "flex", "ultrafast".
    public var mode: String?
    /// 1.1x for a response served in the United States.
    public var isRegion: Bool
    /// The peak hours of a provider that has them.
    public var isPeak: Bool
    public var source: PriceOrigin
    /// The day this price started, when the model had another one before.
    public var since: Date?
}

/// The price of a service mode, as a factor of the standard price, from a
/// moment on. `long`: false when the publisher gives no price for long
/// prompts in this mode (the cost is then unknown).
public struct ModeStep: Sendable, Equatable, Codable {
    public var since: Date?
    public var factor: Double
    public var long: Bool
}

/// Our rules on top of the table, that models.dev and LiteLLM do not have
/// (docs/REGLES.md, « Ce que vaut une réponse »). They ship with the app.
public struct PriceRules: Sendable, Equatable {
    /// model → mode ("fast", "flex", "ultrafast") → steps, oldest first.
    public var modes: [String: [String: [ModeStep]]] = [:]
    /// Models whose `inference_geo: "us"` costs 1.1x, as the publisher says.
    public var region: [String: Bool] = [:]
    /// Per provider: models released on or after this day (yyyy-MM-dd) pay the region surcharge.
    public var regionSince: [String: String] = ["anthropic": "0000-00-00"]
    /// Dollars per web search, per provider. Unknown provider: unknown cost.
    public var webSearch: [String: Double] = ["anthropic": PriceTable.webSearchPrice]
    /// Prices that depend on the hour, per provider (DeepSeek).
    public var peakHours: [String: PeakHours] = [:]

    public init() {}

    /// The id the rules know a model by: as is, else without a trailing date
    /// (models.dev lists `claude-haiku-4-5-20251001` beside `claude-haiku-4-5`).
    /// Read by hand, not with a regular expression: every total asks it for
    /// every model, and the expression was most of a refresh (ticket 09).
    static func undated(_ id: String) -> String {
        let bytes = Array(id.utf8)
        func digits(_ range: Range<Int>) -> Bool { range.allSatisfy { bytes[$0] >= 48 && bytes[$0] <= 57 } }
        let n = bytes.count
        // -20251001
        if n > 9, bytes[n - 9] == 45, digits(n - 8 ..< n) { return String(decoding: bytes[..<(n - 9)], as: UTF8.self) }
        // -2025-10-01
        if n > 11, bytes[n - 11] == 45, bytes[n - 6] == 45, bytes[n - 3] == 45,
           digits(n - 10 ..< n - 6), digits(n - 5 ..< n - 3), digits(n - 2 ..< n) {
            return String(decoding: bytes[..<(n - 11)], as: UTF8.self)
        }
        return id
    }

    func modeFactor(model: String, mode: String, at date: Date, long: Bool) -> Double? {
        guard let steps = modes[model]?[mode] ?? modes[Self.undated(model)]?[mode] else { return nil }
        var found: ModeStep?
        for step in steps {
            if let since = step.since, since > date { break }
            found = step
        }
        guard let step = found ?? steps.first else { return nil }
        if long, !step.long { return nil }
        return step.factor
    }

    func hasMode(model: String, mode: String) -> Bool {
        (modes[model]?[mode] ?? modes[Self.undated(model)]?[mode]) != nil
    }

    func hasRegionSurcharge(model: String, provider: String, released: String?) -> Bool {
        if let known = region[model] ?? region[Self.undated(model)] { return known }
        guard let since = regionSince[provider] else { return false }
        // Without a release day, only a provider whose every model pays it (Anthropic).
        guard let released else { return since == "0000-00-00" }
        return released >= since
    }
}

/// DeepSeek: the table gives the off-peak price; in the peak windows (UTC,
/// Monday to Friday) every price is multiplied by `factor`.
public struct PeakHours: Sendable, Equatable {
    /// Minutes since midnight UTC, start included, end excluded.
    public var windows: [(start: Int, end: Int)]
    public var factor: Double
    /// Weekdays of the Gregorian calendar in UTC (1 = Sunday … 7 = Saturday).
    public var weekdays: Set<Int>

    public static func == (a: PeakHours, b: PeakHours) -> Bool {
        a.factor == b.factor && a.weekdays == b.weekdays && a.windows.map(\.start) == b.windows.map(\.start)
            && a.windows.map(\.end) == b.windows.map(\.end)
    }

    func contains(_ date: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = parts.weekday, weekdays.contains(weekday) else { return false }
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return windows.contains { minute >= $0.start && minute < $0.end }
    }
}

/// The price of every model on every day, and what a response costs (S-002,
/// P-014). A cost is never stored: it is computed from raw tokens when asked,
/// with the price of the moment of the response. The table that ships with
/// the app is `standard` (`BundledPrices`, made by `tools/make-prices.py`);
/// `PriceUpdater` keeps it up to date once a day and keeps the corrections.
public struct PriceTable: Sendable {
    /// The threshold of a model that has a long-prompt price without saying where it starts.
    public static let longPromptThreshold = 100_000
    /// Dollars per web search, Anthropic and OpenAI.
    public static let webSearchPrice = 0.01

    public var models: [String: ModelPrices]
    public var corrections: [String: PriceCorrection]
    public var rules: PriceRules
    /// The day of the table: when the bundled one was made, or the last refresh it took.
    public var date: Date
    /// "bundled", "models.dev", "litellm".
    public var source: String

    public init(models: [String: ModelPrices], corrections: [String: PriceCorrection] = [:], rules: PriceRules = PriceRules(),
                date: Date = Date(timeIntervalSince1970: 0), source: String = "test") {
        self.models = models
        self.corrections = corrections
        self.rules = rules
        self.date = date
        self.source = source
    }

    /// A table with one undated price per model (tests). Every model is
    /// Anthropic's: web searches at 0.01 $, and 1.1x in the US unless listed.
    public init(prices: [String: Price], longPrices: [String: Price] = [:], longPromptThresholds: [String: Int] = [:],
                fastModels: Set<String> = [], noGeoSurchargeModels: Set<String> = []) {
        var models: [String: ModelPrices] = [:]
        var rules = PriceRules()
        for (id, price) in prices {
            let pricing = Pricing(price: price, long: longPrices[id], threshold: longPromptThresholds[id])
            models[id] = ModelPrices(provider: "anthropic", released: nil,
                                     points: [PricePoint(since: nil, pricing: pricing, origin: "test", checked: nil)], seen: [:])
            rules.region[id] = !noGeoSurchargeModels.contains(id)
            if fastModels.contains(id) { rules.modes[id] = ["fast": [ModeStep(since: nil, factor: 2, long: true)]] }
        }
        self.init(models: models, rules: rules)
    }

    /// The table that ships with the app.
    public static let standard: PriceTable = PriceSources.bundled()

    /// The model id as the table knows it: as is, else without a trailing
    /// date (`-YYYYMMDD` or `-YYYY-MM-DD`). nil when the table has neither.
    /// (`claude-haiku-4-5-20251001` is found as `claude-haiku-4-5`.)
    func resolve(_ model: String) -> String? {
        if models[model] != nil || corrections[model] != nil { return model }
        for suffix in [9, 11] where model.count > suffix {
            let cut = model.index(model.endIndex, offsetBy: -suffix)
            let tail = model[cut...]
            let isDate = suffix == 9
                ? tail.first == "-" && tail.dropFirst().allSatisfy(\.isNumber)
                : tail.first == "-" && tail.dropFirst().split(separator: "-").map(\.count) == [4, 2, 2]
                    && tail.dropFirst().allSatisfy { $0.isNumber || $0 == "-" }
            let bare = String(model[..<cut])
            if isDate, models[bare] != nil || corrections[bare] != nil { return bare }
        }
        return nil
    }

    /// The price of a model at a moment: the hand correction first, else the
    /// table's price of that moment. nil when unknown.
    public func pricing(for model: String, at date: Date = Date()) -> Pricing? {
        // A correction of `claude-haiku-4-5` holds for `claude-haiku-4-5-20251001` too.
        if let correction = corrections[model] ?? corrections[PriceRules.undated(model)] { return correction.pricing }
        guard let id = resolve(model) else { return nil }
        return models[id]?.point(at: date)?.pricing
    }

    /// The point of the table that gives a model's price at a moment (not the correction).
    public func point(for model: String, at date: Date = Date()) -> PricePoint? {
        resolve(model).flatMap { models[$0]?.point(at: date) }
    }

    /// The base price of a model (standard mode, no region), nil when unknown.
    /// `longPrompt` picks the tier of models that have one.
    public func price(for model: String, longPrompt: Bool, at date: Date = Date()) -> Price? {
        guard let pricing = pricing(for: model, at: date) else { return nil }
        if longPrompt, let high = pricing.long { return high }
        return pricing.price
    }

    /// The prompt length above which a model's whole response takes its
    /// higher tier; nil when the model has a single price. Asked when totals
    /// are computed, never stored, so a new threshold applies to the past too.
    public func longPromptThreshold(for model: String, at date: Date = Date()) -> Int? {
        guard let pricing = pricing(for: model, at: date), pricing.long != nil else { return nil }
        return pricing.threshold ?? Self.longPromptThreshold
    }

    /// True when a prompt of that length takes the model's higher tier.
    public func isLongPrompt(model: String, promptLength: Int, at date: Date = Date()) -> Bool {
        guard let threshold = longPromptThreshold(for: model, at: date) else { return false }
        return promptLength > threshold
    }

    /// Dollars for tokens of one model at a moment (one response, or a sum of
    /// responses sharing model, mode, geo, tier and 15-minute slot). nil =
    /// unknown price, never 0. `mode`: nil is standard; any other mode needs
    /// its price in the rules ("fast", "flex", "ultrafast"), else unknown.
    public func cost(_ tokens: TokenCounts, model: String, mode: String?, inferenceGeo: String?, longPrompt: Bool,
                     at date: Date = Date()) -> Double? {
        guard let found = effective(model: model, mode: mode, inferenceGeo: inferenceGeo, longPrompt: longPrompt, at: date) else { return nil }
        let price = found.price
        var searches = 0.0
        if tokens.webSearches > 0 {
            guard let each = found.webSearch else { return nil }
            searches = Double(tokens.webSearches) * each
        }
        let perMillion = Double(tokens.input) * price.input
            + Double(tokens.cacheWrite5m) * price.cacheWrite5m
            + Double(tokens.cacheWrite1h) * price.cacheWrite1h
            + Double(tokens.cacheRead) * price.cacheRead
            + Double(tokens.output) * price.output
        return perMillion / 1_000_000 + searches
    }

    /// The price of a response once every rule is applied, and which rules
    /// changed it. `cost` multiplies it by the tokens; `applied` says it.
    private struct Effective {
        var id: String
        var price: Price
        var webSearch: Double?
        var threshold: Int?
        var mode: String?
        var isRegion = false
        var isPeak = false
    }

    private func effective(model: String, mode: String?, inferenceGeo: String?, longPrompt: Bool, at date: Date) -> Effective? {
        guard let id = resolve(model), let pricing = pricing(for: id, at: date) else { return nil }
        let entry = models[id]
        let provider = entry?.provider ?? "anthropic"
        let isLong = longPrompt && pricing.long != nil
        var found = Effective(id: id, price: isLong ? pricing.long! : pricing.price, webSearch: rules.webSearch[provider])
        if isLong { found.threshold = pricing.threshold ?? Self.longPromptThreshold }
        if let mode {
            if let factor = rules.modeFactor(model: id, mode: mode, at: date, long: isLong) {
                found.price = found.price.scaled(by: factor)
                found.mode = mode
            } else if !(mode == "fast" && provider == "anthropic" && !rules.hasMode(model: id, mode: mode)) {
                // A mode without a price: unknown. Claude's speed on a model
                // that has no fast price changes nothing (docs/REGLES.md).
                return nil
            }
        }
        if inferenceGeo == "us", rules.hasRegionSurcharge(model: id, provider: provider, released: entry?.released) {
            found.price = found.price.scaled(by: 1.1)
            found.isRegion = true
        }
        if let peak = rules.peakHours[provider], peak.contains(date) {
            found.price = found.price.scaled(by: peak.factor)
            found.isPeak = true
        }
        return found
    }

    /// The price `cost` uses for the same response, with where it comes from
    /// and its date (ticket 12). nil when the price is unknown.
    public func applied(model: String, mode: String?, inferenceGeo: String?, longPrompt: Bool, at date: Date) -> AppliedPrice? {
        guard let found = effective(model: model, mode: mode, inferenceGeo: inferenceGeo, longPrompt: longPrompt, at: date) else { return nil }
        let source: PriceOrigin
        var since: Date?
        if let correction = corrections[found.id] ?? corrections[PriceRules.undated(found.id)] {
            source = .byHand(made: correction.made)
        } else {
            let point = models[found.id]?.point(at: date)
            since = point?.since
            if let checked = point?.checked {
                source = .publisher(url: checked.url, date: checked.date)
            } else {
                source = .table(name: point?.origin ?? self.source, date: self.date)
            }
        }
        return AppliedPrice(price: found.price, webSearch: found.webSearch, longPromptThreshold: found.threshold, mode: found.mode,
                            isRegion: found.isRegion, isPeak: found.isPeak, source: source, since: since)
    }

    /// The same, with Claude's speed: fast or standard.
    public func cost(_ tokens: TokenCounts, model: String, isFast: Bool, inferenceGeo: String?, longPrompt: Bool,
                     at date: Date = Date()) -> Double? {
        cost(tokens, model: model, mode: isFast ? "fast" : nil, inferenceGeo: inferenceGeo, longPrompt: longPrompt, at: date)
    }

    /// The cost of one response, at the price of its moment; the tier comes from its own tokens.
    public func cost(of response: Response) -> Double? {
        cost(response.tokens, model: response.model, mode: response.mode, inferenceGeo: response.inferenceGeo,
             longPrompt: isLongPrompt(model: response.model, promptLength: response.tokens.promptLength, at: response.timestamp),
             at: response.timestamp)
    }

    /// Ids of `models` that have no price at all (« Prix inconnu »), dated suffixes folded.
    public func unpriced(_ ids: some Sequence<String>) -> [String] {
        Set(ids.filter { resolve($0) == nil }).sorted()
    }
}
