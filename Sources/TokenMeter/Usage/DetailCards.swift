import Charts
import TokenMeterKit
import SwiftUI

/// The cost per day or week over the period, in a detail panel: a project's
/// (S-013) or an agent's (ticket 08).
struct CostBarsCard: View {
    @Environment(AppModel.self) private var model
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
        Card(UsageText.chartTitle(bucket)) {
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
        }
    }
}

/// What each model cost, in a detail panel (a project, a day, an agent).
struct ModelSplitCard: View {
    @Environment(AppModel.self) private var model
    let models: [ModelUsage]
    /// The amounts of the card, every model together.
    let scope: AmountScope

    var body: some View {
        Card(String(localized: "By Model", comment: "Card of a project’s detail")) {
            VStack(alignment: .leading, spacing: Space.md) {
            ForEach(models) { item in
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack(spacing: Space.sm) {
                        ModelSwatch(color: model.usage.color(of: item.id))
                        Text(item.name)
                        Spacer(minLength: Space.md)
                        Amount(UsageText.cost(item), scope.with(model: item.id))
                            .foregroundStyle(item.hasPrice ? .primary : .secondary)
                        Text(UsageText.share(item))
                            .foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                    }
                    ShareBar(fraction: item.share ?? 0, color: model.usage.color(of: item.id))
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
            }
            }
        }
    }
}

/// What each agent made in a project (its detail, ticket 08).
struct AgentSplitCard: View {
    let shares: [AgentShare]
    /// The amounts of the card, every agent together.
    let scope: AmountScope

    var body: some View {
        Card(String(localized: "By Agent", comment: "Card of a project’s detail: what each agent made in it")) {
            VStack(alignment: .leading, spacing: Space.md) {
                ForEach(shares) { item in
                    VStack(alignment: .leading, spacing: Space.sm) {
                        HStack(spacing: Space.sm) {
                            AgentSwatch(agent: item.id)
                            Text(item.name)
                            Spacer(minLength: Space.md)
                            Amount(AgentText.cost(item.totals), scope.with(agent: item.id))
                            Text(item.share.map { Formats.percent($0) } ?? "")
                                .foregroundStyle(.secondary)
                                .frame(width: 52, alignment: .trailing)
                        }
                        ShareBar(fraction: item.share ?? 0, color: AgentColor.color(item.id))
                    }
                    .monospacedDigit()
                    .help(UsageText.detail(item.totals))
                    .accessibilityElement(children: .combine)
                }
            }
        }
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
