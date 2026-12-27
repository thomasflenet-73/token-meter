import Foundation
import TokenMeterKit

/// The sidebar pages, in sidebar order. Snapshot mode walks through every case.
/// The raw values are kept in the preferences and name the snapshots: never translate them.
enum SidebarItem: String, CaseIterable, Identifiable {
    case vueEnsemble
    case activite
    case projets
    case modeles

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vueEnsemble: String(localized: "Overview", comment: "Sidebar page")
        case .activite: String(localized: "Activity", comment: "Sidebar page")
        case .projets: String(localized: "Projects", comment: "Sidebar page")
        case .modeles: String(localized: "Models", comment: "Sidebar page")
        }
    }

    var symbol: String {
        switch self {
        case .vueEnsemble: "gauge.with.dots.needle.50percent"
        case .activite: "square.grid.3x3.fill"
        case .projets: "folder"
        case .modeles: "sparkles"
        }
    }
}

/// Where choices are remembered: `UserDefaults.standard`, or a test suite
/// when the store is overridden, so test and snapshot runs never change what
/// the person sees and the self-test can read its choices back.
enum Preferences {
    static var defaults: UserDefaults {
        Store.isOverridden ? (UserDefaults(suiteName: "org.tokenmeter.app.tests") ?? .standard) : .standard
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
    /// day from models.dev (LiteLLM if it fails). nil for test and snapshot
    /// runs, which use the bundled table and never go on the network.
    @ObservationIgnored let prices: PriceUpdater?

    /// The database was damaged and replaced (P-015): said above every page until closed.
    var repairNotice: RepairNotice?
    /// Snapshots set the banner by hand: the store's own notice must not replace it.
    var holdsRepairNotice = false

    var sidebar: SidebarItem? {
        didSet { if let sidebar, sidebar != oldValue { Preferences.Page.save(sidebar) } }
    }

    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "")
        .flatMap { SettingsTab.shown.contains($0) ? $0 : nil } ?? .appearance {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }

    init() {
        let engine = Store.makeEngine()
        self.engine = engine
        prices = Store.isOverridden ? nil : PriceUpdater(folder: Store.pricesFolder, isEnabled: {
            UserDefaults.standard.object(forKey: PriceUpdater.enabledKey) as? Bool ?? true
        })
        activity = ActivityModel(engine: engine, today: Store.today)
        usage = UsageModel(engine: engine, activity: activity)
        sidebar = Preferences.Page.load()
        activity.onRefresh = { [usage] in usage.requestRefresh() }
        activity.onSelect = { [usage] in usage.updateDayDetail() }
        widget = WidgetFeed.forStore()
        if Features.widgetAndLogin {
            usage.onLoaded = { [activity, usage, widget] in
                widget.publish(.make(usage: activity.usage, today: DayKey(Store.today), overview: usage.overview, now: .now))
            }
        }
        // After every load, the banner of a replaced database (P-015) follows too.
        activity.onRefresh = { [usage, weak self] in
            usage.requestRefresh()
            self?.loadRepairNotice()
        }
        // The engine starts here, not with the window: started at login, there is none (S-026).
        activity.start()
        if let prices { keepPricesCurrent(prices, engine: engine) }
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
        }
    }

    func dismissRepairNotice() {
        repairNotice = nil
        Task { await engine.dismissRepairNotice() }
    }
}
