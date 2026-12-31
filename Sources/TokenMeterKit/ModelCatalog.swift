import Foundation

/// The publisher of a model, told from its id alone (ticket 10): the Models
/// page groups its lines by provider, and the colors follow it. A model used
/// through another service (`anthropic/claude-opus-5-5`, `us.anthropic.claude-…`)
/// keeps its publisher.
public enum ModelProvider: String, Sendable, CaseIterable {
    case anthropic, openai, google, xai, deepseek, mistral, alibaba, moonshot, zai, meta, minimax
    /// A model whose publisher is not known, or whose log names no model.
    case other

    public init(model key: String) {
        let id = ModelName.bare(key).lowercased()
        self = Self.prefixes.first { id.hasPrefix($0.prefix) }?.provider ?? (Self.isOpenAIReasoning(id) ? .openai : .other)
    }

    /// A proper name, the same in every language, except for `other`.
    public func name(lang: Lang = .current) -> String {
        switch self {
        case .anthropic: "Anthropic"
        case .openai: "OpenAI"
        case .google: "Google"
        case .xai: "xAI"
        case .deepseek: "DeepSeek"
        case .mistral: "Mistral AI"
        case .alibaba: "Alibaba"
        case .moonshot: "Moonshot AI"
        case .zai: "Z.ai"
        case .meta: "Meta"
        case .minimax: "MiniMax"
        case .other: lang.text("Other Providers", comment: "Models page: the models whose publisher is not known")
        }
    }

    private static let prefixes: [(prefix: String, provider: ModelProvider)] = [
        ("claude", .anthropic),
        ("gpt", .openai), ("chatgpt", .openai), ("codex", .openai),
        ("gemini", .google), ("gemma", .google),
        ("grok", .xai),
        ("deepseek", .deepseek),
        ("mistral", .mistral), ("codestral", .mistral), ("devstral", .mistral), ("ministral", .mistral),
        ("magistral", .mistral), ("open-mistral", .mistral), ("open-mixtral", .mistral),
        ("qwen", .alibaba), ("qwq", .alibaba),
        ("kimi", .moonshot), ("moonshot", .moonshot),
        ("glm", .zai),
        ("llama", .meta),
        ("minimax", .minimax),
    ]

    /// "o3", "o4-mini": an o, then a digit.
    private static func isOpenAIReasoning(_ id: String) -> Bool {
        id.first == "o" && (id.dropFirst().first.map { ("0"..."9").contains($0) } ?? false)
    }
}

/// The models of one provider, on the Models page.
public struct ModelGroup: Sendable, Equatable, Identifiable {
    public var id: String { provider.rawValue }
    public var provider: ModelProvider
    /// In the order they were given.
    public var models: [ModelUsage]
    public var totals: Totals
    /// Share of the known cost of every group (0 to 1), a model priced only in
    /// part included, as in `totals`; nil when the group has no known cost.
    public var share: Double?

    /// The lines by provider: the provider that cost the most first (then the
    /// most tokens), `other` last. Inside a group, the order given is kept, so
    /// a sort by any column sorts each group.
    public static func groups(_ models: [ModelUsage]) -> [ModelGroup] {
        let known = models.reduce(0) { $0 + $1.cost }
        return Dictionary(grouping: models) { ModelProvider(model: $0.id) }
            .map { provider, models in
                let totals = models.reduce(into: Totals()) { $0.add($1.totals) }
                return ModelGroup(provider: provider, models: models, totals: totals,
                                  share: totals.cost > 0 ? totals.cost / known : nil)
            }
            .sorted { a, b in
                if (a.provider == .other) != (b.provider == .other) { return b.provider == .other }
                if a.totals.cost != b.totals.cost { return a.totals.cost > b.totals.cost }
                if a.totals.tokens.total != b.totals.tokens.total { return a.totals.tokens.total > b.totals.tokens.total }
                return a.provider.rawValue < b.provider.rawValue
            }
    }
}

/// The models this Mac has seen, in the order they were first seen. A model's
/// color comes from its place here, and a place never changes: a new model
/// takes the next one, whatever it costs. The app keeps the list in its
/// preferences (ticket 10: the same color on every page and from day to day).
public struct SeenModels: Sendable, Equatable {
    public private(set) var ids: [String]

    public init(ids: [String] = []) {
        self.ids = []
        for id in ids where !self.ids.contains(id) { self.ids.append(id) }
    }

    /// Adds the models not seen yet, in the order given (the most expensive
    /// first, the first time). True when the list changed.
    @discardableResult
    public mutating func extend(with models: [ModelUsage]) -> Bool {
        let new = models.map(\.id).filter { $0 != ModelName.unknown && !ids.contains($0) }
        ids += new
        return !new.isEmpty
    }

    /// The place of every model (0 is the first seen).
    public var places: [String: Int] {
        Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
    }
}
