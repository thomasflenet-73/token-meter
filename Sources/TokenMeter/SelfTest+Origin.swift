import AppKit
import TokenMeterKit

/// Ticket 12: « D'où vient ce chiffre ? » (P-025), with real mouse events sent
/// to the window of the test run, never to the Mac's own pointer.
extension SelfTest {
    /// One thing on screen, as an assistive app sees it.
    private struct Node {
        let object: NSObject
        let label: String
        let help: String
        /// In the window, from the bottom left.
        let frame: NSRect
    }

    private static func pause(_ seconds: Double = 0.3) async { try? await Task.sleep(for: .seconds(seconds)) }

    private static func nodes(of window: NSWindow) -> [Node] {
        readAccessibility()
        var out: [Node] = []
        var seen = Set<ObjectIdentifier>()
        func walk(_ element: Any, depth: Int) {
            guard depth < 80, let object = element as? NSObject, seen.insert(ObjectIdentifier(object)).inserted else { return }
            func get(_ name: String) -> Any? {
                let selector = NSSelectorFromString(name)
                guard object.responds(to: selector) else { return nil }
                return object.perform(selector)?.takeUnretainedValue()
            }
            func text(_ any: Any?) -> String { (any as? String) ?? (any as? NSAttributedString)?.string ?? "" }
            if object.responds(to: NSSelectorFromString("accessibilityFrame")),
               let screen = (object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue {
                let label = [text(get("accessibilityLabel")), text(get("accessibilityTitle")), text(get("accessibilityValue"))]
                    .filter { !$0.isEmpty }.joined(separator: " ")
                out.append(Node(object: object, label: label, help: text(get("accessibilityHelp")), frame: window.convertFromScreen(screen)))
            }
            (object as? NSView)?.subviews.forEach { walk($0, depth: depth + 1) }
            for child in (get("accessibilityChildren") as? [Any]) ?? [] { walk(child, depth: depth + 1) }
        }
        if let root = window.contentView { walk(root, depth: 0) }
        return out
    }

    private static func mouse(_ type: NSEvent.EventType, _ point: NSPoint, in window: NSWindow) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1,
                           pressure: type == .leftMouseDown ? 1 : 0)
    }

    /// Clicks a point of the window. The window of a run stays in the background, where a first click
    /// only wakes it up: it is told it is the key one, which changes nothing outside this app.
    private static func click(_ point: NSPoint, in window: NSWindow) async {
        window.becomeKey()
        guard let down = mouse(.leftMouseDown, point, in: window) else { return }
        // A table waits for the button to go up in the queue, a chart in the window.
        if let up = mouse(.leftMouseUp, point, in: window) { NSApp.postEvent(up, atStart: false) }
        window.sendEvent(down)
        await pause(0.4)
    }

    /// The amount the open panel must show: the engine asked again, written as the page writes it.
    private static func expected(_ model: AppModel) async -> String? {
        guard case let .origin(scope) = model.sheet, let origin = try? await model.engine.origin(of: model.usage.current(scope)) else { return nil }
        if let agent = scope.agent, model.usage.agentLines.contains(where: { $0.id == agent && $0.figuresUnknown }) { return AgentText.unknown() }
        if scope.isAverage, let average = origin.average { return Formats.dollars(average) }
        return AgentText.cost(origin.totals)
    }

    /// Closes the panel the way a person does, with Escape.
    private static func close(_ model: AppModel, _ window: NSWindow) async -> Bool {
        if let sheet = window.attachedSheet { _ = pressEscape(in: sheet) }
        let start = ContinuousClock.now
        while window.attachedSheet != nil || model.sheet != nil, ContinuousClock.now - start < .seconds(3) { await pause(0.05) }
        let closed = model.sheet == nil
        model.sheet = nil
        await pause(0.1)
        return closed
    }

    /// Clicks amounts of the page on screen, and compares each with its panel.
    private static func amountsOf(_ page: String, _ model: AppModel, _ window: NSWindow, atLeast least: Int, limit: Int = 14) async {
        await pause(0.8)
        let help = OriginText.help(), visible = window.contentLayoutRect
        // The row of a model answers the hover with the model's id: its amount is found by that.
        let ids = Set(model.usage.fullReport.models(.all).map(\.id))
        let all = nodes(of: window).filter { $0.frame.width > 1
            && ($0.help.contains(help) || ids.contains($0.help.components(separatedBy: ", ")[0]) && ($0.label.contains("$") || $0.label.contains(AgentText.cost(Totals(responses: 1, unknownPriceResponses: 1))))) }
        var problems: [String] = [], clicked = 0
        // By the accessible action: what VoiceOver and the keyboard do.
        for node in all.prefix(limit) {
            _ = node.object.perform(NSSelectorFromString("accessibilityPerformPress"))
            await pause(0.5)
            guard let amount = await expected(model), let sheet = window.attachedSheet else { problems.append("nothing opened: \(node.label)"); continue }
            let shown = texts(of: sheet)
            clicked += 1
            if !node.label.contains(amount) { problems.append("page « \(node.label) », panel « \(amount) »") }
            if !shown.contains(where: { $0.contains(amount) }) { problems.append("the panel does not show \(amount)") }
            if !(await close(model, window)) { problems.append("Escape does not close: \(node.label)") }
        }
        check("P-025 \(page): each amount opens its panel, with the same amount (\(clicked) of \(all.count))",
              problems.isEmpty && clicked >= least, problems.prefix(4).joined(separator: " | "))
        // With the mouse, on the first ones in view: the frame of a row holds more than its amount, so only those that are the amount alone.
        let alone = all.filter { visible.contains($0.frame) && $0.frame.width < 160 && $0.frame.height < 50 }
        for node in alone.prefix(2) {
            await click(NSPoint(x: node.frame.midX, y: node.frame.midY), in: window)
            check("P-025 \(page): a click with the mouse opens the panel", window.attachedSheet != nil && model.sheet != nil, "\(node.label) \(node.frame)")
            _ = await close(model, window)
        }
    }

    /// Clicks along a chart until a bar answers.
    private static func bars(_ title: String, _ model: AppModel, _ window: NSWindow) async {
        let found = nodes(of: window).filter { $0.label.contains(title) && $0.frame.width > 150 && $0.frame.height > 60 }
        guard let chart = found.min(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else {
            check("P-025 the chart « \(title) » is on screen", false)
            return
        }
        for step in stride(from: 0.95, to: 0.1, by: -0.06) {
            await click(NSPoint(x: chart.frame.minX + chart.frame.width * step, y: chart.frame.minY + chart.frame.height * 0.4), in: window)
            if model.sheet != nil { break }
        }
        let amount = await expected(model)
        let shown = window.attachedSheet.map(texts(of:)) ?? []
        check("P-025 a click on a bar of « \(title) » opens its panel", amount.map { value in shown.contains { $0.contains(value) } } ?? false,
              "\(chart.frame) \(amount ?? "nothing opened")")
        _ = await close(model, window)
        // Without the mouse: the chart lists its bars as actions, each with its amount.
        func actions(_ node: Node) -> [NSAccessibilityCustomAction] {
            let selector = NSSelectorFromString("accessibilityCustomActions")
            guard node.object.responds(to: selector) else { return [] }
            return (node.object.perform(selector)?.takeUnretainedValue() as? [NSAccessibilityCustomAction] ?? []).filter { $0.name.contains("$") }
        }
        let spoken = found.map(actions).max { $0.count < $1.count } ?? []
        guard let action = spoken.last else {
            check("P-025 the bars of « \(title) » open without the mouse", false, "no action")
            return
        }
        if let handler = action.handler { _ = handler() } else if let selector = action.selector { _ = action.target?.perform(selector, with: action) }
        await pause(0.6)
        let same = await expected(model)
        check("P-025 the bars of « \(title) » open without the mouse (\(spoken.count))",
              window.attachedSheet != nil && same.map { action.name.contains($0) } ?? false, "\(action.name) \(same ?? "nothing opened")")
        _ = await close(model, window)
    }

    /// The small map of the Overview: in dollars a click on a day explains it, in responses it does nothing.
    private static func miniMap(_ model: AppModel, _ window: NSWindow) async {
        await pause(0.5)
        guard let map = nodes(of: window).first(where: { $0.label.contains(String(localized: "Activity heatmap")) && $0.frame.width > 100 }) else {
            check("P-025 the small map is on screen", false)
            return
        }
        func clickDays() async {
            for step in stride(from: 0.9, to: 0.3, by: -0.09) {
                await click(NSPoint(x: map.frame.minX + map.frame.width * step, y: map.frame.midY - 4), in: window)
                if model.sheet != nil { break }
            }
        }
        model.activity.measure = .responses
        await clickDays()
        check("P-025 in responses, a day of the small map opens nothing", model.sheet == nil)
        model.activity.measure = .dollars
        await pause(0.5)
        await clickDays()
        let amount = await expected(model)
        let shown = window.attachedSheet.map(texts(of:)) ?? []
        check("P-025 in dollars, a day of the small map opens its panel", amount.map { value in shown.contains { $0.contains(value) } } ?? false,
              "\(map.frame) \(amount ?? "nothing opened")")
        _ = await close(model, window)
    }

    static func originChecks(_ model: AppModel) async {
        guard let window = mainWindow else {
            check("P-025 the window is there", false)
            return
        }
        let usage = model.usage
        let kept = (model.sidebar, usage.period, model.activity.measure, model.agentFilter)
        window.setContentSize(NSSize(width: 1100, height: 1000))
        model.agentFilter = nil
        model.activity.measure = .dollars
        usage.period = .all

        model.sidebar = .vueEnsemble
        // The first reading of a window only switches its accessibility on.
        _ = nodes(of: window)
        await pause(1)
        await amountsOf("Overview", model, window, atLeast: 8)
        await bars(String(localized: "Cost per day over the last 30 days"), model, window)
        await miniMap(model, window)
        model.sidebar = .projets
        await amountsOf("Projects", model, window, atLeast: 4, limit: 6)
        usage.selectedProject = usage.projects.first?.id
        await amountsOf("Projects, detail", model, window, atLeast: 6)
        usage.selectedProject = nil
        model.sidebar = .modeles
        await amountsOf("Models", model, window, atLeast: 5)
        await bars(UsageText.chartTitleByModel(usage.period.bucket), model, window)
        model.sidebar = .agents
        await amountsOf("Agents", model, window, atLeast: 2)
        usage.selectedAgent = .codex
        await amountsOf("Agents, detail", model, window, atLeast: 4)
        usage.selectedAgent = nil
        model.sidebar = .activite
        await amountsOf("Activity", model, window, atLeast: 2)
        await bars(String(localized: "Busiest Hours"), model, window)
        if let day = model.activity.usage.filter({ $0.value.cost > 0 }).keys.max() {
            model.activity.toggleDetail(day)
            await amountsOf("Activity, a day", model, window, atLeast: 4)
            model.activity.toggleDetail(day)
        }

        // View > Where Does This Number Come From?
        model.sidebar = .modeles
        await pause()
        func find(_ menu: NSMenu) -> NSMenuItem? {
            menu.update()
            for item in menu.items {
                if item.title == OriginText.title() { return item }
                if let sub = item.submenu, let found = find(sub) { return found }
            }
            return nil
        }
        if let item = NSApp.mainMenu.flatMap(find) {
            check("P-025 the menu item has its shortcut", item.keyEquivalent == "i" && item.keyEquivalentModifierMask == .command)
            pressMenuItem(item)
            await pause(0.8)
            // The first reading of the sheet builds its tree, the second one reads all of it.
            _ = window.attachedSheet.map(texts(of:))
            await pause(0.6)
            let shown = window.attachedSheet.map(texts(of:)) ?? []
            let totals = usage.report.totals(usage.period), origin = try? await model.engine.origin(of: usage.scope())
            check("P-025 the menu explains the total of the page",
                  shown.contains(OriginText.title()) && shown.contains { $0.contains(AgentText.cost(totals)) })
            if let origin {
                check("P-025 the panel lists the duplicates and the unknown prices",
                      shown.contains { $0.contains(OriginText.duplicates(origin)) } && shown.contains { $0.contains(OriginText.unpriced(origin)) })
                check("P-025 the panel gives the source and the date of every price", !origin.lines.isEmpty
                      && origin.lines.allSatisfy { line in shown.contains { $0.contains(OriginText.source(line.applied)) } })
            }
            // The problem report never opens over it, nor it over the report.
            _ = await close(model, window)
            model.showsReport = true
            model.explain(usage.scope())
            check("P-025 the panel never takes the place of the problem report", model.showsReport)
            model.showsReport = false
            await pause(0.6)
        } else {
            check("P-025 the menu item exists", false)
        }
        (model.sidebar, usage.period, model.activity.measure, model.agentFilter) = kept
        window.setContentSize(NSSize(width: 1100, height: 720))
        await pause()
    }
}
