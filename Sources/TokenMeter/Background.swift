import AppKit
import Observation
import ServiceManagement
import TokenMeterKit

/// Token Meter in the background, to keep the widget up to date (S-025, S-026).
///
/// Closing the window does not quit: the app leaves the Dock and keeps
/// reading the logs and feeding the widget. Opening
/// Token Meter again (Finder, Spotlight, Launchpad) brings the window and the
/// Dock icon back. Command-Q quits for real.
///
/// At login, a launch agent (`LoginAgent`) opens the app with `--fond`: no
/// window, no Dock icon. Test runs (APP_STORE) never change the Dock icon and
/// write the agent's file next to their store; `dockWanted` records what they
/// would do.
enum Background {
    static let launchArgument = "--fond"

    /// Opened at login: the window stays closed.
    static var launchedHidden: Bool { CommandLine.arguments.contains(launchArgument) }

    /// True while the app wants its Dock icon (a window is open).
    private(set) static var dockWanted = !launchedHidden

    /// The windows that count: the main window and Settings, not panels or menus.
    static func visibleWindows(excluding closing: NSWindow? = nil) -> [NSWindow] {
        NSApp.windows.filter { $0 !== closing && $0.isVisible && !($0 is NSPanel) && $0.canBecomeKey && $0.level == .normal }
    }

    /// After a window closed: no window left, no Dock icon.
    static func windowClosed(_ window: NSWindow) {
        guard visibleWindows(excluding: window).isEmpty else { return }
        setDock(false)
    }

    /// Ticket 09 (chapter 7, at rest): no window open, so only the widget
    /// shows figures. They are not computed again after each new answer then,
    /// but every 5 minutes (`UsageModel.tick`), often enough for a widget
    /// redrawn every 10 minutes at most. The logs are still read at once.
    static var nobodyLooks: Bool { visibleWindows().isEmpty }

    /// A window is shown again (reopen, Settings): the Dock icon comes back.
    static func windowShown() {
        setDock(true)
    }

    private static func setDock(_ wanted: Bool) {
        guard dockWanted != wanted else { return }
        dockWanted = wanted
        guard !Store.isOverridden else { return }
        NSApp.setActivationPolicy(wanted ? .regular : .accessory)
        if wanted { NSApp.activate() }
    }
}

/// `TokenMeter --login`, what the launch agent runs: opens the app like the
/// Finder would, without a window, then quits. macOS then knows a single Token
/// Meter: opening it by hand brings back the one already there, and removing
/// the agent never closes it. Does nothing when Token Meter already runs.
enum LoginRelay {
    static var requested: Bool { CommandLine.arguments.contains(LoginAgent.argument) }

    static func run() {
        let app = Bundle.main.bundleURL.standardizedFileURL
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .contains { $0.processIdentifier != getpid() && $0.bundleURL?.standardizedFileURL == app }
        guard !running, !Store.isOverridden else { return }
        let how = NSWorkspace.OpenConfiguration()
        // No window from the last session either, nor the question macOS asks after a crash.
        how.arguments = [Background.launchArgument, "-ApplePersistenceIgnoreState", "YES"]
        how.activates = false
        how.addsToRecentItems = false
        let opened = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: app, configuration: how) { @Sendable _, _ in opened.signal() }
        _ = opened.wait(timeout: .now() + 30)
    }
}

/// Réglages > Général : « Ouvrir Token Meter à la connexion » (S-026).
@Observable
final class LoginItem {
    enum State: Equatable {
        case off, on
        /// The file is there, but the person turned it off in System Settings.
        case needsApproval
        case failed(String)
    }

    private(set) var state: State = .off
    /// A failure, for Help > Report a Problem.
    @ObservationIgnored var onFailure: ((any Error) -> Void)?
    /// Test runs write next to their store, never in the person's folder.
    let agent = LoginAgent(
        folder: Store.isOverridden ? URL(fileURLWithPath: Store.url.path + "-LaunchAgents", isDirectory: true) : LoginAgent.standardFolder,
        program: Bundle.main.executableURL ?? Bundle.main.bundleURL)

    init() {
        _ = try? agent.followApp()
        reload()
    }

    var isOn: Bool {
        get { state == .on || state == .needsApproval }
        set { set(newValue) }
    }

    func reload() {
        guard agent.isInstalled else {
            if case .failed = state {} else { state = .off }
            return
        }
        let refused = !Store.isOverridden && SMAppService.statusForLegacyPlist(at: agent.file) == .requiresApproval
        state = refused ? .needsApproval : .on
    }

    private func set(_ on: Bool) {
        state = .off
        do {
            if on { try agent.install() } else { try agent.remove() }
            reload()
        } catch {
            state = .failed(error.localizedDescription)
            onFailure?(error)
        }
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
