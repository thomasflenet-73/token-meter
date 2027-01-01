import TokenMeterKit
import Foundation
import SwiftUI

/// What Vue d'ensemble, Projets and Modèles show (M2): the report built from
/// the engine's snapshot, the period, the selected project and the sort of
/// each table. Everything a page draws is computed here once per load or per
/// change of period, never in a view's body.
@Observable
final class UsageModel {
    @ObservationIgnored private let engine: any UsageEngine
    @ObservationIgnored private let activity: ActivityModel
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var refreshAgain = false

    /// The report of the agent chosen in the filter (ticket 08), every agent
    /// when none is: every page reads this one.
    private(set) var report = UsageReport.empty
    /// The report of every agent, whatever the filter: the Agents page, the
    /// share of each agent, the agents of each project.
    private(set) var fullReport = UsageReport.empty
    /// The agent of the filter, nil for every agent (`AppModel.agentFilter` sets it).
    private(set) var agent: AgentID?
    /// What the engine says of each agent, cut ones included (the Agents page).
    private(set) var agentStatuses: [AgentStatus] = []
    /// The agents with at least one response that count (not cut): the
    /// filter shows when there are two or more.
    private(set) var countedAgents: [AgentID] = []
    /// The lines of the Agents page, over the period.
    private(set) var agentLines: [AgentUsage] = []
    /// The agents whose logs changed form (P-017): a banner above every
    /// page, one sentence per agent, whatever the filter.
    var formatAlerts: [FormatAlert] = []
    /// Snapshots set the alerts by hand: a load must not replace them.
    var holdsFormatAlerts = false
    /// What each agent made in the 30 last days (Vue d'ensemble).
    private(set) var agentShares: [AgentShare] = []
    /// The agent whose detail is open on the Agents page.
    var selectedAgent: AgentID?
    var agentOrder = [KeyPathComparator(\AgentUsage.cost, order: .reverse)]
    /// False until the first snapshot arrived (the pages show nothing before).
    private(set) var loaded = false
    /// True once a load started after the first read was over: an agent
    /// without a response then has none, and not « not yet ».
    private(set) var loadedAfterRead = false
    private(set) var overview = UsageReport.empty.overview(last24h: Totals())
    /// The 24 last hours, to the second; they slide even when nothing new arrives.
    @ObservationIgnored private var last24h: [AgentID: Totals] = [:]
    /// The 48 last hours, for the trend of the first figure (the 24 hours before the 24 last).
    @ObservationIgnored private var last48h: [AgentID: Totals] = [:]
    /// When the figures were last loaded, for the foot of the sidebar.
    private(set) var loadedAt: Date?
    @ObservationIgnored private var ticking: Task<Void, Never>?
    /// Called after every load, window open or not: feeds the widget (S-027).
    @ObservationIgnored var onLoaded: (() -> Void)?
    private(set) var projects: [ProjectUsage] = []
    /// Everything of the period, for the line on top of Projets and Modèles.
    private(set) var periodTotals = Totals()
    private(set) var models: [ModelUsage] = []
    private(set) var modelSeries: [SeriesPoint] = []
    /// The models already seen, in the order they were: a model's color comes
    /// from its place (`ModelColor`), kept for the next launches.
    @ObservationIgnored private var seenModels = SeenModels(ids: Preferences.defaults.stringArray(forKey: UsageModel.seenModelsKey) ?? [])
    static let seenModelsKey = "models.seen"
    /// The place of each model among those already seen.
    private(set) var modelPlaces: [String: Int] = [:]
    /// The models of the period, by provider, in the order of the table's headers.
    var modelGroups: [ModelGroup] { ModelGroup.groups(sortedModels) }
    /// The bar under the mouse on the Models page.
    var hoveredModelDate: Date?
    /// True while a snapshot shows `SampleUsage`: a load must not replace it.
    @ObservationIgnored private(set) var showsSample = false
    /// « Mes habitudes » on the Activité page (M3), over the period.
    private(set) var hours: [HourUsage] = []
    private(set) var weekdays: [WeekdayUsage] = []
    private(set) var streaks = Streaks(current: 0, longest: nil)
    /// The day whose detail is open under the map (S-019), nil when closed.
    private(set) var dayDetail: DayDetail?

    /// The period of Projets, Modèles and « Mes habitudes » (S-015), kept for the next launch.
    var period: Period {
        didSet {
            guard period != oldValue else { return }
            Preferences.PeriodChoice.save(period)
            PeriodMenuState.shared.update(period)
            rebuild()
        }
    }

    /// Mode discret (P-027): project names replaced by numbers. The numbers
    /// are given when the mode turns on and kept while it stays on, the next
    /// launches included (`discreet.numbers`); turned off, they are forgotten.
    private(set) var discreet = false
    @ObservationIgnored private var numbers = ProjectNumbers()
    static let numbersKey = "discreet.numbers"

    /// Turns discreet mode on or off, and builds the pages again at once.
    func setDiscreet(_ on: Bool) {
        guard on != discreet else { return }
        discreet = on
        if on {
            let kept = Preferences.defaults.dictionary(forKey: Self.numbersKey) as? [String: Int] ?? [:]
            numbers = ProjectNumbers(numbers: kept)
            extendNumbers(with: fullReport.snapshot)
        } else {
            numbers = ProjectNumbers()
            Preferences.defaults.removeObject(forKey: Self.numbersKey)
        }
        fullReport = UsageReport(snapshot: fullReport.snapshot, today: fullReport.today, numbers: on ? numbers : nil)
        report = fullReport.only(agent)
        rebuild()
        if loaded { onLoaded?() }
    }

    /// Numbers for the projects that have none yet, kept for the next launch.
    private func extendNumbers(with snapshot: UsageSnapshot) {
        let before = numbers
        numbers.extend(with: snapshot)
        if numbers != before || Preferences.defaults.object(forKey: Self.numbersKey) == nil {
            Preferences.defaults.set(numbers.numbers, forKey: Self.numbersKey)
        }
    }

    /// The project whose detail is open (S-013), by path.
    var selectedProject: ProjectUsage.ID?
    var projectOrder = [KeyPathComparator(\ProjectUsage.cost, order: .reverse)]
    var modelOrder = [KeyPathComparator(\ModelUsage.cost, order: .reverse)]

    init(engine: any UsageEngine, activity: ActivityModel) {
        self.engine = engine
        self.activity = activity
        let period = Preferences.PeriodChoice.load()
        self.period = period
        PeriodMenuState.shared.update(period)
    }

    // MARK: Loading

    /// Loads the snapshot again. Concurrent calls fold into one more pass.
    func requestRefresh() {
        if refreshing { refreshAgain = true; return }
        refreshing = true
        Task {
            repeat {
                refreshAgain = false
                await refreshNow()
            } while refreshAgain
            refreshing = false
        }
    }

    /// Awaits one load. For the self-test and snapshots.
    func refreshNow() async {
        let readIsOver = activity.readFinishedAt != nil
        guard !showsSample, let snapshot = try? await engine.usageSnapshot(), !showsSample else { return }
        let now = Store.today
        last24h = (try? await engine.totalsByAgent(since: now.addingTimeInterval(-24 * 3600))) ?? [:]
        last48h = (try? await engine.totalsByAgent(since: now.addingTimeInterval(-48 * 3600))) ?? last24h
        agentStatuses = (try? await engine.agents()) ?? agentStatuses
        // Ticket 09: whatever the filter, the agents whose logs changed form.
        if !holdsFormatAlerts { formatAlerts = (try? await engine.formatAlerts()) ?? formatAlerts }
        loadedAt = now
        if discreet { extendNumbers(with: snapshot) }
        fullReport = UsageReport(snapshot: snapshot, today: DayKey(now), numbers: discreet ? numbers : nil)
        countedAgents = snapshot.agentsWithResponses
        report = fullReport.only(agent)
        loaded = true
        loadedAfterRead = readIsOver
        rebuild()
        onLoaded?()
        startTicking()
    }

    /// Snapshots only: the pages on made-up figures, with no engine (five
    /// agents, fifteen models). nil goes back to the real ones.
    func showSample(_ sample: SampleUsage?) async {
        showsSample = sample != nil
        guard let sample else {
            seenModels = SeenModels(ids: Preferences.defaults.stringArray(forKey: Self.seenModelsKey) ?? [])
            await refreshNow()
            return
        }
        seenModels = SeenModels()
        agentStatuses = sample.statuses
        fullReport = UsageReport(snapshot: sample.snapshot, today: sample.today)
        countedAgents = sample.snapshot.agentsWithResponses
        report = fullReport.only(agent)
        rebuild()
    }

    /// Snapshots only: an agent in a state the fake logs do not have.
    func showStatuses(_ statuses: [AgentStatus]) { agentStatuses = statuses }

    /// Shows one agent on every page, or every agent (nil). The pages are
    /// built again from the snapshot already loaded: nothing is read again.
    func setAgent(_ agent: AgentID?) {
        guard agent != self.agent else { return }
        self.agent = agent
        report = fullReport.only(agent)
        rebuild()
    }

    /// The 24 last hours and the 24 before them, of the filter's agent.
    private func dayFigures() -> (last: Totals, previous: Totals) {
        func pick(_ byAgent: [AgentID: Totals]) -> Totals {
            if let agent { return byAgent[agent] ?? Totals() }
            return byAgent.values.reduce(into: Totals()) { $0.add($1) }
        }
        let last = pick(last24h), both = pick(last48h)
        return (last, Totals(responses: max(0, both.responses - last.responses), cost: max(0, both.cost - last.cost)))
    }

    /// Vue d'ensemble of every agent, whatever the filter (the widget).
    func unfilteredOverview() -> Overview {
        guard agent != nil else { return overview }
        let last = last24h.values.reduce(into: Totals()) { $0.add($1) }, both = last48h.values.reduce(into: Totals()) { $0.add($1) }
        return fullReport.overview(last24h: last, previous24h: Totals(responses: max(0, both.responses - last.responses),
                                                                      cost: max(0, both.cost - last.cost)))
    }

    /// Loads again every 5 minutes, so the 24 last hours keep sliding when
    /// Claude Code is idle.
    private func startTicking() {
        guard ticking == nil else { return }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                self?.tick()
            }
        }
    }

    /// Every 5 minutes. With no window, new answers wait for this turn
    /// (`Background.nobodyLooks`): the map is loaded again first, then the
    /// pages, and the widget gets both.
    func tick() {
        if Background.nobodyLooks { activity.requestRefresh() } else { requestRefresh() }
    }

    private func rebuild() {
        let day = dayFigures()
        overview = report.overview(last24h: day.last, previous24h: day.previous)
        projects = report.projects(period)
        periodTotals = report.totals(period)
        models = report.models(period)
        modelSeries = report.modelSeries(period)
        // Every agent's models, whatever the filter: a model keeps its color, and an agent's detail has its own.
        if seenModels.extend(with: fullReport.models(.all)), !showsSample {
            Preferences.defaults.set(seenModels.ids, forKey: Self.seenModelsKey)
        }
        modelPlaces = seenModels.places
        hours = report.hours(period)
        weekdays = report.weekdays(period)
        streaks = report.streaks
        agentLines = fullReport.agents(period, statuses: agentStatuses)
        agentShares = fullReport.agentShares(from: Period.days30.firstDay(today: fullReport.today))
        updateDayDetail()
    }

    /// Follows the day clicked on the map (S-019).
    func updateDayDetail() {
        dayDetail = activity.selectedDay.map(report.dayDetail)
    }

    /// False when the period has no response: « Mes habitudes » says so instead of empty charts.
    var hasHabits: Bool { hours.contains { $0.totals.responses > 0 } }

    /// The color of a model, the same on every page and for every period.
    func color(of model: String) -> Color { ModelColor.color(place: modelPlaces[model]) }

    // MARK: What the pages show

    /// The projects in the order of the table's headers.
    var sortedProjects: [ProjectUsage] {
        let base = projects   // already by cost, then tokens, then path
        return projectOrder.first.map { order in
            order.keyPath == \ProjectUsage.cost && order.order == .reverse ? base : base.sorted(using: projectOrder)
        } ?? base
    }

    var sortedModels: [ModelUsage] {
        modelOrder.first.map { order in
            order.keyPath == \ModelUsage.cost && order.order == .reverse ? models : models.sorted(using: modelOrder)
        } ?? models
    }

    /// Two agents or more have responses: the filter, the share of each agent
    /// and the Agents column of Projets show (ticket 08).
    var hasSeveralAgents: Bool { countedAgents.count >= 2 }

    /// The share of each agent and the Agents column show: several agents,
    /// and the filter on every agent (on one, they would say only its name).
    var comparesAgents: Bool { hasSeveralAgents && agent == nil }

    var sortedAgents: [AgentUsage] {
        agentOrder.first.map { order in
            order.keyPath == \AgentUsage.cost && order.order == .reverse ? agentLines : agentLines.sorted(using: agentOrder)
        } ?? agentLines
    }

    /// The open agent of the Agents page, in this period.
    var selectedAgentLine: AgentUsage? {
        guard let id = selectedAgent else { return nil }
        return agentLines.first { $0.id == id }
    }

    /// The report of the open agent, whatever the filter.
    func agentReport(_ id: AgentID) -> UsageReport { fullReport.only(id) }

    /// What each agent made in one project over the period (its detail).
    func agentShares(project id: ProjectUsage.ID) -> [AgentShare] { fullReport.agentShares(project: id, period: period) }

    /// The open project in this period, nil when it has no response in it.
    var selected: ProjectUsage? {
        guard let id = selectedProject else { return nil }
        return projects.first { $0.id == id }
    }

    /// The open project's name and dates, even when the period hides it.
    var selectedAnyPeriod: ProjectUsage? {
        guard let id = selectedProject else { return nil }
        // A project of the other agent only, when the filter changed: its name, and no response.
        return selected ?? report.project(id, period: .all) ?? fullReport.project(id, period: .all)
    }

    func series(project id: ProjectUsage.ID) -> [SeriesPoint] { report.series(project: id, period: period) }
    func models(project id: ProjectUsage.ID) -> [ModelUsage] { report.models(project: id, period: period) }

    /// The 12 last weeks of the map, colored like the Activité page (same
    /// measure, same cut points as the year).
    var miniMapData: HeatmapData {
        let year = activity.data
        return HeatmapData(layout: HeatmapLayout(today: year.layout.today, columns: 12),
                           usage: activity.usage, measure: activity.measure, scale: year.scale)
    }

    /// The cases the 12 weeks show, as an amount (P-025): from the first one to today.
    var weeksScope: AmountScope { AmountScope(.lastDays(miniMapData.layout.days.count, today: report.today), agent: agent) }

    /// The days the charts start and end on.
    var chartRange: ClosedRange<DayKey> { chartRange(of: report) }

    /// The days a chart of this report starts and ends on (an agent's detail: its own report).
    func chartRange(of report: UsageReport) -> ClosedRange<DayKey> { report.firstDay(of: period)...report.today }
}

/// The 12 weeks of Vue d'ensemble: the same drawing as the Activité map, with
/// its own case under the mouse.
@Observable
final class MiniMapModel: HeatmapSource {
    var data: HeatmapData
    var hoverDay: DayKey?
    var focusDay: DayKey?
    var bubbleDismissed = false
    /// The small map opens no detail.
    var selectedDay: DayKey? { get { nil } set {} }
    func toggleDetail(_ day: DayKey) { onClick?(day) }
    /// What a click on a day does on Vue d'ensemble.
    @ObservationIgnored var onClick: ((DayKey) -> Void)?
    func closeDetail() {}

    init(data: HeatmapData) { self.data = data }

    func sentence(for day: DayKey) -> String { data.sentence(for: day) }
}

/// View > Agent lives in the app's commands, which do not follow an
/// `@Observable`: the filter's choice and the agents it offers (none when
/// the filter does not show).
@MainActor
final class AgentMenuState: ObservableObject {
    static let shared = AgentMenuState()
    @Published private(set) var choice: AgentID?
    @Published private(set) var agents: [AgentID] = []
    func update(choice: AgentID?, agents: [AgentID]) {
        if self.choice != choice { self.choice = choice }
        if self.agents != agents { self.agents = agents }
    }
}

/// View > Période lives in the app's commands, which do not follow an
/// `@Observable`. This mirror is what they watch, like `MeasureMenuState`.
@MainActor
final class PeriodMenuState: ObservableObject {
    static let shared = PeriodMenuState()
    @Published private(set) var period: Period = .standard
    func update(_ period: Period) { if self.period != period { self.period = period } }
}
