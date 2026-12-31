import Charts
import TokenMeterKit
import SwiftUI

/// Modèles (S-014): what each model cost over the period, in a table grouped
/// by provider, and the cost of each model per day or week, stacked.
struct ModelsView: View {
    @Environment(AppModel.self) private var model
    /// False while the columns do not all fit: the table then scrolls sideways.
    @State private var fits = true
    /// The columns at their least width, with the space between them.
    nonisolated private static let leastWidth: CGFloat = 848

    var body: some View {
        let usage = model.usage
        Group {
            if usage.loaded && usage.models.isEmpty {
                ContentUnavailableView {
                    Label("No Models", systemImage: SidebarItem.modeles.symbol)
                } description: {
                    Text(UsageText.noResponses(usage.period))
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: Space.lg) {
                        header(usage)
                            .gridProbe("header", area: "page")
                        chart(usage)
                            .gridProbe("chart", area: "page")
                    }
                    .padding(Space.margin)
                    Divider()
                    table
                        // The table keeps the widths of a narrow window when it grows back: start it again.
                        .id(fits)
                        .onGeometryChange(for: Bool.self) { $0.size.width >= Self.leastWidth } action: { fits = $0 }
                }
                .gridArea("page", inset: 0)
            }
        }
        .navigationTitle(SidebarItem.modeles.title)
    }

    private func header(_ usage: UsageModel) -> some View {
        let totals = usage.periodTotals
        let count = usage.models.count
        return PageHeader(value: AgentText.cost(totals), caption: UsageText.span(usage.period),
                          detail: String(localized: "\(count) models", comment: "A count of models") + Formats.separator + UsageText.detail(totals),
                          scope: usage.scope()) {
            PeriodPicker()
        }
    }

    // MARK: The table

    private var table: some View {
        @Bindable var usage = model.usage
        return Table(of: ModelUsage.self, sortOrder: $usage.modelOrder) {
            TableColumn("Model", value: \.name) { model in
                HStack(spacing: Space.sm) {
                    ModelSwatch(color: self.model.usage.color(of: model.id))
                    // Codex's names are long (gpt-5.1-codex-mini): cut in the middle, the end tells them apart.
                    Text(model.name).lineLimit(1).truncationMode(.middle)
                }
                .help(model.id)
            }
            .width(min: 112, ideal: 176)
            TableColumn("Cost", value: \.cost) { model in
                Amount(UsageText.cost(model), self.model.usage.scope().with(model: model.id))
                    .foregroundStyle(model.hasPrice ? .primary : .secondary)
            }
            // Wide enough for « Unknown price » beside the sort arrow.
            .width(min: 104, ideal: 116)
            .alignment(.numeric)
            TableColumn("Input", value: \.input) { model in
                Text(Formats.tokenCount(model.input)).monospacedDigit()
            }
            .width(min: 56, ideal: 68)
            .alignment(.numeric)
            TableColumn("Output", value: \.output) { model in
                Text(Formats.tokenCount(model.output)).monospacedDigit()
            }
            .width(min: 56, ideal: 68)
            .alignment(.numeric)
            TableColumn("Cache Write", value: \.cacheWrite) { model in
                Text(Formats.tokenCount(model.cacheWrite)).monospacedDigit()
            }
            .width(min: 72, ideal: 84)
            .alignment(.numeric)
            TableColumn("Cache Read", value: \.cacheRead) { model in
                Text(Formats.tokenCount(model.cacheRead)).monospacedDigit()
            }
            // Wide enough for the French « Lecture du cache » and its sort arrow.
            .width(min: 116, ideal: 124)
            .alignment(.numeric)
            TableColumn("Responses", value: \.responses) { model in
                Text(Formats.integer(model.responses)).monospacedDigit()
            }
            .width(min: 64, ideal: 76)
            .alignment(.numeric)
            TableColumn("Share", value: \.shareSort) { model in
                HStack(spacing: Space.sm) {
                    ShareBar(fraction: model.share ?? 0, color: self.model.usage.color(of: model.id))
                        .frame(width: 56)
                        .opacity(model.share == nil ? 0 : 1)
                    Text(UsageText.share(model))
                        .monospacedDigit()
                        .frame(width: 52, alignment: .trailing)
                }
            }
            .width(min: 124, ideal: 132)
            .alignment(.numeric)
        } rows: {
            // The sort of the headers applies inside each provider.
            ForEach(usage.modelGroups) { group in
                Section {
                    ForEach(group.models) { TableRow($0) }
                } header: {
                    ProviderHeader(group: group, scope: usage.scope().with(provider: group.provider))
                }
            }
        }
        .alternatingRowBackgrounds(.disabled)
        .environment(\.defaultMinListRowHeight, ChartStyle.rowHeight)
    }

    // MARK: The stacked chart

    /// One piece of a stacked bar: a model's cost on a day or a week.
    private struct Piece: Identifiable {
        var start: DayKey
        var model: String
        var name: String
        /// Stack and legend order: the provider, then the model's place in its colors.
        var order: Int
        var cost: Double
        var id: String { "\(start)|\(model)" }
    }

    private func pieces(_ usage: UsageModel) -> [Piece] {
        usage.modelSeries
            .filter { $0.totals.cost > 0 }
            .map { point in
                let id = point.model ?? ""
                return Piece(start: point.start, model: id, name: ModelName.display(id),
                             order: Self.order(id, place: usage.modelPlaces[id]), cost: point.totals.cost)
            }
            .sorted { ($0.start, $0.order, $0.name) < ($1.start, $1.order, $1.name) }
    }

    private static func order(_ model: String, place: Int?) -> Int {
        let provider = ModelProvider.allCases.firstIndex(of: ModelProvider(model: model)) ?? 0
        return provider * 10_000 + (place ?? 9_999)
    }

    private func chart(_ usage: UsageModel) -> some View {
        let bucket = usage.period.bucket
        let unit = ChartStyle.unit(bucket)
        let domain = ChartStyle.domain(usage.chartRange, bucket: bucket)
        let pieces = pieces(usage)
        // Every model of the period, in stack order, with its total for VoiceOver.
        var seen = Set<String>()
        let legend = pieces.sorted { ($0.order, $0.name) < ($1.order, $1.name) }.filter { seen.insert($0.model).inserted }
        @Bindable var hover = usage
        let shown = usage.hoveredModelDate.map { ChartStyle.bucketStart(of: $0, bucket: bucket) }
        return Card(UsageText.chartTitleByModel(bucket), fills: false) {
            VStack(alignment: .leading, spacing: Space.md) {
            // Every model of the period, its provider's models together.
            FlowLayout {
                ForEach(legend) { model in
                    HStack(spacing: Space.xs) {
                        ModelSwatch(color: usage.color(of: model.model))
                        Text(model.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .accessibilityHidden(true)
            Chart {
                ForEach(pieces) { piece in
                    BarMark(x: .value("Day", ChartStyle.date(piece.start), unit: unit, calendar: ChartStyle.calendar),
                            y: .value("Cost", piece.cost), width: ChartStyle.barWidth)
                        .foregroundStyle(by: .value("Model", piece.model))
                        .opacity(shown == nil || shown == piece.start ? 1 : ChartStyle.dimmed)
                        .accessibilityLabel(Text(verbatim: piece.name))
                        .accessibilityValue(UsageText.bar(Totals(responses: 1, cost: piece.cost), start: piece.start, bucket: bucket))
                }
                if let shown {
                    RuleMark(x: .value("Day", ChartStyle.date(shown), unit: unit, calendar: ChartStyle.calendar))
                        .foregroundStyle(.clear)
                        .annotation(position: .top, spacing: 0,
                                    overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            bubble(pieces.filter { $0.start == shown }, start: shown, bucket: bucket, usage: usage)
                        }
                }
            }
            .chartForegroundStyleScale(domain: legend.map(\.model), range: legend.map { usage.color(of: $0.model) })
            .chartLegend(.hidden)
            .chartXScale(domain: domain)
            .chartXSelection(value: $hover.hoveredModelDate)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 6)) { value in
                    if let date = value.as(Date.self), ChartStyle.labelFits(date, in: domain) {
                        AxisValueLabel { Text(ChartStyle.axisLabel(date)).fixedSize() }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: ChartStyle.gridLine)
                    AxisValueLabel { if let dollars = value.as(Double.self) { Text(ChartStyle.axisDollars(dollars)).fixedSize() } }
                }
            }
            .frame(height: ChartStyle.height)
            .explainsBars(hovered: usage.hoveredModelDate, spoken: Dictionary(grouping: pieces, by: \.start).sorted { $0.key < $1.key }.map { start, pieces in
                SpokenBar(text: UsageText.bar(Totals(responses: 1, cost: pieces.reduce(0) { $0 + $1.cost }), start: start, bucket: bucket),
                          scope: usage.scope().bar(start, bucket))
            }) { date in
                let start = ChartStyle.bucketStart(of: date, bucket: bucket)
                return pieces.contains { $0.start == start } ? usage.scope().bar(start, bucket) : nil
            }
            .accessibilityLabel(UsageText.chartTitleByModel(bucket))
            .accessibilityValue(legend.map { model in
                "\(model.name) \(Formats.dollars(pieces.filter { $0.model == model.model }.reduce(0) { $0 + $1.cost }))"
            }.joined(separator: ", "))
            }
        }
    }

    private func bubble(_ pieces: [Piece], start: DayKey, bucket: Bucket, usage: UsageModel) -> some View {
        let total = pieces.reduce(0) { $0 + $1.cost }
        return ChartBubble {
            Text(UsageText.bar(total > 0 ? Totals(responses: 1, cost: total) : nil, start: start, bucket: bucket))
                .fontWeight(.semibold)
            // Top of the bar first, like the stack.
            // Two columns past eight models: the bubble stays as high as the chart.
            let lines = Array(pieces.reversed())
            let rows = lines.count > 8 ? (lines.count + 1) / 2 : max(lines.count, 1)
            HStack(alignment: .top, spacing: Space.lg) {
                ForEach(Array(stride(from: 0, to: lines.count, by: rows)), id: \.self) { first in
                    Grid(alignment: .leading, horizontalSpacing: Space.sm, verticalSpacing: Space.xs) {
                        ForEach(lines[first..<min(first + rows, lines.count)]) { piece in
                            GridRow {
                                ModelSwatch(color: usage.color(of: piece.model))
                                Text(piece.name)
                                Text(Formats.dollars(piece.cost)).gridColumnAlignment(.trailing)
                            }
                        }
                    }
                    .fixedSize()
                }
            }
            .font(lines.count > 8 ? .caption : .callout)
        }
    }
}

/// The line above the models of a provider: its name, what they cost together, their share.
private struct ProviderHeader: View {
    let group: ModelGroup
    let scope: AmountScope

    var body: some View {
        HStack(spacing: Space.sm) {
            Text(group.provider.name())
            if group.totals.cost > 0 || group.models.contains(where: \.hasPrice) {
                HStack(spacing: 0) {
                    Amount(AgentText.cost(group.totals), scope)
                    if let share = group.share { Text(Formats.separator + Formats.percent(share)) }
                }
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}
