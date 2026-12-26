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
                if let note = UsageText.unknown(overview.unknownPriceResponses) {
                    Label("\(note) sur les 30 derniers jours", systemImage: "questionmark.circle")
                        .font(TextStyle.fine)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, Space.xs)
                        .help("Ces réponses viennent d'un modèle dont Token Meter ne connaît pas le prix : elles comptent dans les tokens et les réponses, pas dans les dollars.")
                        .gridProbe("unknown", area: "page")
                }
            }
            .padding(Space.margin)
            .frame(maxWidth: .infinity, alignment: .leading)
            .gridArea("page")
        }
        .navigationTitle(SidebarItem.vueEnsemble.title)
        .onAppear { weeks.data = usage.miniMapData }
        .onChange(of: usage.miniMapData) { _, data in weeks.data = data }
    }

    // MARK: 24 dernières heures, 7 et 30 derniers jours

    private func figures(_ overview: Overview) -> some View {
        HStack(alignment: .top, spacing: Space.gutter) {
            figure("24 dernières heures", overview.last24h, before: overview.previous24h,
                   against: "par rapport aux 24 heures d'avant")
            figure("7 derniers jours", overview.last7Days, before: overview.previous7Days,
                   against: "par rapport aux 7 jours d'avant")
            figure("30 derniers jours", overview.last30Days, before: overview.previous30Days,
                   against: "par rapport aux 30 jours d'avant")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func figure(_ title: String, _ totals: Totals, before: Totals, against: String) -> some View {
        StatTile(title: title, value: Formats.dollars(totals.cost), detail: UsageText.detail(totals), large: true) {
            if let trend = Overview.trend(totals, before: before) {
                TrendBadge(text: trend.text, up: trend.up, against: against)
            }
        }
    }

    // MARK: Coût par jour sur 30 jours

    private func daily(_ overview: Overview, today: DayKey) -> some View {
        let domain = ChartStyle.domain(today.adding(days: -29)...today, bucket: .day)
        let shown = hovered.map { ChartStyle.bucketStart(of: $0, bucket: .day) }
        let shownPoint = shown.flatMap { start in overview.daily.first { $0.start == start } }
        return Card("Coût par jour", note: "30 derniers jours") {
            Chart {
                ForEach(overview.daily) { point in
                    BarMark(x: .value("Jour", ChartStyle.date(point.start), unit: .day, calendar: ChartStyle.calendar),
                            y: .value("Coût", point.totals.cost), width: ChartStyle.barWidth)
                        .foregroundStyle(Palette.accent)
                        .opacity(shown == nil || shown == point.start ? 1 : ChartStyle.dimmed)
                }
                if let shown {
                    RuleMark(x: .value("Jour", ChartStyle.date(shown), unit: .day, calendar: ChartStyle.calendar))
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
                        AxisValueLabel { Text(ChartStyle.axisLabel(date)) }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: ChartStyle.gridLine)
                    AxisValueLabel { if let dollars = value.as(Double.self) { Text(ChartStyle.axisDollars(dollars)) } }
                }
            }
            .frame(height: ChartStyle.height)
            .accessibilityLabel("Coût par jour sur les 30 derniers jours")
            .accessibilityValue("\(overview.daily.count) jours actifs, \(Formats.dollars(overview.last30Days.cost)) en tout")
        }
    }

    // MARK: Les 12 dernières semaines

    private var weeksCard: some View {
        Card("Les 12 dernières semaines") {
            HeatmapView(activity: weeks, takesKeyboard: false)
                .frame(width: Self.weeksWidth, alignment: .leading)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: Projets les plus chers sur 30 jours

    private func topProjects(_ overview: Overview) -> some View {
        let most = overview.topProjects.map(\.cost).max() ?? 0
        return Card("Projets les plus chers", note: "30 derniers jours") {
            if overview.topProjects.isEmpty {
                Text("Aucune réponse sur les 30 derniers jours.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: Space.md) {
                    ForEach(overview.topProjects) { project in
                        Button {
                            model.usage.selectedProject = project.id
                            model.sidebar = .projets
                        } label: {
                            VStack(alignment: .leading, spacing: Space.sm) {
                                HStack(spacing: Space.md) {
                                    ProjectName(project: project)
                                    Spacer(minLength: Space.md)
                                    Text(Formats.dollars(project.cost))
                                        .monospacedDigit()
                                }
                                ShareBar(fraction: most > 0 ? project.cost / most : 0)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .help("Ouvrir \(project.name) dans Projets")
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .frame(minWidth: 240)
    }

    // MARK: Modèles sur 30 jours

    private func models(_ overview: Overview, usage: UsageModel) -> some View {
        let priced = overview.models.filter { $0.hasPrice && $0.cost > 0 }
        let total = priced.reduce(0) { $0 + $1.cost }
        return Card("Modèles", note: "30 derniers jours") {
            if overview.models.isEmpty {
                Text("Aucune réponse sur les 30 derniers jours.")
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
                                Text(UsageText.cost(item))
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
