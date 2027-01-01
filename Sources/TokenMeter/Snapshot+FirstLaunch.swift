import AppKit
import TokenMeterKit
import SwiftUI

/// Ticket 14: the welcome, the screen of a Mac without agents, About, and
/// every page with Increase Contrast.
extension Snapshot {
    static let home = "/Users/demo"

    private static func settle(_ seconds: Double = 1) async { try? await Task.sleep(for: .seconds(seconds)) }
    private static var main: NSWindow? { NSApp.windows.first { $0.canBecomeMain && !$0.isSheet && $0.identifier?.rawValue != AboutCommands.window } }

    private static func look(claude: Int, codex: Int, unreadable: [UnreadableAgent] = []) -> AgentLook {
        AgentLook(found: [AgentFound(id: .claudeCode, name: "Claude Code", folders: ["\(home)/.config/claude/projects", "\(home)/.claude/projects"], sessions: claude),
                          AgentFound(id: .codex, name: "Codex", folders: ["\(home)/.codex/sessions", "\(home)/.codex/archived_sessions"], sessions: codex)],
                  unreadable: unreadable, at: Store.today)
    }

    static func firstLaunchExtras(_ model: AppModel, dir: String, mode: String) async {
        func welcome(_ name: String, _ look: AgentLook, height: Double? = nil) async {
            model.sampleLook = look
            let original = main?.contentView?.bounds.size
            if let height { main?.setContentSize(NSSize(width: 760, height: height)) }
            await model.lookForAgents()
            model.sheet = .welcome
            await settle(1.2)
            capture(to: "\(dir)/accueil-\(name)-\(mode).png", window: main?.attachedSheet)
            model.sheet = nil
            await settle()
            if let original, height != nil { main?.setContentSize(original) }
        }
        model.sidebar = .vueEnsemble
        await welcome("deux-agents", look(claude: 1512, codex: 68))
        await welcome("illisibles", look(claude: 1512, codex: 68, unreadable: UnreadableAgent.allCases))
        await welcome("codex", look(claude: 0, codex: 1), height: 480)
        // Codex's sessions with nothing to count, as with its oldest versions.
        let statuses = model.usage.agentStatuses
        model.usage.showStatuses(statuses.map { status in
            var status = status
            if status.info.id == .codex { status.responses = 0 }
            return status
        })
        await welcome("sans-releve", look(claude: 1512, codex: 68))
        model.usage.showStatuses(statuses)

        model.sampleLook = look(claude: 0, codex: 0, unreadable: [.cursor, .warp])
        await settle()
        capture(to: "\(dir)/aucun-agent-\(mode).png")
        main?.setContentSize(NSSize(width: 760, height: 720))
        await settle()
        capture(to: "\(dir)/aucun-agent-etroit-\(mode).png")
        main?.setContentSize(NSSize(width: 1100, height: 720))
        model.discreet = true
        await settle()
        capture(to: "\(dir)/aucun-agent-discret-\(mode).png")
        model.discreet = false
        model.sampleLook = nil
        model.look = nil
        await settle()
        await aboutShots(dir: dir, mode: mode)
    }

    /// Opened from its menu item, like a person would.
    private static func aboutShots(dir: String, mode: String) async {
        guard let item = SelfTest.menuItem(String(localized: "About Token Meter")) else { return print("SNAPSHOT no About menu item") }
        SelfTest.pressMenuItem(item)
        await settle()
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == AboutCommands.window }) else { return print("SNAPSHOT no About window") }
        capture(to: "\(dir)/a-propos-\(mode).png", window: window)
        window.close()
        await settle(0.5)
    }

    /// Every page, detail, sheet and Settings tab with Increase Contrast, as
    /// System Settings > Accessibility > Display turns it on.
    static func contrastShots(_ model: AppModel, dir: String, openSettings: OpenSettingsAction) async {
        let usage = model.usage
        ThemeStore.shared.samplesIncreasedContrast = true
        defer { ThemeStore.shared.samplesIncreasedContrast = false }
        for (mode, name) in [("light", NSAppearance.Name.accessibilityHighContrastAqua), ("dark", .accessibilityHighContrastDarkAqua)] {
            NSApp.appearance = NSAppearance(named: name)
            let mode = "contraste-\(mode)"
            for page in SidebarItem.allCases {
                model.sidebar = page
                await settle()
                capture(to: "\(dir)/\(page.rawValue)-\(mode).png")
            }
            model.sidebar = .projets
            usage.selectedProject = usage.projects.first?.id
            await settle()
            capture(to: "\(dir)/projets-detail-\(mode).png")
            usage.selectedProject = nil
            model.sidebar = .agents
            usage.selectedAgent = .claudeCode
            await settle()
            capture(to: "\(dir)/agents-detail-\(mode).png")
            usage.selectedAgent = nil
            model.sidebar = .activite
            let layout = model.activity.data.layout
            if let day = layout.days.last(where: { (model.activity.data.level(of: $0) ?? 0) >= 3 }) {
                model.activity.toggleDetail(day)
                await settle()
                capture(to: "\(dir)/activite-jour-\(mode).png")
                model.activity.closeDetail()
            }
            model.explain(usage.scope(.days30))
            await settle()
            capture(to: "\(dir)/origine-\(mode).png", window: main?.attachedSheet)
            model.sheet = nil
            await settle()
            await firstLaunchExtras(model, dir: dir, mode: mode)
            openSettings()
            await settle()
            for tab in SettingsTab.shown {
                model.settingsTab = tab
                await settle()
                let settings = NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet && $0.level == .normal }
                capture(to: "\(dir)/settings-\(tab.rawValue)-\(mode).png", window: settings)
            }
            NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet && $0.level == .normal }?.close()
            await settle(0.5)
        }
    }
}
