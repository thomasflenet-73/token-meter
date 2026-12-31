import TokenMeterKit
import SwiftUI

/// Agents (P-023): one line per agent Token Meter knows a session of, with
/// its cost, tokens, responses, sessions, share, precision and last day read,
/// over the period, sortable by any column. A click opens its detail (its
/// projects, its models, its days): beside the list, or in its place when the
/// window is narrow (`DetailPane`, never `.inspector`). The page compares every
/// agent: the filter by agent does not change it.
struct AgentsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var usage = model.usage
        Group {
            if usage.loaded && usage.agentLines.isEmpty {
                ContentUnavailableView {
                    Label("No Agents", systemImage: SidebarItem.agents.symbol)
                } description: {
                    Text("Token Meter has not found a session of any agent on this Mac.")
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    header(usage)
                        .padding(Space.margin)
                        .gridProbe("header", area: "page")
                    Divider()
                    DetailPane(isPresented: usage.selectedAgent != nil,
                               listMinimum: AgentColumns.base,
                               backTitle: String(localized: "All Agents", comment: "Back button above an agent’s detail, in a narrow window"),
                               closeHelp: String(localized: "Close the agent’s detail (Escape)", comment: "Help of the button that closes an agent’s detail"),
                               close: { usage.selectedAgent = nil }) { width in
                        table(AgentColumns(width: width, sortedBy: usage.agentOrder.first?.keyPath,
                                           withShare: usage.agentLines.filter { $0.share != nil }.count >= 2))
                    } detail: {
                        AgentDetailView()
                    }
                }
                .gridArea("page", inset: 0)
            }
        }
        .navigationTitle(SidebarItem.agents.title)
    }

    private func header(_ usage: UsageModel) -> some View {
        let lines = usage.agentLines.filter(\.enabled)
        let totals = lines.reduce(into: Totals()) { $0.add($1.totals) }
        // The agents counted in the total beside it: a cut agent is listed, not counted.
        let count = lines.count
        return PageHeader(value: Formats.dollars(totals.cost), caption: UsageText.span(usage.period),
                          detail: String(localized: "\(count) agents", comment: "A count of agents") + Formats.separator + UsageText.detail(totals),
                          scope: usage.agentScope(nil)) {
            PeriodPicker()
        }
    }

    private func table(_ columns: AgentColumns) -> some View {
        @Bindable var usage = model.usage
        let most = usage.agentLines.map(\.cost).max() ?? 0
        return Table(usage.sortedAgents, selection: $usage.selectedAgent, sortOrder: $usage.agentOrder) {
            TableColumn("Agent", value: \.sortName) { agent in
                AgentName(agent: agent)
            }
            .width(min: AgentColumns.name, ideal: AgentColumns.name)
            TableColumn("Cost", value: \.cost) { agent in
                HStack(spacing: Space.sm) {
                    ShareBar(fraction: most > 0 && agent.enabled ? agent.cost / most : 0, color: AgentColor.color(agent.id))
                        .frame(width: 56)
                    AgentFigure(agent: agent, text: AgentText.cost(agent.totals), scope: usage.agentScope(agent.id))
                        .frame(minWidth: 64, alignment: .trailing)
                }
            }
            .width(min: AgentColumns.cost, ideal: AgentColumns.cost)
            .alignment(.numeric)
            if columns.tokens {
                TableColumn("Tokens", value: \.tokenTotal) { agent in
                    AgentFigure(agent: agent, text: Formats.tokenCount(agent.tokenTotal))
                }
                .width(min: 64, ideal: 72)
                .alignment(.numeric)
            }
            if columns.responses {
                TableColumn("Responses", value: \.responses) { agent in
                    AgentFigure(agent: agent, text: Formats.integer(agent.responses))
                }
                .width(min: 64, ideal: 76)
                .alignment(.numeric)
            }
            if columns.sessions {
                TableColumn("Sessions", value: \.shownSessions) { agent in
                    // Sessions with a response in the period; an agent with no reading shows every session it has.
                    Text(Formats.integer(agent.shownSessions))
                        .monospacedDigit()
                        .foregroundStyle(agent.enabled ? .primary : .secondary)
                }
                .width(min: 60, ideal: 72)
                .alignment(.numeric)
            }
            if columns.share {
                TableColumn("Share", value: \.shareSort) { agent in
                    Text(agent.share.map { Formats.percent($0) } ?? "")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .width(min: 52, ideal: 60)
                .alignment(.numeric)
            }
            TableColumn("Accuracy", value: \.precisionSort) { agent in
                AgentPrecision(agent: agent)
            }
            .width(min: AgentColumns.precision, ideal: AgentColumns.precision)
            if columns.lastDay {
                TableColumn("Last Day Read", value: \.lastDaySort) { agent in
                    Text(agent.lastDay.map { Formats.shortDate($0) } ?? "")
                        .monospacedDigit()
                        .foregroundStyle(agent.enabled ? .primary : .secondary)
                }
                .width(min: AgentColumns.lastDayWidth, ideal: AgentColumns.lastDayWidth)
            }
        }
        .alternatingRowBackgrounds(.disabled)
        .environment(\.defaultMinListRowHeight, ChartStyle.rowHeight)
        .onExitCommand { usage.selectedAgent = nil }
    }
}

/// An agent's name, in plain text with its color (no logo).
struct AgentName: View {
    let agent: AgentUsage

    var body: some View {
        HStack(spacing: Space.sm) {
            AgentSwatch(agent: agent.id)
            Text(agent.name)
                .foregroundStyle(agent.enabled ? .primary : .secondary)
        }
        .lineLimit(1)
    }
}

/// A figure of the Agents page, or « Inconnu » for an agent with no reading
/// (never 0 $), or nothing for an agent turned off.
private struct AgentFigure: View {
    let agent: AgentUsage
    let text: String
    /// Set for its cost: a click explains it, « Inconnu » included.
    var scope: AmountScope?

    var body: some View {
        if !agent.enabled {
            EmptyView()
        } else if agent.figuresUnknown {
            Amount(AgentText.unknown(), scope, help: AgentText.unknownHelp(agent))
                .foregroundStyle(.secondary)
                .help(AgentText.unknownHelp(agent))
        } else {
            Amount(text, scope)
        }
    }
}

/// « Exact », « Incomplet »… with « Pas encore vérifié » beside it when the
/// reader was never checked on real logs (P-013); « Coupé » for an agent
/// turned off. The meaning comes on hover.
struct AgentPrecision: View {
    let agent: AgentUsage

    var body: some View {
        if !agent.enabled {
            Text(AgentText.turnedOff())
                .foregroundStyle(.secondary)
                .help(AgentText.turnedOffHelp())
                .lineLimit(1)
        } else {
            HStack(spacing: Space.sm) {
                Text(AgentText.precision(agent.precision))
                if !agent.verified {
                    Text(AgentText.notVerified())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .help(AgentText.precisionHelp(agent))
            .accessibilityElement(children: .combine)
            .accessibilityHint(AgentText.precisionHelp(agent))
        }
    }
}

extension AgentUsage {
    /// Sort key of the Accuracy column: the order of the cahier des charges, cut agents last.
    var precisionSort: Int {
        guard enabled else { return 9 }
        return (Precision.allCases.firstIndex(of: precision) ?? 0) * 2 + (verified ? 0 : 1)
    }
}

/// Which columns of the agents' table fit in its width, like `ProjectColumns`.
/// Agent, Cost and Accuracy always show. Last Day Read, Tokens, Responses,
/// Share and Sessions join as the table gets wider, the column the table is
/// sorted by first. Share never shows when fewer than two agents have one:
/// a single 100 % says nothing.
struct AgentColumns {
    static let name: CGFloat = 132
    static let cost: CGFloat = 148
    /// « Incomplet » and « Pas encore vérifié » side by side, in both languages.
    static let precision: CGFloat = 196
    static let lastDayWidth: CGFloat = 124
    /// Agent, Cost and Accuracy with the table's spacing.
    static let base: CGFloat = 520

    private(set) var lastDay = false
    private(set) var tokens = false
    private(set) var responses = false
    private(set) var share = false
    private(set) var sessions = false

    init(width: CGFloat, sortedBy: PartialKeyPath<AgentUsage>? = nil, withShare: Bool = true) {
        var order: [(PartialKeyPath<AgentUsage>, CGFloat)] = [
            (\.lastDaySort, Self.lastDayWidth + 16), (\.tokenTotal, 88), (\.responses, 92), (\.shareSort, 76), (\.shownSessions, 88),
        ]
        if !withShare { order.removeAll { $0.0 == \AgentUsage.shareSort } }
        if let sortedBy, let index = order.firstIndex(where: { $0.0 == sortedBy }) {
            order.insert(order.remove(at: index), at: 0)
        }
        var room = width - Self.base
        for (index, (key, need)) in order.enumerated() {
            // The sorted column shows even without room: the sort stays visible.
            guard room >= need || (index == 0 && key == sortedBy) else { break }
            room -= need
            switch key {
            case \AgentUsage.lastDaySort: lastDay = true
            case \AgentUsage.tokenTotal: tokens = true
            case \AgentUsage.responses: responses = true
            case \AgentUsage.shareSort: share = true
            default: sessions = true
            }
        }
    }
}

/// The detail of one agent (P-023): its precision, its figures over the
/// period, its cost per day or week (its days), its models and its projects.
struct AgentDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    /// How many projects the card lists before « and n more ».
    private static let projectCount = 8

    var body: some View {
        let usage = model.usage
        if let agent = usage.selectedAgentLine {
            let report = usage.agentReport(agent.id)
            let projects = report.projects(usage.period)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.gutter) {
                    header(agent)
                        .padding(.bottom, Space.xs)
                    if !agent.enabled {
                        Text(AgentText.turnedOffHelp())
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if agent.figuresUnknown {
                        Text(AgentText.unknownHelp(agent))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if agent.totals.responses == 0 {
                        Text(UsageText.noResponsesShort(usage.period))
                            .foregroundStyle(.secondary)
                    } else {
                        figures(agent, report: report, period: usage.period)
                        // The axis of every agent together, whatever the filter: it holds this agent's days.
                        CostBarsCard(series: report.series(usage.period), range: usage.chartRange(of: usage.fullReport),
                                     scope: usage.agentScope(agent.id))
                        ModelSplitCard(models: report.models(usage.period), scope: usage.agentScope(agent.id))
                        projectList(projects, scope: usage.agentScope(agent.id))
                    }
                    Button("Agent Settings…") {
                        model.settingsTab = .agents
                        openSettings()
                    }
                    .help("Turn this agent off or on, or choose the folder it is read from")
                }
                .padding(Space.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ContentUnavailableView("No Agent Selected", systemImage: SidebarItem.agents.symbol,
                                   description: Text("Choose an agent in the list."))
        }
    }

    private func header(_ agent: AgentUsage) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            AgentName(agent: agent)
                .font(TextStyle.section)
            AgentPrecision(agent: agent)
                .font(.callout)
                .foregroundStyle(.secondary)
            if let day = agent.lastDay {
                Text("Last day read: \(Formats.longDate(day))", comment: "In an agent's detail; the hole is a long date")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            // Ticket 09: the lines it did not understand, and the change of format they point to.
            if agent.enabled, let alert = model.usage.formatAlerts.first(where: { $0.agent == agent.id }) {
                Label {
                    Text(alert.message(today: model.usage.fullReport.today))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                .font(.callout)
            }
            ForEach(AgentText.formatDetails(agent, alert: model.usage.formatAlerts.first { $0.agent == agent.id }), id: \.self) { line in
                Text(line)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(String(localized: "Lines of its logs that carry tokens but that Token Meter could not read: they are in no total",
                                 comment: "Hover help of the count of unrecognized lines in an agent's detail"))
            }
        }
    }

    private func figures(_ agent: AgentUsage, report: UsageReport, period: Period) -> some View {
        let active = report.activeDays(in: period)
        return StatTile(title: String(localized: "Cost \(UsageText.span(period))", comment: "A tile; the hole is a period, as in: over the last 30 days"),
                        value: AgentText.cost(agent.totals),
                        detail: UsageText.detail(agent.totals) + Formats.separator + HeatmapText.sessions(agent.sessions)
                            + Formats.separator + AgentText.activeDays(active),
                        scope: model.usage.agentScope(agent.id))
    }

    private func projectList(_ projects: [ProjectUsage], scope: AmountScope) -> some View {
        let most = projects.map(\.cost).max() ?? 0
        let more = projects.count - Self.projectCount
        return Card(String(localized: "By Project", comment: "Card of an agent’s detail: what it cost in each project")) {
            VStack(alignment: .leading, spacing: Space.md) {
                ForEach(projects.prefix(Self.projectCount)) { project in
                    VStack(alignment: .leading, spacing: Space.sm) {
                        HStack(spacing: Space.md) {
                            ProjectName(project: project)
                            Spacer(minLength: Space.md)
                            Amount(Formats.dollars(project.cost), scope.with(project: project.id))
                        }
                        ShareBar(fraction: most > 0 ? project.cost / most : 0)
                    }
                    .accessibilityElement(children: .combine)
                }
                if more > 0 {
                    Text("and \(more) more projects", comment: "Under the list of an agent's projects")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
