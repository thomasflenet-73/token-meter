import Foundation
import TokenMeterKit

/// The sidebar pages, in sidebar order. Snapshot mode walks through every case.
/// The raw values are kept in the preferences and name the snapshots: never translate them.
enum SidebarItem: String, CaseIterable, Identifiable {
    case vueEnsemble
    case activite
    case projets
    case agents
    case modeles

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vueEnsemble: String(localized: "Overview", comment: "Sidebar page")
        case .activite: String(localized: "Activity", comment: "Sidebar page")
        case .projets: String(localized: "Projects", comment: "Sidebar page")
        case .agents: String(localized: "Agents", comment: "Sidebar page")
        case .modeles: String(localized: "Models", comment: "Sidebar page")
        }
    }

    var symbol: String {
        switch self {
        case .vueEnsemble: "gauge.with.dots.needle.50percent"
        case .activite: "square.grid.3x3.fill"
        case .projets: "folder"
        case .agents: "terminal"
        case .modeles: "sparkles"
        }
    }
}

/// Where choices are remembered: `UserDefaults.standard`, or a test suite
/// when the store is overridden, so test and snapshot runs never change what
/// the person sees and the self-test can read its choices back. One suite per
/// store: two tickets tested at the same time never change each other's choices.
enum Preferences {
    nonisolated static var defaults: UserDefaults {
        Store.isOverridden ? (UserDefaults(suiteName: "org.tokenmeter.app.tests.\(Store.url.deletingPathExtension().lastPathComponent)") ?? .standard) : .standard
    }

    /// The last page opened (S-010), Vue d'ensemble the first time.
    enum Page {
        static let key = "sidebar.page"
        static func load() -> SidebarItem { defaults.string(forKey: key).flatMap(SidebarItem.init(rawValue:)) ?? .vueEnsemble }
        static func save(_ page: SidebarItem) { defaults.set(page.rawValue, forKey: key) }
        static func reset() { defaults.removeObject(forKey: key) }
    }

    /// The period of Projets, Modèles and « Mes habitudes » (S-015, M3), 30 jours the first time.
    enum PeriodChoice {
        static let key = "usage.period"
        static func load() -> Period { defaults.string(forKey: key).flatMap(Period.init(rawValue:)) ?? .standard }
        static func save(_ period: Period) { defaults.set(period.rawValue, forKey: key) }
        static func reset() { defaults.removeObject(forKey: key) }
    }
}

/// App-wide state that menus, toolbars, and views share.
@Observable
final class AppModel {
    /// The engine that reads Claude Code's logs into Token Meter's own database
    /// (TokenMeterKit/LogEngine.swift). One for the whole app.
    @ObservationIgnored let engine: LogEngine
    /// The Activité page's state; it starts the engine and follows its events.
    let activity: ActivityModel
    /// Vue d'ensemble, Projets and Modèles (M2), loaded again after every load of the map.
    let usage: UsageModel
    /// The desktop widget's file (S-027), written after every load.
    @ObservationIgnored let widget: WidgetFeed
    /// « Ouvrir Token Meter à la connexion » (S-026).
    let loginItem = LoginItem()
    /// The prices (P-014): the table kept beside the database, refreshed once a
    /// day from models.dev (LiteLLM if it fails). Test and snapshot runs get
    /// one whose download always fails, beside their store: they never go on
    /// the network, and Réglages > Prix works on their own files.
    @ObservationIgnored let prices: PriceUpdater?
    /// True for the test runs' updater, which never downloads anything.
    @ObservationIgnored let pricesOffline: Bool

    /// Mode discret (P-027): project names replaced by « Projet 1 »… on every
    /// page. Kept for the next launch, so a screen shown again stays discreet.
    var discreet: Bool {
        didSet {
            guard discreet != oldValue else { return }
            Preferences.defaults.set(discreet, forKey: Self.discreetKey)
            DiscreetMenuState.shared.update(discreet)
            usage.setDiscreet(discreet)
            // The widget follows at once, not at its next turn: it may show projects on the desktop.
            widget.reloadNow()
        }
    }
    static let discreetKey = "discreet.on"

    /// The filter by agent (ticket 08): one agent on every page, nil for
    /// every agent. Kept from page to page, not from one launch to the next:
    /// the app always opens on every agent. It goes back to every agent when
    /// its agent is cut or has no response anymore.
    var agentFilter: AgentID? = nil {
        didSet {
            guard agentFilter != oldValue else { return }
            AgentMenuState.shared.update(choice: agentFilter, agents: usage.hasSeveralAgents ? usage.countedAgents : [])
            usage.setAgent(agentFilter)
            activity.setAgent(agentFilter)
        }
    }

    /// The filter shows: two agents or more have responses.
    var showsAgentFilter: Bool { usage.hasSeveralAgents }

    /// The filter can show this agent: it shows, and the agent has responses (the menu's items).
    func filters(by agent: AgentID) -> Bool { usage.hasSeveralAgents && usage.countedAgents.contains(agent) }

    /// After every load: an agent cut or gone takes the filter back to every agent.
    private func followAgents() {
        if let agentFilter, !usage.hasSeveralAgents || !usage.countedAgents.contains(agentFilter) { self.agentFilter = nil }
        AgentMenuState.shared.update(choice: agentFilter, agents: usage.hasSeveralAgents ? usage.countedAgents : [])
        if let open = usage.selectedAgent, !usage.agentLines.contains(where: { $0.id == open }) { usage.selectedAgent = nil }
    }

    /// The agents of Réglages > Agents, loaded when the tab opens or changes.
    var agents: [AgentStatus] = []
    /// The folders each agent would read with nothing chosen (asking the shell takes a moment).
    var agentFoldersFound: [AgentID: [URL]] = [:]
    /// Snapshots only: the model whose price sheet Réglages > Prix opens (nil closes it).
    var priceSheetRequest: String?

    /// The database was damaged and replaced (P-015): said above every page until closed.
    var repairNotice: RepairNotice?
    /// Files an erase cut short could not delete: a banner names the first until it is gone.
    var unfinishedErase: [String] = []
    /// Snapshots set the banner by hand: the store's own notice must not replace it.
    var holdsRepairNotice = false

    /// Looks for a newer version once a day (P-031, `Updates.swift`).
    @ObservationIgnored let releases: ReleaseChecker = AppModel.makeReleaseChecker()
    /// The newer version the banner announces, nil when there is none or it was ignored.
    var release: Release?
    /// The newer version, ignored or not: Settings > General still gives its command.
    var newerRelease: Release?
    /// Snapshots set the banner by hand.
    @ObservationIgnored var holdsRelease = false

    /// Help > Report a Problem (P-035): the sheet on the main window.
    var showsReport: Bool {
        get { sheet == .report }
        set { if newValue { sheet = .report } else if sheet == .report { sheet = nil } }
    }

    /// The sheet of the main window, one at a time: the problem report, or
    /// « D'où vient ce chiffre ? » (`explain`).
    var sheet: MainSheet? {
        // However it is closed, the welcome is shown once.
        didSet { if oldValue == .welcome, sheet != .welcome { Welcome.seen = true } }
    }
    /// What was last found on this Mac (the welcome, the screen without agents, Settings > Agents).
    var look: AgentLook?
    /// Snapshots and the self-test only: what `lookForAgents` finds, in place of this Mac.
    var sampleLook: AgentLook?
    /// Snapshots only: made-up figures for the panel that explains an amount.
    @ObservationIgnored var sampleOrigin: AmountOrigin?

    var sidebar: SidebarItem? {
        didSet { if let sidebar, sidebar != oldValue { Preferences.Page.save(sidebar) } }
    }

    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "")
        .flatMap { SettingsTab.shown.contains($0) ? $0 : nil } ?? .general {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }

    init() {
        let engine = Store.makeEngine()
        self.engine = engine
        pricesOffline = Store.isOverridden
        if Store.isOverridden {
            prices = PriceUpdater(folder: Store.pricesFolder, fetch: { _ in throw URLError(.notConnectedToInternet) }, isEnabled: {
                Preferences.defaults.object(forKey: PriceUpdater.enabledKey) as? Bool ?? true
            })
        } else {
            prices = PriceUpdater(folder: Store.pricesFolder, isEnabled: {
                UserDefaults.standard.object(forKey: PriceUpdater.enabledKey) as? Bool ?? true
            })
        }
        discreet = Preferences.defaults.bool(forKey: Self.discreetKey)
        activity = ActivityModel(engine: engine, today: Store.today)
        usage = UsageModel(engine: engine, activity: activity)
        sidebar = Preferences.Page.load()
        activity.onRefresh = { [usage] in usage.requestRefresh() }
        activity.onSelect = { [usage] in usage.updateDayDetail() }
        widget = WidgetFeed.forStore()
        // Ticket 08: the widget shows every agent, whatever the filter of the window.
        usage.onLoaded = { [activity, usage, widget, weak self] in
            self?.followAgents()
            widget.publish(.make(usage: activity.allUsage, today: DayKey(Store.today), overview: usage.unfilteredOverview(), now: .now))
        }
        // After every load, the banner of a replaced database (P-015) follows too.
        activity.onRefresh = { [usage, weak self] in
            usage.requestRefresh()
            self?.loadRepairNotice()
        }
        // P-035: failures the pages do not show are kept for Help > Report a Problem.
        engine.onProblem { [weak self] problem in Task { @MainActor in self?.note(problem) } }
        loginItem.onFailure = { [weak self] in self?.note(Problem($0, doing: .settingLogin)) }
        // The engine starts here, not with the window: started at login, there is none (S-026).
        activity.start()
        if discreet {
            DiscreetMenuState.shared.update(true)
            usage.setDiscreet(true)
        }
        keepReleaseCurrent()
        if let prices {
            if pricesOffline {
                // Test runs: the kept table (corrections included), never a refresh.
                Task.detached(priority: .utility) {
                    let kept = await prices.table()
                    if !kept.corrections.isEmpty { await engine.setPrices(kept) }
                }
            } else {
                keepPricesCurrent(prices, engine: engine)
            }
        }
    }

    /// The kept table at launch, then a look every hour: the updater goes on
    /// the network only when its day has passed (and the switch is on).
    private func keepPricesCurrent(_ prices: PriceUpdater, engine: LogEngine) {
        Task.detached(priority: .utility) {
            let kept = await prices.table()
            if kept.models != engine.priceTable.models || !kept.corrections.isEmpty { await engine.setPrices(kept) }
            while !Task.isCancelled {
                if case .updated = await prices.refreshIfDue() { await engine.setPrices(await prices.table()) }
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    /// Asks the engine whether the database was replaced since the person last closed the banner.
    func loadRepairNotice() {
        Task {
            let notice = await engine.repairNotice()
            if !holdsRepairNotice, notice != repairNotice { repairNotice = notice }
            let left = engine.unfinishedErase()
            if !holdsRepairNotice, left != unfinishedErase { unfinishedErase = left }
        }
    }

    /// The banner of a change of format (ticket 09): the agent's detail on
    /// the Agents page, or the page itself when several agents changed.
    func showFormatAlerts() {
        sidebar = .agents
        let alerts = usage.formatAlerts
        usage.selectedAgent = alerts.count == 1 ? alerts[0].agent : nil
    }

    func dismissRepairNotice() {
        repairNotice = nil
        Task { await engine.dismissRepairNotice() }
    }
}
