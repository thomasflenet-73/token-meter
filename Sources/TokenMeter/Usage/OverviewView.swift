import Charts
import TokenMeterKit
import SwiftUI

/// Vue d'ensemble (S-011): the 24 last hours, the 7 and the 30 last days in
/// dollars, each against the span before; the cost of each of the 30 last
/// days; the 12 last weeks of the map; the projects
/// and the models that cost the most in the 30 last days.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @State private var weeks = MiniMapModel(data: HeatmapData(
        layout: HeatmapLayout(today: DayKey(Store.today), columns: 12), usage: [:], measure: .dollars))
    @State private var hovered: Date?

    /// Wide enough for 12 columns at the largest pitch, with the day labels.
    private static let weeksWidth: CGFloat = 276

    var body: some View {
        let usage = model.usage
        let overview = usage.overview
        ScrollView {
            VStack(alignment: .leading, spacing: Space.gutter) {
                figures(overview)
                    .gridProbe("figures", area: "page")
                daily(overview, today: usage.report.today)
                    .gridProbe("daily", area: "page")
                // Ticket 08: the share of each agent, with two agents or more and the filter on every agent.
                if usage.comparesAgents {
                    agents(usage.agentShares)
                        .gridProbe("agents", area: "page")
                }
                // The cards share the width left by the map, so only the row is probed.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Space.gutter) {
                        weeksCard
                        topProjects(overview)
                        models(overview, usage: usage)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: Space.gutter) {
                        HStack(alignment: .top, spacing: Space.gutter) {
                            weeksCard
                            topProjects(overview)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        models(overview, usage: usage)
                    }
                    VStack(alignment: .leading, spacing: Space.gutter) {
                        weeksCard
                        topProjects(overview)
                        models(overview, usage: usage)
                    }
                }
                .gridProbe("cards", area: "page")
                if overview.unknownPriceResponses > 0 {
                    Label(UsageText.unknownLast30Days(overview.unknownPriceResponses), systemImage: "questionmark.circle")
                        .font(TextStyle.fine)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, Space.xs)
                        .help("These responses come from a model whose price Token Meter does not know: they count in the tokens and the responses, not in the dollars.")
                        .gridProbe("unknown", area: "page")
                }
            }
            .padding(Space.margin)
            .frame(maxWidth: .infinity, alignment: .leading)
            .gridArea("page")
        }
        .navigationTitle(SidebarItem.vueEnsemble.title)
        .onAppear {
            weeks.data = usage.miniMapData
            // P-025: in dollars, a day of the small map is an amount like the others.
            weeks.onClick = { [model] day in
                guard model.activity.measure == .dollars, (model.activity.usage[day]?.responses ?? 0) > 0 else { return }
                model.explain(AmountScope(.day(day), agent: model.usage.agent))
            }
        }
        .onChange(of: usage.miniMapData) { _, data in weeks.data = data }
    }

    // MARK: 24 dernières heures, 7 et 30 derniers jours

    private func figures(_ overview: Overview) -> some View {
        HStack(alignment: .top, spacing: Space.gutter) {
            figure(String(localized: "Last 24 Hours", comment: "A figure of the Overview"), overview.last24h, scope: model.usage.dayScope, before: overview.previous24h,
                   against: String(localized: "compared with the 24 hours before", comment: "After a change: +12% compared with the 24 hours before"))
            figure(String(localized: "Last 7 Days", comment: "A figure of the Overview"), overview.last7Days, scope: model.usage.scope(.days7), before: overview.previous7Days,
                   against: String(localized: "compared with the 7 days before", comment: "After a change: +12% compared with the 7 days before"))
            figure(String(localized: "Last 30 Days", comment: "A figure of the Overview"), overview.last30Days, scope: model.usage.scope(.days30), before: overview.previous30Days,
                   against: String(localized: "compared with the 30 days before", comment: "After a change: +12% compared with the 30 days before"))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func figure(_ title: String, _ totals: Totals, scope: AmountScope, before: Totals, against: String) -> some View {
        StatTile(title: title, value: AgentText.cost(totals), detail: UsageText.detail(totals), large: true, scope: scope) {
            if let trend = Overview.trend(totals, before: before) {
                TrendBadge(text: trend.text, up: trend.up, against: against)
            }
        }
    }

    // MARK: Coût par jour sur 30 jours

    private func daily(_ overview: Overview, today: DayKey) -> some View {
        let domain = ChartStyle.domain(today.adding(days: -29)...today, bucket: .day)
        let shown = hovered.map { ChartStyle.bucketStart(of: $0, bucket: .day) }
        let last30 = String(localized: "Last 30 Days", comment: "What a card covers")
        let shownPoint = shown.flatMap { start in overview.daily.first { $0.start == start } }
        return Card(UsageText.chartTitle(.day), note: last30) {
            Chart {
                ForEach(overview.daily) { point in
                    BarMark(x: .value("Day", ChartStyle.date(point.start), unit: .day, calendar: ChartStyle.calendar),
                            y: .value("Cost", point.totals.cost), width: ChartStyle.barWidth)
                        .foregroundStyle(Palette.accent)
                        .opacity(shown == nil || shown == point.start ? 1 : ChartStyle.dimmed)
                }
                if let shown {
                    RuleMark(x: .value("Day", ChartStyle.date(shown), unit: .day, calendar: ChartStyle.calendar))
                        .foregroundStyle(.clear)
                        .annotation(position: .top, spacing: 0,
                                    overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            ChartBubble {
                                Text(UsageText.bar(shownPoint?.totals, start: shown, bucket: .day))
                            }
                        }
                }
            }
            .chartXScale(domain: domain)
            .chartXSelection(value: $hovered)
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
            .explainsBars(hovered: hovered, spoken: overview.daily.map { point in
                SpokenBar(text: UsageText.bar(point.totals, start: point.start, bucket: .day), scope: model.usage.scope(.days30).bar(point.start, .day))
            }) { date in
                let start = ChartStyle.bucketStart(of: date, bucket: .day)
                return overview.daily.contains { $0.start == start } ? model.usage.scope(.days30).bar(start, .day) : nil
            }
            .accessibilityLabel("Cost per day over the last 30 days")
            .accessibilityValue("\(overview.daily.count) active days, \(Formats.dollars(overview.last30Days.cost)) in all")
        }
    }

    // MARK: La part de chaque agent sur 30 jours

    private func agents(_ shares: [AgentShare]) -> some View {
        let priced = shares.filter { $0.totals.cost > 0 }
        let total = priced.reduce(0) { $0 + $1.totals.cost }
        return Card(String(localized: "Agents", comment: "Card of the Overview: the share of each agent"),
                    note: String(localized: "Last 30 Days", comment: "What a card covers")) {
            if shares.isEmpty {
                Text(UsageText.noResponsesShort(.days30))
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: Space.md) {
                    if total > 0 {
                        GeometryReader { proxy in
                            HStack(spacing: 2) {
                                ForEach(priced) { item in
                                    Rectangle()
                                        .fill(AgentColor.color(item.id))
                                        .frame(width: max(2, (proxy.size.width - CGFloat(priced.count - 1) * 2) * item.totals.cost / total))
                                }
                            }
                        }
                        .frame(height: Space.sm)
                        .clipShape(.capsule)
                        .accessibilityHidden(true)
                    }
                    // One agent per line, its color, its cost and its share: never cut, whatever the width.
                    VStack(alignment: .leading, spacing: Space.sm) {
                        ForEach(shares) { item in
                            HStack(spacing: Space.sm) {
                                AgentSwatch(agent: item.id)
                                Text(item.name).lineLimit(1)
                                Spacer(minLength: Space.md)
                                Text(UsageText.detail(item.totals))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Amount(AgentText.cost(item.totals), model.usage.scope(.days30).with(agent: item.id))
                                    .frame(minWidth: 72, alignment: .trailing)
                                Text(item.share.map { Formats.percent($0) } ?? "")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 52, alignment: .trailing)
                            }
                            .monospacedDigit()
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }

    // MARK: Les 12 dernières semaines

    private var weeksCard: some View {
        Card(String(localized: "Last 12 Weeks", comment: "Card of the Overview: the small heatmap")) {
            HeatmapView(activity: weeks, takesKeyboard: false)
                .frame(width: Self.weeksWidth, alignment: .leading)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: Projets les plus chers sur 30 jours

    private func topProjects(_ overview: Overview) -> some View {
        let most = overview.topProjects.map(\.cost).max() ?? 0
        return Card(String(localized: "Most Expensive Projects", comment: "Card of the Overview"),
                    note: String(localized: "Last 30 Days", comment: "What a card covers")) {
            if overview.topProjects.isEmpty {
                Text(UsageText.noResponsesShort(.days30))
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: Space.md) {
                    ForEach(overview.topProjects) { project in
                        // Two buttons side by side: the name opens the project, the amount explains itself.
                        VStack(alignment: .leading, spacing: Space.sm) {
                            HStack(spacing: Space.md) {
                                Button { open(project) } label: {
                                    HStack(spacing: 0) {
                                        ProjectName(project: project)
                                        Spacer(minLength: 0)
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .help("Open \(project.name) in Projects")
                                Amount(AgentText.cost(project.totals), model.usage.scope(.days30).with(project: project.id))
                            }
                            ShareBar(fraction: most > 0 ? project.cost / most : 0)
                                .contentShape(.rect)
                                .onTapGesture { open(project) }
                        }
                    }
                }
            }
        }
        .frame(minWidth: 240)
    }

    private func open(_ project: ProjectUsage) {
        model.usage.selectedProject = project.id
        model.sidebar = .projets
    }

    // MARK: Modèles sur 30 jours

    private func models(_ overview: Overview, usage: UsageModel) -> some View {
        let priced = overview.models.filter { $0.hasPrice && $0.cost > 0 }
        let total = priced.reduce(0) { $0 + $1.cost }
        return Card(String(localized: "Models", comment: "Card of the Overview"),
                    note: String(localized: "Last 30 Days", comment: "What a card covers")) {
            if overview.models.isEmpty {
                Text(UsageText.noResponsesShort(.days30))
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: Space.md) {
                    if total > 0 {
                        // One strip cut in shares, the most expensive model first.
                        GeometryReader { proxy in
                            HStack(spacing: 2) {
                                ForEach(priced) { item in
                                    Rectangle()
                                        .fill(usage.color(of: item.id))
                                        .frame(width: max(2, (proxy.size.width - CGFloat(priced.count - 1) * 2) * item.cost / total))
                                }
                            }
                        }
                        .frame(height: Space.sm)
                        .clipShape(.capsule)
                        .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: Space.sm) {
                        ForEach(overview.models.prefix(Overview.topCount)) { item in
                            HStack(spacing: Space.sm) {
                                ModelSwatch(color: usage.color(of: item.id))
                                Text(item.name).lineLimit(1)
                                Spacer(minLength: Space.md)
                                Amount(UsageText.cost(item), usage.scope(.days30).with(model: item.id))
                                    .foregroundStyle(item.hasPrice ? .primary : .secondary)
                                Text(UsageText.share(item))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 52, alignment: .trailing)
                            }
                            .monospacedDigit()
                            .help(item.id)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .frame(minWidth: 240)
    }
}
