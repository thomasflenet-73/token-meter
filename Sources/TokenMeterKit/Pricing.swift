import Foundation

/// Dollars per million tokens (glossary: « Prix »).
public struct Price: Sendable, Equatable {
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
}

/// The price of every model, and what a response costs (S-002). Prices
/// verified 2026-12-01 (docs/REGLES.md). A cost is never stored: it is
/// computed from raw tokens when asked.
public struct PriceTable: Sendable {
    public static let longPromptThreshold = 100_000
    public static let webSearchPrice = 0.01

    private let prices: [String: Price]
    private let longPrices: [String: Price]
    /// The threshold of each model that has a higher tier, when it is not `longPromptThreshold`.
    private let longPromptThresholds: [String: Int]
    private let fastModels: Set<String>
    private let noGeoSurchargeModels: Set<String>

    public init(prices: [String: Price], longPrices: [String: Price] = [:], longPromptThresholds: [String: Int] = [:],
                fastModels: Set<String> = [], noGeoSurchargeModels: Set<String> = []) {
        self.prices = prices
        self.longPrices = longPrices
        self.longPromptThresholds = longPromptThresholds
        self.fastModels = fastModels
        self.noGeoSurchargeModels = noGeoSurchargeModels
    }

    public static let standard = PriceTable(
        prices: [
            "claude-opus-5-5": Price(input: 4, cacheWrite5m: 5, cacheWrite1h: 8, cacheRead: 0.20, output: 20),
            "claude-opus-5": Price(input: 5, cacheWrite5m: 6.25, cacheWrite1h: 10, cacheRead: 0.50, output: 25),
            "claude-opus-4-8": Price(input: 5, cacheWrite5m: 6.25, cacheWrite1h: 10, cacheRead: 0.50, output: 25),
            "claude-fable-5-2": Price(input: 8, cacheWrite5m: 10, cacheWrite1h: 16, cacheRead: 0.20, output: 40),
            "claude-fable-5-1": Price(input: 10, cacheWrite5m: 12.5, cacheWrite1h: 20, cacheRead: 0.25, output: 50),
            "claude-fable-5": Price(input: 10, cacheWrite5m: 12.5, cacheWrite1h: 20, cacheRead: 1, output: 50),
            "claude-sonnet-5-5": Price(input: 2, cacheWrite5m: 2.5, cacheWrite1h: 4, cacheRead: 0.10, output: 10),
            "claude-sonnet-5": Price(input: 2, cacheWrite5m: 2.5, cacheWrite1h: 4, cacheRead: 0.20, output: 10),
            "claude-haiku-5-5": Price(input: 0.10, cacheWrite5m: 0.125, cacheWrite1h: 0.20, cacheRead: 0.01, output: 0.50),
            "claude-haiku-4-5": Price(input: 1, cacheWrite5m: 1.25, cacheWrite1h: 2, cacheRead: 0.10, output: 5),
        ],
        longPrices: [
            "claude-haiku-5-5": Price(input: 0.50, cacheWrite5m: 0.625, cacheWrite1h: 1, cacheRead: 0.05, output: 2.50),
        ],
        fastModels: ["claude-opus-5-5", "claude-opus-5", "claude-fable-5-2"],
        noGeoSurchargeModels: ["claude-haiku-4-5"])

    /// The model id as the table knows it: as is, else without a trailing
    /// `-YYYYMMDD`. nil when the table has neither. (`claude-haiku-4-5-20251001`
    /// is found as `claude-haiku-4-5`.)
    func resolve(_ model: String) -> String? {
        if prices[model] != nil { return model }
        let parts = model.split(separator: "-", omittingEmptySubsequences: false)
        if let last = parts.last, last.count == 8, last.allSatisfy({ $0 >= "0" && $0 <= "9" }) {
            let bare = parts.dropLast().joined(separator: "-")
            if prices[bare] != nil { return bare }
        }
        return nil
    }

    /// The base price of a model (no fast mode, no geo), nil when unknown.
    /// `longPrompt` picks the tier of models that have one.
    public func price(for model: String, longPrompt: Bool) -> Price? {
        guard let id = resolve(model) else { return nil }
        if longPrompt, let high = longPrices[id] { return high }
        return prices[id]
    }

    /// Dollars for tokens of one model (one response, or a sum of responses
    /// sharing model, speed, geo and tier). nil = unknown price, never 0.
    public func cost(_ tokens: TokenCounts, model: String, isFast: Bool, inferenceGeo: String?, longPrompt: Bool) -> Double? {
        guard let id = resolve(model), var price = price(for: model, longPrompt: longPrompt) else { return nil }
        if isFast, fastModels.contains(id) { price = price.scaled(by: 2) }
        if inferenceGeo == "us", !noGeoSurchargeModels.contains(id) { price = price.scaled(by: 1.1) }
        let perMillion = Double(tokens.input) * price.input
            + Double(tokens.cacheWrite5m) * price.cacheWrite5m
            + Double(tokens.cacheWrite1h) * price.cacheWrite1h
            + Double(tokens.cacheRead) * price.cacheRead
            + Double(tokens.output) * price.output
        return perMillion / 1_000_000 + Double(tokens.webSearches) * Self.webSearchPrice
    }

    /// Dollars for tokens in a service mode: nil (standard) and "fast" are
    /// known; any other mode has no price yet, so the cost is unknown, never
    /// a guess (ticket 05 adds Codex's modes).
    public func cost(_ tokens: TokenCounts, model: String, mode: String?, inferenceGeo: String?, longPrompt: Bool) -> Double? {
        switch mode {
        case nil: cost(tokens, model: model, isFast: false, inferenceGeo: inferenceGeo, longPrompt: longPrompt)
        case "fast": cost(tokens, model: model, isFast: true, inferenceGeo: inferenceGeo, longPrompt: longPrompt)
        default: nil
        }
    }

    /// The prompt length above which a model's whole response takes its
    /// higher tier; nil when the model has a single price. Asked when totals
    /// are computed, never stored, so a new threshold applies to the past too.
    public func longPromptThreshold(for model: String) -> Int? {
        guard let id = resolve(model), longPrices[id] != nil else { return nil }
        return longPromptThresholds[id] ?? Self.longPromptThreshold
    }

    /// True when a prompt of that length takes the model's higher tier.
    public func isLongPrompt(model: String, promptLength: Int) -> Bool {
        guard let threshold = longPromptThreshold(for: model) else { return false }
        return promptLength > threshold
    }

    /// The cost of one response; the tier comes from its own tokens.
    public func cost(of response: Response) -> Double? {
        cost(response.tokens, model: response.model, mode: response.mode, inferenceGeo: response.inferenceGeo,
             longPrompt: isLongPrompt(model: response.model, promptLength: response.tokens.promptLength))
    }
}
