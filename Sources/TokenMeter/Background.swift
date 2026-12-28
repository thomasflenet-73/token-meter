import AppKit
import Observation
import ServiceManagement

/// What the app ships with. The desktop widget, the login agent and the life in
/// the background that feeds the widget (S-025 to S-027) are kept in the code
/// but left out of the app until ticket 13: no widget in `build.sh`, no login
/// agent in the bundle, no Général tab, no widget file, and closing the
/// window quits. Ticket 13 turns this on and packs the widget again.
enum Features {
    static let widgetAndLogin = false
}

/// Token Meter in the background, to keep the widget up to date (S-025, S-026).
/// Only with `Features.widgetAndLogin`.
///
/// Closing the window does not quit: the app leaves the Dock and keeps
/// reading the logs and feeding the widget. Opening
/// Token Meter again (Finder, Spotlight, Launchpad) brings the window and the
/// Dock icon back. Command-Q quits for real.
///
/// At login, a launch agent (`Contents/Library/LaunchAgents/<agentPlist>`,
/// registered with `SMAppService`) starts the app with `--fond`: no window, no
/// Dock icon. Test runs (APP_STORE) never change the Dock icon and never
/// register the agent; `dockWanted` and `LoginItem` record what they would do.
enum Background {
    static let launchArgument = "--fond"
    static let agentPlist = "org.tokenmeter.app.fond.plist"

    /// Started by the launch agent at login: the window stays closed.
    static var launchedHidden: Bool { CommandLine.arguments.contains(launchArgument) }

    /// True while the app wants its Dock icon (a window is open).
    private(set) static var dockWanted = !launchedHidden

    /// The windows that count: the main window and Settings, not panels or menus.
    static func visibleWindows(excluding closing: NSWindow? = nil) -> [NSWindow] {
        NSApp.windows.filter { $0 !== closing && $0.isVisible && !($0 is NSPanel) && $0.canBecomeKey && $0.level == .normal }
    }

    /// After a window closed: no window left, no Dock icon.
    static func windowClosed(_ window: NSWindow) {
        guard Features.widgetAndLogin, visibleWindows(excluding: window).isEmpty else { return }
        setDock(false)
    }

    /// Ticket 09 (chapter 7, at rest): no window open and no widget to feed,
    /// so nothing shows the pages. They are not built again after each new
    /// answer then, only when a window comes back. The logs are still read.
    static var nobodyLooks: Bool { !Features.widgetAndLogin && visibleWindows().isEmpty }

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

    /// The agent's plist inside the app, for the self-test.
    static var agentPlistURL: URL {
        Bundle.main.bundleURL.appending(path: "Contents/Library/LaunchAgents/\(agentPlist)")
    }
}

/// Réglages > Général : « Ouvrir Token Meter à la connexion » (S-026).
@Observable
final class LoginItem {
    enum State: Equatable {
        case off, on
        /// Registered, waiting for the person to allow it in System Settings.
        case needsApproval
        case failed(String)
    }

    private(set) var state: State = .off
    private let service = SMAppService.agent(plistName: Background.agentPlist)
    /// Test runs keep the choice here instead of registering the agent.
    private static let testKey = "login.item"

    init() { reload() }

    var isOn: Bool {
        get { state == .on || state == .needsApproval }
        set { set(newValue) }
    }

    func reload() {
        if Store.isOverridden {
            state = Preferences.defaults.bool(forKey: Self.testKey) ? .on : .off
            return
        }
        switch service.status {
        case .enabled: state = .on
        case .requiresApproval: state = .needsApproval
        default: if case .failed = state {} else { state = .off }
        }
    }

    private func set(_ on: Bool) {
        if Store.isOverridden {
            Preferences.defaults.set(on, forKey: Self.testKey)
            reload()
            return
        }
        do {
            if on { try service.register() } else { try service.unregister() }
            state = .off
            reload()
        } catch {
            state = .failed(error.localizedDescription)
            reload()
        }
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
