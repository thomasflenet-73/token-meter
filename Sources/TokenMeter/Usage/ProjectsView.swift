import Charts
import TokenMeterKit
import TokenMeterUI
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
        return PageHeader(period: UsageText.title(usage.period), value: AgentText.cost(totals),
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
                    .fontWeight(.medium)
            }
            .width(min: 140, ideal: 260)
            TableColumn("Cost", value: \.cost) { project in
                Amount(AgentText.cost(project.totals), usage.scope().with(project: project.id))
                    .fontWeight(.semibold)
            }
            .width(min: 80, ideal: 88)
            .alignment(.numeric)
            // Against the dearest project, so the longest bar is always the first. It needs no title: the cost is beside it.
            TableColumn(Text(verbatim: "")) { project in
                ShareBar(fraction: most > 0 ? project.cost / most : 0, color: Palette.accent, height: ChartStyle.tableBar, least: ChartStyle.tableBar)
            }
            .width(min: 48, ideal: 160)
            // Ticket 08: the agents that worked on each project, with two agents or more.
            if columns.agents {
                TableColumn("Agents", value: \.agentSort) { project in
                    Text(AgentText.list(project.agents))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(AgentText.list(project.agents))
                }
                .width(min: ProjectColumns.agentsWidth, ideal: ProjectColumns.agentsWidth)
            }
            if columns.tokens {
                TableColumn("Tokens", value: \.tokenTotal) { project in
                    Text(Formats.tokenCount(project.tokenTotal)).monospacedDigit().foregroundStyle(.secondary)
                }
                .width(min: 56, ideal: 72)
                .alignment(.numeric)
            }
            if columns.responses {
                TableColumn("Responses", value: \.responses) { project in
                    Text(Formats.integer(project.responses)).monospacedDigit().foregroundStyle(.secondary)
                }
                .width(min: 64, ideal: 76)
                .alignment(.numeric)
            }
            if columns.sessions {
                TableColumn("Sessions", value: \.sessions) { project in
                    Text(Formats.integer(project.sessions)).monospacedDigit().foregroundStyle(.secondary)
                }
                .width(min: 60, ideal: 72)
                .alignment(.numeric)
            }
            TableColumn("Last Used", value: \.lastUsedSort) { project in
                Text(project.lastUsed.map { Formats.shortDate(DayKey($0)) } ?? "")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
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
    /// Project, Cost, its bar and Last Used at their least widths, with the table's spacing.
    static let base: CGFloat = 480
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
                        let scope = usage.scope().with(project: id)
                        CostBarsCard(totals: project.totals,
                                     detail: UsageText.detail(project.totals) + Formats.separator + HeatmapText.sessions(project.sessions),
                                     series: usage.series(project: id), scope: scope)
                        if usage.comparesAgents, project.agents.count > 1 {
                            Card(String(localized: "By Agent", comment: "Card of a project’s detail: what each agent made in it")) {
                                AgentSplit(shares: usage.agentShares(project: id), scope: scope)
                            }
                        }
                        Card(String(localized: "By Model", comment: "Card of a project’s detail")) {
                            ModelSplit(models: usage.models(project: id), scope: scope)
                        }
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
}
