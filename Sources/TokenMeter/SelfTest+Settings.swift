import AppKit
import SwiftUI
import TokenMeterKit

/// Ticket 07: Réglages (Agents, Prix, Données, Général) and the discreet mode (P-026, P-027).
extension SelfTest {

    // MARK: The guard

    /// No test run can change a database outside /tmp: the person's real one above all.
    static func guardChecks() async {
        let real = URL.homeDirectory.appending(path: "Library/Application Support/Token Meter/TokenMeter.sqlite")
        check("P-026 a test run is known as one", TestSafety.isTestRun)
        check("P-026 the guard refuses the real database in a test run", !TestSafety.allows(real))
        let outside = URL(fileURLWithPath: "/var/empty/TokenMeter-guard/TokenMeter.sqlite")
        let engine = LogEngine(logsFolder: Store.logsFolder, databaseURL: outside)
        var refused = 0
        do { try await engine.eraseEverything() } catch DataControlError.notATestDatabase { refused += 1 } catch {}
        do { _ = try await engine.backUpNow() } catch DataControlError.notATestDatabase { refused += 1 } catch {}
        do { _ = try await engine.importCompteur(from: outside) } catch DataControlError.notATestDatabase { refused += 1 } catch {}
        do { _ = try await engine.restore(from: outside) } catch DataControlError.notATestDatabase { refused += 1 } catch {}
        check("P-026 erasing, backing up, importing and restoring a database outside /tmp are refused",
              refused == 4 && !FileManager.default.fileExists(atPath: outside.deletingLastPathComponent().path), "\(refused) of 4")
    }

    // MARK: Données: back up, restore, erase, on a store of their own in /tmp

    static func dataChecks() async {
        let fm = FileManager.default
        let work = URL(fileURLWithPath: Store.url.path + "-data", isDirectory: true)
        try? fm.removeItem(at: work)
        defer { try? fm.removeItem(at: work) }
        let logs = work.appending(path: "projects")
        let database = work.appending(path: "store/TokenMeter.sqlite")
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            try fm.copyItem(at: Store.logsFolder, to: logs)
        } catch {
            check("P-026 the logs are copied to /tmp for the data checks", false, "\(error)")
            return
        }
        func fingerprints() -> [String: String] {
            var out: [String: String] = [:]
            for p in (fm.enumerator(atPath: logs.path)?.allObjects as? [String]) ?? [] {
                let attributes = try? fm.attributesOfItem(atPath: logs.appending(path: p).path)
                out[p] = "\(attributes?[.size] ?? 0)|\((attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
            }
            return out
        }
        func read(_ engine: LogEngine) async {
            for await event in engine.start() { if case .finished = event { break }; if case .noLogs = event { break } }
        }
        let engine = LogEngine(logsFolder: logs, databaseURL: database)
        await read(engine)
        let logsBefore = fingerprints()
        guard let first = try? await engine.dailyUsage() else {
            check("P-026 the data store is read", false)
            return
        }
        let responses = sums(first).responses
        do {
            // Sauvegarder maintenant.
            let copy = try await engine.backUpNow()
            func held(_ url: URL?) -> Int? { engine.backupDetails().first { $0.file.url == url }?.responses ?? nil }
            check("P-026 « Sauvegarder maintenant » makes a whole copy", held(copy) == responses)
            // Restaurer: the database of the moment is kept first, and restoring it undoes the restore.
            guard let copy else { return }
            let undo = try await engine.restore(from: copy)
            check("P-026 restoring keeps a copy of the database as it was first",
                  held(undo) == responses && engine.backups().contains { $0.kind == .beforeRestore })
            await read(engine)
            check("P-026 after a restore the totals are whole again", (try? await engine.dailyUsage()).map(sums)?.responses == responses)
            try await engine.restore(from: undo)
            await read(engine)
            check("P-026 restoring the copy made before undoes the restore",
                  (try? await engine.dailyUsage()).map(sums)?.responses == responses)
            // Tout effacer: nothing is lost while every log is there; then only Token Meter's files go.
            let preview = try await engine.erasePreview()
            check("P-026 the erase confirmation counts no lost day while every log is on the Mac",
                  preview.lostDays == 0 && preview.responses == responses, "\(preview)")
            let alert = DataSettings.eraseAlert(ErasePreview(lostDays: 12, lostResponses: 40, responses: 100, backups: 3))
            let twelve = String(localized: "\(12) days will be lost for good: the agents have already deleted their logs.",
                                comment: "Confirmation of Erase All Data")
            check("P-026 the confirmation says how many days are lost for good, Cancel is the default button",
                  alert.informativeText.contains(twelve) && alert.buttons.count == 2
                  && alert.buttons[0].keyEquivalent == "\r" && alert.buttons[1].keyEquivalent.isEmpty
                  && alert.buttons[1].hasDestructiveAction, alert.informativeText)
            let restoreAlert = DataSettings.restoreAlert((engine.backups()[0], responses))
            check("P-026 the restore confirmation has Cancel as its default button too",
                  restoreAlert.buttons.first?.keyEquivalent == "\r" && restoreAlert.buttons.last?.keyEquivalent.isEmpty == true)
            let prices = work.appending(path: "store/Prices/prices.json")
            try fm.createDirectory(at: prices.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: prices)
            try await engine.eraseEverything(alsoFiles: [prices])
            check("P-026 « Tout effacer » deletes the database, its backups and the prices",
                  !fm.fileExists(atPath: database.path) && engine.backups().isEmpty && !fm.fileExists(atPath: prices.path))
            check("P-026 « Tout effacer » touches no log", fingerprints() == logsBefore)
            await read(engine)
            check("P-026 after « Tout effacer » the logs are read again like a first launch",
                  (try? await engine.dailyUsage()).map(sums)?.responses == responses)
            // An erase cut by a crash: the next opening finishes it, then reads the logs again.
            await engine.close()
            // The marker as a crash leaves it: written, nothing deleted yet.
            try Data().write(to: URL(fileURLWithPath: database.path + ".erasing"))
            let again = LogEngine(logsFolder: logs, databaseURL: database)
            await read(again)
            let afterCrash = (try? await again.dailyUsage()).map(sums)?.responses
            check("P-026 an erase cut in the middle is finished at the next launch, and the app starts cleanly",
                  !fm.fileExists(atPath: database.path + ".erasing") && afterCrash == responses)
            await again.close()
        } catch {
            check("P-026 back up, restore and erase on a /tmp store", false, "\(error)")
        }
    }

    // MARK: Agents: another folder, then back

    /// The same responses, tokens and unknown prices, and the same cost to a millionth of a dollar
    /// (sums of the days in another order may differ in their last digit).
    static func same(_ a: (responses: Int, unknown: Int, tokens: Int, cost: Double),
                     _ b: (responses: Int, unknown: Int, tokens: Int, cost: Double)) -> Bool {
        a.responses == b.responses && a.unknown == b.unknown && a.tokens == b.tokens && abs(a.cost - b.cost) < 1e-6
    }

    static func folderChecks(_ model: AppModel) async {
        let before = sums(model.activity.usage)
        let empty = URL(fileURLWithPath: Store.url.path + "-empty-folder", isDirectory: true)
        try? FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }
        await model.chooseFolder(.claudeCode, empty)
        let claude = model.agents.first { $0.info.id == .claudeCode }
        check("P-026 Claude Code reads the folder chosen in Réglages > Agents",
              Store.chosenFolder(.claudeCode) == empty && claude?.folders == [empty.path], "\(claude?.folders ?? [])")
        await model.activity.refreshNow()
        check("P-026 an empty folder chosen keeps the whole history", sums(model.activity.usage).responses == before.responses)
        await model.chooseFolder(.claudeCode, Store.logsFolder)
        await model.activity.refreshNow()
        check("P-026 a folder with the same logs counts nothing twice", same(sums(model.activity.usage), before))
        await model.chooseFolder(.claudeCode, nil)
        await model.activity.refreshNow()
        let back = model.agents.first { $0.info.id == .claudeCode }
        check("P-026 back to the folders found: the same totals, nothing lost",
              Store.chosenFolder(.claudeCode) == nil && back?.folders == [Store.logsFolder.path] && same(sums(model.activity.usage), before),
              "\(back?.folders ?? [])")
    }

    // MARK: Prix: a correction

    static func correctionChecks(_ model: AppModel) async {
        let id = "claude-nova-1"
        func nova() -> ModelUsage? { model.usage.report.models(.all).first { $0.id == id } }
        check("P-026 claude-nova-1 has no price in the fake logs", (nova()?.totals.unknownPriceResponses ?? 0) > 0)
        do {
            try await model.setCorrection(Pricing(price: Price(input: 2, cacheWrite5m: 2.5, cacheWrite1h: 4, cacheRead: 0.2, output: 8)), for: id)
            let fixed = nova()
            check("P-026 a price set by hand counts every day of that model at once",
                  fixed?.totals.unknownPriceResponses == 0 && (fixed?.cost ?? 0) > 0, "\(fixed?.cost ?? -1)")
            let table = await model.prices?.table()
            check("P-026 the correction is kept beside the store, not in the real one",
                  table?.corrections[id] != nil && (model.prices?.files.allSatisfy { $0.path.hasPrefix("/tmp") || $0.path.hasPrefix("/private/tmp") } ?? false))
            try await model.removeCorrection(for: id)
            check("P-026 « Revenir au prix d'origine » brings « Prix inconnu » back", (nova()?.totals.unknownPriceResponses ?? 0) > 0)
        } catch {
            check("P-026 setting a price by hand", false, "\(error)")
        }
    }

    // MARK: Mode discret

    /// Names that must never show in discreet mode: the fake logs' projects and the home folder.
    static var hiddenWords: [String] {
        ["Agenda", "Carnets de route", "Newsletter", "Site Boulangerie", "Clients/api", "Projets/api", "/Users/", "demo",
         NSUserName()]
    }

    // MARK: Confirmations: Escape and Return cancel

    /// Shows a confirmation, sends one key to the alert's window as the
    /// keyboard would, and says whether the action ran and whether the key
    /// closed it. A key that does nothing is followed by a click on Cancel,
    /// so the run never hangs.
    static func answer(_ alert: NSAlert, key: UInt16, chars: String) async -> (acted: Bool, closedByKey: Bool) {
        let asked = Task { await Confirm.ask(alert) }
        try? await Task.sleep(for: .seconds(0.8))
        let open = alert.window.isVisible
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: alert.window.windowNumber, context: nil, characters: chars,
                                        charactersIgnoringModifiers: chars, isARepeat: false, keyCode: key) {
            NSApp.postEvent(event, atStart: false)
        }
        var waited = 0.0
        while alert.window.isVisible && waited < 2 {
            try? await Task.sleep(for: .seconds(0.1))
            waited += 0.1
        }
        let closed = open && !alert.window.isVisible
        if alert.window.isVisible { alert.buttons.first?.performClick(nil) }
        return (await asked.value, closed)
    }

    static func confirmKeyChecks(_ model: AppModel) async {
        // The price put back just before must be in the map's totals before they are noted.
        await model.activity.refreshNow()
        let before = sums(model.activity.usage)
        let preview = (try? await model.erasePreview()) ?? ErasePreview(lostDays: 0, lostResponses: 0, responses: 0, backups: 0)
        let escape = await answer(DataSettings.eraseAlert(preview), key: 53, chars: "\u{1b}")
        let back = await answer(DataSettings.eraseAlert(preview), key: 36, chars: "\r")
        var restore = (acted: false, closedByKey: true)
        if let copy = model.engine.backups().first {
            restore = await answer(DataSettings.restoreAlert((copy, 1)), key: 53, chars: "\u{1b}")
        }
        await model.activity.refreshNow()
        let whole = FileManager.default.fileExists(atPath: Store.url.path) && same(sums(model.activity.usage), before)
        check("P-026 Escape closes the erase confirmation and erases nothing", escape.closedByKey && !escape.acted && whole,
              "closed \(escape.closedByKey), acted \(escape.acted)")
        check("P-026 Return closes the erase confirmation and erases nothing", back.closedByKey && !back.acted && whole,
              "closed \(back.closedByKey), acted \(back.acted)")
        check("P-026 Escape closes the restore confirmation and restores nothing", restore.closedByKey && !restore.acted && whole,
              "closed \(restore.closedByKey), acted \(restore.acted)")
    }


    /// Every text a window says: its title, then every label, value, title and
    /// help of its accessibility tree (what VoiceOver reads and what the bubbles
    /// say), and the tooltips of its views.
    static func firstSplitView(in view: NSView?) -> NSSplitView? {
        guard let view else { return nil }
        if let split = view as? NSSplitView { return split }
        for sub in view.subviews { if let found = firstSplitView(in: sub) { return found } }
        return nil
    }

    static func texts(of window: NSWindow) -> [String] {
        // SwiftUI builds its accessibility tree only for an assistive app: say there is one.
        readAccessibility()
        var out = [window.title]
        var seen = Set<ObjectIdentifier>()
        func add(_ any: Any?) {
            switch any {
            case let s as String: if !s.isEmpty { out.append(s) }
            case let a as NSAttributedString: if a.length > 0 { out.append(a.string) }
            default: break
            }
        }
        func walk(_ element: Any, depth: Int) {
            guard depth < 80, let object = element as? NSObject, seen.insert(ObjectIdentifier(object)).inserted else { return }
            if let view = object as? NSView { add(view.toolTip); view.subviews.forEach { walk($0, depth: depth + 1) } }
            // SwiftUI's nodes answer these selectors without being NSAccessibilityProtocol for Swift:
            // ask by name, only for the five that return an object.
            func get(_ name: String) -> Any? {
                let selector = NSSelectorFromString(name)
                guard object.responds(to: selector) else { return nil }
                return object.perform(selector)?.takeUnretainedValue()
            }
            for name in ["accessibilityLabel", "accessibilityValue", "accessibilityTitle", "accessibilityHelp"] { add(get(name)) }
            for child in (get("accessibilityChildren") as? [Any]) ?? [] { walk(child, depth: depth + 1) }
        }
        if let root = window.contentView?.superview ?? window.contentView { walk(root, depth: 0) }
        return out
    }

    /// Tells AppKit and SwiftUI that an assistive app reads this one (as VoiceOver
    /// does), so the tree of every view exists. Once per run.
    private static var accessibilityOn = false

    static func readAccessibility() {
        guard !accessibilityOn else { return }
        NSApp.setValue(true, forKey: "accessibilityEnhancedUserInterface")
        accessibilityOn = true
    }

    /// The hidden words a window shows, with where.
    static func leaks(in window: NSWindow) -> [String] {
        let words = hiddenWords
        var found: [String] = []
        for text in texts(of: window) {
            for word in words where text.contains(word) { found.append("\(word) in « \(text.prefix(60)) »") }
            // « api » alone is a project's name; the word as a whole only.
            if text.split(whereSeparator: { !$0.isLetter }).contains("api") { found.append("api in « \(text.prefix(60)) »") }
        }
        return found
    }

    static var mainWindow: NSWindow? { NSApp.windows.first { $0.canBecomeMain && !$0.isSheet && $0.isVisible } }

    /// View > Mode discret: the menu item, its shortcut, and what it does.
    static func discreetMenuItem() -> NSMenuItem? {
        let title = String(localized: "Discreet Mode")
        func find(_ menu: NSMenu) -> NSMenuItem? {
            for item in menu.items {
                if item.title == title { return item }
                if let sub = item.submenu, let found = find(sub) { return found }
            }
            return nil
        }
        return NSApp.mainMenu.flatMap(find)
    }

    static func pressMenuItem(_ item: NSMenuItem) {
        guard let menu = item.menu else { return }
        menu.performActionForItem(at: menu.index(of: item))
    }

    /// First launch, in French: every page, every detail and the Settings tabs, read back with the mode on.
    static func discreetChecks(_ model: AppModel, openSettings: OpenSettingsAction) async {
        func settle() async { try? await Task.sleep(for: .seconds(0.8)) }
        guard let window = mainWindow else {
            check("P-027 the main window is open", false)
            return
        }
        // The reader of the texts sees the names when the mode is off: a check that finds nothing proves something.
        model.sidebar = .projets
        await settle()
        let seen = leaks(in: window)
        check("P-027 with the mode off, the texts read back show the projects' names (the reading works)",
              seen.contains { $0.hasPrefix("Agenda") } && texts(of: window).count > 30, "\(texts(of: window).count) texts")

        guard let item = discreetMenuItem() else {
            check("P-027 View > Mode discret exists", false)
            return
        }
        check("P-027 View > Mode discret has the shortcut ⇧⌘D",
              item.keyEquivalent.lowercased() == "d" && item.keyEquivalentModifierMask.contains([.command, .shift]),
              "\(item.keyEquivalent) \(item.keyEquivalentModifierMask)")
        /// The project names in the widget's file, among those the mode must hide.
        func widgetLeaks() -> [String] {
            let text = (try? String(contentsOf: model.widget.file, encoding: .utf8)) ?? ""
            return hiddenWords.filter { text.contains($0) }
        }
        let named = widgetLeaks(), reloads = model.widget.reloads
        pressMenuItem(item)
        await settle()
        check("P-027 the widget loses the projects' names at once, without waiting for its next turn",
              !named.isEmpty && widgetLeaks().isEmpty && model.widget.reloads > reloads
                && model.widget.written?.topProjects.isEmpty == false, "\(named.count) before, \(widgetLeaks().count) after")
        check("P-027 the menu item turns the mode on, and it is kept for the next launch",
              model.discreet && Preferences.defaults.bool(forKey: AppModel.discreetKey))
        check("P-027 the menu item shows it on", DiscreetMenuState.shared.on)
        // The sign with the sidebar hidden: the title bar still says it.
        let split = mainWindow.flatMap { firstSplitView(in: $0.contentView) }
        let sidebar = (split?.delegate as? NSSplitViewController)?.splitViewItems.first
        sidebar?.isCollapsed = true
        await settle()
        let sign = String(localized: "Discreet Mode", comment: "Window subtitle while project names are hidden")
        check("P-027 with the sidebar hidden, the title bar still says Discreet Mode",
              sidebar?.isCollapsed == true && mainWindow?.subtitle == sign, "collapsed \(sidebar?.isCollapsed == true), subtitle '\(mainWindow?.subtitle ?? "-")'")
        sidebar?.isCollapsed = false
        await settle()

        var leaked: [String] = []
        func scan(_ place: String, _ w: NSWindow? = nil) {
            guard let w = w ?? mainWindow else { leaked.append("\(place): no window"); return }
            leaked += leaks(in: w).map { "\(place): \($0)" }
        }
        for page in SidebarItem.allCases {
            model.sidebar = page
            await settle()
            scan(page.rawValue)
        }
        // A project's detail, then the detail of a day.
        model.sidebar = .projets
        model.usage.selectedProject = model.usage.projects.first?.id
        await settle()
        scan("projets-detail")
        model.usage.selectedProject = nil
        // Ticket 08: each agent's detail (its projects), then the pages with the filter on one agent.
        model.sidebar = .agents
        for agent in model.usage.agentLines.map(\.id) {
            model.usage.selectedAgent = agent
            await settle()
            scan("agents-detail-\(agent.rawValue)")
        }
        model.usage.selectedAgent = nil
        if model.showsAgentFilter {
            model.agentFilter = .codex
            for page in SidebarItem.allCases where page != .agents {
                model.sidebar = page
                await settle()
                scan("\(page.rawValue)-codex")
            }
            model.agentFilter = nil
        }
        model.sidebar = .activite
        if let day = model.activity.data.layout.days.last(where: { (model.activity.data.level(of: $0) ?? 0) >= 2 }) {
            model.activity.toggleDetail(day)
            await settle()
            scan("activite-jour")
            model.activity.hoverDay = day
            await settle()
            scan("activite-bulle")
            model.activity.hoverDay = nil
            model.activity.closeDetail()
        }
        // Every window title, then the Settings tabs.
        leaked += NSApp.windows.flatMap { w in hiddenWords.filter { w.title.contains($0) }.map { "title: \($0)" } }
        let settings = await settingsTour(model, openSettings: openSettings) { tab, w in scan("settings-\(tab.rawValue)", w) }
        check("P-027 no project name or path anywhere with the mode on: \(SidebarItem.allCases.count) pages, details (an agent's too), the filter on one agent, bubbles, titles, \(settings) Settings tabs",
              leaked.isEmpty, leaked.prefix(5).joined(separator: "; "))

        // Each project keeps its number whatever the period, the order or the page.
        let report = model.usage.report
        var numbers: [String: Set<Int>] = [:]
        for period in Period.allCases {
            for p in report.projects(period) { numbers[p.id, default: []].insert(p.number ?? -1) }
        }
        for p in model.usage.overview.topProjects { numbers[p.id, default: []].insert(p.number ?? -1) }
        let sorted = report.projects(.all).sorted { $0.sortName < $1.sortName }.compactMap(\.number)
        check("P-027 a project's number is the same whatever the period, the order or the page",
              !numbers.isEmpty && numbers.values.allSatisfy { $0.count == 1 && !$0.contains(-1) } && sorted == sorted.sorted(),
              "\(numbers.filter { $0.value.count != 1 }.keys.prefix(3))")
        check("P-027 numbers follow first use: the oldest project is number 1",
              report.projects(.all).min { ($0.firstUsed ?? .distantFuture) < ($1.firstUsed ?? .distantFuture) }?.number == 1)
        model.sidebar = .vueEnsemble
        await settle()
    }

    /// Second launch, in English: the mode is found again, the pages and the
    /// Settings say no name in English either, then the menu turns it off.
    static func discreetSecondLaunchChecks(_ model: AppModel, openSettings: OpenSettingsAction) async {
        func settle() async { try? await Task.sleep(for: .seconds(0.8)) }
        check("P-027 the mode is still on at the next launch", model.discreet && DiscreetMenuState.shared.on)
        let kept = Preferences.defaults.dictionary(forKey: UsageModel.numbersKey) as? [String: Int] ?? [:]
        let numbered = model.usage.report.projects(.all).filter { $0.path != nil }
        let keptNumbers = ProjectNumbers(numbers: kept)
        check("P-027 each project keeps its number at the next launch",
              !kept.isEmpty && numbered.allSatisfy { keptNumbers.number(of: $0.path ?? "") == $0.number }, "\(kept.count) kept")
        check("P-027 the numbers kept in the preferences name no project", !kept.keys.contains { $0.contains("/") })
        var leaked: [String] = []
        for page in [SidebarItem.vueEnsemble, .projets, .activite] {
            model.sidebar = page
            await settle()
            if let w = mainWindow { leaked += leaks(in: w).map { "\(page.rawValue): \($0)" } }
        }
        let tabs = await settingsTour(model, openSettings: openSettings) { tab, w in
            leaked += leaks(in: w).map { "settings-\(tab.rawValue): \($0)" }
        }
        check("P-027 in English too, no project name with the mode on (3 pages, \(tabs) Settings tabs)",
              leaked.isEmpty && tabs == SettingsTab.shown.count, leaked.prefix(5).joined(separator: "; "))
        if let item = discreetMenuItem() {
            pressMenuItem(item)
            model.sidebar = .projets
            await settle()
            check("P-027 the menu item turns the mode off: the names are back",
                  !model.discreet && (mainWindow.map { leaks(in: $0).contains { $0.hasPrefix("Agenda") } } ?? false))
        } else {
            check("P-027 View > Discreet Mode exists in English", false)
        }
    }

    /// Opens Settings and every tab, in the language of the run; `look` reads
    /// each. Returns the tabs shown. The window is closed after.
    @discardableResult
    static func settingsTour(_ model: AppModel, openSettings: OpenSettingsAction,
                             look: (SettingsTab, NSWindow) -> Void) async -> Int {
        let main = mainWindow
        openSettings()
        try? await Task.sleep(for: .seconds(1))
        var shown = 0
        for tab in SettingsTab.shown {
            model.settingsTab = tab
            try? await Task.sleep(for: .seconds(0.8))
            guard let w = NSApp.windows.first(where: { $0.isVisible && $0 !== main && !$0.isSheet && $0.level == .normal }) else { continue }
            // The window fits the screen at its one size, and shows the tab's words.
            let fits = (w.screen?.visibleFrame.height ?? 10_000) >= w.frame.height && w.frame.width >= 400
            if fits && texts(of: w).count > 3 { shown += 1 }
            look(tab, w)
        }
        NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet && $0.level == .normal }?.close()
        try? await Task.sleep(for: .seconds(0.3))
        return shown
    }

    /// Réglages in the language of the run: every tab opens, and Général holds the login switch and the price update.
    static func settingsLanguageChecks(_ model: AppModel, openSettings: OpenSettingsAction) async {
        var general: [String] = []
        var agents: [String] = []
        // As at launch: nothing loaded before the tab opens.
        model.agents = []
        model.agentFoldersFound = [:]
        let tabs = await settingsTour(model, openSettings: openSettings) { tab, w in
            if tab == .general { general = texts(of: w) }
            if tab == .agents { agents = texts(of: w) }
        }
        let update = String(localized: "Update Prices Every Day")
        let login = String(localized: "Open Token Meter at Login")
        check("P-026 every Settings tab opens in \(Lang.current.locale.identifier): \(SettingsTab.shown.map(\.rawValue).joined(separator: ", "))",
              tabs == SettingsTab.shown.count, "\(tabs) of \(SettingsTab.shown.count)")
        check("P-026 Agents lists Claude Code and Codex as soon as it opens",
              agents.contains("Claude Code") && agents.contains("Codex"), agents.prefix(10).joined(separator: " | "))
        check("P-026 Général shows the login switch and the price update",
              general.contains { $0.contains(update) } && general.contains { $0.contains(login) },
              general.prefix(8).joined(separator: " | "))
    }
}

