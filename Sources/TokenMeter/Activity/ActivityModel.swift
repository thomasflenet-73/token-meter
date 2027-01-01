import AppKit
import TokenMeterKit
import Foundation
import SwiftUI

/// What the Activité page shows and remembers: the usage per day, the
/// measure, the reading banner. It talks to the engine only through
/// `UsageEngine`.
@Observable
final class ActivityModel: HeatmapSource {
    /// The banner above the map (S-003).
    enum Banner: Equatable {
        case hidden
        case reading(done: Int, total: Int)
        case finished(sessions: Int)
    }

    /// The measure (S-006) is kept in `UserDefaults.standard`, or in a test
    /// suite when the store is overridden, so the self-test can read it back.
    enum MeasureStore {
        static let key = "activity.measure"
        static var defaults: UserDefaults { Preferences.defaults }
        static func load() -> Measure {
            defaults.string(forKey: key).flatMap(Measure.init(rawValue:)) ?? .dollars
        }
        static func save(_ measure: Measure) { defaults.set(measure.rawValue, forKey: key) }
        static func reset() { defaults.removeObject(forKey: key) }
    }

    @ObservationIgnored private let engine: any UsageEngine
    @ObservationIgnored private var todayDate: Date
    @ObservationIgnored private var started = false
    /// True once the engine sent a `.reading`: this launch is a first read.
    @ObservationIgnored private(set) var sawReading = false
    /// True once a read is over (`.finished` or `.noLogs`), and when it happened.
    @ObservationIgnored private(set) var readFinishedAt: Date?
    /// How many `.updated` arrived (S-008).
    @ObservationIgnored private(set) var updates = 0
    @ObservationIgnored private var collapseTask: Task<Void, Never>?
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private var lastRefresh = Date.distantPast
    /// Called after every new load of the totals, so the other pages follow (M2).
    @ObservationIgnored var onRefresh: (() -> Void)?
    /// How long "1,512 sessions read" stays before the banner folds.
    @ObservationIgnored var collapseDelay: Duration = .seconds(3)

    /// The usage per day of the filter's agent (ticket 08), every agent when none is.
    private(set) var usage: [DayKey: DayUsage] = [:] {
        didSet { if firstDataAt == nil, !usage.isEmpty { firstDataAt = .now } }
    }
    /// The usage per day of each agent, as the engine gave it.
    @ObservationIgnored private(set) var usageByAgent: [AgentID: [DayKey: DayUsage]] = [:]
    /// Every agent together, whatever the filter (the widget).
    @ObservationIgnored private(set) var allUsage: [DayKey: DayUsage] = [:]
    /// The agent of the filter, nil for every agent. The map's levels follow it.
    @ObservationIgnored private(set) var agent: AgentID?

    /// Shows one agent's days, or every agent's (nil), without reading again.
    func setAgent(_ agent: AgentID?) {
        guard agent != self.agent else { return }
        self.agent = agent
        usage = agent.map { usageByAgent[$0] ?? [:] } ?? allUsage
        rebuild()
    }

    /// Takes a new load from the engine.
    private func take(_ byAgent: [AgentID: [DayKey: DayUsage]]) {
        usageByAgent = byAgent
        var all: [DayKey: DayUsage] = [:]
        for days in byAgent.values { all.merge(days) { $0.adding($1) } }
        allUsage = all
        usage = agent.map { byAgent[$0] ?? [:] } ?? all
        rebuild()
    }
    /// When the map first had numbers in this launch (S-007).
    @ObservationIgnored private(set) var firstDataAt: Date?
    /// New answers arrived while no window was open (ticket 09).
    @ObservationIgnored private(set) var staleWhileHidden = false
    private(set) var banner: Banner = .hidden
    /// The engine found no journal of any agent and waits for the first one (P-020).
    private(set) var noLogs = false
    /// Paths of journals the engine could not open.
    private(set) var unreadable: [String] = []
    private(set) var data: HeatmapData
    /// The case under the mouse, and the case the keyboard is on (S-005).
    var hoverDay: DayKey?
    var focusDay: DayKey?
    /// Escape hides the bubble until the mouse or the arrows move again.
    var bubbleDismissed = false
    /// The day whose detail is open under the map (S-019).
    var selectedDay: DayKey? {
        didSet { if selectedDay != oldValue { onSelect?() } }
    }
    /// Called when the open day changes, so the detail follows.
    @ObservationIgnored var onSelect: (() -> Void)?

    var measure: Measure {
        didSet {
            guard measure != oldValue else { return }
            MeasureStore.save(measure)
            MeasureMenuState.shared.update(measure)
            rebuild()
        }
    }

    init(engine: any UsageEngine, today: Date) {
        self.engine = engine
        todayDate = today
        let measure = MeasureStore.load()
        self.measure = measure
        data = HeatmapData(layout: HeatmapLayout(today: DayKey(today)), usage: [:], measure: measure)
        MeasureMenuState.shared.update(measure)
    }

    /// Starts the engine once and follows its events.
    func start() {
        guard !started else { return }
        started = true
        let stream = engine.start()
        Task {
            for await event in stream { apply(event) }
        }
        requestRefresh()
        let center = NotificationCenter.default
        Task { [weak self] in
            for await _ in center.notifications(named: NSWindow.didBecomeKeyNotification) { self?.windowCameBack() }
        }
        // A window left open at midnight (or a changed clock or time zone) moves to the new day by itself.
        let changes = [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange]
        for name in changes {
            Task { [weak self] in
                for await _ in center.notifications(named: name) { self?.dayChanged() }
            }
        }
    }

    /// Starts the engine again (a folder changed, a restore, « Tout effacer »)
    /// and follows the new run; the stream of the run before ends by itself.
    /// The read that follows is shown like a first read when it is one.
    func restart() {
        guard started else { start(); return }
        readFinishedAt = nil
        sawReading = false
        unreadable = []
        let stream = engine.start()
        Task {
            for await event in stream { apply(event) }
        }
        requestRefresh()
    }

    /// Recomputes "today" (Store.today, so snapshots and the self-test keep their fixed day) and the map.
    func dayChanged() {
        rebuild()
        requestRefresh()
    }

    func apply(_ event: EngineEvent) {
        switch event {
        case .reading(let done, let total):
            sawReading = true
            collapseTask?.cancel()
            banner = .reading(done: done, total: total)
            if Date.now.timeIntervalSince(lastRefresh) > 0.5 { refreshIfSomeoneLooks() }
        case .finished(let sessions, let paths):
            if readFinishedAt == nil { readFinishedAt = .now }
            noLogs = false
            unreadable = paths
            requestRefresh()
            guard sawReading || !paths.isEmpty else { return }
            banner = .finished(sessions: sessions)
            collapseTask?.cancel()
            // Journals that were skipped keep the banner: the message must not vanish unread.
            guard paths.isEmpty else { return }
            collapseTask = Task { [collapseDelay] in
                try? await Task.sleep(for: collapseDelay)
                if !Task.isCancelled { banner = .hidden }
            }
        case .updated:
            updates += 1
            refreshIfSomeoneLooks()
        case .noLogs:
            if readFinishedAt == nil { readFinishedAt = .now }
            noLogs = true
            banner = .hidden
            // The database may have changed without any log (an erase finished at launch).
            requestRefresh()
        }
    }

    func dismissBanner() {
        collapseTask?.cancel()
        banner = .hidden
    }

    /// A click on a case opens its detail; a click on the same case closes it (S-019).
    func toggleDetail(_ day: DayKey) {
        selectedDay = selectedDay == day ? nil : day
    }

    /// Escape, or the close button of the panel.
    func closeDetail() { selectedDay = nil }

    /// The sentence of a case: the same for the bubble and for VoiceOver.
    func sentence(for day: DayKey) -> String { data.sentence(for: day) }

    /// After new answers: loads the totals again, or, with no window
    /// (`Background.nobodyLooks`), waits until one comes back or the next 5-minute turn.
    func refreshIfSomeoneLooks() {
        if Background.nobodyLooks { staleWhileHidden = true; return }
        requestRefresh()
    }

    /// A window became key: what arrived while none was open is loaded now,
    /// and figures older than the pages' own 5-minute tick are brought up to date.
    private func windowCameBack() {
        guard staleWhileHidden || Date.now.timeIntervalSince(lastRefresh) > 300 else { return }
        staleWhileHidden = false
        requestRefresh()
    }

    /// Loads the totals again. Concurrent calls fold into one more pass.
    func requestRefresh() {
        if refreshing { refreshAgain = true; return }
        refreshing = true
        Task {
            repeat {
                refreshAgain = false
                lastRefresh = .now
                if let fresh = try? await engine.dailyUsageByAgent() { take(fresh) }
                onRefresh?()
            } while refreshAgain
            refreshing = false
        }
    }

    /// Waits until the engine's first read of this launch is over, then loads
    /// the totals. For the self-test and snapshots.
    func waitForRead(timeout: Duration = .seconds(60)) async {
        let end = ContinuousClock.now + timeout
        while readFinishedAt == nil, ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(50))
        }
        await refreshNow()
    }

    /// Awaits one refresh. For the self-test and snapshots.
    func refreshNow() async {
        if let fresh = try? await engine.dailyUsageByAgent() { take(fresh) }
    }

    private func rebuild() {
        todayDate = Store.today
        let day = DayKey(todayDate)
        let layout = day == data.layout.today ? data.layout : HeatmapLayout(today: day)
        data = HeatmapData(layout: layout, usage: usage, measure: measure)
    }
}

/// View > Mesure lives in the app's commands, which do not follow an
/// `@Observable`. This mirror is what they watch (skill swift-swiftui, "Menu commands").
@MainActor
final class MeasureMenuState: ObservableObject {
    static let shared = MeasureMenuState()
    @Published private(set) var measure: Measure = .dollars
    func update(_ measure: Measure) { if self.measure != measure { self.measure = measure } }
}

extension Measure {
    /// The word on the picker and in the menu (glossary: « Mesure »).
    var title: String {
        switch self {
        case .dollars: String(localized: "Dollars", comment: "Measure of the heatmap")
        case .tokens: String(localized: "Tokens", comment: "Measure of the heatmap")
        case .responses: String(localized: "Responses", comment: "Measure of the heatmap")
        }
    }
}
