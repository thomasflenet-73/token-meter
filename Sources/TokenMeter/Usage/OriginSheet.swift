import TokenMeterKit
import SwiftUI

/// « D'où vient ce chiffre ? » (P-025, ticket 12): the amount clicked, what
/// was set aside, the most expensive responses with their tokens and prices,
/// and every price applied with its source and date. The figures come from
/// `AmountOrigin`; its lists add up to the amount, to the cent. A response is
/// named by its date, project, model and session, never by its words.
struct OriginSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let scope: AmountScope
    /// Snapshots only: made-up figures instead of the engine's.
    var sample: AmountOrigin?
    @State private var origin: AmountOrigin?
    @State private var failed = false
    /// Shown only when the reading takes longer than half a second.
    @State private var isSlow = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .gridProbe("header", area: "origin")
                .padding(Space.margin)
            Divider()
            content
            Divider()
            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, Space.margin)
            .padding(.vertical, Space.md)
        }
        .frame(width: 760)
        .gridArea("origin")
        .noInitialFocus()
        // The pages were counted again: so is the panel, which keeps what it shows meanwhile.
        .task(id: model.usage.loadedAt) { await load() }
    }

    private func load() async {
        if let sample { origin = sample; return }
        let slow = Task {
            try? await Task.sleep(for: .seconds(0.5))
            if !Task.isCancelled { isSlow = true }
        }
        defer { slow.cancel(); isSlow = false }
        do {
            // The engine keeps the failure for Help > Report a Problem.
            origin = try await model.engine.origin(of: model.usage.current(scope))
            failed = false
        } catch {
            if !(error is CancellationError) { failed = true }
        }
    }

    // MARK: The amount

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(OriginText.title())
                .font(TextStyle.cardTitle)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(value)
                    .font(TextStyle.pageValue)
                    .monospacedDigit()
                Text(OriginText.span(model.usage.current(scope)))
                    .font(TextStyle.pageCaption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            let filters = filters
            if !filters.isEmpty {
                Text(filters.joined(separator: Formats.separator))
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            if let origin, origin.totals.responses > 0 {
                Text(UsageText.detail(origin.totals))
                    .font(TextStyle.note)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                if scope.isAverage {
                    Text(OriginText.average(origin))
                        .font(TextStyle.note)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The amount clicked, as its page writes it.
    private var value: String {
        if unread != nil { return AgentText.unknown() }
        guard let origin else { return " " }
        if scope.isAverage, let average = origin.average, origin.totals.cost > 0 { return Formats.dollars(average) }
        return AgentText.cost(origin.totals)
    }

    private var filters: [String] {
        var out = OriginText.filters(scope)
        // The name as the pages show it: a number in discreet mode.
        switch scope.project {
        case .any: break
        case .unknown: out.append(model.usage.fullReport.named(nil).name)
        case let .path(path): out.append(model.usage.fullReport.named(path).name)
        }
        return out
    }

    /// The agent whose sessions have no reading at all (« Inconnu »).
    private var unread: AgentUsage? {
        guard let agent = scope.agent, sample == nil else { return nil }
        return model.usage.agentLines.first { $0.id == agent && $0.figuresUnknown }
    }

    // MARK: What it is made of

    @ViewBuilder private var content: some View {
        if let unread {
            message(AgentText.unknownHelp(unread), symbol: "questionmark.circle")
        } else if let origin {
            if origin.totals.responses == 0 {
                message(String(localized: "No response in this amount.", comment: "The panel that explains an amount, when nothing was counted"),
                        symbol: "tray")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.xxl) {
                        if failed { failure }
                        notes(origin)
                            .gridProbe("notes", area: "origin-list")
                        OriginResponses(origin: origin)
                            .gridProbe("responses", area: "origin-list")
                        if !origin.lines.isEmpty {
                            OriginPrices(origin: origin)
                                .gridProbe("prices", area: "origin-list")
                        }
                    }
                    .padding(Space.margin)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Its own area: it scrolls under the header.
                    .gridArea("origin-list")
                }
                .fitsContent(max: 440)
            }
        } else if failed {
            failure
                .padding(Space.margin)
                .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
        } else {
            ProgressView()
                .controlSize(.small)
                .opacity(isSlow ? 1 : 0)
                .frame(maxWidth: .infinity, minHeight: 240)
                .accessibilityLabel(String(localized: "Finding the responses of this amount", comment: "Read by VoiceOver while the panel loads"))
        }
    }

    private var failure: some View {
        Label("Unable to read the responses of this amount. Close this panel and click the amount again.", systemImage: "exclamationmark.triangle")
            .fixedSize(horizontal: false, vertical: true)
    }

    private func message(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(Space.margin)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
    }

    /// What was set aside, and what the agent says: the duplicates and the
    /// unknown prices always have their line, even with nothing to report.
    private func notes(_ origin: AmountOrigin) -> some View {
        VStack(alignment: .leading, spacing: Space.md) {
            OriginNote(text: OriginText.duplicates(origin), symbol: "square.on.square")
            OriginNote(text: OriginText.unpriced(origin),
                       detail: origin.unpriced.isEmpty ? nil : OriginText.unpricedModels(origin), symbol: "questionmark.circle")
            if let imported = OriginText.imported(origin) {
                OriginNote(text: imported, symbol: "square.and.arrow.down")
            }
            ForEach(origin.reported) { cost in
                OriginNote(text: OriginText.reported(cost), detail: OriginText.reportedUnknown(cost), symbol: "terminal")
            }
        }
    }
}

/// One line of what was set aside.
private struct OriginNote: View {
    let text: String
    var detail: String?
    let symbol: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: Space.xl)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(text)
                if let detail { Text(detail).font(TextStyle.fine).foregroundStyle(.secondary) }
            }
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The widths of the columns of figures, the same in both lists.
private enum OriginColumn {
    static let tokens: CGFloat = 80
    static let cost: CGFloat = 92
}

/// The ten most expensive responses, the others together, and the total.
private struct OriginResponses: View {
    @Environment(AppModel.self) private var model
    let origin: AmountOrigin

    var body: some View {
        let cents = origin.topCents
        let others = origin.others
        VStack(alignment: .leading, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Most Expensive Responses", comment: "A list of the panel that explains an amount")
                    .font(TextStyle.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                Text("Tokens of each kind, with the price of a million of them under each count.", comment: "Under the title of the list of responses")
                    .font(TextStyle.fine)
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 0) {
                row {
                    Text("Response", comment: "Column title: one response of a model")
                } figures: {
                    title("Input")
                    title("Output")
                    title("Cache Write")
                    title("Cache Read")
                    title("Cost", width: OriginColumn.cost)
                }
                .font(TextStyle.fine)
                .foregroundStyle(.secondary)
                ForEach(Array(origin.top.enumerated()), id: \.element.id) { index, response in
                    Divider()
                    line(response, cents: cents[index])
                }
                if others.responses > 0 {
                    Divider()
                    row {
                        Text(OriginText.others(others.responses))
                    } figures: {
                        counts(others.tokens)
                        cost(OriginText.amount(others.cost, cents: cents.last))
                    }
                    .foregroundStyle(.secondary)
                }
                Divider()
                row {
                    Text("Total", comment: "Last line of a list")
                } figures: {
                    counts(origin.totals.tokens)
                    cost(AgentText.cost(origin.totals))
                }
                .fontWeight(.semibold)
            }
            .monospacedDigit()
        }
    }

    private func line(_ response: OriginResponse, cents: Int) -> some View {
        row {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.sm) {
                    ModelSwatch(color: model.usage.color(of: response.model))
                    Text(ModelName.display(response.model)).lineLimit(1).truncationMode(.middle)
                }
                ForEach(details(response), id: \.self) { text in
                    Text(text)
                        .font(TextStyle.fine)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(text)
                }
            }
        } figures: {
            let tokens = response.tokens, price = response.applied
            count(tokens.input, price.map { $0.price.input }, .input, model: response.model)
            count(tokens.output, price.map { $0.price.output }, .output, model: response.model)
            if tokens.cacheWrite5m > 0, tokens.cacheWrite1h > 0 {
                // Two prices: each count over its own.
                VStack(alignment: .trailing, spacing: Space.xs) {
                    count(tokens.cacheWrite5m, price.map { $0.price.cacheWrite5m }, .cacheWriteShort, model: response.model)
                    count(tokens.cacheWrite1h, price.map { $0.price.cacheWrite1h }, .cacheWriteLong, model: response.model)
                }
            } else {
                count(tokens.cacheWrite5m + tokens.cacheWrite1h,
                      price.map { tokens.cacheWrite1h > 0 ? $0.price.cacheWrite1h : $0.price.cacheWrite5m },
                      tokens.cacheWrite1h > 0 ? .cacheWriteLong : .cacheWriteShort, model: response.model)
            }
            count(tokens.cacheRead, price.map { $0.price.cacheRead }, .cacheRead, model: response.model)
            if let dollars = response.cost {
                cost(OriginText.amount(dollars, cents: cents))
            } else {
                cost(AgentText.cost(Totals(responses: 1, unknownPriceResponses: 1)))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// What identifies a response: when, where, which session; then what is particular to it.
    private func details(_ response: OriginResponse) -> [String] {
        let agents = model.usage.hasSeveralAgents ? [AgentNames.name(response.agent)] : []
        let first = [Formats.dateAndTime(response.date)] + agents
        let second = [model.usage.fullReport.named(response.project).name, OriginText.session(response.session)]
        var more: [String] = []
        if response.isSubagent { more.append(String(localized: "by a subagent", comment: "Under a response made by a subagent of the session")) }
        if let price = response.applied { more += OriginText.conditions(price) }
        if response.tokens.webSearches > 0 { more.append(OriginText.searches(response.tokens.webSearches)) }
        if let announced = response.reportedCost { more.append(OriginText.announced(announced, agent: response.agent)) }
        var lines = [first, second]
        if !more.isEmpty { lines.append(more) }
        if let imported = response.imported { lines.append([OriginText.imported(on: imported)]) }
        return lines.map { $0.joined(separator: Formats.separator) }
    }

    private func row(@ViewBuilder name: () -> some View, @ViewBuilder figures: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            name()
            Spacer(minLength: Space.md)
            figures()
        }
        .padding(.vertical, Space.sm)
        .accessibilityElement(children: .combine)
    }

    private func title(_ text: LocalizedStringKey, width: CGFloat = OriginColumn.tokens) -> some View {
        Text(text)
            .multilineTextAlignment(.trailing)
            .frame(width: width, alignment: .trailing)
    }

    @ViewBuilder private func counts(_ tokens: TokenCounts) -> some View {
        count(tokens.input, nil, named: String(localized: "Input"))
        count(tokens.output, nil, named: String(localized: "Output"))
        count(tokens.cacheWrite5m + tokens.cacheWrite1h, nil, named: String(localized: "Cache Write"))
        count(tokens.cacheRead, nil, named: String(localized: "Cache Read"))
    }

    /// The kind says how long a cache write is kept: VoiceOver and the hover help tell the two prices apart.
    private func count(_ tokens: Int, _ price: Double?, _ kind: CostKind, model: String) -> some View {
        count(tokens, price, named: OriginText.kind(kind, model: model)).help(OriginText.kind(kind, model: model))
    }

    /// `named` is the column, read before the figures: VoiceOver reads the row in one go.
    private func count(_ tokens: Int, _ price: Double?, named name: String) -> some View {
        VStack(alignment: .trailing, spacing: Space.xs) {
            Text(Formats.tokenCount(tokens))
            if tokens > 0, let price {
                Text(Formats.pricePerMillion(price)).font(TextStyle.fine).foregroundStyle(.secondary)
            }
        }
        .frame(width: OriginColumn.tokens, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        // All in the label: a row read in one go keeps the labels of its parts, and drops their values.
        .accessibilityLabel(Text(verbatim: ([name, Formats.tokens(tokens)] + (tokens > 0 ? price.map { [Formats.pricePerMillion($0)] } ?? [] : []))
            .joined(separator: ", ")))
    }

    private func cost(_ text: String) -> some View {
        Text(text).frame(width: OriginColumn.cost, alignment: .trailing)
    }
}

/// Every price applied: tokens of each kind, times their price, and where the price comes from.
private struct OriginPrices: View {
    @Environment(AppModel.self) private var model
    let origin: AmountOrigin

    var body: some View {
        let cents = origin.lineCents
        VStack(alignment: .leading, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Prices Applied", comment: "A list of the panel that explains an amount")
                    .font(TextStyle.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                Text("Each response is counted at the price of its own day, in dollars per million tokens.", comment: "Under the title of the list of prices")
                    .font(TextStyle.fine)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(origin.lines.enumerated()), id: \.element.id) { index, line in
                Divider()
                price(line, cents: cents[index])
            }
        }
        .monospacedDigit()
    }

    private func price(_ line: PricedLine, cents: Int) -> some View {
        let parts = Cents.split(line.costs, total: cents)
        return VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                ModelSwatch(color: model.usage.color(of: line.model))
                Text(ModelName.display(line.model)).fontWeight(.medium)
                Text(([Formats.responses(line.responses)] + OriginText.conditions(line.applied)).joined(separator: Formats.separator))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: Space.md)
                Text(OriginText.amount(line.cost, cents: cents)).fontWeight(.medium)
            }
            .accessibilityElement(children: .combine)
            Grid(alignment: .trailing, horizontalSpacing: Space.lg, verticalSpacing: Space.xs) {
                ForEach(CostKind.allCases.filter { $0.count(line.tokens) > 0 }, id: \.self) { kind in
                    GridRow {
                        Text(OriginText.kind(kind, model: line.model))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(Formats.integer(kind.count(line.tokens)))
                            .accessibilityLabel(Text("\(kind.count(line.tokens)) tokens"))
                        Text(verbatim: "× " + Formats.pricePerMillion(kind.price(line.applied) ?? 0))
                            .foregroundStyle(.secondary)
                        Text(OriginText.amount(line.costs[kind.rawValue], cents: parts[kind.rawValue]))
                            .frame(width: OriginColumn.cost, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(TextStyle.note)
            .padding(.leading, Space.lg)
            HStack(spacing: Space.xs) {
                if case let .publisher(address, _) = line.applied.source, let url = URL(string: address) {
                    Link(OriginText.source(line.applied), destination: url)
                        .foregroundStyle(Palette.accentText)
                        .pointerStyle(.link)
                        .help(address)
                } else {
                    Text(OriginText.source(line.applied))
                }
                if let since = OriginText.since(line.applied) {
                    Text(Formats.separator + since)
                }
            }
            .font(TextStyle.fine)
            .foregroundStyle(.secondary)
            .padding(.leading, Space.lg)
        }
    }
}
