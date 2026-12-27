import Charts
import TokenMeterKit
import SwiftUI

/// Projets (S-012): every project of the period, the most expensive first,
/// sortable by any column. A click opens its detail (S-013): beside the list,
/// or in its place when the window is narrow (`DetailPane`, ticket 03b).
struct ProjectsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var usage = model.usage
        Group {
            if usage.loaded && usage.projects.isEmpty {
                ContentUnavailableView {
                    Label("No Projects", systemImage: SidebarItem.projets.symbol)
                } description: {
                    Text(UsageText.noResponses(usage.period))
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    header(usage)
                        .padding(Space.margin)
                        .gridProbe("header", area: "page")
                    Divider()
                    DetailPane(isPresented: usage.selectedProject != nil,
                               listMinimum: ProjectColumns.base,
                               backTitle: String(localized: "All Projects", comment: "Back button above a project’s detail, in a narrow window"),
                               closeHelp: String(localized: "Close the project’s detail (Escape)", comment: "Help of the button that closes a project’s detail"),
                               close: { usage.selectedProject = nil }) { width in
                        table(ProjectColumns(width: width, sortedBy: usage.projectOrder.first?.keyPath))
                    } detail: {
                        ProjectDetailView()
                    }
                }
                .gridArea("page", inset: 0)
            }
        }
        .navigationTitle(SidebarItem.projets.title)
    }

    private func header(_ usage: UsageModel) -> some View {
        let totals = usage.periodTotals
        let count = usage.projects.count
        return PageHeader(value: Formats.dollars(totals.cost), caption: UsageText.span(usage.period),
                          detail: String(localized: "\(count) projects", comment: "A count of projects") + Formats.separator + UsageText.detail(totals)) {
            PeriodPicker()
        }
    }

    private func table(_ columns: ProjectColumns) -> some View {
        @Bindable var usage = model.usage
        let most = usage.projects.map(\.cost).max() ?? 0
        return Table(usage.sortedProjects, selection: $usage.selectedProject, sortOrder: $usage.projectOrder) {
            TableColumn("Project", value: \.sortName) { project in
                ProjectName(project: project)
            }
            .width(min: 140, ideal: 240)
            TableColumn("Cost", value: \.cost) { project in
                HStack(spacing: Space.sm) {
                    ShareBar(fraction: most > 0 ? project.cost / most : 0)
                        .frame(width: 56)
                    Text(Formats.dollars(project.cost))
                        .monospacedDigit()
                        .frame(minWidth: 64, alignment: .trailing)
                }
            }
            .width(min: 136, ideal: 148)
            .alignment(.numeric)
            if columns.tokens {
                TableColumn("Tokens", value: \.tokenTotal) { project in
                    Text(Formats.tokenCount(project.tokenTotal)).monospacedDigit()
                }
                .width(min: 56, ideal: 72)
                .alignment(.numeric)
            }
            if columns.responses {
                TableColumn("Responses", value: \.responses) { project in
                    Text(Formats.integer(project.responses)).monospacedDigit()
                }
                .width(min: 64, ideal: 76)
                .alignment(.numeric)
            }
            if columns.sessions {
                TableColumn("Sessions", value: \.sessions) { project in
                    Text(Formats.integer(project.sessions)).monospacedDigit()
                }
                .width(min: 60, ideal: 72)
                .alignment(.numeric)
            }
            TableColumn("Last Used", value: \.lastUsedSort) { project in
                Text(project.lastUsed.map { Formats.shortDate(DayKey($0)) } ?? "")
                    .monospacedDigit()
            }
            // Wide enough for its French title, « Dernière utilisation », with the sort arrow.
            .width(min: 140, ideal: 140)
        }
        .alternatingRowBackgrounds(.disabled)
        .environment(\.defaultMinListRowHeight, ChartStyle.rowHeight)
        .onExitCommand { usage.selectedProject = nil }
    }
}

/// Which columns of the projects' table fit in its width (ticket 03b). Project,
/// Cost and Last Used always show. Tokens, then Responses, then Sessions join
/// as the table gets wider, the column the table is sorted by first: a list is
/// never sorted by a column that cannot be seen. A narrow window, or the detail
/// open beside the list, drops them instead of hiding Last Used past the
/// table's edge. The detail shows them for the chosen project.
struct ProjectColumns {
    /// Project, Cost and Last Used at their ideal widths, with the table's spacing.
    static let base: CGFloat = 460
    /// What each more column needs, with its spacing.
    static let more: CGFloat = 92

    private(set) var tokens = false
    private(set) var responses = false
    private(set) var sessions = false

    init(width: CGFloat, sortedBy: PartialKeyPath<ProjectUsage>? = nil) {
        var order: [PartialKeyPath<ProjectUsage>] = [\.tokenTotal, \.responses, \.sessions]
        if let sortedBy, let index = order.firstIndex(of: sortedBy) {
            order.insert(order.remove(at: index), at: 0)
        }
        let room = max(0, Int(((width - Self.base) / Self.more).rounded(.down)))
        // The sorted column shows even when there is no room for any: one column scrolls, the sort stays visible.
        let count = min(order.count, max(room, order.first == sortedBy ? 1 : 0))
        for key in order.prefix(count) {
            switch key {
            case \ProjectUsage.tokenTotal: tokens = true
            case \ProjectUsage.responses: responses = true
            default: sessions = true
            }
        }
    }
}

/// The detail of one project (S-013): its path, its dates, its cost per day
/// or week over the period, and what each model cost in it.
struct ProjectDetailView: View {
    @Environment(AppModel.self) private var model
    @State private var hovered: Date?

    var body: some View {
        let usage = model.usage
        if let id = usage.selectedProject, let head = usage.selectedAnyPeriod {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.gutter) {
                    header(head)
                        .padding(.bottom, Space.xs)
                    if let project = usage.selected {
                        figures(project, period: usage.period)
                        chart(usage.series(project: id), usage: usage)
                        modelSplit(usage.models(project: id))
                    } else {
                        Text(UsageText.noResponsesShort(usage.period))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(Space.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ContentUnavailableView("No Project Selected", systemImage: SidebarItem.projets.symbol,
                                   description: Text("Choose a project in the list."))
        }
    }

    private func header(_ project: ProjectUsage) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            ProjectName(project: project)
                .font(TextStyle.section)
            if let path = project.shownPath {
                Text(path)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let first = project.firstUsed {
                Text("First used on \(Formats.longDate(DayKey(first)))", comment: "The hole is a long date")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func figures(_ project: ProjectUsage, period: Period) -> some View {
        StatTile(title: String(localized: "Cost \(UsageText.span(period))", comment: "A tile; the hole is a period, as in: over the last 30 days"),
                 value: Formats.dollars(project.cost),
                 detail: UsageText.detail(project.totals) + Formats.separator + HeatmapText.sessions(project.sessions))
    }

    private func chart(_ series: [SeriesPoint], usage: UsageModel) -> some View {
        let bucket = usage.period.bucket
        let unit = ChartStyle.unit(bucket)
        let domain = ChartStyle.domain(usage.chartRange, bucket: bucket)
        let shown = hovered.map { ChartStyle.bucketStart(of: $0, bucket: bucket) }
        let shownPoint = shown.flatMap { start in series.first { $0.start == start } }
        return Card(UsageText.chartTitle(bucket)) {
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
            .accessibilityLabel(UsageText.chartTitle(bucket))
            .accessibilityValue("\(series.count) bars, \(Formats.dollars(series.reduce(0) { $0 + $1.totals.cost })) in all")
        }
    }

    private func modelSplit(_ models: [ModelUsage]) -> some View {
        Card(String(localized: "By Model", comment: "Card of a project’s detail")) {
            VStack(alignment: .leading, spacing: Space.md) {
            ForEach(models) { model in
                VStack(alignment: .leading, spacing: Space.sm) {
                    HStack(spacing: Space.sm) {
                        ModelSwatch(color: self.model.usage.color(of: model.id))
                        Text(model.name)
                        Spacer(minLength: Space.md)
                        Text(UsageText.cost(model))
                            .foregroundStyle(model.hasPrice ? .primary : .secondary)
                        Text(UsageText.share(model))
                            .foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                    }
                    ShareBar(fraction: model.share ?? 0, color: self.model.usage.color(of: model.id))
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
            }
            }
        }
    }
}
