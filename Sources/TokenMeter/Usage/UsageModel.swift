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

    private(set) var report = UsageReport.empty
    /// False until the first snapshot arrived (the pages show nothing before).
    private(set) var loaded = false
    private(set) var overview = UsageReport.empty.overview(last24h: Totals())
    /// The 24 last hours, to the second; they slide even when nothing new arrives.
    @ObservationIgnored private var last24h = Totals()
    /// The 24 hours before those, for the trend of the first figure.
    @ObservationIgnored private var previous24h = Totals()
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
    /// Each priced model's color slot, by cost over all time (`ModelColor`).
    private(set) var modelSlots: [String: Int] = [:]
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
            extendNumbers(with: report.snapshot)
        } else {
            numbers = ProjectNumbers()
            Preferences.defaults.removeObject(forKey: Self.numbersKey)
        }
        report = UsageReport(snapshot: report.snapshot, today: report.today, numbers: on ? numbers : nil)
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
        guard let snapshot = try? await engine.usageSnapshot() else { return }
        let now = Store.today
        last24h = (try? await engine.totals(since: now.addingTimeInterval(-24 * 3600))) ?? Totals()
        let last48h = (try? await engine.totals(since: now.addingTimeInterval(-48 * 3600))) ?? last24h
        previous24h = Totals(responses: max(0, last48h.responses - last24h.responses), cost: max(0, last48h.cost - last24h.cost))
        loadedAt = now
        if discreet { extendNumbers(with: snapshot) }
        report = UsageReport(snapshot: snapshot, today: DayKey(now), numbers: discreet ? numbers : nil)
        loaded = true
        rebuild()
        onLoaded?()
        startTicking()
    }

    /// Loads again every 5 minutes, so the 24 last hours keep sliding when
    /// Claude Code is idle.
    private func startTicking() {
        guard ticking == nil else { return }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                self?.requestRefresh()
            }
        }
    }

    private func rebuild() {
        overview = report.overview(last24h: last24h, previous24h: previous24h)
        projects = report.projects(period)
        periodTotals = report.totals(period)
        models = report.models(period)
        modelSeries = report.modelSeries(period)
        modelSlots = ModelColor.slots(report.models(.all))
        hours = report.hours(period)
        weekdays = report.weekdays(period)
        streaks = report.streaks
        updateDayDetail()
    }

    /// Follows the day clicked on the map (S-019).
    func updateDayDetail() {
        dayDetail = activity.selectedDay.map(report.dayDetail)
    }

    /// False when the period has no response: « Mes habitudes » says so instead of empty charts.
    var hasHabits: Bool { hours.contains { $0.totals.responses > 0 } }

    /// The color of a model, the same on every page and for every period.
    func color(of model: String) -> Color { ModelColor.color(slot: modelSlots[model]) }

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

    /// The open project in this period, nil when it has no response in it.
    var selected: ProjectUsage? {
        guard let id = selectedProject else { return nil }
        return projects.first { $0.id == id }
    }

    /// The open project's name and dates, even when the period hides it.
    var selectedAnyPeriod: ProjectUsage? {
        guard let id = selectedProject else { return nil }
        return selected ?? report.project(id, period: .all)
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

    /// The days the charts start and end on.
    var chartRange: ClosedRange<DayKey> { report.firstDay(of: period)...report.today }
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
    func toggleDetail(_ day: DayKey) {}
    func closeDetail() {}

    init(data: HeatmapData) { self.data = data }

    func sentence(for day: DayKey) -> String { data.sentence(for: day) }
}

/// View > Période lives in the app's commands, which do not follow an
/// `@Observable`. This mirror is what they watch, like `MeasureMenuState`.
@MainActor
final class PeriodMenuState: ObservableObject {
    static let shared = PeriodMenuState()
    @Published private(set) var period: Period = .standard
    func update(_ period: Period) { if self.period != period { self.period = period } }
}
