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
                        table(ProjectColumns(width: width, sortedBy: usage.projectOrder.first?.keyPath, agents: usage.comparesAgents))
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
                          detail: String(localized: "\(count) projects", comment: "A count of projects") + Formats.separator + UsageText.detail(totals),
                          scope: usage.scope()) {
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
                    Amount(Formats.dollars(project.cost), usage.scope().with(project: project.id))
                        .frame(minWidth: 64, alignment: .trailing)
                }
            }
            .width(min: 136, ideal: 148)
            .alignment(.numeric)
            // Ticket 08: the agents that worked on each project, with two agents or more.
            if columns.agents {
                TableColumn("Agents", value: \.agentSort) { project in
                    Text(AgentText.list(project.agents))
                        .lineLimit(1)
                        .help(AgentText.list(project.agents))
                }
                .width(min: ProjectColumns.agentsWidth, ideal: ProjectColumns.agentsWidth)
            }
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

    /// The Agents column: « Claude Code, Codex » in both languages.
    static let agentsWidth: CGFloat = 148

    private(set) var agents = false
    private(set) var tokens = false
    private(set) var responses = false
    private(set) var sessions = false

    /// `agents`: the Agents column is wanted (two agents or more, filter on every agent).
    init(width: CGFloat, sortedBy: PartialKeyPath<ProjectUsage>? = nil, agents wanted: Bool = false) {
        var order: [(PartialKeyPath<ProjectUsage>, CGFloat)] = [(\.tokenTotal, Self.more), (\.responses, Self.more), (\.sessions, Self.more)]
        // The agents come first: with two agents, they are what the page adds.
        if wanted { order.insert((\.agentSort, Self.agentsWidth + 16), at: 0) }
        if let sortedBy, let index = order.firstIndex(where: { $0.0 == sortedBy }) {
            order.insert(order.remove(at: index), at: 0)
        }
        var room = width - Self.base
        for (index, (key, need)) in order.enumerated() {
            // The sorted column shows even when there is no room for any: one column scrolls, the sort stays visible.
            guard room >= need || (index == 0 && key == sortedBy) else { break }
            room -= need
            switch key {
            case \ProjectUsage.agentSort: agents = true
            case \ProjectUsage.tokenTotal: tokens = true
            case \ProjectUsage.responses: responses = true
            default: sessions = true
            }
        }
    }
}

extension ProjectUsage {
    /// Sort key of the Agents column: by names, Claude Code first.
    var agentSort: String { agents.map(\.rawValue).joined(separator: ",") }
}

/// The detail of one project (S-013): its path, its dates, its cost per day
/// or week over the period, and what each model cost in it.
struct ProjectDetailView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let usage = model.usage
        if let id = usage.selectedProject, let head = usage.selectedAnyPeriod {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.gutter) {
                    header(head)
                        .padding(.bottom, Space.xs)
                    if let project = usage.selected {
                        figures(project, period: usage.period)
                        let scope = usage.scope().with(project: id)
                        CostBarsCard(series: usage.series(project: id), scope: scope)
                        if usage.comparesAgents, project.agents.count > 1 {
                            AgentSplitCard(shares: usage.agentShares(project: id), scope: scope)
                        }
                        ModelSplitCard(models: usage.models(project: id), scope: scope)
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
                 detail: UsageText.detail(project.totals) + Formats.separator + HeatmapText.sessions(project.sessions),
                 scope: model.usage.scope(period).with(project: project.id))
    }
}
