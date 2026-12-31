import Foundation
import Testing
@testable import TokenMeterKit

/// Ticket 10: the provider and the readable name of a model, the lines by
/// provider, and the place its color comes from.
struct ModelCatalogTests {
    private func usage(_ id: String, cost: Double, share: Double? = nil, priced: Bool = true) -> ModelUsage {
        ModelUsage(id: id, name: ModelName.display(id, lang: Langs.enUS),
                   totals: Totals(responses: 1, cost: cost, unknownPriceResponses: priced ? 0 : 1), share: share)
    }

    @Test func providerComesFromTheId() {
        let expected: [(String, ModelProvider)] = [
            ("claude-opus-5-5", .anthropic), ("anthropic/claude-opus-5-5", .anthropic), ("us.anthropic.claude-haiku-4-5", .anthropic),
            ("gpt-5.1-codex", .openai), ("o3", .openai), ("o4-mini", .openai), ("codex-auto-review", .openai), ("chatgpt-4o-latest", .openai),
            ("gemini-3.1-pro-preview", .google), ("grok-code-fast-1", .xai), ("deepseek-v3.2", .deepseek), ("devstral-latest", .mistral),
            ("qwen3-vl-32b-instruct", .alibaba), ("kimi-k2.5", .moonshot), ("glm-5-2", .zai),
            ("demo-model-1", .other), ("opus", .other), ("", .other), (ModelName.unknown, .other),
        ]
        for (id, provider) in expected { #expect(ModelProvider(model: id) == provider, "\(id)") }
        #expect(ModelProvider.other.name(lang: Langs.fr) == "Autres fournisseurs")
        #expect(ModelProvider.other.name(lang: Langs.enUS) == "Other Providers")
    }

    @Test func namesOfTheOtherModelsRead() {
        let expected = [
            "gpt-5.1-codex-mini": "GPT-5.1 Codex Mini", "gpt-5.6-luna": "GPT-5.6 Luna", "gpt-4o": "GPT-4o", "o4-mini": "o4-mini",
            "codex-auto-review": "Codex Auto Review", "gemini-3.1-pro-preview": "Gemini 3.1 Pro Preview", "grok-code-fast-1": "Grok Code Fast 1",
            "grok-4.20-0309": "Grok 4.20 0309", "deepseek-v3.2": "DeepSeek V3.2", "deepseek-r1": "DeepSeek R1", "kimi-k2.5": "Kimi K2.5",
            "glm-5-2": "GLM-5.2", "mistral-medium-3-5": "Mistral Medium 3.5", "qwen3-vl-32b-instruct": "Qwen3 VL 32B Instruct",
            "openai/gpt-5-mini": "GPT-5 Mini", "anthropic/claude-opus-5-5": "Opus 5.5",
            // A dated version, and the ids of Amazon Bedrock.
            "gpt-5-2025-08-07": "GPT-5 2025-08-07", "gpt-4o-2024-08-06": "GPT-4o 2024-08-06",
            "gemini-2.5-flash-preview-05-20": "Gemini 2.5 Flash Preview 05-20",
            "us.anthropic.claude-haiku-4-5-20251001-v1:0": "Haiku 4.5",
            // Not known: as it is.
            "demo-model-1": "demo-model-1", "acme/thing-2": "acme/thing-2",
        ]
        for (id, name) in expected { #expect(ModelName.display(id, lang: Langs.enUS) == name, "\(id)") }
    }

    @Test func linesAreGroupedByProvider() {
        let models = [usage("gpt-5", cost: 30, share: 0.3), usage("claude-opus-5-5", cost: 25, share: 0.25),
                      usage("claude-haiku-5-5", cost: 45, share: 0.45), usage("demo-model-1", cost: 0, priced: false)]
        let groups = ModelGroup.groups(models)
        #expect(groups.map(\.provider) == [.anthropic, .openai, .other])
        // The order given is kept inside a group: the headers' sort.
        #expect(groups[0].models.map(\.id) == ["claude-opus-5-5", "claude-haiku-5-5"])
        #expect(groups[0].totals.cost == 70)
        #expect(abs((groups[0].share ?? 0) - 0.7) < 1e-9)
        #expect(groups[2].share == nil)
        #expect(groups.flatMap(\.models).count == models.count)
    }

    /// Unknown models stay last even when they cost the most.
    @Test func otherProvidersComeLast() {
        let groups = ModelGroup.groups([usage("demo-model-1", cost: 90), usage("gpt-5", cost: 1)])
        #expect(groups.map(\.provider) == [.openai, .other])
    }

    /// A model priced only in part has no share of its own, but its known cost is in its provider's.
    @Test func aModelPricedInPartCountsInItsProvidersShare() {
        let groups = ModelGroup.groups([usage("claude-opus-5-5", cost: 90, share: 0.9), usage("gpt-5", cost: 1, share: 0.01),
                                        usage("gpt-5.6-luna", cost: 9, priced: false)])
        #expect(groups.map(\.provider) == [.anthropic, .openai])
        #expect(abs((groups[1].share ?? 0) - 0.1) < 1e-9)
        #expect(abs(groups.compactMap(\.share).reduce(0, +) - 1) < 1e-9)
    }

    /// P-024: from day to day, a model keeps its place, whatever the costs become.
    @Test func aModelKeepsItsPlace() {
        var seen = SeenModels()
        let first = seen.extend(with: [usage("claude-opus-5-5", cost: 50), usage("gpt-5", cost: 20), usage("claude-haiku-5-5", cost: 5)])
        #expect(first)
        let monday = seen.places
        #expect(monday == ["claude-opus-5-5": 0, "gpt-5": 1, "claude-haiku-5-5": 2])
        // The next day Haiku costs the most, a new model arrives in front, GPT-5 is out of the period.
        let second = seen.extend(with: [usage("claude-sonnet-5-6", cost: 99), usage("claude-haiku-5-5", cost: 80), usage("claude-opus-5-5", cost: 50)])
        #expect(second)
        let tuesday = seen.places
        for (id, place) in monday { #expect(tuesday[id] == place, "\(id)") }
        #expect(tuesday["claude-sonnet-5-6"] == 3)
        // The next launch: the list the app kept.
        var again = SeenModels(ids: seen.ids)
        let changed = again.extend(with: [usage("gpt-5", cost: 1)])
        #expect(!changed)
        #expect(again == seen)
        #expect(again.places == tuesday)
    }

    /// Fifteen models of several providers: never two at the same place.
    @Test func placesNeverMeet() {
        var seen = SeenModels()
        seen.extend(with: (0..<15).map { usage(["claude-a\($0)", "gpt-\($0)", "gemini-\($0)"][$0 % 3], cost: 1) } + [usage(ModelName.unknown, cost: 1)])
        #expect(Set(seen.places.values) == Set(0..<15))
        // A response with no model name has no color of its own.
        #expect(seen.places[ModelName.unknown] == nil)
    }
}
