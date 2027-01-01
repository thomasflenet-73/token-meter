import Charts
import TokenMeterKit
import TokenMeterUI
import SwiftUI

/// Vue d'ensemble (S-011): the 30 last days first, with the bars they add up
/// to; beside them, smaller, the 24 last hours, the 7 last days and the 12
/// last weeks of the map. Under, where the money goes in the same 30 days:
/// the projects, the models and the agents.
struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @State private var weeks = MiniMapModel(data: HeatmapData(
        layout: HeatmapLayout(today: DayKey(Store.today), columns: 12), usage: [:], measure: .dollars))
    @State private var hovered: Date?

    /// The column at the right: 12 weeks with the day labels, and the legend under.
    private static let sideWidth: CGFloat = 276
    /// The narrowest 30 days worth keeping beside it.
    private static let mainWidth: CGFloat = 420

    var body: some View {
        let usage = model.usage
        let overview = usage.overview
        ScrollView {
            VStack(alignment: .leading, spacing: Space.gutter) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Space.gutter) {
                        month(overview, today: usage.report.today)
                            .frame(minWidth: Self.mainWidth, idealWidth: Self.mainWidth, maxWidth: .infinity)
                        VStack(spacing: Space.gutter) {
                            day(overview).fixedSize(horizontal: false, vertical: true)
                            week(overview).fixedSize(horizontal: false, vertical: true)
                            weeksCard
                        }
                        .frame(width: Self.sideWidth)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: Space.gutter) {
                        month(overview, today: usage.report.today)
                        HStack(alignment: .top, spacing: Space.gutter) {
                            VStack(spacing: Space.gutter) {
                                day(overview)
                                week(overview)
                            }
                            weeksCard.frame(width: Self.sideWidth)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .gridProbe("figures", area: "page")
                SectionHeader(title: String(localized: "Where the Money Goes", comment: "Section of the Overview: the projects, the models and the agents that cost the most"),
                              note: UsageText.title(.days30))
                    .padding(.top, Space.sm)
                    .gridProbe("where", area: "page")
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: Space.gutter) {
                        topProjects(overview)
                        models(overview)
                        agents(usage)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: Space.gutter) {
                        topProjects(overview)
                        models(overview)
                        agents(usage)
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

    // MARK: 24 dernières heures et 7 derniers jours

    private func day(_ overview: Overview) -> some View {
        StatTile(title: String(localized: "Last 24 Hours", comment: "A figure of the Overview"), value: AgentText.cost(overview.last24h),
                 detail: UsageText.detail(overview.last24h), scope: model.usage.dayScope) {
            trend(overview.last24h, before: overview.previous24h,
                  against: String(localized: "compared with the 24 hours before", comment: "After a change: +12% compared with the 24 hours before"))
        }
    }

    private func week(_ overview: Overview) -> some View {
        StatTile(title: UsageText.title(.days7), value: AgentText.cost(overview.last7Days),
                 detail: UsageText.detail(overview.last7Days), scope: model.usage.scope(.days7)) {
            trend(overview.last7Days, before: overview.previous7Days,
                  against: String(localized: "compared with the 7 days before", comment: "After a change: +12% compared with the 7 days before"))
        }
    }

    @ViewBuilder
    private func trend(_ totals: Totals, before: Totals, against: String) -> some View {
        if let trend = Overview.trend(totals, before: before) {
            TrendBadge(text: trend.text, up: trend.up, against: against)
        }
    }

    // MARK: 30 derniers jours, et leur coût par jour

    private func month(_ overview: Overview, today: DayKey) -> some View {
        let domain = ChartStyle.domain(today.adding(days: -29)...today, bucket: .day)
        let shown = hovered.map { ChartStyle.bucketStart(of: $0, bucket: .day) }
        let shownPoint = shown.flatMap { start in overview.daily.first { $0.start == start } }
        return Card {
            FigureBlock(title: UsageText.title(.days30), value: AgentText.cost(overview.last30Days),
                        detail: UsageText.detail(overview.last30Days), size: .page, scope: model.usage.scope(.days30)) {
                trend(overview.last30Days, before: overview.previous30Days,
                      against: String(localized: "compared with the 30 days before", comment: "After a change: +12% compared with the 30 days before"))
            }
            Chart {
                ForEach(overview.daily) { point in
                    BarMark(x: .value("Day", ChartStyle.date(point.start), unit: .day, calendar: ChartStyle.calendar),
                            y: .value("Cost", point.totals.cost), width: ChartStyle.barWidth)
                        .foregroundStyle(Palette.accent)
                        .opacity(shown == nil || shown == point.start ? 1 : ChartStyle.dimmed)
                        .cornerRadius(ChartStyle.barRadius)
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
            // As tall as the column beside it.
            .frame(minHeight: ChartStyle.height, idealHeight: ChartStyle.height, maxHeight: .infinity)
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

    // MARK: Les 12 dernières semaines

    private var weeksCard: some View {
        let data = model.usage.miniMapData
        return Card {
            FigureBlock(title: String(localized: "Last 12 Weeks", comment: "Card of the Overview: the small heatmap"), value: HeatmapText.totalValue(data),
                        dimmed: !data.hasData, scope: data.measure == .dollars && data.activeDays > 0 ? model.usage.weeksScope : nil)
            VStack(alignment: .leading, spacing: Space.sm) {
                HeatmapView(activity: weeks, takesKeyboard: false)
                MapFootnote(columns: data.layout.columns, underLabels: true)
            }
        }
    }

    // MARK: Projets les plus chers sur 30 jours

    private func topProjects(_ overview: Overview) -> some View {
        let most = overview.topProjects.map(\.cost).max() ?? 0
        return Card(String(localized: "Most Expensive Projects", comment: "Card of the Overview")) {
            if overview.topProjects.isEmpty {
                nothing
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
                            ShareBar(fraction: most > 0 ? project.cost / most : 0, color: Palette.accent, least: 4)
                                .contentShape(.rect)
                                .onTapGesture { open(project) }
                        }
                    }
                }
            }
        }
        .frame(minWidth: 240, idealWidth: 240, maxWidth: .infinity)
    }

    private func open(_ project: ProjectUsage) {
        model.usage.selectedProject = project.id
        model.sidebar = .projets
    }

    // MARK: Modèles et agents sur 30 jours

    private func models(_ overview: Overview) -> some View {
        Card(String(localized: "Models", comment: "Card of the Overview")) {
            if overview.models.isEmpty {
                nothing
            } else {
                ModelSplit(models: overview.models, listed: Overview.topCount, scope: model.usage.scope(.days30))
            }
        }
        .frame(minWidth: 240, idealWidth: 240, maxWidth: .infinity)
    }

    /// Ticket 08: with two agents or more and the filter on every agent.
    @ViewBuilder
    private func agents(_ usage: UsageModel) -> some View {
        if usage.comparesAgents {
            Card(String(localized: "Agents", comment: "Card of the Overview: the share of each agent")) {
                if usage.agentShares.isEmpty {
                    nothing
                } else {
                    AgentSplit(shares: usage.agentShares, detailed: true, scope: usage.scope(.days30))
                }
            }
            .frame(minWidth: 240, idealWidth: 240, maxWidth: .infinity)
        }
    }

    private var nothing: some View {
        Text(UsageText.noResponsesShort(.days30))
            .foregroundStyle(.secondary)
    }
}
