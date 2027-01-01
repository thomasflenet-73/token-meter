import AppKit
import SwiftUI
import TokenMeterKit

/// Ticket 14, on a store nobody has opened yet (tools/selftest-first.sh):
/// APP_SELFTEST_FIRST=empty   no journal at all, then the first one appears
/// APP_SELFTEST_FIRST=logs    journals are there: the welcome, one click, the figures
/// APP_SELFTEST_FIRST=keys    Tab alone goes from the sidebar to the list or the map of each page
/// APP_SELFTEST_FIRST=voice   prints what VoiceOver reads on every page
extension SelfTest {
    private static func settle(_ seconds: Double = 0.8) async { try? await Task.sleep(for: .seconds(seconds)) }

    private static func wait(_ seconds: Double = 10, _ done: () -> Bool) async -> Bool {
        let end = ContinuousClock.now + .seconds(seconds)
        while !done(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(50)) }
        return done()
    }

    /// What a window says, read twice: SwiftUI builds its tree at the first reading.
    private static func words(_ window: NSWindow?) async -> String {
        guard let window else { return "" }
        _ = texts(of: window)
        await settle(0.5)
        return texts(of: window).joined(separator: "\n")
    }

    static func firstLaunchChecks(_ model: AppModel, part: String, openSettings: OpenSettingsAction) async {
        switch part {
        case "empty": await noAgentChecks(model)
        case "logs": await welcomeChecks(model)
        case "keys": await keyboardChecks(model)
        default: await voiceChecks(model, openSettings: openSettings)
        }
    }

    private static func noAgentChecks(_ model: AppModel) async {
        check("P-020 without any journal, the screen of a Mac without agents shows", await wait { model.showsNoAgent && model.look != nil })
        await settle()
        for page in SidebarItem.allCases {
            model.sidebar = page
            await settle(0.4)
            let said = await words(mainWindow)
            check("P-020 \(page.rawValue): it names the agents and the folders, with a way to choose one and to try again",
                  ["Claude Code", "Codex", Store.logsFolder.lastPathComponent, String(localized: "Try Again"), String(localized: "No Agent Found on This Mac")]
                      .allSatisfy { said.contains($0) } && said.contains(String(localized: "Choose Folder…")))
        }
        check("P-020 no welcome over it, and its notes count as read", model.sheet == nil && Welcome.seen)
        if let window = mainWindow {
            let bare = spoken(window).filter(isBareNumber)
            check("P-020 VoiceOver, the Mac without agents: every figure has its unit", bare.isEmpty, "\(bare)")
        }
        if let item = menuItem(OriginText.title()) { pressMenuItem(item) }
        if let item = menuItem(String(localized: "Welcome to Token Meter")) { pressMenuItem(item) }
        await settle()
        check("P-020 nothing to explain and no second welcome while there is no agent", model.sheet == nil)
        await model.tryAgain()
        check("P-020 trying again with nothing new stays on the same screen", model.showsNoAgent)

        // A folder chosen by hand that holds nothing, then back.
        let empty = URL(fileURLWithPath: Store.url.path + "-empty-folder", isDirectory: true)
        try? FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        await model.chooseFolder(.claudeCode, empty)
        await model.lookForAgents()
        let said = await words(mainWindow)
        check("P-020 a chosen folder without journals says so, and the way back shows",
              model.showsNoAgent && said.contains(empty.lastPathComponent) && said.contains(String(localized: "Use Original Folders")))
        await model.chooseFolder(.claudeCode, nil)
        await model.lookForAgents()

        // The first journal: no click, no new launch.
        guard let source = ProcessInfo.processInfo.environment["APP_FIRST_JOURNALS"] else { return check("APP_FIRST_JOURNALS is set", false) }
        model.sidebar = .vueEnsemble
        try? FileManager.default.copyItem(atPath: source, toPath: Store.logsFolder.path)
        check("P-020 the first journal brings the figures by itself", await wait(20) { !model.showsNoAgent && model.usage.periodTotals.responses > 0 })
        await settle()
        check("P-020 no welcome comes after it", model.sheet == nil)
        check("P-020 the page is the Overview", !(await words(mainWindow)).contains(String(localized: "No Agent Found on This Mac")))
    }

    private static func welcomeChecks(_ model: AppModel) async {
        check("P-020 the welcome comes by itself at the first launch", await wait { model.sheet == .welcome })
        check("P-020 the figures fill in behind it", await wait(30) { model.usage.loadedAfterRead && model.usage.fullReport.totals(.all).responses > 0 })
        await settle()
        let sheet = mainWindow?.attachedSheet
        let said = await words(sheet)
        let look = model.look
        check("P-020 it gives the sessions of each agent, and their total",
              look.map { look in (look.sessions > 0 && said.contains(Formats.integer(look.sessions)))
                  && look.withSessions.allSatisfy { said.contains($0.name) && said.contains(HeatmapText.sessions($0.sessions)) } } == true, said)
        check("P-020 an agent without a session is not named", look?.found.filter { $0.sessions == 0 }.allSatisfy { !said.contains("\($0.name),") } == true)
        check("P-020 it is not seen until it is closed", !Welcome.seen)
        // Return, the default button: the one action between opening and the figures.
        if let sheet, let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: sheet.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                                   isARepeat: false, keyCode: 36) {
            check("P-020 Return is the button", sheet.performKeyEquivalent(with: event))
        }
        check("P-020 closed, it does not come back", await wait { model.sheet == nil && Welcome.seen })
        await model.welcomeIfNeeded()
        check("P-020 once seen, it does not open by itself", model.sheet == nil)
        check("P-020 the map has figures", model.activity.data.hasData && !model.showsNoAgent)

        if let item = menuItem(String(localized: "Welcome to Token Meter")) { pressMenuItem(item) }
        check("P-020 Help > Welcome opens it again", await wait { model.sheet == .welcome && mainWindow?.attachedSheet != nil })
        await settle()
        if let sheet = mainWindow?.attachedSheet { check("P-020 Escape closes it", pressEscape(in: sheet)) }
        check("P-020 it is closed", await wait { model.sheet == nil })

        guard let item = menuItem(String(localized: "About Token Meter")) else { return check("the About menu item exists", false) }
        pressMenuItem(item)
        func about() -> NSWindow? { NSApp.windows.first { $0.identifier?.rawValue == AboutCommands.window && $0.isVisible } }
        check("the About window opens from its menu", await wait { about() != nil })
        let text = await words(about())
        check("About gives the version, the license, the credits and the absence of link",
              [AppVersion.number, "MIT", "BAMA", "ccusage", "models.dev", "LiteLLM", "Zstandard",
               String(localized: "Not affiliated with Anthropic, OpenAI, Google, GitHub or the other publishers named.")].allSatisfy { text.contains($0) }, text)
        let licenses = LicenseText.all()
        check("the three licenses travel with the app", licenses.count == 3 && licenses.allSatisfy { $0.text.contains("Copyright") || $0.text.contains("copyright") })
        about()?.close()
        await settle()
        // The run ends with the welcome open: it must not hold the app back (the script would say « no answer »).
        model.showWelcome()
        await settle()
        check("P-020 Command-Q works with the welcome open", mainWindow?.attachedSheet?.preventsApplicationTerminationWhenModal == false)
    }

    // MARK: The keyboard alone

    /// The stops of Tab in a window, in order: the class of each. Read from the window's own loop: a test
    /// window never takes the keyboard, so a Tab key sent to it does nothing.
    private static func tabStops(_ window: NSWindow) -> [String] {
        window.recalculateKeyViewLoop()
        guard let root = window.contentView else { return [] }
        var stops: [String] = []
        var seen = Set<ObjectIdentifier>()
        var view = root.nextValidKeyView
        while let current = view, seen.insert(ObjectIdentifier(current)).inserted {
            stops.append("\(type(of: current))")
            view = current.nextValidKeyView
        }
        return stops
    }

    /// Without the mouse and without any setting of the Mac: Tab goes from the
    /// sidebar to the list or the map of the page. Buttons join the loop with
    /// System Settings > Keyboard > Keyboard Navigation, which a run cannot turn
    /// on for itself: they are all real buttons, so macOS takes care of them.
    private static func keyboardChecks(_ model: AppModel) async {
        model.sheet = nil
        Welcome.seen = true
        await model.activity.waitForRead()
        await model.usage.refreshNow()
        func kinds(_ page: SidebarItem) async -> [String] {
            model.sidebar = page
            await settle()
            return mainWindow.map(tabStops) ?? []
        }
        for page in SidebarItem.allCases {
            let stops = await kinds(page)
            check("P-020 keyboard, \(page.rawValue): Tab reaches the sidebar", stops.contains { $0.contains("OutlineListView") }, "\(stops)")
            switch page {
            case .activite: check("P-020 keyboard, \(page.rawValue): Tab reaches the map", stops.contains { $0.contains("KeyViewProxy") }, "\(stops)")
            case .projets, .modeles, .agents: check("P-020 keyboard, \(page.rawValue): Tab reaches the table", stops.contains { $0.contains("TableView") }, "\(stops)")
            case .vueEnsemble: break
            }
        }
        model.usage.selectedProject = model.usage.projects.first?.id
        let stops = await kinds(.projets)
        check("P-020 keyboard, a project open: the table keeps its place", stops.contains { $0.contains("TableView") }, "\(stops)")
        model.usage.selectedProject = nil
    }

    // MARK: What VoiceOver reads

    /// An element as VoiceOver meets it: its label, then its value.
    private static func spoken(_ window: NSWindow) -> [String] {
        readAccessibility()
        var out: [String] = []
        var seen = Set<ObjectIdentifier>()
        func walk(_ any: Any, _ depth: Int) {
            guard depth < 80, let object = any as? NSObject, seen.insert(ObjectIdentifier(object)).inserted else { return }
            func get(_ name: String) -> Any? {
                let selector = NSSelectorFromString(name)
                return object.responds(to: selector) ? object.perform(selector)?.takeUnretainedValue() : nil
            }
            func text(_ any: Any?) -> String { (any as? String) ?? (any as? NSAttributedString)?.string ?? (any as? NSNumber)?.stringValue ?? "" }
            let role = text(get("accessibilityRole")).replacingOccurrences(of: "AX", with: "")
            let parts = [text(get("accessibilityLabel")), text(get("accessibilityTitle")), text(get("accessibilityValue"))].filter { !$0.isEmpty }
            // A control may take its name from the text beside it.
            let title = (get("accessibilityTitleUIElement") as? NSObject).map { text($0.perform(NSSelectorFromString("accessibilityValue"))?.takeUnretainedValue()) } ?? ""
            let splits = ["Splitter", "ScrollBar", "ValueIndicator"].contains(role)
            if !parts.isEmpty, !splits { out.append("\(role) | \((title.isEmpty ? parts : [title] + parts).joined(separator: " | "))") }
            (object as? NSView)?.subviews.forEach { walk($0, depth + 1) }
            for child in (get("accessibilityChildren") as? [Any]) ?? [] { walk(child, depth + 1) }
        }
        if let root = window.contentView { walk(root, 0) }
        return out
    }

    /// A number with nothing that says what it counts.
    static func isBareNumber(_ line: String) -> Bool {
        let text = line.split(separator: " | ").dropFirst().joined(separator: " ")
        return !text.isEmpty && text.contains(where: \.isNumber) && !text.contains(where: { $0.isLetter || "$%".contains($0) })
    }

    private static func voiceChecks(_ model: AppModel, openSettings: OpenSettingsAction) async {
        model.sheet = nil
        Welcome.seen = true
        await model.activity.waitForRead()
        await model.usage.refreshNow()
        func read(_ name: String, _ window: NSWindow?) async {
            guard let window else { return check("\(name) is open", false) }
            _ = spoken(window)
            await settle()
            let lines = spoken(window)
            let bare = lines.filter(isBareNumber)
            check("P-020 VoiceOver, \(name): every figure has its unit", lines.count > 3 && bare.isEmpty, "\(bare.count) bare of \(lines.count): \(bare.prefix(12))")
            if ProcessInfo.processInfo.environment["APP_VOICE"] == "1" { print("VOICE == \(name)"); lines.forEach { print("VOICE \($0)") } }
        }
        for page in SidebarItem.allCases {
            model.sidebar = page
            await settle()
            await read(page.rawValue, mainWindow)
        }
        model.sidebar = .projets
        model.usage.selectedProject = model.usage.projects.first?.id
        await settle()
        await read("a project", mainWindow)
        model.usage.selectedProject = nil
        model.sidebar = .agents
        model.usage.selectedAgent = .claudeCode
        await settle()
        await read("an agent", mainWindow)
        model.usage.selectedAgent = nil
        model.sidebar = .activite
        if let day = model.activity.data.layout.days.last(where: { (model.activity.data.level(of: $0) ?? 0) >= 3 }) {
            model.activity.toggleDetail(day)
            await settle()
            await read("a day", mainWindow)
            model.activity.closeDetail()
        }
        model.explain(model.usage.scope(.days30))
        await settle(1.2)
        await read("an amount", mainWindow?.attachedSheet)
        model.sheet = nil
        await settle()
        model.showWelcome()
        await settle(1.2)
        await read("the welcome", mainWindow?.attachedSheet)
        model.sheet = nil
        await settle()
        if let item = menuItem(String(localized: "About Token Meter")) { pressMenuItem(item) }
        await settle()
        let about = NSApp.windows.first { $0.identifier?.rawValue == AboutCommands.window }
        await read("About", about)
        about?.close()
        openSettings()
        await settle(1)
        for tab in SettingsTab.shown {
            model.settingsTab = tab
            await settle()
            await read("Settings, \(tab.rawValue)", NSApp.windows.first { $0.isVisible && $0 !== mainWindow && !$0.isSheet && $0.level == .normal })
        }
    }
}
