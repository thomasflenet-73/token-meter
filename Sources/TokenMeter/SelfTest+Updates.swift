import AppKit
import TokenMeterKit

/// Ticket 11: the banner of a new version (P-031) and Help > Report a Problem (P-035).
extension SelfTest {
    private static func settle() async { try? await Task.sleep(for: .seconds(0.8)) }

    /// A menu bar item by its title, and whether it can be chosen now.
    static func menuItem(_ title: String) -> NSMenuItem? {
        func find(_ menu: NSMenu) -> NSMenuItem? {
            menu.update()
            for item in menu.items {
                if item.title == title { return item }
                if let sub = item.submenu, let found = find(sub) { return found }
            }
            return nil
        }
        return NSApp.mainMenu.flatMap(find)
    }

    static func releaseChecks(_ model: AppModel) async {
        await model.checkRelease()
        check("P-031 without a connection, no banner", model.release == nil && model.newerRelease == nil)
        check("P-031 the check is in Settings with somewhere to look only", AppModel.canCheckReleases == (AppModel.releaseAccount != nil))
        if let item = menuItem(UpdateText.ignore) { pressMenuItem(item) }
        await settle()
        check("P-031 with no new version, ignoring one from the menu does nothing", Preferences.defaults.string(forKey: "updates.ignored") == nil)

        // A version read as if GitHub had answered, in the test run's own preferences.
        let release = Snapshot.sampleRelease
        let checker = ReleaseChecker(account: "example", current: AppVersion.number, defaults: { Preferences.defaults },
                                     fetch: { _ in try JSONEncoder().encode(release) }, now: { .now.addingTimeInterval(2 * 3600) })
        await checker.checkIfDue()
        await model.loadRelease()
        await settle()
        let shown = mainWindow.map(texts(of:)) ?? []
        check("P-031 the banner says the version, what changes, and the command",
              shown.contains(release.title()) && shown.contains(release.sentence()) && shown.contains { $0.contains(AppModel.updateCommand) })
        check("P-031 the command is the whole one", AppModel.updateCommand == "brew update && brew upgrade example/apps/token-meter && token-meter")
        Clipboard.board.clearContents()
        if let item = menuItem(UpdateText.copyMenu), item.isEnabled { pressMenuItem(item) }
        check("P-031 the menu item copies the command, and nothing else", Clipboard.board.string(forType: .string) == AppModel.updateCommand)
        Clipboard.board.clearContents()
        if let item = menuItem(UpdateText.requestMenu), item.isEnabled { pressMenuItem(item) }
        check("P-031 another one copies what to give to one's agent, with the guide's address",
              Clipboard.board.string(forType: .string) == AppModel.updateRequest
              && AppModel.updateRequest.hasSuffix("https://github.com/example/token-meter/blob/main/INSTALL.md"))
        check("P-031 the banner has the button for one's agent", shown.contains(UpdateText.request))
        if let item = menuItem(UpdateText.ignore), item.isEnabled { pressMenuItem(item) }
        await settle()
        await model.checkRelease()
        check("P-031 an ignored version leaves the window and does not come back", model.release == nil)
        check("P-031 Settings still gives the command of the ignored version", model.newerRelease == release)
        Preferences.defaults.set(false, forKey: ReleaseChecker.enabledKey)
        await model.loadRelease()
        check("P-031 with the check off, nothing is announced", model.newerRelease == nil)
        for key in [ReleaseChecker.enabledKey, "updates.state", "updates.ignored"] { Preferences.defaults.removeObject(forKey: key) }
        await model.loadRelease()
        await settle()
    }

    static func reportChecks(_ model: AppModel) async {
        let kept = AppModel.problems
        // An error that names a project, its folder and the account.
        AppModel.problems = [Problem(at: Store.today, doing: .readingLogs, detail: "SQLite 14: Agenda /Users/demo/Projets/Carnets de route \(NSUserName())")]
        Clipboard.board.clearContents()
        guard let item = menuItem(String(localized: "Report a Problem…")) else {
            check("P-035 Help > Report a Problem exists", false)
            return
        }
        pressMenuItem(item)
        try? await Task.sleep(for: .seconds(1.5))
        guard let sheet = mainWindow?.attachedSheet else {
            check("P-035 Help > Report a Problem opens its sheet", false)
            AppModel.problems = kept
            return
        }
        let report = await model.problemReport().text()
        check("P-035 the sheet shows the text of the report", texts(of: sheet).contains(report), report)
        check("P-035 opening the sheet copies nothing", Clipboard.board.string(forType: .string) == nil)
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: sheet.windowNumber, context: nil, characters: "\r",
                                        charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
            _ = sheet.performKeyEquivalent(with: event)
        }
        await settle()
        check("P-035 Return copies the text shown, word for word", Clipboard.board.string(forType: .string) == report)
        let projects = model.usage.fullReport.projects(.all).flatMap { [$0.name, $0.path ?? $0.name] }
        let named = (projects + ["/Users/", "demo", NSUserName()]).filter { report.contains($0) }
        check("P-035 the report names no project, folder or account", named.isEmpty, "\(named.prefix(3))")
        let agents = AgentOrder.readable.map(AgentNames.name)
        check("P-035 the report gives the versions, the agents, the error and the last crash",
              report.contains("Token Meter \(AppVersion.number) (\(AppVersion.build))") && report.contains("macOS \(ProblemReport.currentSystem)")
              && agents.allSatisfy(report.contains) && report.contains("SQLite 14") && report.contains("EXC_BREAKPOINT"))
        let all = sums(model.activity.allUsage)
        check("P-035 the report has no usage figure",
              !report.contains("$") && !report.contains(Formats.integer(all.responses)) && !report.contains("\(all.responses)"))
        model.showsReport = false
        await settle()
        AppModel.problems = kept
    }
}
