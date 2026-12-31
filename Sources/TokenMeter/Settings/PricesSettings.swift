import TokenMeterKit
import SwiftUI

/// Réglages > Prix (P-014, P-026): the date and source of the price table,
/// the models of this Mac that have no price, and the prices set by hand,
/// each with a way back to the table's price.
struct PricesSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage(PriceUpdater.enabledKey, store: Preferences.defaults) private var updatePrices = true
    @State private var table: PriceTable?
    @State private var status: (lastAttempt: Date?, lastSuccess: Date?, lastRefusal: PriceRefusal?) = (nil, nil, nil)
    @State private var refreshing = false
    @State private var message: String?
    /// The model whose price is being set, nil when the sheet is closed.
    @State private var editing: EditedPrice?

    var body: some View {
        Section {
            LabeledContent("Price Table") {
                Text(table.map(Self.tableText) ?? "")
                    .foregroundStyle(.secondary)
            }
            if let success = status.lastSuccess {
                LabeledContent("Last Update") {
                    Text(Formats.dateAndTime(success)).foregroundStyle(.secondary)
                }
            }
            if let refusal = status.lastRefusal, refusal.date > (status.lastSuccess ?? .distantPast) {
                Label(Self.refusalText(refusal), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
            HStack {
                if let message {
                    Text(message).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Update Now") { Task { await refresh() } }
                    .disabled(!updatePrices || refreshing || model.prices == nil)
                    .help(updatePrices
                          ? String(localized: "Download the price table of models.dev now", comment: "Help")
                          : String(localized: "The update of the prices is off in General", comment: "Help of a disabled button"))
            }
        } header: {
            Text("Price Table")
        } footer: {
            Text("Every response is counted at the price of its own day. A price set by hand comes before the table, for every day.")
        }

        Section {
            let unpriced = model.usage.fullReport.models(.all).filter { $0.totals.unknownPriceResponses > 0 }
            if unpriced.isEmpty {
                Text("Every model of this Mac has a price.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(unpriced) { usage in
                    LabeledContent {
                        Button("Set Price…") { edit(usage.id) }
                    } label: {
                        Text(usage.name)
                        Text(Formats.responses(usage.responses))
                    }
                }
            }
        } header: {
            Text("Models Without a Price")
        } footer: {
            Text("Their responses count in tokens, not in the cost, until they have a price.")
        }

        Section {
            let corrections = (table?.corrections ?? [:]).sorted { $0.key < $1.key }
            if corrections.isEmpty {
                Text("No price set by hand.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(corrections, id: \.key) { id, correction in
                    LabeledContent {
                        HStack {
                            Button("Edit…") { edit(id) }
                            Button("Use Original Price") { Task { await revert(id) } }
                        }
                    } label: {
                        Text(ModelName.display(ModelName.key(id)))
                        Text(Self.priceLine(correction.pricing.price))
                    }
                }
            }
            HStack {
                Spacer()
                Button("Set a Price…") { edit(nil) }
                    .help(String(localized: "Set the price of a model by hand", comment: "Help"))
            }
        } header: {
            Text("Prices Set by Hand")
        }
        .task { await load() }
        // Snapshots open and close the sheet from outside (`AppModel.priceSheetRequest`).
        .onChange(of: model.priceSheetRequest) { _, id in
            if let id { edit(id) } else { editing = nil }
        }
        .sheet(item: $editing) { edited in
            PriceSheet(edited: edited, models: model.usage.fullReport.models(.all), table: table ?? model.engine.priceTable) { pricing, id in
                Task {
                    try? await model.setCorrection(pricing, for: id)
                    await load()
                }
            }
        }
    }

    private func edit(_ id: String?) {
        editing = EditedPrice(model: id ?? model.usage.fullReport.models(.all).first?.id ?? "")
    }

    private func load() async {
        guard let prices = model.prices else {
            table = model.engine.priceTable
            return
        }
        table = await prices.table()
        status = await prices.status()
    }

    private func refresh() async {
        refreshing = true
        message = String(localized: "Updating…", comment: "While the price table downloads")
        let result = await model.refreshPrices()
        message = result.map(Self.resultText)
        await load()
        refreshing = false
    }

    private func revert(_ id: String) async {
        try? await model.removeCorrection(for: id)
        await load()
    }

    /// « 27 déc. 2026, vérifiée sur les pages des éditeurs ».
    static func tableText(_ table: PriceTable) -> String {
        let day = Formats.shortDate(DayKey(table.date))
        switch table.source {
        case "models.dev": return String(localized: "\(day), from models.dev", comment: "Settings > Prices: the table's date and source")
        case "litellm": return String(localized: "\(day), from LiteLLM", comment: "Settings > Prices: the table's date and source")
        default: return String(localized: "\(day), checked on the publishers’ pages", comment: "Settings > Prices: the table shipped with the app")
        }
    }

    /// « 15,00 $ en entrée, 75,00 $ en sortie, par million de tokens ».
    static func priceLine(_ price: Price) -> String {
        String(localized: "\(Formats.pricePerMillion(price.input)) input, \(Formats.pricePerMillion(price.output)) output, per million tokens",
               comment: "A model's price: input and output, in dollars per million tokens")
    }

    static func resultText(_ result: PriceRefresh) -> String {
        switch result {
        case .updated, .unchanged: String(localized: "The prices are up to date.", comment: "After Update Now")
        case .refused: String(localized: "The table received was refused: the prices before stay.", comment: "After Update Now")
        case .failed: String(localized: "Unable to reach models.dev or LiteLLM. The prices before stay.", comment: "After Update Now")
        case .disabled: String(localized: "The update of the prices is off in General.", comment: "After Update Now")
        }
    }

    /// Why a table was refused, as a whole sentence (never the code).
    static func refusalText(_ refusal: PriceRefusal) -> String {
        let day = Formats.shortDate(DayKey(refusal.date))
        let source = refusal.source == "litellm" ? "LiteLLM" : "models.dev"
        switch refusal.reason {
        case .unreadable:
            return String(localized: "On \(day), the table of \(source) was refused: it could not be read. The prices before stay.", comment: "Settings > Prices")
        case .missingProvider(let provider):
            return String(localized: "On \(day), the table of \(source) was refused: it had no price for \(provider). The prices before stay.", comment: "Settings > Prices; the last hole is a company")
        case .invalidPrice(let model):
            return String(localized: "On \(day), the table of \(source) was refused: a price of \(ModelName.display(ModelName.key(model))) was not valid. The prices before stay.", comment: "Settings > Prices")
        case .tooFewModels(let count, let before):
            return String(localized: "On \(day), the table of \(source) was refused: it had \(count) models instead of \(before). The prices before stay.", comment: "Settings > Prices")
        case .priceJump(let model, _):
            return String(localized: "On \(day), the table of \(source) was refused: a price of \(ModelName.display(ModelName.key(model))) changed more than tenfold. The prices before stay.", comment: "Settings > Prices")
        }
    }
}

/// The model whose price the sheet sets.
struct EditedPrice: Identifiable {
    var model: String
    var id: String { model }
}

/// « Corriger le prix »: one short task, in a sheet. The fields start from
/// the price in use; Return saves, Escape cancels.
struct PriceSheet: View {
    let edited: EditedPrice
    let models: [ModelUsage]
    let table: PriceTable
    let save: (Pricing, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var modelID = ""
    @State private var input = 0.0
    @State private var cacheWrite5m = 0.0
    @State private var cacheWrite1h = 0.0
    @State private var cacheRead = 0.0
    @State private var output = 0.0

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Set Price")
                .font(.headline)
            Form {
                Picker("Model", selection: $modelID) {
                    ForEach(models) { usage in Text(usage.name).tag(usage.id) }
                    if !models.contains(where: { $0.id == modelID }) { Text(ModelName.display(modelID)).tag(modelID) }
                }
                field("Input", $input)
                field("Cache Write, 5 Minutes", $cacheWrite5m)
                field("Cache Write, 1 Hour", $cacheWrite1h)
                field("Cache Read", $cacheRead)
                field("Output", $output)
            }
            .formStyle(.columns)
            Text("Dollars per million tokens. The price of long prompts, if the model has one, stays the table’s.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    let price = Price(input: input, cacheWrite5m: cacheWrite5m, cacheWrite1h: cacheWrite1h, cacheRead: cacheRead, output: output)
                    let current = table.pricing(for: modelID)
                    save(Pricing(price: price, long: current?.long, threshold: current?.threshold), modelID)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(modelID.isEmpty || [input, cacheWrite5m, cacheWrite1h, cacheRead, output].contains { $0 < 0 })
            }
        }
        .padding(Space.xl)
        .frame(width: 420)
        .noInitialFocus()
        .onAppear { choose(edited.model) }
        .onChange(of: modelID) { _, id in choose(id) }
    }

    private func field(_ title: LocalizedStringKey, _ value: Binding<Double>) -> some View {
        TextField(title, value: value, format: .number.precision(.fractionLength(0...6)))
            .multilineTextAlignment(.trailing)
    }

    private func choose(_ id: String) {
        if modelID != id { modelID = id }
        let price = table.pricing(for: id)?.price
        input = price?.input ?? 0
        cacheWrite5m = price?.cacheWrite5m ?? 0
        cacheWrite1h = price?.cacheWrite1h ?? 0
        cacheRead = price?.cacheRead ?? 0
        output = price?.output ?? 0
    }
}
