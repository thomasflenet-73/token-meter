import AppKit
import SwiftUI
import TokenMeterKit

/// Ticket 08: the filter by agent and the Agents page, on the fake logs of
/// Claude Code and Codex read together (Fixtures/both/reference.json, totals
/// computed outside the app by tools/reference-both.py).
@MainActor
extension SelfTest {
    private static func settle(_ seconds: Double = 0.3) async { try? await Task.sleep(for: .seconds(seconds)) }

    /// Each agent alone equals its part of reference.json on every page; the
    /// two agents add up to the total on every page, a project and a day
    /// worked by both included; the menu, the shortcuts, the filter kept from
    /// page to page; then Codex cut: one agent, no filter, the series again.
    static func agentFilterChecks(_ model: AppModel) async {
        let usage = model.usage, activity = model.activity
        guard let whole = Reference.load(), let claude = Reference.load(agent: "claude-code"), let codex = Reference.load(agent: "codex"),
              let json = referenceJSON() else {
            check("T-08 Fixtures/both/reference.json is readable, with each agent's part", false)
            return
        }
        model.agentFilter = nil
        await usage.refreshNow()
        check("T-08 two agents with responses: the filter, the Agents card and the Agents column show",
              model.showsAgentFilter && usage.comparesAgents && usage.countedAgents == [.claudeCode, .codex],
              "\(usage.countedAgents)")
        check("T-08 the Agents page lists both, the most expensive first",
              usage.agentLines.map(\.id) == [.claudeCode, .codex] && usage.agentLines.allSatisfy(\.enabled))
        let sharedProjects = json["sharedProjects"] as? [String] ?? []
        let sharedDays = (json["sharedDays"] as? [String] ?? []).compactMap(dayKey)
        check("T-08 the fake logs have projects and days worked by both agents", sharedProjects.count >= 2 && sharedDays.count >= 2)

        // Every figure of every page, for every agent, then each agent alone.
        let all = await figures(model, sharedProjects: sharedProjects, sharedDays: sharedDays)
        var each: [AgentID: Figures] = [:]
        for id in [AgentID.claudeCode, .codex] {
            model.agentFilter = id
            await settle(0.1)
            each[id] = await figures(model, sharedProjects: sharedProjects, sharedDays: sharedDays)
        }
        model.agentFilter = nil
        await settle(0.1)
        let claudeFigures = each[.claudeCode] ?? Figures(), codexFigures = each[.codex] ?? Figures()
        var wrong: [String] = []
        for key in Set(all.sums.keys).union(claudeFigures.sums.keys).union(codexFigures.sums.keys).sorted() {
            let a = all.sums[key] ?? Totals(), c = claudeFigures.sums[key] ?? Totals(), x = codexFigures.sums[key] ?? Totals()
            if a.responses != c.responses + x.responses || a.tokens.total != c.tokens.total + x.tokens.total
                || a.unknownPriceResponses != c.unknownPriceResponses + x.unknownPriceResponses || abs(a.cost - c.cost - x.cost) > 1e-6 {
                wrong.append(key)
            }
        }
        let pages = Set(all.sums.keys.map { $0.split(separator: ".").first.map(String.init) ?? $0 }).sorted()
        check("T-08 Claude Code + Codex = every agent, figure by figure on every page (\(all.sums.count) figures: \(pages.joined(separator: ", ")))",
              wrong.isEmpty && all.sums.count > 300, "\(wrong.prefix(8))")
        check("T-08 the figures of a project worked by both add up (Projets, its bars, its models, its sessions)",
              sharedProjects.allSatisfy { path in all.sums.keys.contains { $0.hasPrefix("series.\(path)") } && all.sums["projects.\(Period.all.rawValue).\(path)"] != nil }
                && wrong.filter { $0.hasPrefix("series.") || $0.hasPrefix("projectModels.") || $0.hasPrefix("projects.") }.isEmpty)
        check("T-08 the figures of a day worked by both add up (Activité, its bubble, its detail, its projects and models)",
              sharedDays.allSatisfy { all.sums["detail.\($0)"] != nil && all.sums["activity.\($0)"] != nil }
                && wrong.filter { $0.hasPrefix("detail.") || $0.hasPrefix("activity.") }.isEmpty)
        // What does not add up, and why: a project or a day worked by both counts once.
        let unionProjects = Set(claudeFigures.projects).union(codexFigures.projects)
        check("T-08 a project worked by both is one project: the count of projects is the union",
              Set(all.projects) == unionProjects && all.projects.count < claudeFigures.projects.count + codexFigures.projects.count)
        let unionDays = claudeFigures.activeDays.union(codexFigures.activeDays)
        check("T-08 a day worked by both is one active day (« Mes habitudes », the streaks)",
              all.activeDays == unionDays && all.weekdayActive == unionDays.filter { $0 >= all.firstDay }.count
                && all.longest >= max(claudeFigures.longest, codexFigures.longest),
              "\(all.weekdayActive) vs \(unionDays.count)")
        check("T-08 sessions add up: each one belongs to one agent",
              all.sessions == claudeFigures.sessions + codexFigures.sessions && all.sessions > 0, "\(all.sessions)")
        check("T-08 with one agent, the map's levels follow its own days: a day of the other agent only is empty",
              codexFigures.levelDays.isSubset(of: codexFigures.activeDays) && !codexFigures.levelDays.isEmpty
                && claudeFigures.levelDays.isSubset(of: claudeFigures.activeDays) && codexFigures.levelDays != all.levelDays)
        check("T-08 with one agent, the map's numbers are its own (bubble, scale)",
              codexFigures.mapMatches && claudeFigures.mapMatches && all.mapMatches)
        check("T-08 with one agent, the map's levels are those of a map built apart on its own days, from 0 to 4",
              codexFigures.levelsRebuilt && claudeFigures.levelsRebuilt && all.levelsRebuilt
                && [codexFigures, claudeFigures, all].allSatisfy { $0.maxLevel <= 4 && $0.maxLevel > 0 })

        // The series of the pages again, on each agent alone, against its own part of reference.json.
        for (id, ref, name) in [(AgentID.claudeCode, claude, "Claude Code"), (.codex, codex, "Codex")] {
            model.agentFilter = id
            await settle(0.1)
            scope = "[\(name) only] "
            dayChecks(activity, ref)
            await usageChecks(usage, ref)
            await habitsChecks(activity, usage, ref)
            scope = ""
        }
        model.agentFilter = nil
        await settle(0.1)
        check("T-08 back on every agent, the map has every response again", sums(activity.usage).responses == whole.responses)

        await filterKeptChecks(model)
        await agentMenuChecks(model)
        await agentPageChecks(model, codexRef: json)
        await oneAgentChecks(model, claude: claude)
    }

    /// The map and its days equal the reference, day by day (S-001 on one agent).
    private static func dayChecks(_ activity: ActivityModel, _ ref: Reference) {
        let total = sums(activity.usage)
        check("S-001 responses, tokens and cost equal reference.json",
              total.responses == ref.responses && total.tokens == ref.tokens && total.unknown == ref.unknown && abs(total.cost - ref.cost) < 1e-5,
              "\(total) vs \(ref.responses) \(ref.tokens) \(ref.cost)")
        let wrongDays = activity.usage.filter { day, u in
            guard let e = ref.days[day.description] else { return u.responses > 0 }
            return e.responses != u.responses || e.tokens != u.tokens || abs(e.cost - u.cost) > 1e-5
        }
        check("S-001 every day of the map equals reference.json", wrongDays.isEmpty, "\(wrongDays.keys.prefix(5))")
    }

    /// The filter keeps its choice from page to page, and the Agents page greys it.
    private static func filterKeptChecks(_ model: AppModel) async {
        model.agentFilter = .codex
        var kept = 0
        for page in SidebarItem.allCases {
            model.sidebar = page
            await settle(0.2)
            if model.agentFilter == .codex && model.usage.agent == .codex && model.activity.agent == .codex { kept += 1 }
        }
        check("T-08 the filter keeps its choice on every page", kept == SidebarItem.allCases.count, "\(kept)")
        model.sidebar = .agents
        await settle(0.3)
        check("T-08 the Agents page compares every agent whatever the filter",
              model.usage.agentLines.count == 2 && model.usage.agentLines.allSatisfy { $0.totals.responses > 0 })
        model.agentFilter = nil
        model.sidebar = .vueEnsemble
        await settle(0.2)
        if let shown = filterInToolbar() {
            check("T-08 the filter is in the window's toolbar, with its help", shown)
        } else {
            check("T-08 the main window is open for the toolbar", false)
        }
    }

    /// The items of Présentation > Agent, separators left out.
    static func agentMenuItems() -> [NSMenuItem] {
        let all = AgentText.all()
        var found: NSMenu?
        func walk(_ menu: NSMenu?) {
            for item in menu?.items ?? [] where found == nil {
                if item.title == all, let parent = item.menu { found = parent; return }
                walk(item.submenu)
            }
        }
        walk(NSApp.mainMenu)
        // SwiftUI fills a submenu when it opens: ask it to, as opening it would.
        if let found {
            found.delegate?.menuNeedsUpdate?(found)
            found.update()
        }
        return found?.items.filter { !$0.isSeparatorItem } ?? []
    }

    /// Présentation > Agent: Tous les agents ⌃⌥⌘0, then one item per agent ⌃⌥⌘1, ⌃⌥⌘2.
    private static func agentMenuChecks(_ model: AppModel) async {
        await settle(0.3)
        let all = AgentText.all()
        let menu = agentMenuItems()
        print("INFO T-08 the Agent menu's items enabled: \(menu.map(\.isEnabled)), filter shows \(model.showsAgentFilter)")
        let titles = menu.map(\.title)
        // The keys 0, 1, 2 of the keyboard: on a French one AppKit names the first « à » (the same key, without Shift).
        let keys = menu.map(\.keyEquivalent)
        let modifiers = menu.allSatisfy { $0.keyEquivalentModifierMask.intersection([.command, .control, .option, .shift]) == [.command, .control, .option] }
        print("INFO T-08 the Agent menu's keys: \(keys)")
        check("T-08 Présentation > Agent lists every agent and each one's shortcut (⌃⌥⌘0, ⌃⌥⌘1, ⌃⌥⌘2)",
              titles == [all, "Claude Code", "Codex"] && keys.count == 3 && Set(keys).count == 3 && !keys.contains("") && modifiers
                && (keys[1...] == ["1", "2"] || keys[1...] == ["&", "é"]), "\(titles) \(keys)")
        if let codex = menu.first(where: { $0.title == "Codex" }) {
            pressMenuItem(codex)
            await settle(0.3)
            check("T-08 the menu's Codex item shows Codex on every page", model.agentFilter == .codex && model.usage.agent == .codex,
                  "enabled \(codex.isEnabled), filters \(model.filters(by: .codex)), action \(String(describing: codex.action)), state \(codex.state.rawValue)")
            if let back = agentMenuItems().first(where: { $0.title == all }) {
                pressMenuItem(back)
                await settle(0.3)
            }
            check("T-08 the menu's « all agents » item shows every agent again", model.agentFilter == nil && model.usage.agent == nil)
        }
    }

    /// The Agents page's figures (P-023), its detail, its columns, and the discreet mode on it.
    private static func agentPageChecks(_ model: AppModel, codexRef json: [String: Any]) async {
        let usage = model.usage
        let parts = json["agents"] as? [String: [String: Any]] ?? [:]
        usage.period = .all
        await settle(0.2)
        var wrong: [String] = []
        for line in usage.agentLines {
            guard let part = parts[line.id.rawValue] else { wrong.append(line.id.rawValue); continue }
            let ok = line.totals.responses == part["responses"] as? Int && line.totals.tokens.total == part["tokens"] as? Int
                && abs(line.totals.cost - Reference.number(part["knownCost"])) < 1e-5
                && line.allSessions == part["sessions"] as? Int
                && line.lastDay?.description == part["lastDay"] as? String
            if !ok { wrong.append("\(line.id.rawValue): \(line.totals.responses) \(line.totals.cost) \(line.allSessions) \(line.lastDay?.description ?? "-")") }
        }
        check("T-08 Agents, all time: each agent's cost, tokens, responses, sessions and last day equal reference.json", wrong.isEmpty, "\(wrong)")
        let shares = usage.agentLines.compactMap(\.share)
        check("T-08 the shares of cost add up to 100 %", shares.count == 2 && abs(shares.reduce(0, +) - 1) < 1e-9)
        let codex = usage.agentLines.first { $0.id == .codex }
        check("T-08 Codex has a session with no reading: « Incomplet », with every session counted, its figures known",
              codex?.precision == .incomplete && codex?.incompleteSessions == 1 && codex?.hasReadings == true && codex?.figuresUnknown == false,
              "\(String(describing: codex?.precision))")
        check("T-08 Claude Code is verified, Codex says « Pas encore vérifié »",
              usage.agentLines.first { $0.id == .claudeCode }?.verified == true && codex?.verified == false)
        for period in Period.allCases {
            usage.period = period
            let lines = usage.agentLines.filter(\.enabled)
            let sum = lines.reduce(0) { $0 + $1.totals.responses }
            check("T-08 Agents, \(period.rawValue): the agents add up to the period", sum == usage.fullReport.totals(period).responses)
        }
        usage.period = .standard

        // The detail of an agent: its bars, its models and its projects add up to its line.
        usage.selectedAgent = .codex
        await settle(0.2)
        if let line = usage.selectedAgentLine {
            let report = usage.agentReport(.codex)
            let bars = report.series(usage.period).reduce(0) { $0 + $1.totals.cost }
            let models = report.models(usage.period).reduce(0) { $0 + $1.totals.responses }
            let projects = report.projects(usage.period).reduce(0) { $0 + $1.totals.responses }
            check("T-08 an agent's detail: its bars, models and projects add up to its line",
                  abs(bars - line.totals.cost) < 1e-9 && models == line.totals.responses && projects == line.totals.responses)
        } else {
            check("T-08 a click on Codex opens its detail", false)
        }
        usage.selectedAgent = nil
        // Présentation > Fermer le détail de l'agent (and the project's, ticket 03b), pressed as in the menu bar.
        func menuItem(_ title: String) -> NSMenuItem? {
            func walk(_ menu: NSMenu?) -> NSMenuItem? {
                for item in menu?.items ?? [] {
                    if item.title == title { return item }
                    if let found = walk(item.submenu) { return found }
                }
                return nil
            }
            return walk(NSApp.mainMenu)
        }
        model.sidebar = .agents
        usage.selectedAgent = .codex
        await settle(0.5)
        let closeAgent = menuItem(String(localized: "Close Agent Detail"))
        closeAgent.map(pressMenuItem)
        await settle(0.3)
        check("T-08 Présentation > Close Agent Detail closes it", closeAgent != nil && usage.selectedAgent == nil,
              "found \(closeAgent != nil), enabled \(closeAgent?.isEnabled ?? false)")
        model.sidebar = .projets
        usage.selectedProject = usage.projects.first?.id
        await settle(0.5)
        let closeProject = menuItem(String(localized: "Close Project Detail"))
        closeProject.map(pressMenuItem)
        await settle(0.3)
        check("T-03b Présentation > Close Project Detail closes it", closeProject != nil && usage.selectedProject == nil,
              "found \(closeProject != nil), enabled \(closeProject?.isEnabled ?? false)")
        usage.selectedProject = nil
        model.sidebar = .vueEnsemble
        let narrow = AgentColumns(width: AgentColumns.base), wide = AgentColumns(width: 1200)
        check("T-08 a narrow Agents table keeps Agent, Cost and Accuracy only, a wide one shows every column",
              !narrow.tokens && !narrow.responses && !narrow.sessions && !narrow.share && !narrow.lastDay
                && wide.tokens && wide.responses && wide.sessions && wide.share && wide.lastDay)
        let alone = AgentColumns(width: 1200, sortedBy: \AgentUsage.shareSort, withShare: false)
        check("T-08 the Share column hides when fewer than two agents have a share, even sorted by it",
              !alone.share && alone.tokens && alone.sessions)

        // An agent with sessions and no reading at all: « Inconnu », never 0 $ (Codex on the Mac of departure,
        // 12 sessions). The page's own function, on Claude Code's figures and a Codex with no reading.
        if let claudeStatus = usage.agentStatuses.first(where: { $0.info.id == .claudeCode }),
           let codexStatus = usage.agentStatuses.first(where: { $0.info.id == .codex }) {
            let bare = AgentStatus(info: codexStatus.info, enabled: true, folders: codexStatus.folders, responses: 0, unrecognizedLines: 0,
                                   lastUnrecognized: nil, sessions: 12, incompleteSessions: 12)
            let line = usage.fullReport.only(.claudeCode).agents(.all, statuses: [claudeStatus, bare]).first { $0.id == .codex }
            check("T-08 an agent with 12 sessions and no reading: listed with its 12 sessions, its figures unknown (« Inconnu »), no share",
                  line?.figuresUnknown == true && line?.shownSessions == 12 && line?.precision == .incomplete && line?.share == nil,
                  "\(String(describing: line))")
        } else {
            check("T-08 the engine gives each agent's status", false)
        }
    }

    /// Codex cut in Réglages > Agents: the filter on it goes back to every
    /// agent and leaves; the series of the pages runs again on one agent.
    private static func oneAgentChecks(_ model: AppModel, claude: Reference) async {
        let usage = model.usage, activity = model.activity
        model.agentFilter = .codex
        await settle(0.1)
        await model.setAgent(.codex, enabled: false)
        let start = ContinuousClock.now
        while usage.countedAgents != [.claudeCode] || model.agentFilter != nil || sums(activity.usage).responses != claude.responses,
              ContinuousClock.now - start < .seconds(5) {
            await settle(0.1)
        }
        check("T-08 cutting Codex while the filter shows it: the filter goes back to every agent",
              model.agentFilter == nil && usage.agent == nil && activity.agent == nil)
        check("T-08 one agent with responses: no filter, no Agents card, no Agents column, no agent the menu acts on",
              !model.showsAgentFilter && !usage.comparesAgents && AgentMenuState.shared.agents.isEmpty)
        await settle(0.2)
        if let shown = filterInToolbar() {
            check("T-08 one agent with responses: the toolbar has no filter", !shown)
        }
        // The menu keeps Codex's item: with Codex cut, it does nothing.
        if let item = agentMenuItems().first(where: { $0.title == "Codex" }) {
            pressMenuItem(item)
            await settle(0.3)
            check("T-08 with Codex cut, its menu item and shortcut do nothing", model.agentFilter == nil && usage.agent == nil)
        } else {
            check("T-08 Présentation > Agent keeps Codex's item", false)
        }
        let cut = usage.agentLines.last
        model.sidebar = .agents
        await settle(0.4)
        let pageTexts = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }).map(texts(of:)) ?? []
        model.sidebar = .vueEnsemble
        check("T-08 the Agents page still lists Codex, last, « Coupé », in no total",
              cut?.id == .codex && cut?.enabled == false && cut?.totals.responses == 0 && usage.agentLines.count == 2
                && pageTexts.contains(AgentText.turnedOff()), "\(pageTexts.count) texts read")
        scope = "[one agent] "
        dayChecks(activity, claude)
        await usageChecks(usage, claude)
        await habitsChecks(activity, usage, claude)
        scope = ""
        await model.setAgent(.codex, enabled: true)
        let back = ContinuousClock.now
        while usage.countedAgents.count != 2, ContinuousClock.now - back < .seconds(5) { await settle(0.1) }
        check("T-08 Codex back: the filter shows again, on every agent", model.showsAgentFilter && model.agentFilter == nil
              && AgentMenuState.shared.agents == [.claudeCode, .codex])
    }

    /// The Agents page at 9 widths (the same path as Projets in ticket 03b):
    /// choose an agent, another, change the width, Escape closes the detail.
    static func agentDetailWindowChecks(_ model: AppModel, rounds: Int) async {
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            check("T-08 the main window is open for the Agents page", false)
            return
        }
        let agents = model.usage.agentLines.map(\.id)
        guard agents.count >= 2 else {
            check("T-08 there are two agents to choose on the Agents page", false, "\(agents)")
            return
        }
        let original = window.contentView?.bounds.size ?? NSSize(width: 1100, height: 720)
        let screen = window.screen?.visibleFrame.width ?? 1440
        let widest = max(1100, (screen - 40).rounded(.down))
        let widths: [CGFloat] = [760, 800, 860, 920, 980, 1040, 1100, 1280, widest]
        var shown = 0, beside = 0, escaped = 0, sized = 0
        func shownNow() -> Bool {
            let frame = DetailPaneProbe.frame
            let inside = (window.contentView?.bounds.width).map { frame.minX >= 0 && frame.maxX <= $0 + 0.5 } ?? false
            let wide = DetailPaneProbe.beside ? abs(frame.width - DetailPane<EmptyView, EmptyView>.panelWidth) < 0.5 : frame.width >= 280
            return model.usage.selectedAgent != nil && inside && wide && frame.height > 0
        }
        for round in 0..<rounds {
            for (index, width) in widths.enumerated() {
                model.usage.selectedAgent = nil
                model.sidebar = .activite
                await settle(0.1)
                window.setContentSize(NSSize(width: width, height: 720))
                await settle(0.2)
                if abs((window.contentView?.bounds.width ?? 0) - width) < 0.5 { sized += 1 }
                model.sidebar = .agents
                await settle([0, 0.05, 0.3][(round + index) % 3])
                model.usage.selectedAgent = agents[(round + index) % agents.count]
                await settle(0.5)
                if shownNow() {
                    shown += 1
                    if DetailPaneProbe.beside { beside += 1 }
                }
                model.usage.selectedAgent = agents[(round + index + 1) % agents.count]
                await settle(0.3)
                window.setContentSize(NSSize(width: widths[(index + 3) % widths.count], height: 720))
                await settle(0.3)
                if pressEscape(in: window) {
                    await settle(0.2)
                    if model.usage.selectedAgent == nil { escaped += 1 }
                }
                model.usage.selectedAgent = nil
            }
        }
        let total = rounds * widths.count
        let lang = Bundle.main.preferredLocalizations.first ?? ""
        check("T-08 choosing an agent at \(widths.count) widths from 760 to \(Int(widest)), \(rounds)×, in \(lang): the app keeps running and the detail shows",
              shown == total && beside > 0 && beside < total && sized == total, "detail shown \(shown) of \(total), beside \(beside), sized \(sized)")
        check("T-08 Escape closes an agent's detail, beside the list or in its place", escaped == total, "\(escaped) of \(total)")
        model.sidebar = .activite
        window.setContentSize(original)
        await settle(0.5)
    }

    // MARK: Every figure of every page

    /// Whether the main window's toolbar holds the filter by agent, read by its
    /// help in the window's texts; nil without a main window.
    private static func filterInToolbar() -> Bool? {
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else { return nil }
        return texts(of: window).contains(AgentFilter.help)
    }

    struct Figures {
        var sums: [String: Totals] = [:]
        var projects: [String] = []
        var activeDays: Set<DayKey> = []
        var levelDays: Set<DayKey> = []
        var weekdayActive = 0
        var firstDay = DayKey(year: 2000, month: 1, day: 1)
        var longest = 0
        var sessions = 0
        var mapMatches = false
        var levelsRebuilt = false
        var maxLevel = 0
    }

    /// What every page shows, read from the models the views draw from.
    private static func figures(_ model: AppModel, sharedProjects: [String], sharedDays: [DayKey]) async -> Figures {
        let usage = model.usage, activity = model.activity
        var f = Figures()
        func put(_ key: String, _ t: Totals) { f.sums[key, default: Totals()].add(t) }
        func put(_ key: String, _ d: DayUsage) {
            put(key, Totals(responses: d.responses, tokens: TokenCounts(input: d.tokens), cost: d.cost, unknownPriceResponses: d.unknownPriceResponses))
        }
        // Vue d'ensemble: the figures, the trends' bases, the bars, the models.
        let o = usage.overview
        put("overview.last24h", o.last24h); put("overview.previous24h", o.previous24h)
        put("overview.last7", o.last7Days); put("overview.previous7", o.previous7Days)
        put("overview.last30", o.last30Days); put("overview.previous30", o.previous30Days)
        for bar in o.daily { put("overview.bar.\(bar.start)", bar.totals) }
        for m in o.models { put("overview.model.\(m.id)", m.totals) }
        // Projets, Modèles and « Mes habitudes », for every period.
        let standard = usage.period
        for period in Period.allCases {
            usage.period = period
            put("period.\(period.rawValue)", usage.periodTotals)
            for p in usage.projects {
                put("projects.\(period.rawValue).\(p.id)", p.totals)
                put("sessions.\(period.rawValue).\(p.id)", Totals(responses: p.sessions))
            }
            for m in usage.models { put("models.\(period.rawValue).\(m.id)", m.totals) }
            for point in usage.modelSeries { put("modelSeries.\(period.rawValue).\(point.id)", point.totals) }
            for h in usage.hours { put("hours.\(period.rawValue).\(h.hour)", h.totals) }
            for w in usage.weekdays { put("weekdays.\(period.rawValue).\(w.weekday)", w.totals) }
        }
        usage.period = .all
        f.projects = usage.projects.map(\.id)
        f.sessions = usage.projects.reduce(0) { $0 + $1.sessions }
        f.weekdayActive = usage.weekdays.reduce(0) { $0 + $1.activeDays }
        f.firstDay = usage.report.firstDay(of: .all)
        usage.period = standard
        // A project worked by both: its bars and its models (its detail).
        for path in sharedProjects {
            for point in usage.series(project: path) { put("series.\(path).\(point.start)", point.totals) }
            for m in usage.models(project: path) { put("projectModels.\(path).\(m.id)", m.totals) }
        }
        // Activité: the map, its bubbles and levels, and the detail of a day worked by both.
        for (day, u) in activity.usage { put("activity.\(day)", u) }
        f.activeDays = Set(activity.usage.filter { $0.value.responses > 0 }.keys)
        let data = activity.data
        f.levelDays = Set(data.layout.days.filter { (data.level(of: $0) ?? 0) > 0 })
        f.mapMatches = data.usage == activity.usage
        let apart = HeatmapData(layout: data.layout, usage: activity.usage, measure: data.measure)
        f.levelsRebuilt = data.layout.days.allSatisfy { data.level(of: $0) == apart.level(of: $0) }
        f.maxLevel = data.layout.days.compactMap { data.level(of: $0) }.max() ?? 0
        f.longest = usage.streaks.longest?.length ?? 0
        for day in sharedDays {
            activity.toggleDetail(day)
            if let detail = usage.dayDetail {
                put("detail.\(day)", detail.totals)
                for p in detail.projects { put("detail.\(day).project.\(p.id)", p.totals) }
                for m in detail.models { put("detail.\(day).model.\(m.id)", m.totals) }
            }
            activity.closeDetail()
        }
        return f
    }

    private static func referenceJSON() -> [String: Any]? {
        guard let path = ProcessInfo.processInfo.environment["APP_REFERENCE"],
              let data = FileManager.default.contents(atPath: path) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func dayKey(_ text: String) -> DayKey? {
        let p = text.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? DayKey(year: p[0], month: p[1], day: p[2]) : nil
    }
}
