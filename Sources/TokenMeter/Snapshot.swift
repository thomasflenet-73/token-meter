import AppKit
import TokenMeterKit
import TokenMeterUI
import IOKit.pwr_mgt
import SwiftUI

/// Screenshot mode for agents.
///   APP_STORE=/tmp/test.store APP_SNAPSHOT=/tmp/shots ~/Applications/Token Meter.app/Contents/MacOS/TokenMeter
/// writes <page>-light.png and <page>-dark.png for every sidebar page, and
/// settings-<tab>-light.png and settings-<tab>-dark.png for every Settings tab, then quits.
/// Each PNG gets a <page>-<mode>-layout.json with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=all,starred limits the pages. Add "settings" to include Settings.
/// Add APP_ACCENT=<id> to see the pages in another accent.
enum Snapshot {
    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        // Snapshots never run against the real database.
        guard Store.isOverridden else {
            print("SNAPSHOT refused: set APP_STORE to a file in /tmp")
            NSApp.terminate(nil)
            return
        }
        let only = env["APP_SNAPSHOT_PAGES"].flatMap { $0.isEmpty ? nil : Set($0.split(separator: ",").map(String.init)) }
        Task {
            // A sleeping display gives screencapture nothing. Declaring user
            // activity wakes it; the assertion keeps it on until the run quits.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            var awake: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Snapshots" as CFString, &awake)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? await Task.sleep(for: .seconds(1.5))
            // The engine reads the fake logs first; the pictures show the map, not the banner.
            await model.activity.waitForRead()
            model.activity.dismissBanner()
            try? await Task.sleep(for: .seconds(1))
            ActivityModel.MeasureStore.reset()
            model.activity.measure = .dollars
            // A run stopped before its end leaves its choices: the pictures start from none.
            if model.discreet { model.discreet = false }
            for id in [AgentID.claudeCode, .codex] where Store.chosenFolder(id) != nil { Store.setChosenFolder(id, nil) }
            Preferences.PeriodChoice.reset()
            model.usage.period = .standard
            await model.usage.refreshNow()
            await writeDataWords(model, dir: dir)
            // The window's start size (App.swift), whatever size an earlier run left behind.
            NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }?.setContentSize(NSSize(width: 1100, height: 720))
            for mode in ["light", "dark"] {
                NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                for page in SidebarItem.allCases where only?.contains(page.rawValue) ?? true {
                    model.sidebar = page
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/\(page.rawValue)-\(mode).png")
                }
                if only?.contains("activite") ?? true {
                    // The extras are pictures of the Activité page: go back to it first.
                    model.sidebar = .activite
                    try? await Task.sleep(for: .seconds(0.8))
                    await activityExtras(model.activity, dir: dir, mode: mode)
                }
                if only?.contains("projets") ?? true { await projectExtras(model, dir: dir, mode: mode) }
                if only?.contains("modeles") ?? true { await modelExtras(model, dir: dir, mode: mode) }
                if only?.contains("reparation") ?? true { await repairExtras(model, dir: dir, mode: mode) }
                if only?.contains("version") ?? true { await releaseExtras(model, dir: dir, mode: mode) }
                if only?.contains("probleme") ?? true { await reportExtras(model, dir: dir, mode: mode) }
                if only?.contains("origine") ?? true { await originExtras(model, dir: dir, mode: mode) }
                if only?.contains("agents") ?? true { await agentExtras(model, dir: dir, mode: mode) }
                if only?.contains("palette") ?? true { await paletteExtras(model, dir: dir, mode: mode) }
                if only?.contains("accueil") ?? true { await firstLaunchExtras(model, dir: dir, mode: mode) }
                if only?.contains("format") ?? true { await formatExtras(model, dir: dir, mode: mode) }
            }
            if only == nil || only?.contains("discret") == true { await discreetShots(model, dir: dir) }
            if only == nil || only?.contains("contraste") == true { await contrastShots(model, dir: dir, openSettings: openSettings) }
            if only == nil || only?.contains("settings") == true {
                let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                // Réglages > Prix with a price set by hand, on the test run's own files (never the network).
                try? await model.setCorrection(Pricing(price: Price(input: 2, cacheWrite5m: 2.5, cacheWrite1h: 4, cacheRead: 0.2, output: 8)),
                                               for: "claude-sonnet-4-5")
                // Réglages > Général with a version ignored: its command is still there (ticket 11).
                model.holdsRelease = true
                model.newerRelease = sampleRelease
                openSettings()
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for tab in SettingsTab.shown {
                        model.settingsTab = tab
                        try? await Task.sleep(for: .seconds(0.8))
                        let settings = NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet }
                        capture(to: "\(dir)/settings-\(tab.rawValue)-\(mode).png", window: settings)
                    }
                    await settingsExtras(model, main: main, dir: dir, mode: mode)
                }
                try? await model.removeCorrection(for: "claude-sonnet-4-5")
                model.newerRelease = nil
                model.holdsRelease = false
                model.discreet = false
            }
            if only == nil || only?.contains("widget") == true {
                widgetShots(model.widget, dir: dir)
                model.discreet = true
                widgetShots(model.widget, dir: dir, discreet: true)
                model.discreet = false
            }
            ActivityModel.MeasureStore.reset()
            Preferences.PeriodChoice.reset()
            Preferences.Page.reset()
            Preferences.defaults.removeObject(forKey: AppModel.discreetKey)
            Preferences.defaults.removeObject(forKey: UsageModel.numbersKey)
            print("SNAPSHOT done \(dir)")
            // An open sheet refuses terminate, and the run would wait forever.
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
            NSApp.terminate(nil)
        }
    }

    /// Every page in discreet mode (P-027), with a project's detail and a day's detail.
    private static func discreetShots(_ model: AppModel, dir: String) async {
        func settle() async { try? await Task.sleep(for: .seconds(0.8)) }
        model.discreet = true
        for mode in ["light", "dark"] {
            NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
            for page in SidebarItem.allCases {
                model.sidebar = page
                await settle()
                capture(to: "\(dir)/\(page.rawValue)-discret-\(mode).png")
            }
            model.sidebar = .projets
            model.usage.selectedProject = model.usage.projects.first?.id
            await settle()
            capture(to: "\(dir)/projets-detail-discret-\(mode).png")
            model.usage.selectedProject = nil
            // Ticket 08: an agent's detail (its projects) in discreet mode.
            model.sidebar = .agents
            model.usage.selectedAgent = .claudeCode
            await settle()
            capture(to: "\(dir)/agents-detail-discret-\(mode).png")
            model.usage.selectedAgent = nil
            model.sidebar = .activite
            let layout = model.activity.data.layout
            if let day = layout.days.last(where: { (model.activity.data.level(of: $0) ?? 0) >= 3 }) {
                model.activity.toggleDetail(day)
                await settle()
                capture(to: "\(dir)/activite-jour-discret-\(mode).png")
                model.activity.closeDetail()
                await settle()
            }
        }
        model.discreet = false
        model.sidebar = .vueEnsemble
        await settle()
    }

    /// Réglages' sheet and confirmation: setting a price (Prix), the
    /// confirmation of « Tout effacer » (Données), and Agents in discreet mode.
    private static func settingsExtras(_ model: AppModel, main: NSWindow?, dir: String, mode: String) async {
        func settle() async { try? await Task.sleep(for: .seconds(0.8)) }
        func settings() -> NSWindow? { NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet && $0.level == .normal } }
        model.settingsTab = .prices
        await settle()
        model.priceSheetRequest = "claude-nova-1"
        await settle()
        if let sheet = settings()?.attachedSheet { capture(to: "\(dir)/settings-prices-sheet-\(mode).png", window: sheet) }
        model.priceSheetRequest = nil
        await settle()
        model.settingsTab = .data
        await settle()
        if let window = settings() {
            let preview = (try? await model.erasePreview()) ?? ErasePreview(lostDays: 0, lostResponses: 0, responses: 0, backups: 0)
            // The fake logs are all on disk: show the case where days would be lost, as after an agent's cleanup.
            let alert = DataSettings.eraseAlert(ErasePreview(lostDays: 12, lostResponses: 40, responses: preview.responses,
                                                            backups: preview.backups))
            alert.beginSheetModal(for: window) { _ in }
            await settle()
            capture(to: "\(dir)/settings-data-erase-\(mode).png", window: alert.window)
            window.endSheet(alert.window)
            await settle()
        }
        model.discreet = true
        model.settingsTab = .agents
        await settle()
        capture(to: "\(dir)/settings-agents-discret-\(mode).png", window: settings())
        model.discreet = false
        await settle()
    }

    /// Projets with a project's detail open (S-013), over 30 days then 12 months.
    private static func projectExtras(_ model: AppModel, dir: String, mode: String) async {
        func settle() async { try? await Task.sleep(for: .seconds(1)) }
        model.sidebar = .projets
        model.usage.selectedProject = model.usage.projects.first?.id
        await settle()
        capture(to: "\(dir)/projets-detail-\(mode).png")
        model.usage.period = .months12
        await settle()
        capture(to: "\(dir)/projets-12m-\(mode).png")
        model.usage.period = .standard
        // Ticket 03b: the detail in a small window. At 1000 it stays beside the
        // list, at the narrowest (760) it takes the list's place.
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) {
            let original = window.contentView?.bounds.size ?? NSSize(width: 1100, height: 720)
            for (name, width) in [("1000", 1000.0), ("etroit", 760.0)] {
                window.setContentSize(NSSize(width: width, height: original.height))
                await settle()
                capture(to: "\(dir)/projets-detail-\(name)-\(mode).png")
            }
            model.usage.selectedProject = nil
            await settle()
            capture(to: "\(dir)/projets-etroit-\(mode).png")
            window.setContentSize(original)
        }
        model.usage.selectedProject = nil
        await settle()
    }

    /// Ticket 08: the Agents page and each agent's detail, every page with the
    /// filter on one agent, a project worked by both, the narrowest window
    /// (the filter in the toolbar must fit), and Codex cut (one agent left).
    private static func agentExtras(_ model: AppModel, dir: String, mode: String) async {
        func settle() async { try? await Task.sleep(for: .seconds(1)) }
        let usage = model.usage
        model.sidebar = .agents
        for agent in usage.agentLines.map(\.id) {
            usage.selectedAgent = agent
            await settle()
            capture(to: "\(dir)/agents-detail-\(agent.rawValue)-\(mode).png")
        }
        usage.selectedAgent = nil
        // Every page with the filter on Codex, the Agents page included (the filter greyed there).
        if model.showsAgentFilter {
            model.agentFilter = .codex
            for page in SidebarItem.allCases {
                model.sidebar = page
                await settle()
                capture(to: "\(dir)/\(page.rawValue)-codex-\(mode).png")
            }
            model.sidebar = .projets
            usage.selectedProject = usage.projects.first?.id
            await settle()
            capture(to: "\(dir)/projets-detail-codex-\(mode).png")
            usage.selectedProject = nil
            model.agentFilter = nil
        }
        // A project worked by both: its detail splits it by agent.
        model.sidebar = .projets
        usage.selectedProject = usage.fullReport.projects(usage.period).first { $0.agents.count > 1 }?.id
        await settle()
        capture(to: "\(dir)/projets-detail-deux-agents-\(mode).png")
        usage.selectedProject = nil
        // The narrowest window: the filter in the toolbar, the Agents page and its detail.
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) {
            let original = window.contentView?.bounds.size ?? NSSize(width: 1100, height: 720)
            window.setContentSize(NSSize(width: 760, height: original.height))
            model.sidebar = .vueEnsemble
            await settle()
            capture(to: "\(dir)/vueEnsemble-etroit-\(mode).png")
            model.agentFilter = .claudeCode
            await settle()
            capture(to: "\(dir)/vueEnsemble-etroit-claude-\(mode).png")
            model.agentFilter = nil
            model.sidebar = .agents
            await settle()
            capture(to: "\(dir)/agents-etroit-\(mode).png")
            usage.selectedAgent = .codex
            await settle()
            capture(to: "\(dir)/agents-detail-etroit-\(mode).png")
            usage.selectedAgent = nil
            window.setContentSize(original)
            await settle()
        }
        // Codex cut: one agent with responses, no filter, no share; Agents still lists Codex, « Coupé ».
        await model.setAgent(.codex, enabled: false)
        let start = ContinuousClock.now
        while usage.countedAgents.count > 1, ContinuousClock.now - start < .seconds(5) { try? await Task.sleep(for: .milliseconds(100)) }
        for page in [SidebarItem.vueEnsemble, .projets, .agents] {
            model.sidebar = page
            await settle()
            capture(to: "\(dir)/\(page.rawValue)-un-agent-\(mode).png")
        }
        await model.setAgent(.codex, enabled: true)
        let back = ContinuousClock.now
        while usage.countedAgents.count < 2, ContinuousClock.now - back < .seconds(5) { try? await Task.sleep(for: .milliseconds(100)) }
        model.sidebar = .vueEnsemble
        await settle()
    }

    /// Vue d'ensemble under the banner of a replaced database (P-015): with a
    /// backup, then without one.
    private static func repairExtras(_ model: AppModel, dir: String, mode: String) async {
        func settle() async { try? await Task.sleep(for: .seconds(1)) }
        model.sidebar = .vueEnsemble
        model.holdsRepairNotice = true
        model.repairNotice = RepairNotice(at: Store.today, backupDay: "2026-11-30")
        await settle()
        capture(to: "\(dir)/reparation-\(mode).png")
        model.repairNotice = RepairNotice(at: Store.today, backupDay: nil)
        await settle()
        capture(to: "\(dir)/reparation-sans-sauvegarde-\(mode).png")
        model.repairNotice = nil
        // An erase cut short that a file stops (« Tout effacer »).
        model.unfinishedErase = ["/Users/demo/Library/Application Support/Token Meter/Backups/TokenMeter-2026-11-30.sqlite"]
        await settle()
        capture(to: "\(dir)/effacement-inacheve-\(mode).png")
        model.unfinishedErase = []
        model.holdsRepairNotice = false
        await settle()
    }

    /// Far above any real number: the self-test needs it newer than the app, whatever version is being made.
    static let sampleRelease = Release(version: "99.1", date: "2027-01-15", summary: [
        "en": "Token Meter now reads Copilot, and the heatmap opens faster.",
        "fr": "Token Meter lit maintenant Copilot, et la carte de chaleur s’ouvre plus vite.",
    ])

    /// The banner of a new version (ticket 11): alone, in the narrowest
    /// window, and under the banner of a replaced database.
    private static func releaseExtras(_ model: AppModel, dir: String, mode: String) async {
        func settle() async { try? await Task.sleep(for: .seconds(1)) }
        model.sidebar = .vueEnsemble
        model.holdsRelease = true
        model.release = sampleRelease
        await settle()
        capture(to: "\(dir)/version-\(mode).png")
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) {
            let original = window.contentView?.bounds.size ?? NSSize(width: 1100, height: 720)
            window.setContentSize(NSSize(width: 760, height: original.height))
            await settle()
            capture(to: "\(dir)/version-etroit-\(mode).png")
            window.setContentSize(original)
        }
        model.holdsRepairNotice = true
        model.repairNotice = RepairNotice(at: Store.today, backupDay: "2026-11-30")
        await settle()
        capture(to: "\(dir)/version-avec-reparation-\(mode).png")
        model.repairNotice = nil
        model.holdsRepairNotice = false
        model.release = nil
        model.holdsRelease = false
        await settle()
    }

    /// Help > Report a Problem (ticket 11): with no error, then with two
    /// errors, a change of format and a crash.
    private static func reportExtras(_ model: AppModel, dir: String, mode: String) async {
        func settle() async { try? await Task.sleep(for: .seconds(1)) }
        func shot(_ name: String) async {
            model.showsReport = true
            await settle()
            let sheet = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }?.attachedSheet
            capture(to: "\(dir)/\(name)-\(mode).png", window: sheet)
            model.showsReport = false
            await settle()
        }
        model.sidebar = .vueEnsemble
        let kept = AppModel.problems
        AppModel.problems = []
        await shot("probleme")
        AppModel.problems = [
            Problem(at: Store.today.addingTimeInterval(-7200), doing: .backingUp, detail: "NSCocoaErrorDomain 640 (NSPOSIXErrorDomain 28)"),
            Problem(at: Store.today.addingTimeInterval(-600), doing: .readingLogs, detail: "SQLite 13: /Users/demo/Projets/Agenda"),
        ]
        model.usage.holdsFormatAlerts = true
        model.usage.formatAlerts = [FormatAlert(agent: .codex, since: DayKey(year: 2026, month: 11, day: 24), unrecognizedLines: 3)]
        await shot("probleme-erreurs")
        model.usage.formatAlerts = []
        model.usage.holdsFormatAlerts = false
        AppModel.problems = kept
        await settle()
    }

    /// The banner of a change of format (ticket 09): one agent, two agents,
    /// the narrowest window, under the banner of a replaced database, and the
    /// agent's detail with its unrecognized lines.
    private static func originExtras(_ model: AppModel, dir: String, mode: String) async {
        let usage = model.usage
        func settle() async { try? await Task.sleep(for: .seconds(1)) }
        func shot(_ name: String, _ scope: AmountScope, scrolled: Bool = false) async {
            model.explain(scope)
            await settle()
            let sheet = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }?.attachedSheet
            capture(to: "\(dir)/origine-\(name)-\(mode).png", window: sheet)
            if scrolled, let scroll = sheet?.contentView.flatMap(tallScroll), let document = scroll.documentView {
                let visible = scroll.contentView.bounds.height
                document.scroll(NSPoint(x: 0, y: document.isFlipped ? document.bounds.height - visible : 0))
                try? await Task.sleep(for: .seconds(0.4))
                capture(to: "\(dir)/origine-\(name)-bas-\(mode).png", window: sheet)
            }
            model.sheet = nil
            await settle()
        }
        await shot("mois", usage.scope(.days30), scrolled: true)
        await shot("tout", usage.scope(.all), scrolled: true)
        await shot("codex", usage.agentScope(.codex).with(agent: .codex), scrolled: true)
        await shot("moyenne", usage.yearScope.averaged())
        await shot("jour-vide", AmountScope(.day(DayKey(year: 2020, month: 1, day: 1))))
        if let project = usage.projects.first { await shot("projet", usage.scope(.days30).with(project: project.id)) }
        // Made-up: an agent that writes its own cost, and an imported history.
        if var origin = try? await model.engine.origin(of: usage.scope(.all)), !origin.top.isEmpty {
            let imported = Store.today.addingTimeInterval(-3 * 86400)
            origin.imported = 12
            origin.importedAt = imported
            origin.reported = [ReportedCost(agent: .openCode, responses: 84, reported: 12.41, ours: 11.87, unknownPriceResponses: 3)]
            origin.top[0].imported = imported
            origin.top[0].reportedCost = 1.23
            origin.top[0].agent = .openCode
            model.sampleOrigin = origin
            await shot("annonce", usage.scope(.all))
            model.sampleOrigin = nil
        }
        model.discreet = true
        await settle()
        await shot("discret", usage.scope(.days30))
        model.discreet = false
        await settle()
    }

    private static func tallScroll(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView, scroll.bounds.height > 100 { return scroll }
        for sub in view.subviews { if let found = tallScroll(in: sub) { return found } }
        return nil
    }

    private static func formatExtras(_ model: AppModel, dir: String, mode: String) async {
        func settle() async { try? await Task.sleep(for: .seconds(1)) }
        let usage = model.usage
        usage.holdsFormatAlerts = true
        let codex = FormatAlert(agent: .codex, since: DayKey(year: 2026, month: 11, day: 24), unrecognizedLines: 3)
        let claude = FormatAlert(agent: .claudeCode, since: DayKey(year: 2026, month: 11, day: 28), unrecognizedLines: 3)
        model.sidebar = .vueEnsemble
        usage.formatAlerts = [codex]
        await settle()
        capture(to: "\(dir)/format-un-agent-\(mode).png")
        usage.formatAlerts = [claude, codex]
        await settle()
        capture(to: "\(dir)/format-deux-agents-\(mode).png")
        model.holdsRepairNotice = true
        model.repairNotice = RepairNotice(at: Store.today, backupDay: "2026-11-30")
        await settle()
        capture(to: "\(dir)/format-avec-reparation-\(mode).png")
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) {
            let original = window.contentView?.bounds.size ?? NSSize(width: 1100, height: 720)
            window.setContentSize(NSSize(width: 760, height: original.height))
            await settle()
            capture(to: "\(dir)/format-etroit-\(mode).png")
            model.repairNotice = nil
            model.holdsRepairNotice = false
            usage.formatAlerts = [codex]
            model.showFormatAlerts()
            await settle()
            capture(to: "\(dir)/format-detail-agent-etroit-\(mode).png")
            window.setContentSize(original)
        }
        model.repairNotice = nil
        model.holdsRepairNotice = false
        usage.formatAlerts = [codex]
        model.showFormatAlerts()
        await settle()
        capture(to: "\(dir)/format-detail-agent-\(mode).png")
        usage.selectedAgent = nil
        usage.formatAlerts = []
        usage.holdsFormatAlerts = false
        model.sidebar = .vueEnsemble
        await settle()
    }

    /// Ticket 10 (P-024): five agents and fifteen models, on every page that
    /// colors them, the bubble of a full bar, and the narrowest window.
    private static func paletteExtras(_ model: AppModel, dir: String, mode: String) async {
        func settle() async { try? await Task.sleep(for: .seconds(0.8)) }
        let usage = model.usage, today = DayKey(Store.today)
        await usage.showSample(SampleUsage(today: today, calendar: ChartStyle.calendar))
        for page in [SidebarItem.vueEnsemble, .agents, .modeles] {
            model.sidebar = page
            await settle()
            capture(to: "\(dir)/palette-\(page.rawValue)-\(mode).png")
        }
        usage.hoveredModelDate = ChartStyle.calendar.date(byAdding: .day, value: -12, to: ChartStyle.date(today))
        await settle()
        capture(to: "\(dir)/palette-modeles-bulle-\(mode).png")
        usage.hoveredModelDate = nil
        model.sidebar = .projets
        usage.selectedProject = usage.projects.first?.id
        await settle()
        capture(to: "\(dir)/palette-projet-\(mode).png")
        usage.selectedProject = nil
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) {
            let original = window.contentView?.bounds.size ?? NSSize(width: 1100, height: 720)
            window.setContentSize(NSSize(width: 760, height: original.height))
            model.sidebar = .modeles
            await settle()
            capture(to: "\(dir)/palette-modeles-etroit-\(mode).png")
            // The whole table, every provider.
            window.setContentSize(NSSize(width: original.width, height: 1240))
            await settle()
            capture(to: "\(dir)/palette-modeles-haut-\(mode).png")
            window.setContentSize(original)
        }
        await usage.showSample(nil)
        model.sidebar = .vueEnsemble
        await settle()
    }

    /// Modèles over 12 months (bars per week) and over 7 days.
    private static func modelExtras(_ model: AppModel, dir: String, mode: String) async {
        func settle() async { try? await Task.sleep(for: .seconds(1)) }
        model.sidebar = .modeles
        model.usage.period = .months12
        await settle()
        capture(to: "\(dir)/modeles-12m-\(mode).png")
        model.usage.period = .days7
        await settle()
        capture(to: "\(dir)/modeles-7j-\(mode).png")
        model.usage.period = .standard
        await settle()
    }

    /// The Activité page in its other states: another measure, the bubble on
    /// a case, the detail of a day, the reading banner (stories S-003, S-005, S-006, S-019).
    private static func activityExtras(_ activity: ActivityModel, dir: String, mode: String) async {
        func settle() async { try? await Task.sleep(for: .seconds(0.8)) }
        await activity.refreshNow()
        activity.measure = .tokens
        await settle()
        capture(to: "\(dir)/activite-tokens-\(mode).png")
        activity.measure = .responses
        await settle()
        capture(to: "\(dir)/activite-reponses-\(mode).png")
        activity.measure = .dollars
        // Bubble on an active day with a dark case, then on a day with unknown prices.
        let layout = activity.data.layout
        let strong = layout.days.last { (activity.data.level(of: $0) ?? 0) >= 3 && layout.place(of: $0)?.column ?? 0 < 51 }
        activity.hoverDay = strong
        await settle()
        capture(to: "\(dir)/activite-bulle-\(mode).png")
        // A Monday of the second to last column: the bubble goes below its case.
        activity.hoverDay = (0...51).reversed().compactMap { layout.day(column: $0, row: 0) }.first { (activity.data.level(of: $0) ?? 0) >= 1 }
        await settle()
        capture(to: "\(dir)/activite-bulle-haut-\(mode).png")
        activity.hoverDay = layout.days.last { activity.usage[$0]?.unknownPriceResponses ?? 0 > 0 && activity.usage[$0]?.cost ?? 0 > 0 }
        await settle()
        capture(to: "\(dir)/activite-bulle-inconnu-\(mode).png")
        activity.hoverDay = layout.days.last { activity.data.level(of: $0) == 0 && layout.isInWindow($0) }
        await settle()
        capture(to: "\(dir)/activite-bulle-vide-\(mode).png")
        activity.hoverDay = nil
        // S-019: the detail of a day that has a model with no price, then of an empty day.
        if let day = layout.days.last(where: { activity.usage[$0]?.unknownPriceResponses ?? 0 > 0 && activity.usage[$0]?.cost ?? 0 > 0 }) {
            activity.toggleDetail(day)
            await settle()
            capture(to: "\(dir)/activite-jour-\(mode).png")
        }
        if let empty = layout.days.last(where: { activity.data.level(of: $0) == 0 && layout.isInWindow($0) }) {
            activity.toggleDetail(empty)
            await settle()
            capture(to: "\(dir)/activite-jour-vide-\(mode).png")
        }
        activity.closeDetail()
        await settle()   // the panel fades out before the next picture
        // The reading banner, in the middle of a read.
        activity.apply(.reading(done: 412, total: 1512))
        await settle()
        capture(to: "\(dir)/lecture-\(mode).png")
        activity.apply(.finished(sessions: 1512, unreadable: ["/x/a.jsonl", "/x/b.jsonl", "/x/c.jsonl"]))
        await settle()
        capture(to: "\(dir)/lecture-erreur-\(mode).png")
        activity.dismissBanner()
        await settle()
        // A very wide window and the narrowest one (the map stays left, then scrolls to today).
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) {
            let original = window.contentView?.bounds.size ?? NSSize(width: 1100, height: 720)
            window.setContentSize(NSSize(width: 1900, height: original.height))
            await settle()
            capture(to: "\(dir)/activite-large-\(mode).png")
            window.setContentSize(NSSize(width: 760, height: original.height))
            await settle()
            capture(to: "\(dir)/activite-etroit-\(mode).png")
            activity.hoverDay = layout.days.last { (activity.data.level(of: $0) ?? 0) >= 3 }
            await settle()
            capture(to: "\(dir)/activite-etroit-bulle-\(mode).png")
            activity.hoverDay = nil
            window.setContentSize(original)
            await settle()
        }
    }

    /// The desktop widget (S-027), drawn from the file the app just wrote for it:
    /// widget-<map|projects|days>-<medium|large>-<light|dark>.png, the same without color as the
    /// desktop shows it behind other windows (-vibrant), an old file (-ancien),
    /// and the widget before Token Meter's first file (widget-vide). With the
    /// discreet mode on, the projects one again, the only one with names (-discret).
    private static func widgetShots(_ feed: WidgetFeed, dir: String, discreet: Bool = false) {
        guard var snapshot = feed.written else {
            print("SNAPSHOT no widget file")
            return
        }
        // macOS widget sizes, in points, with the system's 16 pt margins.
        func frame(_ size: WidgetCard.Size) -> CGSize { CGSize(width: 338, height: size == .medium ? 158 : 354) }   // grid: ok the sizes macOS gives widgets
        // The day of the fake logs, or the bars would carry a date instead of "Today".
        snapshot.updatedAt = Store.today
        var old = snapshot
        old.updatedAt = snapshot.updatedAt.addingTimeInterval(-2 * 3600)
        let now = snapshot.updatedAt
        for scheme in [ColorScheme.light, .dark] {
            let mode = scheme == .light ? "light" : "dark"
            for (topic, size) in WidgetCard.Topic.allCases.flatMap({ topic in WidgetCard.Size.allCases.map { (topic, $0) } }) {
                let frame = frame(size)
                let name = "widget-\(topic.rawValue)-\(size.rawValue)"
                func shot(_ name: String, _ card: WidgetCard) {
                    let view = card
                        .padding(16)
                        .frame(width: frame.width, height: frame.height)
                        .background(scheme == .light ? Color(white: 0.97) : Color(white: 0.14), in: .rect(cornerRadius: 20))
                        .padding(8)
                        .environment(\.colorScheme, scheme)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 2
                    guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                          let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
                    let path = "\(dir)/\(name)-\(mode).png"
                    try? png.write(to: URL(fileURLWithPath: path))
                    print("SNAPSHOT \(path)")
                }
                if discreet {
                    if topic == .projects { shot("\(name)-discret", WidgetCard(snapshot: snapshot, topic: topic, size: size, now: now)) }
                    continue
                }
                shot("\(name)", WidgetCard(snapshot: snapshot, topic: topic, size: size, now: now))
                shot("\(name)-vibrant", WidgetCard(snapshot: snapshot, topic: topic, size: size, now: now, vibrant: true))
                shot("\(name)-ancien", WidgetCard(snapshot: old, topic: topic, size: size, now: now))
            }
            if discreet { continue }
            let frame = frame(.medium)
            let empty = WidgetCard(snapshot: nil, topic: .map, size: .medium, now: now)
                .padding(16).frame(width: frame.width, height: frame.height)
                .background(scheme == .light ? Color(white: 0.97) : Color(white: 0.14), in: .rect(cornerRadius: 20))
                .padding(8).environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: empty)
            renderer.scale = 2
            if let tiff = renderer.nsImage?.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "\(dir)/widget-vide-\(mode).png"))
            }
        }
    }

    /// Names that come from the data, never from the catalog (projects,
    /// folders, models, agents): the same in every language. data-words.json,
    /// next to the language folders, for `tools/strings.py shown`.
    private static func writeDataWords(_ model: AppModel, dir: String) async {
        var words = Set<String>()
        func add(_ text: String?) {
            guard let text else { return }
            for word in text.split(whereSeparator: { !$0.isLetter }) where word.count >= 2 { words.insert(String(word)) }
        }
        let report = model.usage.report
        for project in report.projects(.all) { add(project.name); add(project.parent); add(project.path) }
        for usage in report.models(.all) { add(usage.name); add(usage.id) }
        for agent in (try? await model.engine.agents()) ?? [] { add(agent.info.name) }
        // The made-up pages of ticket 10.
        for row in SampleUsage(today: DayKey(Store.today), calendar: ChartStyle.calendar).snapshot.rows {
            add(row.project)
            add(ModelName.display(row.model))
            add(AgentNames.name(row.agent))
        }
        add("Token Meter")
        // The problem report: names of the system, error codes, functions of the program (ticket 11).
        add("macOS SQLite NSCocoaErrorDomain NSPOSIXErrorDomain EXC BREAKPOINT SIGTRAP TokenMeter LogEngine pass changes progress closure in start")
        // The agents it cannot read and the projects it builds on (ticket 14).
        for agent in UnreadableAgent.allCases { add(agent.name) }
        add("BAMA ccusage Zstandard Codex models dev LiteLLM Dave Ebbelaar ryoppippi Berri")
        let parent = URL(fileURLWithPath: dir).deletingLastPathComponent()
        if let data = try? JSONSerialization.data(withJSONObject: words.sorted(), options: [.prettyPrinted]) {
            try? data.write(to: parent.appending(path: "data-words.json"))
        }
    }

    /// True once the Mac refused a capture (no Screen Recording permission).
    private static var captureRefused = false

    /// Captures the real window with screencapture, so glass, sidebars, and
    /// materials look exactly as on screen. That needs Screen Recording
    /// permission for the app that started this one (your terminal, or Claude).
    /// Without it, falls back to drawing the view hierarchy, which leaves
    /// sidebars and glass blank.
    static func capture(to path: String, window: NSWindow? = nil) {
        // Another app can hide this one while snapshots run (computer use hides
        // apps it does not control). Hidden windows cannot be captured.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        guard let window = window ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            print("SNAPSHOT no window")
            return
        }
        // Never activate the app: snapshots run while someone works on this Mac.
        // The window is drawn as it is (the capture below falls back to drawing
        // the view hierarchy, which does not need the window in front).
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size)
        try? FileManager.default.removeItem(atPath: path)
        // The first capture of a run sometimes misses the window. Try three times,
        // then never again in this run: without the permission each try costs a second.
        for _ in 0..<(captureRefused ? 0 : 3) {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        captureRefused = true
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: no Screen Recording permission, sidebars and glass are blank)")
        }
    }
}
