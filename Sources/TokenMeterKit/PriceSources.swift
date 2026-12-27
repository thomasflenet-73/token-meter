import Foundation

/// What one source says about one model, in our terms.
public struct SourceModel: Sendable, Equatable {
    public var provider: String
    public var released: String?
    public var pricing: Pricing
}

public struct PriceSourceError: Error, Equatable {
    public var reason: String
}

/// Reads the tables Token Meter knows (models.dev, LiteLLM, the official
/// prices of `tools/official-prices.py`) and adds what they do not say:
/// - Anthropic: a 5-minute cache write at 1.25x the input, a 1-hour one at
///   2x the input, when the source does not give them (models.dev gives only
///   the 5-minute one);
/// - every other provider: a cache write at the input price when the source
///   has none (the write is billed as input), and a cache read at the input
///   price when the model has no cache price;
/// - modes, region surcharge, web searches and DeepSeek's hours (`rules`).
/// The bundled table and the daily refresh go through the same code.
public enum PriceSources {
    /// The providers whose models Token Meter prices, as models.dev names them.
    public static let providers = ["anthropic", "openai", "google", "deepseek", "xai", "mistral", "moonshotai", "zai", "alibaba"]
    /// LiteLLM's name of each.
    static let liteLLMProviders = ["anthropic": "anthropic", "openai": "openai", "gemini": "google", "deepseek": "deepseek",
                                   "xai": "xai", "mistral": "mistral", "moonshot": "moonshotai", "zai": "zai", "dashscope": "alibaba"]
    public static let modelsDevURL = URL(string: "https://models.dev/api.json")!
    public static let liteLLMURL = URL(string: "https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json")!

    // MARK: models.dev

    public static func modelsDev(_ data: Data) throws -> [String: SourceModel] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PriceSourceError(reason: "not JSON")
        }
        return modelsDev(root)
    }

    static func modelsDev(_ root: [String: Any]) -> [String: SourceModel] {
        var out: [String: SourceModel] = [:]
        for provider in providers {
            guard let models = (root[provider] as? [String: Any])?["models"] as? [String: Any] else { continue }
            for (id, raw) in models {
                guard let model = raw as? [String: Any], let cost = model["cost"] as? [String: Any],
                      let pricing = modelsDevPricing(cost, provider: provider), out[id] == nil else { continue }
                out[id] = SourceModel(provider: provider, released: model["release_date"] as? String, pricing: pricing)
            }
        }
        return out
    }

    private static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return n.doubleValue
    }

    private static func modelsDevPricing(_ cost: [String: Any], provider: String) -> Pricing? {
        guard let price = price(input: number(cost["input"]), output: number(cost["output"]), read: number(cost["cache_read"]),
                                write5m: number(cost["cache_write"]), write1h: nil, provider: provider) else { return nil }
        // The long-prompt tier: `tiers` (context size), else the older `context_over_200k`.
        if let tiers = cost["tiers"] as? [[String: Any]] {
            let context = tiers.compactMap { tier -> (Int, [String: Any])? in
                guard let kind = tier["tier"] as? [String: Any], kind["type"] as? String == "context",
                      let size = number(kind["size"]) else { return nil }
                return (Int(size), tier)
            }.sorted { $0.0 < $1.0 }
            if let (size, tier) = context.first,
               let long = Self.price(input: number(tier["input"]), output: number(tier["output"]), read: number(tier["cache_read"]),
                                     write5m: number(tier["cache_write"]), write1h: nil, provider: provider) {
                return Pricing(price: price, long: long, threshold: size)
            }
        }
        if let over = cost["context_over_200k"] as? [String: Any],
           let long = Self.price(input: number(over["input"]), output: number(over["output"]), read: number(over["cache_read"]),
                                 write5m: number(over["cache_write"]), write1h: nil, provider: provider) {
            return Pricing(price: price, long: long, threshold: 200_000)
        }
        return Pricing(price: price)
    }

    /// Our price from a source's numbers, with the missing cache prices filled in.
    static func price(input: Double?, output: Double?, read: Double?, write5m: Double?, write1h: Double?, provider: String) -> Price? {
        guard let input, let output else { return nil }
        let anthropic = provider == "anthropic"
        let w5 = write5m ?? (anthropic ? input * 1.25 : input)
        let w1 = write1h ?? (anthropic ? input * 2 : w5)
        return Price(input: input, cacheWrite5m: w5, cacheWrite1h: w1, cacheRead: read ?? input, output: output)
    }

    // MARK: LiteLLM

    public static func liteLLM(_ data: Data) throws -> [String: SourceModel] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PriceSourceError(reason: "not JSON")
        }
        return liteLLM(root)
    }

    /// LiteLLM's entries of our providers, in dollars per million. Its keys
    /// may start with the provider (`gemini/…`): the model id is what follows.
    static func liteLLM(_ root: [String: Any]) -> [String: SourceModel] {
        var out: [String: SourceModel] = [:]
        for key in root.keys.sorted() {
            guard let entry = root[key] as? [String: Any], let mode = entry["mode"] as? String, mode == "chat" || mode == "responses",
                  let provider = (entry["litellm_provider"] as? String).flatMap({ liteLLMProviders[$0] }) else { continue }
            let id = key.split(separator: "/", maxSplits: 1).last.map(String.init) ?? key
            guard out[id] == nil else { continue }
            func m(_ name: String) -> Double? { number(entry[name]).map(perMillion) }
            guard let price = price(input: m("input_cost_per_token"), output: m("output_cost_per_token"),
                                    read: m("cache_read_input_token_cost"), write5m: m("cache_creation_input_token_cost"),
                                    write1h: m("cache_creation_input_token_cost_above_1hr") ?? m("cache_creation_input_token_cost_above_12hr"),
                                    provider: provider) else { continue }
            // The long tier: `…_above_<N>k_tokens`, the smallest N.
            var pricing = Pricing(price: price)
            let sizes = entry.keys.compactMap { name -> Int? in
                guard name.hasPrefix("input_cost_per_token_above_"), name.hasSuffix("k_tokens") else { return nil }
                return Int(name.dropFirst("input_cost_per_token_above_".count).dropLast("k_tokens".count))
            }.sorted()
            if let k = sizes.first {
                let tail = "_above_\(k)k_tokens"
                if let long = Self.price(input: m("input_cost_per_token" + tail), output: m("output_cost_per_token" + tail),
                                         read: m("cache_read_input_token_cost" + tail), write5m: m("cache_creation_input_token_cost" + tail),
                                         write1h: m("cache_creation_input_token_cost_above_1hr" + tail) ?? m("cache_creation_input_token_cost_above_12hr" + tail),
                                         provider: provider) {
                    pricing = Pricing(price: price, long: long, threshold: k * 1000)
                }
            }
            out[id] = SourceModel(provider: provider, released: nil, pricing: pricing)
        }
        return out
    }

    /// Per token to per million, without the noise of binary fractions (3e-06 → 3).
    private static func perMillion(_ perToken: Double) -> Double {
        (perToken * 1e12).rounded() / 1e6
    }

    // MARK: The official prices and our rules

    struct Official {
        var models: [String: (pricing: Pricing?, provider: String, check: PriceCheck)] = [:]
        var rules = PriceRules()
    }

    private static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        return formatter.date(from: text)
    }

    /// `tools/prices/official.json`: prices confirmed on the publishers' pages, with modes and region.
    static func official(_ root: [String: Any], fill sources: [String: SourceModel]) -> Official {
        var out = Official()
        let models = root["models"] as? [String: Any] ?? [:]
        for (id, raw) in models {
            guard let entry = raw as? [String: Any], let provider = entry["provider"] as? String,
                  let url = entry["url"] as? String, let day = entry["date"] as? String else { continue }
            let known = sources[id]?.pricing
            func read(_ dict: Any?, fallback: Price?) -> Price? {
                guard let d = dict as? [String: Any] else { return nil }
                guard let base = price(input: number(d["input"]), output: number(d["output"]), read: number(d["cacheRead"]),
                                       write5m: number(d["cacheWrite5m"]) ?? fallback?.cacheWrite5m,
                                       write1h: number(d["cacheWrite1h"]) ?? fallback?.cacheWrite1h, provider: provider) else { return nil }
                return base
            }
            var pricing: Pricing?
            if let price = read(entry["price"], fallback: known?.price) {
                if let long = read(entry["long"], fallback: known?.long) {
                    pricing = Pricing(price: price, long: long, threshold: (number(entry["threshold"]).map(Int.init)) ?? known?.threshold)
                } else {
                    pricing = Pricing(price: price, long: known?.long, threshold: known?.threshold)
                }
            }
            out.models[id] = (pricing, provider, PriceCheck(url: url, date: day))
            if let region = entry["region"] as? Bool { out.rules.region[id] = region }
            if let modes = entry["modes"] as? [String: Any] {
                for (mode, rawSteps) in modes {
                    let steps = (rawSteps as? [[String: Any]] ?? []).compactMap { step -> ModeStep? in
                        guard let factor = number(step["factor"]) else { return nil }
                        return ModeStep(since: (step["since"] as? String).flatMap(date), factor: factor, long: step["long"] as? Bool ?? false)
                    }.sorted { ($0.since ?? .distantPast) < ($1.since ?? .distantPast) }
                    if !steps.isEmpty { out.rules.modes[id, default: [:]][mode] = steps }
                }
            }
        }
        if let searches = root["webSearch"] as? [String: Any] {
            for (provider, raw) in searches {
                if let price = number((raw as? [String: Any])?["price"]) { out.rules.webSearch[provider] = price }
            }
        }
        if let region = root["regionOpenAI"] as? [String: Any], let since = region["releasedOnOrAfter"] as? String {
            out.rules.regionSince["openai"] = since
        }
        // Read on https://api-docs.deepseek.com/quick_start/pricing on 2026-12-27: the
        // off-peak price is half the peak one; peak is 01:00-04:00 and 06:00-10:00 UTC,
        // Monday to Friday. models.dev gives the off-peak price. Chinese public
        // holidays are off-peak too: not known here, they count as peak.
        out.rules.peakHours["deepseek"] = PeakHours(windows: [(60, 240), (360, 600)], factor: 2, weekdays: [2, 3, 4, 5, 6])
        return out
    }

    // MARK: The bundled table

    /// What the bundled table says, model by model, source by source: the
    /// snapshots `PriceUpdater` merges when a new version of the app brings a newer table.
    struct Bundle {
        var built: Date
        var modelsDev: [String: SourceModel]
        var liteLLM: [String: SourceModel]
        var official: Official
    }

    static func bundle(json: String = BundledPrices.json, built: String = BundledPrices.built) -> Bundle {
        guard let data = json.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            preconditionFailure("BundledPrices.json is not JSON: run tools/make-prices.py")
        }
        let md = modelsDev(root["modelsDev"] as? [String: Any] ?? [:])
        let ll = liteLLM(root["liteLLM"] as? [String: Any] ?? [:])
        var all = ll
        all.merge(md) { _, new in new }
        let official = Self.official(root["official"] as? [String: Any] ?? [:], fill: all)
        return Bundle(built: day(built), modelsDev: md, liteLLM: ll, official: official)
    }

    /// Noon UTC of a yyyy-MM-dd day: the same calendar day in every time zone
    /// people live in. A full moment (`2026-12-27T10:12:00Z`) counts by its day too.
    static func day(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text.prefix(10) + "T12:00:00Z") ?? Date(timeIntervalSince1970: 0)
    }

    /// The table the app ships with: models.dev, then LiteLLM for what
    /// models.dev no longer has, then the official prices over both. Every
    /// price is undated: it covers every day, until a refresh says otherwise.
    public static func bundled() -> PriceTable {
        let bundle = bundle()
        var models: [String: ModelPrices] = [:]
        for (source, snapshot) in [("litellm", bundle.liteLLM), ("models.dev", bundle.modelsDev)] {
            for (id, model) in snapshot {
                if models[id] == nil {
                    models[id] = ModelPrices(provider: model.provider, released: model.released,
                                             points: [PricePoint(since: nil, pricing: model.pricing, origin: source, checked: nil)], seen: [:])
                } else if source == "models.dev" {
                    models[id]!.points = [PricePoint(since: nil, pricing: model.pricing, origin: source, checked: nil)]
                    models[id]!.released = model.released ?? models[id]!.released
                }
                models[id]!.seen[source] = model.pricing
            }
        }
        for (id, official) in bundle.official.models {
            guard let pricing = official.pricing else { continue }
            let point = PricePoint(since: nil, pricing: pricing, origin: "official", checked: official.check)
            if models[id] == nil {
                models[id] = ModelPrices(provider: official.provider, released: nil, points: [point], seen: [:])
            } else {
                models[id]!.points = [point]
            }
        }
        // models.dev also lists dated ids (`claude-haiku-4-5-20251001`): the
        // official price of the undated model is theirs too.
        for id in models.keys where bundle.official.models[id] == nil {
            let bare = PriceRules.undated(id)
            guard bare != id, let official = bundle.official.models[bare], let pricing = official.pricing else { continue }
            models[id]!.points = [PricePoint(since: nil, pricing: pricing, origin: "official", checked: official.check)]
        }
        for id in models.keys { models[id]!.seen["bundled"] = models[id]!.points[0].pricing }
        return PriceTable(models: models, rules: bundle.official.rules, date: bundle.built, source: "bundled")
    }

    /// The bundled table as one snapshot (the prices it gives, official ones first), for `PriceUpdater`.
    static func bundledSnapshot() -> [String: SourceModel] {
        let table = bundled()
        return table.models.mapValues {
            SourceModel(provider: $0.provider, released: $0.released, pricing: $0.points[0].pricing)
        }
    }
}
