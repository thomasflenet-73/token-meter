import AppKit
import TokenMeterKit
import SwiftUI

// Token Meter
//   TokenMeter                      the app
//   APP_STORE=<file> TokenMeter     use another database (tests, experiments)
//   APP_LOGS=<dir> TokenMeter       read Claude Code's logs in this folder only, no other agent (only with APP_STORE)
//   APP_TODAY=2026-12-01 TokenMeter pretend today is this day (only with APP_STORE), for stable snapshots
//   APP_SNAPSHOT=<dir> TokenMeter   save a PNG of every sidebar page and Settings tab in light and dark mode, then quit
//   TokenMeter --fond               start without a window or Dock icon (at login, S-026)
//   TokenMeter --login              what the login agent runs: opens the app with --fond and quits (LoginRelay)
//   TokenMeter --selftest           run the self-test on a /tmp store and quit with 0 or 1 (tools/selftest.sh)
//   APP_CRASHES=<dir> TokenMeter    the crash reports Help > Report a Problem reads (only with APP_STORE, else none)
//   APP_WELCOME=1 TokenMeter        show the welcome of the first launch in a test run (only with APP_STORE)
//   APP_ACCENT=<id> TokenMeter      run with another accent from Theme.all (UI/Theme.swift)
//   APP_SHOW_WINDOWS=1 TokenMeter   show the windows of a test run (with APP_STORE they are transparent and stay behind: TestWindows)
//   APP_GRID=1 TokenMeter           draw the 8 pt grid and the layout probes over the window
//   APP_LANGUAGE=fr APP_REGION=fr_FR TokenMeter  words and numbers of another language and region (only with APP_STORE)

@main
enum Launch {
    /// Before anything of the app exists: `--login` never opens the database.
    static func main() {
        if LoginRelay.requested { return LoginRelay.run() }
        TokenMeterApp.main()
    }
}

struct TokenMeterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    /// View > Mesure does not follow an @Observable: the menu watches this mirror.
    @ObservedObject private var measureMenu = MeasureMenuState.shared
    /// View > Période, the same way.
    @ObservedObject private var periodMenu = PeriodMenuState.shared
    /// View > Mode discret, the same way.
    @ObservedObject private var discreetMenu = DiscreetMenuState.shared
    /// View > Agent, the same way (ticket 08).
    @ObservedObject private var agentMenu = AgentMenuState.shared


    init() {
        TestLanguage.apply()
        TestWindows.hideIfNeeded()
    }

    var body: some Scene {
        Window("Token Meter", id: "main") {
            ContentView()
                .environment(model)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 760, minHeight: 480)
                .background { if Background.closesFirstWindow { FirstWindowCloser() } }
        }
        .defaultSize(width: 1100, height: 720)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            CommandGroup(replacing: .newItem) {}
            AboutCommands()
            HelpCommands(model: model)
            OriginCommands(model: model)
            // P-031: what the banner of a new version does, without the mouse.
            // No `.disabled`: a menu bar item keeps the state it had at launch (the
            // self-test showed it). With no banner, ignoring does nothing.
            CommandGroup(after: .appInfo) {
                if AppModel.canCheckReleases {
                    Button(UpdateText.requestMenu) { model.copyUpdateRequest() }
                    Button(UpdateText.copyMenu) { model.copyUpdateCommand() }
                    Button(UpdateText.ignore) { model.ignoreRelease() }
                }
            }
            CommandGroup(after: .sidebar) {
                Menu("Measure") {
                    ForEach(Array(Measure.allCases.enumerated()), id: \.element) { index, measure in
                        Toggle(measure.title, isOn: Binding(
                            get: { measureMenu.measure == measure },
                            set: { _ in model.activity.measure = measure }))
                            .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option])
                    }
                }
                Menu("Period") {
                    ForEach(Array(Period.allCases.enumerated()), id: \.element) { index, period in
                        Toggle(period.title, isOn: Binding(
                            get: { periodMenu.period == period },
                            set: { _ in model.usage.period = period }))
                            .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .control])
                    }
                }
                // Ticket 08: the filter by agent, without the mouse. One fixed item per agent Token Meter
                // can read (SwiftUI does not add items to a menu bar menu after launch), each with its own
                // shortcut; an agent without responses, or the filter hidden (one agent), does nothing.
                Menu("Agent") {
                    Toggle(AgentText.all(), isOn: Binding(
                        get: { agentMenu.choice == nil },
                        set: { _ in model.agentFilter = nil }))
                        .keyboardShortcut("0", modifiers: [.command, .control, .option])
                    ForEach(Array(AgentOrder.readable.prefix(9).enumerated()), id: \.element) { index, agent in
                        Toggle(AgentNames.name(agent), isOn: Binding(
                            get: { agentMenu.choice == agent },
                            set: { _ in if model.filters(by: agent) { model.agentFilter = agent } }))
                            .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .control, .option])
                        // No `.disabled`: a menu bar item keeps the state it had at launch (the self-test showed it).
                    }
                }
                // S-019: opens the Activité page on the detail of the case the keyboard is on (today at first), or closes it.
                Button("Day Detail") {
                    model.sidebar = .activite
                    model.activity.toggleDetail(model.activity.focusDay ?? DayKey(Store.today))
                }
                .keyboardShortcut("d", modifiers: .command)
                // Ticket 03b: the project's detail also closes from the menu bar (Escape in the page).
                // Ticket 08: the same for an agent's detail. No `.disabled` on either: a menu bar item
                // keeps the state it had at launch (the self-test showed both greyed with a detail open).
                // With no detail open, they do nothing.
                Button("Close Project Detail") { model.usage.selectedProject = nil }
                Button("Close Agent Detail") { model.usage.selectedAgent = nil }
                Divider()
                // P-027: project names replaced by numbers, to show the screen.
                Toggle("Discreet Mode", isOn: Binding(get: { discreetMenu.on }, set: { model.discreet = $0 }))
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Divider()
                // P-015: the banner of a replaced database also closes from the menu bar.
                Button("Hide Repair Notice") { model.dismissRepairNotice() }
                    .disabled(model.repairNotice == nil)
            }
        }

        Window("About Token Meter", id: AboutCommands.window) {
            AboutView()
                .themed()
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        .commandsRemoved()

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Opened at login (S-026): no icon in the Dock, not even for a moment.
        if Background.launchedHidden { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = NotificationCenter.default
        center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            guard let window = note.object as? NSWindow else { return }
            // Let the window finish closing before counting what is left.
            Task { @MainActor in Background.windowClosed(window) }
        }
        center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in Background.windowShown() }
        }
        // Test and snapshot runs (APP_STORE set) stay in the background: no Dock
        // icon, and they never take the focus from someone working on this Mac.
        // Started at login (S-026): no Dock icon until a window opens.
        if Store.isOverridden || Background.launchedHidden {
            NSApp.setActivationPolicy(.accessory)
            return
        }
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    /// S-025: closing the window keeps Token Meter running for the widget.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening Token Meter while it runs without a window (Finder, Spotlight,
    /// Launchpad, Dock): SwiftUI opens the window again, and the Dock icon comes back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Background.windowShown()
        return true
    }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}

/// Where the data lives, and where the logs are read from.
///   database: ~/Library/Application Support/Token Meter/TokenMeter.sqlite
///   logs:     every agent's folders (LogEngine.standard), read only, never written
enum Store {
    nonisolated private static let env = ProcessInfo.processInfo.environment

    /// True when APP_STORE points somewhere else (tests, snapshots, self-test).
    nonisolated static var isOverridden: Bool {
        !(env["APP_STORE"] ?? "").isEmpty
    }

    nonisolated static var url: URL {
        if let path = env["APP_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        let dir = URL.applicationSupportDirectory.appending(path: "Token Meter", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "TokenMeter.sqlite")
    }

    /// The prices kept beside the database (P-014): `Prices/` next to it. A
    /// test store keeps its own (`<store>-prices/`): test stores share /tmp.
    static var pricesFolder: URL {
        if isOverridden { return URL(fileURLWithPath: url.path + "-prices", isDirectory: true) }
        return url.deletingLastPathComponent().appending(path: "Prices", directoryHint: .isDirectory)
    }

    /// Compteur's database, when there is one on this Mac (Réglages >
    /// Données shows its import only then). A test store uses APP_COMPTEUR.
    static var compteurSource: URL? {
        if isOverridden {
            guard let path = env["APP_COMPTEUR"], !path.isEmpty else { return nil }
            return URL(fileURLWithPath: path)
        }
        let source = CompteurImport.defaultSource
        return FileManager.default.fileExists(atPath: source.path) ? source : nil
    }

    /// The folder the person chose for an agent in Réglages > Agents, nil for the folders found.
    nonisolated static func chosenFolder(_ agent: AgentID) -> URL? {
        Preferences.defaults.string(forKey: "agents.folder.\(agent.rawValue)").map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static func setChosenFolder(_ agent: AgentID, _ folder: URL?) {
        let key = "agents.folder.\(agent.rawValue)"
        if let folder { Preferences.defaults.set(folder.path, forKey: key) } else { Preferences.defaults.removeObject(forKey: key) }
    }

    /// Claude Code's logs. APP_LOGS is honored only with a test store, so fake
    /// logs never land in the real database.
    static var logsFolder: URL {
        customLogs ?? URL.homeDirectory.appending(path: ".claude/projects", directoryHint: .isDirectory)
    }

    /// APP_LOGS, with a test store only.
    nonisolated static var customLogs: URL? {
        guard isOverridden, let path = env["APP_LOGS"], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// APP_CODEX_HOME, with a test store only: the fake Codex home the
    /// self-test and snapshots also read (tools/env.sh sets it).
    nonisolated static var customCodexHome: URL? {
        guard isOverridden, let path = env["APP_CODEX_HOME"], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Codex's home in a test run: APP_CODEX_HOME, else an empty folder
    /// beside the store, so Codex is listed without changing any total.
    nonisolated static var testCodexHome: URL {
        customCodexHome ?? URL(fileURLWithPath: url.path + "-codex", isDirectory: true)
    }

    /// The engine: Claude Code in APP_LOGS (and Codex in APP_CODEX_HOME) for
    /// tests and snapshots, else every agent in its usual folders. A folder
    /// chosen in Réglages > Agents comes before both.
    static func makeEngine() -> LogEngine {
        let chosen: @Sendable (AgentID) -> URL? = { Store.chosenFolder($0) }
        if let logs = customLogs {
            return LogEngine.fixed(claudeLogs: logs, codexHome: testCodexHome, databaseURL: url, chosen: chosen)
        }
        return LogEngine.standard(databaseURL: url, chosen: chosen)
    }

    /// The folders an agent reads when nothing is chosen.
    nonisolated static func foundFolders(_ agent: AgentID) -> [URL] {
        if let logs = customLogs {
            return agent == .claudeCode ? [logs] : [testCodexHome.appending(path: "sessions"), testCodexHome.appending(path: "archived_sessions")]
        }
        return LogEngine.foundFolders()[agent] ?? []
    }

    /// "Today" for the heatmap: APP_TODAY (yyyy-MM-dd, test store only), else now.
    static var today: Date {
        if isOverridden, let text = env["APP_TODAY"], !text.isEmpty {
            let parser = DateFormatter()
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.timeZone = .current
            parser.dateFormat = "yyyy-MM-dd HH:mm"
            if let date = parser.date(from: text + " 18:00") { return date }
        }
        return .now
    }
}

/// Tests and snapshots choose the language and the region (only with
/// APP_STORE): APP_LANGUAGE=en APP_REGION=en_FR. Passing -AppleLanguages on
/// the command line would do the same, but then SwiftUI opens no window.
enum TestLanguage {
    static func apply() {
        let env = ProcessInfo.processInfo.environment
        guard Store.isOverridden else { return }
        var domain = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        if let language = env["APP_LANGUAGE"], !language.isEmpty { domain["AppleLanguages"] = [language] }
        if let region = env["APP_REGION"], !region.isEmpty { domain["AppleLocale"] = region }
        UserDefaults.standard.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)
    }
}
