import Charts
import TokenMeterKit
import SwiftUI

/// What a project (S-013) or an agent (ticket 08) cost over the period, and
/// the bars, per day or week, that add up to it: the first card of a detail panel.
struct CostBarsCard: View {
    @Environment(AppModel.self) private var model
    let totals: Totals
    /// "11.4M tokens · 185 responses · 16 sessions"
    let detail: String
    let series: [SeriesPoint]
    /// The days of the axis; nil: the page's (`UsageModel.chartRange`).
    var range: ClosedRange<DayKey>? = nil
    /// The amounts of the card: the whole period (a bar takes its days).
    let scope: AmountScope
    @State private var hovered: Date?

    var body: some View {
        let usage = model.usage
        let bucket = usage.period.bucket
        let unit = ChartStyle.unit(bucket)
        let domain = ChartStyle.domain(range ?? usage.chartRange, bucket: bucket)
        let shown = hovered.map { ChartStyle.bucketStart(of: $0, bucket: bucket) }
        let shownPoint = shown.flatMap { start in series.first { $0.start == start } }
        Card {
            FigureBlock(title: UsageText.title(usage.period), value: AgentText.cost(totals), detail: detail, scope: scope)
            Chart {
                ForEach(series) { point in
                    BarMark(x: .value("Day", ChartStyle.date(point.start), unit: unit, calendar: ChartStyle.calendar),
                            y: .value("Cost", point.totals.cost), width: ChartStyle.barWidth)
                        .foregroundStyle(Palette.accent.opacity(shown == nil || shown == point.start ? 1 : ChartStyle.dimmed))
                        .cornerRadius(ChartStyle.barRadius)
                }
                if let shown {
                    RuleMark(x: .value("Day", ChartStyle.date(shown), unit: unit, calendar: ChartStyle.calendar))
                        .foregroundStyle(.clear)
                        .annotation(position: .top, spacing: 0,
                                    overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            ChartBubble { Text(UsageText.bar(shownPoint?.totals, start: shown, bucket: bucket)) }
                        }
                }
            }
            .chartXScale(domain: domain)
            .chartXSelection(value: $hovered)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    if let date = value.as(Date.self), ChartStyle.labelFits(date, in: domain, margin: 0.15) {
                        AxisValueLabel { Text(ChartStyle.axisLabel(date)) }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: ChartStyle.gridLine)
                    AxisValueLabel { if let dollars = value.as(Double.self) { Text(ChartStyle.axisDollars(dollars)).fixedSize() } }
                }
            }
            .frame(height: ChartStyle.smallHeight)
            .explainsBars(hovered: hovered, spoken: series.map { point in
                SpokenBar(text: UsageText.bar(point.totals, start: point.start, bucket: bucket), scope: scope.bar(point.start, bucket))
            }) { date in
                let start = ChartStyle.bucketStart(of: date, bucket: bucket)
                return series.contains { $0.start == start } ? scope.bar(start, bucket) : nil
            }
            .accessibilityLabel(UsageText.chartTitle(bucket))
            .accessibilityValue("\(series.count) bars, \(Formats.dollars(series.reduce(0) { $0 + $1.totals.cost })) in all")
            BarMeaning(bucket: bucket)
        }
    }
}

/// Under a chart whose bars are weeks, a word that says so.
struct BarMeaning: View {
    let bucket: Bucket

    var body: some View {
        if let text = UsageText.barMeaning(bucket) {
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// A strip cut in shares, then one line per model: its color, its cost, its
/// share. The same on Vue d'ensemble and in every detail panel.
struct ModelSplit: View {
    @Environment(AppModel.self) private var model
    let models: [ModelUsage]
    /// How many lines are written, nil for all; the strip shows every model.
    var listed: Int?
    /// The amounts of the lines, every model together.
    let scope: AmountScope

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            ShareStrip(parts: models.filter(\.hasPrice).map { .init(id: $0.id, color: model.usage.color(of: $0.id), value: $0.cost) })
            VStack(alignment: .leading, spacing: Space.sm) {
                ForEach(models.prefix(listed ?? models.count)) { item in
                    HStack(spacing: Space.sm) {
                        ModelSwatch(color: model.usage.color(of: item.id))
                        Text(item.name).lineLimit(1)
                        Spacer(minLength: Space.sm)
                        Amount(UsageText.cost(item), scope.with(model: item.id))
                            .foregroundStyle(item.hasPrice ? .primary : .secondary)
                            .fixedSize()
                        ShareText(text: UsageText.share(item))
                    }
                    .monospacedDigit()
                    .help(item.id)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// The same for the agents. `detailed`: the tokens and the responses of each
/// under its name; otherwise they come on hover.
struct AgentSplit: View {
    let shares: [AgentShare]
    var detailed = false
    /// The amounts of the lines, every agent together.
    let scope: AmountScope

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            ShareStrip(parts: shares.map { .init(id: $0.id.rawValue, color: AgentColor.color($0.id), value: $0.totals.cost) })
            VStack(alignment: .leading, spacing: detailed ? Space.md : Space.sm) {
                ForEach(shares) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: Space.sm) {
                            AgentSwatch(agent: item.id)
                            Text(item.name).lineLimit(1)
                            Spacer(minLength: Space.sm)
                            Amount(AgentText.cost(item.totals), scope.with(agent: item.id))
                                .fixedSize()
                            ShareText(text: item.share.map { Formats.percent($0) } ?? "")
                        }
                        if detailed {
                            Text(UsageText.detail(item.totals))
                                .font(TextStyle.fine)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .padding(.leading, ChartStyle.swatch + Space.sm)
                        }
                    }
                    .monospacedDigit()
                    .help(detailed ? "" : UsageText.detail(item.totals))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// « 56 % » at the end of a line, all of them on one right edge.
struct ShareText: View {
    let text: String

    var body: some View {
        Text(text)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(width: 48, alignment: .trailing)
    }
}

/// The filter by agent (ticket 08, P-022): in the window's toolbar, at the
/// same place on every page, with two agents or more. Its choice stays from
/// page to page. The Agents page compares every agent: there it waits, grayed.
struct AgentFilter: View {
    @Environment(AppModel.self) private var model

    /// Its help, also how the self-test finds it in the toolbar.
    static var help: String {
        String(localized: "Show one agent on every page, or every agent together", comment: "Help of the filter by agent")
    }

    var body: some View {
        @Bindable var model = model
        let onAgents = model.sidebar == .agents
        Picker(selection: $model.agentFilter) {
            Text(AgentText.all()).tag(AgentID?.none)
            Divider()
            ForEach(model.usage.countedAgents, id: \.self) { agent in
                Text(AgentNames.name(agent)).tag(AgentID?.some(agent))
            }
        } label: {
            Text("Agent", comment: "The filter by agent, in the toolbar")
        }
        .pickerStyle(.menu)
        .fixedSize()
        .disabled(onAgents)
        .help(onAgents ? String(localized: "The Agents page always compares every agent", comment: "Help of the filter by agent, grayed on the Agents page")
              : Self.help)
        .accessibilityLabel(String(localized: "Agent", comment: "The filter by agent, in the toolbar"))
    }
}
