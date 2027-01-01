import AppKit
import SwiftUI
import CryptoKit
import TokenMeterKit
import TokenMeterUI

/// Self-test for agents: runs the app's real functions on a test store,
/// prints PASS or FAIL per check, and quits with exit code 0 or 1.
///   APP_STORE=/tmp/TokenMeter-self.store ~/Applications/Token Meter.app/Contents/MacOS/TokenMeter --selftest
/// (tools/selftest.sh does this.) Add a check for every story with logic.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    /// The window comes back during the run (S-025) and asks again: one run only.
    private static var started = false

    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        guard requested, !started else { return }
        started = true
        app = model
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("SELFTEST refused: set APP_STORE to a file in /tmp")
            finish(code: 1)
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(0.5))
            check("the test store is in /tmp", Store.url.path.hasPrefix("/tmp") || Store.url.path.hasPrefix("/private/tmp"))
            check("the logs are a copy of the fake logs in /tmp", Store.logsFolder.path.hasPrefix("/tmp") || Store.logsFolder.path.hasPrefix("/private/tmp"))
            languageChecks()
            if !CommandLine.arguments.contains("--second-launch") {
                // A run stopped before its end leaves its choices: start from none.
                Preferences.defaults.removeObject(forKey: AppModel.discreetKey)
                Preferences.defaults.removeObject(forKey: UsageModel.numbersKey)
                for key in [AppModel.problemsKey, ReleaseChecker.enabledKey, "updates.state", "updates.ignored"] {
                    Preferences.defaults.removeObject(forKey: key)
                }
                if model.discreet { model.discreet = false }
                for id in [AgentID.claudeCode, .codex] where Store.chosenFolder(id) != nil { Store.setChosenFolder(id, nil) }
            }

            // tools/selftest-window.sh: only the window checks of ticket 03b, many rounds.
            // tools/speed.sh: only the speed checks of ticket 09, on 4 GB or on the real journals.
            if let megabytes = ProcessInfo.processInfo.environment["APP_SELFTEST_SPEED_ONLY"].flatMap(Int.init) {
                await speedChecks(megabytes: megabytes)
            } else if let part = ProcessInfo.processInfo.environment["APP_SELFTEST_FIRST"] {
                await firstLaunchChecks(model, part: part, openSettings: openSettings)
            } else if ProcessInfo.processInfo.environment["APP_SELFTEST_ORIGIN_ONLY"] != nil {
                await engineReady(model)
                await originChecks(model)
            } else if let rounds = ProcessInfo.processInfo.environment["APP_SELFTEST_WINDOW_ONLY"].flatMap(Int.init) {
                await engineReady(model)
                await projectDetailWindowChecks(model, rounds: rounds)
                await agentDetailWindowChecks(model, rounds: rounds)
            } else if CommandLine.arguments.contains("--second-launch") {
                await secondLaunchChecks(model.activity)
                rememberedChoicesChecks(model)
                await discreetSecondLaunchChecks(model, openSettings: openSettings)
                await settingsLanguageChecks(model, openSettings: openSettings)
                await reportChecks(model)
                await projectDetailWindowChecks(model, rounds: 1)
                await agentDetailWindowChecks(model, rounds: 1)
            } else {
                await engineChecks(model.activity, usage: model.usage)
                await agentChecks(model.engine, activity: model.activity)
                await activityChecks()
                colorChecks(model.usage)
                await projectDetailWindowChecks(model, rounds: 1)
                await agentDetailWindowChecks(model, rounds: 1)
                await historyChecks()
                await codexChecks()
                // Ticket 09: chapter 7, the short form (tools/speed.sh runs the whole one).
                await speedChecks()
                await priceChecks(model)
                // Ticket 07: Réglages and the discreet mode.
                await guardChecks()
                await dataChecks()
                await folderChecks(model)
                await correctionChecks(model)
                await confirmKeyChecks(model)
                await settingsLanguageChecks(model, openSettings: openSettings)
                await releaseChecks(model)
                await reportChecks(model)
                await originChecks(model)
                await discreetChecks(model, openSettings: openSettings)
                // Choices the second launch must find again (S-010, S-015, P-027: the mode stays on).
                model.sidebar = .modeles
                model.usage.period = .months12
                await widgetChecks(model)
                await backgroundChecks(model)
            }

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    /// When this process started, from the kernel: the clock S-007 counts from.
    static let processStart: Date = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return .now }
        let start = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
    }()

    /// Totals of the fake logs, computed outside the app (tools/reference.py).
    struct Reference {
        var responses = 0, unknown = 0, tokens = 0, cost = 0.0
        var days: [String: (responses: Int, tokens: Int, cost: Double)] = [:]
        var projects: [String: (responses: Int, tokens: Int, cost: Double)] = [:]
        /// Dated ids folded into their model, as the Modèles page shows them.
        var models: [String: (responses: Int, tokens: Int, cost: Double)] = [:]

        /// Every agent together, or one agent's part (`"claude-code"`, `"codex"`)
        /// of Fixtures/both/reference.json (tools/reference-both.py).
        static func load(agent: String? = nil) -> Reference? {
            guard let path = ProcessInfo.processInfo.environment["APP_REFERENCE"],
                  let data = FileManager.default.contents(atPath: path),
                  let whole = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            var json = whole
            if let agent {
                guard let part = (whole["agents"] as? [String: Any])?[agent] as? [String: Any] else { return nil }
                json = part
            }
            var ref = Reference()
            ref.responses = json["responses"] as? Int ?? -1
            ref.unknown = json["unknownPriceResponses"] as? Int ?? -1
            ref.tokens = (json["tokens"] as? [String: Any])?["total"] as? Int ?? json["tokens"] as? Int ?? -1
            ref.cost = json["knownCost"] as? Double ?? -1
            for (day, value) in json["days"] as? [String: [String: Any]] ?? [:] {
                ref.days[day] = (value["responses"] as? Int ?? -1, value["tokens"] as? Int ?? -1, number(value["cost"]))
            }
            for (path, value) in json["projects"] as? [String: [String: Any]] ?? [:] {
                ref.projects[path] = (value["responses"] as? Int ?? -1, value["tokens"] as? Int ?? -1, number(value["cost"]))
            }
            for (id, value) in json["models"] as? [String: [String: Any]] ?? [:] {
                var sums = ref.models[ModelName.key(id)] ?? (0, 0, 0)
                sums.responses += value["responses"] as? Int ?? 0
                sums.tokens += value["tokens"] as? Int ?? 0
                sums.cost += (value["cost"] as? Double) ?? Double(value["cost"] as? Int ?? 0)
                ref.models[ModelName.key(id)] = sums
            }
            return ref
        }

        /// A JSON number, whole or not (a cost of 0 is written 0.0 or 0).
        static func number(_ any: Any?) -> Double { (any as? NSNumber)?.doubleValue ?? -1 }

        /// Sum of the reference days from `first` to `last`, both counted.
        func sum(from first: DayKey, to last: DayKey) -> (responses: Int, cost: Double) {
            days.filter { $0.key >= first.description && $0.key <= last.description }
                .values.reduce((0, 0.0)) { ($0.0 + $1.responses, $0.1 + $1.cost) }
        }
    }

    static func sums(_ usage: [DayKey: DayUsage]) -> (responses: Int, unknown: Int, tokens: Int, cost: Double) {
        usage.values.reduce((0, 0, 0, 0.0)) { ($0.0 + $1.responses, $0.1 + $1.unknownPriceResponses, $0.2 + $1.tokens, $0.3 + $1.cost) }
    }

    /// P-011: Claude Code is one agent among others, every response is its,
    /// and cutting it empties the totals without losing anything.
    private static func agentChecks(_ engine: LogEngine, activity: ActivityModel) async {
        guard let ref = Reference.load(), let agents = try? await engine.agents(), let claude = agents.first(where: { $0.info.id == .claudeCode }) else {
            check("P-011 the engine lists its agents", false)
            return
        }
        // The checks before added an answer: compare with what the map shows now.
        let shown = sums(activity.usage).responses
        let codex = agents.first { $0.info.id == .codex }
        let codexRef = Reference.load(agent: "codex")?.responses ?? -1
        check("P-011 Claude Code and Codex are both read (ticket 08: Codex's fake journals are on), every response is one of theirs",
              claude.info.id == .claudeCode && claude.enabled && codex?.enabled == true
              && claude.responses + (codex?.responses ?? 0) == shown && shown >= ref.responses
              && codex?.responses == codexRef && agents.count == 2,
              "\(agents.map(\.info.id)) \(claude.responses) + \(codex?.responses ?? -1) vs \(shown)")
        // Two broken lines with tokens, and since ticket 09 the answer without `usage` (Fixtures/claude/README.md).
        check("P-011 its precision is Exact and its three lines with tokens not understood are counted apart",
              claude.info.precision == .exact && claude.unrecognizedLines == 3, "\(claude.unrecognizedLines)")
        do {
            try await engine.setAgent(.claudeCode, enabled: false)
            let cut = try await engine.dailyUsage()
            try await engine.setAgent(.claudeCode, enabled: true)
            let back = try await engine.dailyUsage()
            check("P-011 cutting Claude Code leaves only Codex in the totals, bringing it back restores them",
                  sums(cut).responses == codex?.responses && sums(back).responses == shown, "\(sums(cut).responses) left, \(sums(back).responses) back")
            // The window follows (`.updated`): wait for the map to have every response again.
            let start = ContinuousClock.now
            while sums(activity.usage).responses != shown, ContinuousClock.now - start < .seconds(5) {
                try? await Task.sleep(for: .milliseconds(100))
            }
            check("P-011 the map has every response again", sums(activity.usage).responses == shown)
        } catch {
            check("P-011 cutting Claude Code and bringing it back", false, "\(error)")
        }
    }

    /// The real engine on a copy of the fake logs (S-001, S-003, S-008, S-009).
    private static func engineChecks(_ activity: ActivityModel, usage: UsageModel) async {
        await activity.waitForRead()
        check("S-003 the first launch reads the logs with a progress bar", activity.sawReading)
        check("S-003 the read is over", activity.readFinishedAt != nil)

        // S-003: the journals are never written (every file is older than this launch).
        let folder = Store.logsFolder
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])?
            .compactMap { $0 as? URL } ?? []
        let touched = files.filter { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) >= processStart }
        check("S-003 no journal was modified by the read", !files.isEmpty && touched.isEmpty, touched.prefix(3).map(\.lastPathComponent).joined(separator: ", "))

        // S-001: the app's totals equal the totals computed outside the app.
        guard let ref = Reference.load() else {
            check("S-001 Fixtures/claude/reference.json is readable (APP_REFERENCE)", false)
            return
        }
        let total = sums(activity.usage)
        check("S-001 responses equal reference.json", total.responses == ref.responses, "\(total.responses) vs \(ref.responses)")
        check("S-001 tokens equal reference.json", total.tokens == ref.tokens, "\(total.tokens) vs \(ref.tokens)")
        check("S-001 unknown-price responses equal reference.json", total.unknown == ref.unknown, "\(total.unknown) vs \(ref.unknown)")
        check("S-002 known cost equals reference.json", abs(total.cost - ref.cost) < 1e-5, "\(total.cost) vs \(ref.cost)")
        let wrongDays = activity.usage.filter { day, usage in
            guard let expected = ref.days[day.description] else { return true }
            return expected.responses != usage.responses || expected.tokens != usage.tokens || abs(expected.cost - usage.cost) > 1e-5
        }
        check("S-001 every day equals reference.json", wrongDays.isEmpty && activity.usage.count == ref.days.count,
              "\(wrongDays.count) wrong days, \(activity.usage.count) vs \(ref.days.count) days")
        await usageChecks(usage, ref)
        await habitsChecks(activity, usage, ref)
        // Ticket 08: each agent alone, the sum of both, the menu, then one agent only.
        if let app { await agentFilterChecks(app) }

        // S-008: a new answer in a new session of a new project shows up in under 5 seconds.
        let before = sums(activity.usage)
        let updatesBefore = activity.updates
        let project = folder.appending(path: "-Users-demo-Documents-Selftest", directoryHint: .isDirectory)
        let id = UUID().uuidString.lowercased()
        let line = #"{"type":"assistant","timestamp":"2026-11-15T10:00:00.000Z","requestId":"req_selftest_\#(id)","sessionId":"\#(id)","cwd":"/Users/demo/Documents/Selftest","message":{"id":"msg_selftest_\#(id)","model":"claude-opus-5-5","role":"assistant","stop_reason":"end_turn","usage":{"input_tokens":1000,"output_tokens":500,"cache_read_input_tokens":0,"cache_creation_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":0},"server_tool_use":{"web_search_requests":0},"speed":"standard"}}}"# + "\n"
        try? FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try? line.write(to: project.appending(path: "\(id).jsonl"), atomically: false, encoding: .utf8)
        let added = ContinuousClock.now
        while sums(activity.usage).responses == before.responses, ContinuousClock.now - added < .seconds(5) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        let waited = ContinuousClock.now - added
        let after = sums(activity.usage)
        check("S-008 a new answer arrives in under 5 s, without any action", after.responses == before.responses + 1 && activity.updates > updatesBefore, "\(waited)")
        check("S-008 its cost is counted (0,014 $)", abs(after.cost - before.cost - 0.014) < 1e-9)
        // The other pages follow without any action.
        let followed = ContinuousClock.now
        while usage.report.totals(.all).responses != after.responses, ContinuousClock.now - followed < .seconds(3) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        check("S-008 Projets and Modèles follow the new answer",
              usage.report.totals(.all).responses == after.responses
                && usage.report.projects(.all).contains { $0.path == "/Users/demo/Documents/Selftest" })

        // S-009: Claude Code deletes an old journal; the map and the totals stay the same.
        if let old = files.first(where: { $0.lastPathComponent.hasPrefix("5eed0001-") }) {
            try? FileManager.default.removeItem(at: old)
            try? await Task.sleep(for: .seconds(2))
            await activity.refreshNow()
            let kept = sums(activity.usage)
            check("S-009 deleting a journal keeps its responses", kept.responses == after.responses && abs(kept.cost - after.cost) < 1e-9)
        } else {
            check("S-009 the journal to delete exists", false)
        }
    }

    /// S-027: the widget's file holds Vue d'ensemble's figures and the map's colors.
    private static func widgetChecks(_ model: AppModel) async {
        let usage = model.usage, activity = model.activity, feed = model.widget
        await usage.refreshNow()
        let read = WidgetSnapshot.read(from: feed.file)
        check("S-027 the app writes the widget's file next to the test store, never in the real one",
              read != nil && feed.file.path.hasPrefix("/tmp"))
        guard let read else { return }
        let o = usage.overview
        check("S-027 the widget's figures are Vue d'ensemble's (24 h, 7 and 30 days)",
              abs(read.last24h - o.last24h.cost) < 1e-9 && abs(read.last7Days - o.last7Days.cost) < 1e-9
                && abs(read.last30Days - o.last30Days.cost) < 1e-9 && read.last30Days > 0)
        check("S-027 the widget's projects are Vue d'ensemble's top projects",
              read.topProjects.map(\.name) == o.topProjects.map(\.name) && !read.topProjects.isEmpty)
        // Ticket 08: the widget shows every agent, whatever the filter of the window.
        if model.showsAgentFilter {
            model.agentFilter = .codex
            await usage.refreshNow()
            let filtered = WidgetSnapshot.read(from: feed.file)
            // Not `sameFigures`: the agents add up in any order, and the last decimals of a sum follow it.
            let close = filtered.map { f in
                f.levels == read.levels && f.topProjects.map(\.name) == read.topProjects.map(\.name)
                    && zip([f.last24h, f.last7Days, f.last30Days] + f.topProjects.map(\.cost),
                           [read.last24h, read.last7Days, read.last30Days] + read.topProjects.map(\.cost)).allSatisfy { abs($0 - $1) < 1e-9 }
            } ?? false
            check("S-027 with the window on one agent, the widget still counts every agent",
                  close && abs(usage.overview.last30Days.cost - read.last30Days) > 1e-9,
                  "24 h \(read.last24h) \(filtered?.last24h ?? -1), 7 d \(read.last7Days) \(filtered?.last7Days ?? -1), 30 d \(read.last30Days) \(filtered?.last30Days ?? -1), projects \(read.topProjects.map(\.name)) \(filtered?.topProjects.map(\.name) ?? []), levels \(filtered?.levels == read.levels)")
            model.agentFilter = nil
            await usage.refreshNow()
        }
        widgetBundleChecks()
        let today = DayKey(Store.today)
        check("S-027 the widget's map ends today", read.today == today.description)
        // Every case has the color of the same day on the Activité page in dollars.
        let year = HeatmapData(layout: HeatmapLayout(today: today), usage: activity.usage, measure: .dollars)
        let weeks = HeatmapLayout(today: today, columns: WidgetSnapshot.columns)
        var wrong = 0, filled = 0
        for column in 0..<WidgetSnapshot.columns {
            for row in 0..<HeatmapLayout.rowCount {
                let level = read.level(column: column, row: row, of: WidgetSnapshot.columns)
                if let day = weeks.day(column: column, row: row) {
                    if level != year.level(of: day) { wrong += 1 }
                    if level > 0 { filled += 1 }
                } else if level != -1 { wrong += 1 }
            }
        }
        check("S-027 every case of the 13 weeks has the Activité page's level in dollars", wrong == 0 && filled > 0, "\(wrong) wrong cases")
        let sums = [WidgetSnapshot.columns, WidgetSnapshot.mediumColumns].allSatisfy { count in
            let shown = HeatmapLayout(today: today, columns: count).days.reduce(0) { $0 + (activity.usage[$1]?.cost ?? 0) }
            return shown > 0 && abs(read.cost(ofLastWeeks: count) - shown) < 1e-9
        }
        check("S-027 the figure above the widget's map is the sum of its cases, large and medium", sums)
        let days = (0..<WidgetSnapshot.dayCount).map { activity.usage[today.adding(days: $0 + 1 - WidgetSnapshot.dayCount)]?.cost ?? 0 }
        check("S-027 the widget's bars are the Activité page's 14 last days in dollars",
              read.days.count == days.count && zip(read.days, days).allSatisfy { abs($0 - $1) < 1e-9 } && read.days.contains { $0 > 0 }, "\(read.days)")
        let medium = (0..<WidgetSnapshot.mediumColumns).allSatisfy { column in
            (0..<7).allSatisfy { read.level(column: column, row: $0, of: WidgetSnapshot.mediumColumns)
                == read.level(column: column + WidgetSnapshot.columns - WidgetSnapshot.mediumColumns, row: $0, of: WidgetSnapshot.columns) }
        }
        check("S-027 the medium widget shows the last 12 of those weeks", medium)
        // Noon: one hour earlier is the same day, even when the checks run just after midnight.
        let now = Lang.current.calendar.startOfDay(for: .now).addingTimeInterval(12 * 3600)
        check("S-027 WidgetKit is asked again at most every 10 minutes (the widget also reads every 15)",
              WidgetFeed.reloadInterval <= 15 * 60 && WidgetFeed.delay(lastReload: nil, now: now) == 0
                && abs(WidgetFeed.delay(lastReload: now.addingTimeInterval(-60), now: now) - 540) < 1e-6
                && WidgetFeed.delay(lastReload: now.addingTimeInterval(-700), now: now) == 0)
        // At noon: just after midnight, an hour ago is yesterday, which is said with its date.
        let noon = Calendar.current.startOfDay(for: now).addingTimeInterval(12 * 3600)
        check("S-027 an old file says when it was updated, a fresh one says nothing",
              WidgetCard.staleText(updatedAt: noon.addingTimeInterval(-600), now: noon) == nil
                && WidgetCard.staleText(updatedAt: noon.addingTimeInterval(-3600), now: noon)?.contains(Formats.clock(noon.addingTimeInterval(-3600))) == true)
    }

    /// P-002: the extension `build.sh` made, in the app, or beside a lot's copy.
    private static func widgetBundleChecks() {
        let name = "TokenMeterWidget.appex"
        let places = [Bundle.main.bundleURL.appending(path: "Contents/PlugIns/\(name)"),
                      Bundle.main.bundleURL.deletingLastPathComponent().appending(path: name)]
        guard let widget = places.first(where: { FileManager.default.fileExists(atPath: $0.path) }).flatMap(Bundle.init(url:)) else {
            check("P-002 the widget is made with the app", false)
            return
        }
        func info(_ key: String, _ bundle: Bundle) -> String? { bundle.object(forInfoDictionaryKey: key) as? String }
        check("P-002 the widget has the app's version", ["CFBundleShortVersionString", "CFBundleVersion"].allSatisfy {
            info($0, widget) != nil && info($0, widget) == info($0, .main)
        })
        // Every text of the widget in both languages: the app's own words, in the extension.
        let same = ["en", "fr"].allSatisfy { language in
            ["Localizable.strings", "Localizable.stringsdict"].allSatisfy { file in
                func words(_ bundle: Bundle) -> Data? {
                    bundle.resourceURL.flatMap { FileManager.default.contents(atPath: $0.appending(path: "\(language).lproj/\(file)").path) }
                }
                // English has no Localizable.strings: its sentences are the keys.
                return words(widget) == words(.main) && (words(widget) != nil || (language, file) == ("en", "Localizable.strings"))
            }
        }
        check("P-002 the widget holds the words in English and in French", same)
    }

    /// S-025 and S-026: the window closes, Token Meter keeps feeding the widget,
    /// and opening it again brings the window back.
    private static func backgroundChecks(_ model: AppModel) async {
        check("S-025 closing the last window does not quit",
              AppDelegate().applicationShouldTerminateAfterLastWindowClosed(NSApp) == false)
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && $0.isVisible }) else {
            check("S-025 the main window is open", false)
            return
        }
        // If closing quit the app, the run must not pass.
        exitCode = 1
        window.close()
        try? await Task.sleep(for: .seconds(1))
        exitCode = 0
        check("S-025 the window closed and the Dock icon goes, Token Meter still runs",
              !Background.dockWanted && Background.visibleWindows().isEmpty)

        // A new answer while the window is closed still reaches the widget, at the next 5-minute turn.
        let feed = model.widget
        let before = feed.written?.last7Days ?? -1
        let project = Store.logsFolder.appending(path: "-Users-demo-Documents-Fond", directoryHint: .isDirectory)
        let id = UUID().uuidString.lowercased()
        let line = #"{"type":"assistant","timestamp":"2026-12-01T09:00:00.000Z","requestId":"req_fond_\#(id)","sessionId":"\#(id)","cwd":"/Users/demo/Documents/Fond","message":{"id":"msg_fond_\#(id)","model":"claude-opus-5-5","role":"assistant","stop_reason":"end_turn","usage":{"input_tokens":1000,"output_tokens":500,"cache_read_input_tokens":0,"cache_creation_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":0},"server_tool_use":{"web_search_requests":0},"speed":"standard"}}}"# + "\n"
        try? FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try? line.write(to: project.appending(path: "\(id).jsonl"), atomically: false, encoding: .utf8)
        let added = ContinuousClock.now
        while !model.activity.staleWhileHidden, ContinuousClock.now - added < .seconds(8) {
            try? await Task.sleep(for: .milliseconds(100))
        }
        check("T-09 with no window, a new answer is read but the pages are not computed again",
              model.activity.staleWhileHidden && feed.written?.last7Days == before)
        model.usage.tick()
        while abs((feed.written?.last7Days ?? -1) - before - 0.014) > 1e-9, ContinuousClock.now - added < .seconds(16) {
            try? await Task.sleep(for: .milliseconds(100))
        }
        let onDisk = WidgetSnapshot.read(from: feed.file)?.last7Days ?? -1
        check("S-025 with the window closed, a new answer reaches the widget's file (+0,014 $ on 7 days)",
              abs(onDisk - before - 0.014) < 1e-9, "\(before) -> \(onDisk)")

        // Opening Token Meter again, as the Finder does: a reopen Apple event.
        let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication),
                                           targetDescriptor: NSAppleEventDescriptor(processIdentifier: getpid()),
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        _ = try? event.sendEvent(options: [.noReply], timeout: 2)
        let reopened = ContinuousClock.now
        while !NSApp.windows.contains(where: { $0.canBecomeMain && $0.isVisible }), ContinuousClock.now - reopened < .seconds(4) {
            try? await Task.sleep(for: .milliseconds(100))
        }
        check("S-025 opening Token Meter again brings the window and the Dock icon back",
              NSApp.windows.contains { $0.canBecomeMain && $0.isVisible } && Background.dockWanted)

        // Ticket 11: Help > Report a Problem with the window closed opens it again, with its sheet.
        NSApp.windows.first { $0.canBecomeMain && $0.isVisible }?.close()
        try? await Task.sleep(for: .seconds(1))
        let closed = Background.visibleWindows().isEmpty
        if let item = menuItem(String(localized: "Report a Problem…")) { pressMenuItem(item) }
        let asked = ContinuousClock.now
        while !NSApp.windows.contains(where: { $0.isVisible && $0.attachedSheet != nil }), ContinuousClock.now - asked < .seconds(4) {
            try? await Task.sleep(for: .milliseconds(100))
        }
        check("P-035 with the window closed, Help > Report a Problem opens it with its sheet",
              closed && NSApp.windows.contains { $0.isVisible && $0.attachedSheet != nil })
        model.showsReport = false
        try? await Task.sleep(for: .seconds(1))

        // S-026: the file that opens Token Meter at login, without a window.
        let login = model.loginItem
        check("S-026 a test run writes the login file beside its store, never in the person's folder",
              login.agent.folder.path.hasPrefix("/tmp") && login.state == .off && !login.agent.isInstalled)
        login.isOn = true
        let plist = NSDictionary(contentsOf: login.agent.file)
        let program = (plist?["ProgramArguments"] as? [String]) ?? []
        check("S-026 the login switch on writes a file that runs this app at login",
              login.state == .on && plist?["RunAtLoad"] as? Bool == true
                && program == [Bundle.main.executableURL?.path ?? "", LoginAgent.argument], program.joined(separator: " "))
        login.isOn = false
        check("S-026 the login switch off removes it", login.state == .off && !login.agent.isInstalled)
    }

    /// The same database, launched again (tools/selftest.sh runs it after the first pass).
    private static func secondLaunchChecks(_ activity: ActivityModel) async {
        await activity.waitForRead()
        check("S-007 the second launch shows no progress bar", !activity.sawReading)
        let shown = activity.firstDataAt.map { $0.timeIntervalSince(processStart) } ?? .infinity
        check("S-007 the map has its numbers in under 1 s after launch", shown < 1, String(format: "%.2f s", shown))
        if let ref = Reference.load() {
            let total = sums(activity.usage)
            // The first pass added two answers (S-008, and S-025) and deleted a journal (S-009).
            let added = 2
            check("S-009 nothing was lost after the deleted journal", total.responses == ref.responses + added, "\(total.responses) vs \(ref.responses + added)")
        }
    }

    /// P-012 on a store of its own, next to the test store: Codex's fake
    /// journals (Fixtures/codex), against their totals computed outside the
    /// app and against ccusage 20.1.4's output recorded next to them. The
    /// main store stays Claude Code's only, so its reference totals hold.
    private static func codexChecks() async {
        let fm = FileManager.default
        guard let referencePath = ProcessInfo.processInfo.environment["APP_REFERENCE"] else {
            check("P-012 Fixtures/ is found (APP_REFERENCE)", false)
            return
        }
        let fixtures = URL(fileURLWithPath: referencePath).deletingLastPathComponent().deletingLastPathComponent()
        let work = URL(fileURLWithPath: Store.url.path + "-codex", isDirectory: true)
        try? fm.removeItem(at: work)
        defer { try? fm.removeItem(at: work) }
        let home = work.appending(path: "codex"), claude = work.appending(path: "projects")
        let store = work.appending(path: "store/TokenMeter.sqlite")
        func json(_ name: String) -> [String: Any]? {
            fm.contents(atPath: fixtures.appending(path: "codex/\(name)").path)
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        }
        guard let ref = json("reference.json"), let days = ref["days"] as? [String: [String: Any]],
              let ccusage = json("ccusage-20.1.4-daily.json"), let theirs = ccusage["daily"] as? [[String: Any]] else {
            check("P-012 Fixtures/codex/reference.json and ccusage-20.1.4-daily.json are readable", false)
            return
        }
        do {
            try fm.createDirectory(at: claude, withIntermediateDirectories: true)
            try fm.copyItem(at: fixtures.appending(path: "codex/home"), to: home)
        } catch {
            check("P-012 Codex's fake journals are copied to /tmp", false, "\(error)")
            return
        }
        func n(_ any: Any?) -> Double { (any as? NSNumber)?.doubleValue ?? -1 }
        let engine = LogEngine(logsFolder: claude, codexHome: home, databaseURL: store, timeZone: TimeZone(identifier: "Europe/Paris")!)
        for await event in engine.start() { if case .finished = event { break } }
        defer { engine.stop() }
        do {
            let usage = try await engine.dailyUsage()
            var wrong: [String] = []
            for (day, r) in days {
                let u = usage.first { $0.key.description == day }?.value
                if Double(u?.responses ?? -1) != n(r["responses"]) || Double(u?.tokens ?? -1) != n(r["tokens"])
                    || Double(u?.unknownPriceResponses ?? -1) != n(r["unknownPriceResponses"]) || abs((u?.cost ?? -1) - n(r["cost"])) > 1e-9 {
                    wrong.append(day)
                }
            }
            check("P-012 Codex's fake journals give reference.json's totals, every day", wrong.isEmpty && usage.count == days.count,
                  "\(wrong.prefix(5)) \(usage.count) vs \(days.count) days")
            let agents = try await engine.agents()
            let codex = agents.first { $0.info.id == .codex }
            let spans = try await engine.usageSnapshot().sessions.count
            check("P-012 the session with no token reading is incomplete, and in no page",
                  codex?.incompleteSessions == 1 && codex?.sessions == ref["sessions"] as? Int && spans == (ref["sessions"] as? Int ?? 0) - 1,
                  "\(codex?.incompleteSessions ?? -1) incomplete, \(spans) sessions shown")
            check("P-012 Codex's lines not understood are counted apart", codex?.unrecognizedLines == ref["unrecognizedLines"] as? Int)

            // ccusage: the same tokens every day but 2026-11-20 (Fixtures/codex/README.md, case 11),
            // the same cost wherever both know the price.
            var ours = 0.0, other = 0.0
            var tokenDays: [String] = [], costDays: [String] = []
            for d in theirs {
                guard let day = d["date"] as? String else { continue }
                let u = usage.first { $0.key.description == day }?.value
                ours += Double(u?.tokens ?? 0); other += n(d["totalTokens"])
                if Double(u?.tokens ?? -1) != n(d["totalTokens"]) { tokenDays.append(day) }
                if u?.unknownPriceResponses == 0, abs((u?.cost ?? -1) - n(d["costUSD"])) > 1e-9 { costDays.append(day) }
            }
            let gap = String(format: "%.2f %%", abs(other - ours) / ours * 100)
            check("P-012 ccusage 20.1.4 counts the same tokens every day but the one explained (\(gap) in all)",
                  tokenDays == ["2026-11-20"] && theirs.count == days.count, "\(tokenDays)")
            check("P-012 ccusage 20.1.4 gives the same cost wherever both know the price", costDays == ["2026-11-20"], "\(costDays)")
        } catch {
            check("P-012 Codex's fake journals are read", false, "\(error)")
        }
    }

    /// P-016 and P-015 on a store of their own, next to the test store: a
    /// fresh copy of the fake logs, then the fake Compteur database
    /// (Fixtures/compteur, totals computed outside the app), opened read-only.
    private static func historyChecks() async {
        let fm = FileManager.default
        guard let referencePath = ProcessInfo.processInfo.environment["APP_REFERENCE"] else {
            check("P-016 Fixtures/ is found (APP_REFERENCE)", false)
            return
        }
        let fixtures = URL(fileURLWithPath: referencePath).deletingLastPathComponent().deletingLastPathComponent()
        let work = URL(fileURLWithPath: Store.url.path + "-history", isDirectory: true)
        try? fm.removeItem(at: work)
        let logs = work.appending(path: "projects"), sourceFolder = work.appending(path: "compteur")
        let source = sourceFolder.appending(path: "Compteur.sqlite"), store = work.appending(path: "store/TokenMeter.sqlite")
        do {
            try fm.createDirectory(at: sourceFolder, withIntermediateDirectories: true)
            try fm.copyItem(at: fixtures.appending(path: "claude/projects"), to: logs)
            try fm.copyItem(at: fixtures.appending(path: "compteur/Compteur.sqlite"), to: source)
        } catch {
            check("P-016 the fake logs and the fake Compteur database are copied to /tmp", false, "\(error)")
            return
        }
        defer {
            chmod(sourceFolder.path, 0o755)
            try? fm.removeItem(at: work)
        }
        guard let data = fm.contents(atPath: fixtures.appending(path: "compteur/reference.json").path),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let days = json["days"] as? [String: [String: Any]] else {
            check("P-016 Fixtures/compteur/reference.json is readable", false)
            return
        }
        chmod(source.path, 0o444)
        chmod(sourceFolder.path, 0o555)
        func digest() -> String { SHA256.hash(data: fm.contents(atPath: source.path) ?? Data()).description }
        let before = digest()
        func sameDays(_ usage: [DayKey: DayUsage]) -> [String] {
            var wrong: [String] = []
            for (day, r) in days {
                let u = usage.first { $0.key.description == day }?.value
                if u?.responses != r["responses"] as? Int || u?.tokens != r["tokens"] as? Int
                    || abs((u?.cost ?? -1) - ((r["cost"] as? Double) ?? Double(r["cost"] as? Int ?? -1))) > 1e-6 {
                    wrong.append(day)
                }
            }
            if usage.count != days.count { wrong.append("\(usage.count) days vs \(days.count)") }
            return wrong
        }

        let engine = LogEngine(logsFolder: logs, databaseURL: store, timeZone: TimeZone(identifier: "Europe/Paris")!)
        let events = engine.start()
        for await event in events { if case .finished = event { break } }
        do {
            let result = try await engine.importCompteur(from: source)
            check("P-016 Compteur's database is imported", result.read == json["responses"] as? Int && result.added == json["onlyHere"] as? Int,
                  "\(result.read) read, \(result.added) added")
            check("P-016 the import opens it read-only: not a byte of it changes", digest() == before
                  && (try? fm.contentsOfDirectory(atPath: sourceFolder.path)) == ["Compteur.sqlite"])
            let usage = try await engine.dailyUsage()
            let wrong = sameDays(usage)
            check("P-016 every day equals Compteur's, the days Claude Code deleted included", wrong.isEmpty, wrong.prefix(5).joined(separator: ", "))
            let onlyHere = json["daysOnlyHere"] as? [String] ?? []
            check("P-016 the days only Compteur still has are there", !onlyHere.isEmpty && onlyHere.allSatisfy { d in usage.keys.contains { $0.description == d } })
            let snapshot = try await engine.usageSnapshot()
            var server: [String: Int] = [:]
            for row in snapshot.rows where row.project?.hasPrefix("serveur:") == true { server[row.project!, default: 0] += row.responses }
            check("P-016 the server's projects are named as Compteur named them", server == json["serverProjects"] as? [String: Int] ?? [:],
                  "\(server)")
            let again = try await engine.importCompteur(from: source)
            let afterAgain = try await engine.dailyUsage()
            check("P-016 importing twice counts nothing twice", again.added == 0 && afterAgain == usage)
            print("     \(result.sentences().joined(separator: " "))")

            // P-015: the day's backup, then a damaged database replaced by it.
            let backup = try await engine.backUpToday()
            check("P-015 the day's backup is made", backup.map { fm.fileExists(atPath: $0.path) } ?? false)
            await engine.close()
        } catch {
            check("P-016 the import", false, "\(error)")
            engine.stop()
            return
        }
        // The engine is gone: damage its database and start another one.
        let reading = LogEngine(logsFolder: logs, databaseURL: store, timeZone: TimeZone(identifier: "Europe/Paris")!)
        let expected = try? await reading.dailyUsage()
        await reading.close()
        if let handle = FileHandle(forWritingAtPath: store.path) {
            try? handle.write(contentsOf: Data(repeating: 0x55, count: 100))
            try? handle.close()
        }
        let repaired = LogEngine(logsFolder: logs, databaseURL: store, timeZone: TimeZone(identifier: "Europe/Paris")!)
        for await event in repaired.start() { if case .finished = event { break } }
        let notice = await repaired.repairNotice()
        check("P-015 a damaged database is replaced by the backup and the app says so", notice?.backupDay != nil, notice?.message() ?? "no notice")
        let usage = (try? await repaired.dailyUsage()) ?? [:]
        check("P-015 nothing is lost: every day equals Compteur's again", sameDays(usage).isEmpty && usage == expected)
        repaired.stop()
    }

    /// Vue d'ensemble, Projets, Modèles and the period on the fake logs (S-011 to S-015).
    static func usageChecks(_ usage: UsageModel, _ ref: Reference) async {
        usage.period = .standard
        await usage.refreshNow()
        let report = usage.report
        let today = DayKey(Store.today)
        check("S-011 today is 2026-12-01 for the pages", report.today == DayKey(year: 2026, month: 12, day: 1))

        // S-011: the 24 last hours, the 7 and the 30 last days (rolling).
        let o = usage.overview
        let twoDays = ref.sum(from: today.adding(days: -1), to: today)
        let week = ref.sum(from: today.adding(days: -6), to: today), month = ref.sum(from: today.adding(days: -29), to: today)
        // One agent alone may have nothing in the last two days (Codex's fake journals end on 26 November).
        check("S-011 the 24 last hours hold some of the last two days",
              (twoDays.responses == 0 ? o.last24h.responses == 0 : o.last24h.responses > 0) && o.last24h.responses <= twoDays.responses
              && o.last24h.cost <= twoDays.cost + 1e-9, "\(o.last24h.responses) vs at most \(twoDays.responses)")
        check("S-011 the 7 last days equal reference.json",
              o.last7Days.responses == week.responses && abs(o.last7Days.cost - week.cost) < 1e-5, "\(o.last7Days.cost) vs \(week.cost)")
        check("S-011 the 30 last days equal reference.json",
              o.last30Days.responses == month.responses && abs(o.last30Days.cost - month.cost) < 1e-5, "\(o.last30Days.cost) vs \(month.cost)")
        check("S-011 at most 5 projects, the most expensive of 30 days first",
              !o.topProjects.isEmpty && o.topProjects == Array(report.projects(.days30).prefix(Overview.topCount)))
        let before = ref.sum(from: today.adding(days: -13), to: today.adding(days: -7))
        check("S-011 the 7 days before equal reference.json (the trend's base)",
              o.previous7Days.responses == before.responses && abs(o.previous7Days.cost - before.cost) < 1e-5, "\(o.previous7Days.cost) vs \(before.cost)")
        check("S-011 the bars of the 30 last days add up to the 30 last days",
              abs(o.daily.reduce(0) { $0 + $1.totals.cost } - o.last30Days.cost) < 1e-5 && o.daily.count <= 30)
        check("S-011 the models of the 30 last days add up to the 30 last days",
              abs(o.models.reduce(0) { $0 + $1.cost } - o.last30Days.cost) < 1e-5)
        check("S-011 the 12 weeks have 12 columns", usage.miniMapData.layout.columns == 12)

        // S-012: every project, as reference.json (grouped on the full path).
        let all = report.projects(.all)
        let wrong = all.filter { p in
            guard let e = ref.projects[p.path ?? ""] else { return true }
            return e.responses != p.responses || e.tokens != p.tokenTotal || abs(e.cost - p.cost) > 1e-5
        }
        check("S-012 every project equals reference.json", wrong.isEmpty && all.count == ref.projects.count,
              "\(wrong.map(\.name)) \(all.count) vs \(ref.projects.count)")
        check("S-012 projects come most expensive first", all.map(\.cost) == all.map(\.cost).sorted(by: >))
        // Two projects named api (in Clients and in Projets): each shows its parent folder, also when the
        // filter shows an agent that worked only one of them (its name does not change with the filter).
        let apis = ref.projects.keys.filter { $0.hasSuffix("/api") }.count
        check("S-012 the api projects show their parent folder",
              all.filter { $0.name == "api" }.allSatisfy { $0.parent != nil } && all.filter { $0.name == "api" }.count == apis && apis >= 1)
        check("S-012 other projects show no parent", all.filter { $0.name != "api" }.allSatisfy { $0.parent == nil })

        // S-013: a project's bars add up to its total.
        if let top = usage.projects.first {
            let bars = usage.series(project: top.id)
            check("S-013 the bars of a project add up to its cost",
                  abs(bars.reduce(0) { $0 + $1.totals.cost } - top.cost) < 1e-9 && bars.allSatisfy { $0.start >= today.adding(days: -29) })
            check("S-013 its split by model adds up too",
                  usage.models(project: top.id).reduce(0) { $0 + $1.totals.responses } == top.responses)
        } else {
            check("S-013 a project has responses in 30 days", false)
        }

        // S-014: every model, dated ids folded in, the one with no price last.
        let models = report.models(.all)
        let wrongModels = models.filter { m in
            guard let e = ref.models[m.id] else { return true }
            return e.responses != m.responses || e.tokens != m.tokenTotal || abs(e.cost - m.cost) > 1e-5
        }
        check("S-014 every model equals reference.json", wrongModels.isEmpty && models.count == ref.models.count,
              "\(wrongModels.map(\.id)) \(models.count) vs \(ref.models.count)")
        check("S-014 a model with no price says « Prix inconnu »",
              models.last.map { !$0.hasPrice && UsageText.cost($0) == Lang.current.text("Unknown price", comment: "A model with no price") && $0.share == nil } ?? false)

        // S-015: the period changes the tables, and is remembered.
        Preferences.PeriodChoice.reset()
        check("S-015 the period starts on 30 jours", Preferences.PeriodChoice.load() == .days30)
        for period in [Period.days7, .days30, .months12, .all] {
            usage.period = period
            let first = period.firstDay(today: today) ?? DayKey(year: 2000, month: 1, day: 1)
            let expected = ref.sum(from: first, to: today)
            let shown = usage.projects.reduce((0, 0.0)) { ($0.0 + $1.responses, $0.1 + $1.cost) }
            check("S-015 \(period.title): the projects add up to reference.json",
                  shown.0 == expected.responses && abs(shown.1 - expected.cost) < 1e-5, "\(shown) vs \(expected)")
            check("S-015 \(period.title): the models too",
                  usage.models.reduce(0) { $0 + $1.responses } == expected.responses)
            check("S-015 \(period.title) is remembered", Preferences.PeriodChoice.load() == period)
        }
        check("S-015 the menu mirror follows the period", PeriodMenuState.shared.period == .all)
        usage.period = .standard
    }

    /// « Mes habitudes », the streaks and the detail of a day on the fake logs (S-016 to S-019).
    static func habitsChecks(_ activity: ActivityModel, _ usage: UsageModel, _ ref: Reference) async {
        func key(_ text: String) -> DayKey? {
            let p = text.split(separator: "-").compactMap { Int($0) }
            return p.count == 3 ? DayKey(year: p[0], month: p[1], day: p[2]) : nil
        }
        let report = usage.report
        let today = report.today
        for period in Period.allCases {
            usage.period = period
            let first = report.firstDay(of: period)
            let expected = ref.sum(from: first, to: today)
            let hours = usage.hours
            let hourCost = hours.reduce(0) { $0 + $1.totals.cost }, hourResponses = hours.reduce(0) { $0 + $1.totals.responses }
            check("S-016 \(period.rawValue): the 24 hours add up to reference.json",
                  hours.map(\.hour) == Array(0..<24) && hourResponses == expected.responses && abs(hourCost - expected.cost) < 1e-5,
                  "\(hourResponses) vs \(expected.responses)")
            let active = ref.days.filter { $0.key >= first.description && $0.key <= today.description && $0.value.responses > 0 }.count
            let week = usage.weekdays
            check("S-017 \(period.rawValue): the seven days from the region's first, each active day counted once",
                  week.map(\.weekday) == Lang.current.weekdays && week.reduce(0) { $0 + $1.activeDays } == active
                    && week.reduce(0) { $0 + $1.totals.responses } == expected.responses,
                  "\(week.reduce(0) { $0 + $1.activeDays }) vs \(active) days")
        }
        usage.period = .standard
        activity.measure = .responses
        check("S-016 the bars follow the measure",
              HabitText.hour(usage.hours[14], .responses) == HabitText.hour(usage.hours[14], activity.measure)
                && usage.hours[14].totals.value(activity.measure) == Double(usage.hours[14].totals.responses))
        activity.measure = .dollars

        // S-018: the streaks, walked again from the days of reference.json.
        let days = Set(ref.days.filter { $0.value.responses > 0 }.keys.compactMap(key)).filter { $0 <= today }
        var current = 0
        var cursor = days.contains(today) ? today : today.adding(days: -1)
        while days.contains(cursor) { current += 1; cursor = cursor.adding(days: -1) }
        var best = 0, run = 0
        var previous: DayKey?
        for day in days.sorted() {
            run = previous.map { $0.adding(days: 1) == day } == true ? run + 1 : 1
            best = max(best, run)
            previous = day
        }
        let streaks = usage.streaks
        check("S-018 the current streak equals reference.json", streaks.current == current, "\(streaks.current) vs \(current)")
        check("S-018 the longest streak equals reference.json", streaks.longest?.length == best, "\(streaks.longest?.length ?? 0) vs \(best)")
        if let longest = streaks.longest {
            check("S-018 the longest streak's days are all active",
                  (0..<longest.length).allSatisfy { days.contains(longest.first.adding(days: $0)) } && longest.first.adding(days: longest.length - 1) == longest.last)
        }
        print("INFO \(HabitText.current(streaks)) ; \(HabitText.longest(streaks) ?? "-")")

        // S-019: a click opens the detail of the day, a second click or Escape closes it.
        guard let day = ref.days.filter({ $0.value.responses > 0 }).keys.compactMap(key).filter({ $0 <= today }).max(),
              let expected = ref.days[day.description] else {
            check("S-019 an active day exists", false)
            return
        }
        activity.toggleDetail(day)
        let detail = usage.dayDetail
        check("S-019 a click opens the detail of that day", detail?.day == day)
        if let detail {
            check("S-019 the day's totals equal reference.json",
                  detail.totals.responses == expected.responses && abs(detail.totals.cost - expected.cost) < 1e-5)
            check("S-019 its projects add up to the day",
                  abs(detail.projects.reduce(0) { $0 + $1.cost } - detail.totals.cost) < 1e-9
                    && detail.projects.reduce(0) { $0 + $1.responses } == detail.totals.responses)
            check("S-019 its models add up to the day",
                  abs(detail.models.reduce(0) { $0 + $1.cost } - detail.totals.cost) < 1e-9
                    && detail.models.reduce(0) { $0 + $1.responses } == detail.totals.responses)
            check("S-019 it says the hours of activity", HabitText.activeHours(detail) != nil
                  && detail.first.map { DayKey($0) == day } == true && detail.last.map { DayKey($0) == day } == true)
        }
        activity.toggleDetail(day)
        check("S-019 a click on the same case closes it", usage.dayDetail == nil && activity.selectedDay == nil)
        activity.toggleDetail(day)
        activity.toggleDetail(day.adding(days: -1))
        check("S-019 a click on another case shows that day", usage.dayDetail?.day == day.adding(days: -1))
        activity.closeDetail()
        check("S-019 Escape closes it", usage.dayDetail == nil)
    }

    /// The second launch finds the page and the period of the first (S-010, S-015).
    private static func rememberedChoicesChecks(_ model: AppModel) {
        check("S-010 the last page is opened again", model.sidebar == .modeles, "\(String(describing: model.sidebar))")
        check("S-015 the period is found again", model.usage.period == .months12, model.usage.period.rawValue)
        Preferences.Page.reset()
        Preferences.PeriodChoice.reset()
    }

    /// The Activité page's logic (S-003 banner, S-005 sentence, S-006 measure).
    /// Words follow the Mac's language, numbers and the first day of the week
    /// its region (ticket 03). tools/selftest.sh launches the app once in
    /// French (fr, fr_FR) and once in English with a French region (en, en_FR),
    /// and says which with APP_EXPECT_LANGUAGE and APP_EXPECT_REGION.
    private static func languageChecks() {
        let env = ProcessInfo.processInfo.environment
        let languages = Bundle.main.localizations
        check("T-03 the app holds its words in English and French", languages.contains("en") && languages.contains("fr"),
              languages.joined(separator: ", "))
        guard let language = env["APP_EXPECT_LANGUAGE"], let region = env["APP_EXPECT_REGION"] else { return }
        let lang = Lang.current
        let chosen = Bundle.main.preferredLocalizations.first ?? ""
        check("T-03 the words are in the Mac's language (\(language))", chosen == language, chosen)
        check("T-03 the numbers follow the Mac's region (\(region))", lang.locale.identifier == region, lang.locale.identifier)
        let page = SidebarItem.vueEnsemble.title
        let french = language == "fr"
        check("T-03 a page name comes from the catalog in that language", page == (french ? "Vue d\u{2019}ensemble" : "Overview"), page)
        let one = Formats.responses(1), two = Formats.responses(2)
        check("T-03 plurals follow the language", french ? (one == "1 réponse" && two == "2 réponses") : (one == "1 response" && two == "2 responses"),
              "\(one), \(two)")
        let dollars = Formats.dollars(1234.5)
        let expected = switch region {
        case "fr_FR": "1\u{202F}234,50\u{00A0}$"
        case "en_FR": "$1\u{00A0}234,50"
        case "en_US": "$1,234.50"
        default: dollars
        }
        check("T-03 dollars are written the region's way", dollars == expected, dollars)
        let monday = region.hasSuffix("_FR")
        check("T-03 the week starts on the region's first day", lang.firstWeekday == (monday ? 1 : 7), "\(lang.firstWeekday)")
        let date = Formats.longDate(DayKey(year: 2026, month: 12, day: 1))
        let longDate = switch region {
        case "fr_FR": "mardi 1 décembre 2026"
        case "en_FR": "Tuesday 1 December 2026"
        default: "Tuesday, December 1, 2026"
        }
        check("T-03 dates follow the region, in the language's words", date == longDate, date)
    }

    /// Waits until the figures are read, so Projets has projects to choose.
    private static func engineReady(_ model: AppModel) async {
        for _ in 0..<100 where model.usage.projects.isEmpty {
            try? await Task.sleep(for: .seconds(0.1))
        }
    }

    /// Ticket 03b: choosing a project in a narrow window stopped the app
    /// ("more Update Constraints in Window passes than there are views"), and
    /// the path of ticket 01 (back on Projets with a project chosen, after a
    /// narrow window) did too, now and then. Both gestures, at every width
    /// from the smallest to the screen's, with several delays: the crash
    /// depended on the moment as much as on the width. A crash ends the run.
    static func projectDetailWindowChecks(_ model: AppModel, rounds: Int) async {
        func wait(_ seconds: Double) async { if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) } }
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            check("T-03b the main window is open for the window checks", false)
            return
        }
        projectColumnsChecks()
        let projects = model.usage.projects.map(\.id)
        guard projects.count >= 2 else {
            check("T-03b there are projects to choose", false, "\(projects.count)")
            return
        }
        let original = window.contentView?.bounds.size ?? NSSize(width: 1100, height: 720)
        let height: CGFloat = 720
        let screen = window.screen?.visibleFrame.width ?? 1440
        let widest = max(1100, (screen - 40).rounded(.down))
        // The smallest the window allows (App.swift), the widths of the crash, the start size, the screen.
        let widths: [CGFloat] = [760, 800, 860, 920, 980, 1040, 1100, 1280, widest]
        let delays: [Double] = [0, 0.05, 0.3]
        var pathA = 0, pathB = 0, shownA = 0, shownB = 0, beside = 0, linked = 0, sized = 0, escaped = 0
        func resize(_ width: CGFloat) async {
            window.setContentSize(NSSize(width: width, height: height))
            await wait(0.2)
            if abs((window.contentView?.bounds.width ?? 0) - width) < 0.5 { sized += 1 }
        }
        for round in 0..<rounds {
            for (index, width) in widths.enumerated() {
                let delay = delays[(round + index) % delays.count]
                // Path of ticket 03b: a narrow window, Projets, choose a project, then another.
                model.usage.selectedProject = nil
                model.sidebar = .activite
                await wait(0.1)
                await resize(width)
                model.sidebar = .projets
                await wait(delay)
                model.usage.selectedProject = projects[(round + index) % projects.count]
                await wait(0.5)
                if detailShown(model, in: window) {
                    shownA += 1
                    if DetailPaneProbe.beside { beside += 1 }
                }
                model.usage.selectedProject = projects[(round + index + 1) % projects.count]
                await wait(0.3)
                await resize(widths[(index + 3) % widths.count])
                await wait(0.1)
                // Escape closes the detail, beside the list or in its place.
                if pressEscape(in: window) {
                    await wait(0.2)
                    if model.usage.selectedProject == nil { escaped += 1 }
                }
                model.usage.selectedProject = nil
                await wait(0.2)
                pathA += 1

                // Path of ticket 01: a project chosen, another page in a narrow window,
                // then back to Projets at another width.
                model.usage.selectedProject = projects[index % projects.count]
                await wait(0.2)
                model.sidebar = .activite
                await wait(0.2)
                await resize(760)
                window.setContentSize(NSSize(width: width, height: height))
                await wait(delay)
                model.sidebar = .projets
                await wait(0.6)
                if detailShown(model, in: window) { shownB += 1 }
                // The Overview's link: choose and change page in one go.
                model.sidebar = .vueEnsemble
                await wait(0.2)
                model.usage.selectedProject = projects[(index + 1) % projects.count]
                model.sidebar = .projets
                await wait(0.4)
                if detailShown(model, in: window) { linked += 1 }
                model.usage.selectedProject = nil
                pathB += 1
            }
        }
        let total = rounds * widths.count
        let lang = Bundle.main.preferredLocalizations.first ?? ""
        check("T-03b choosing a project at \(widths.count) widths from 760 to \(Int(widest)), \(rounds)×, in \(lang): the app keeps running and the detail shows",
              pathA == total && shownA == total && beside > 0 && beside < total,
              "\(pathA) runs, detail shown \(shownA) of \(total), beside the list \(beside)")
        check("T-03b the window took every width asked (\(3 * total) resizes)", sized == 3 * total, "\(sized)")
        check("T-03b Escape closes the detail, beside the list or in its place", escaped == total, "\(escaped) of \(total)")
        check("T-03b the Overview's link opens the project's detail", linked == total, "\(linked) of \(total)")
        print("INFO T-03b the detail was beside the list \(beside) times and in its place \(shownA - beside) times")
        check("T-03 back on Projets with a project chosen after a narrow window, at \(widths.count) widths, \(rounds)×, in \(lang): the app keeps running and the detail shows",
              pathB == total && shownB == total, "\(pathB) runs, detail shown \(shownB) of \(total)")
        model.sidebar = .activite
        window.setContentSize(original)
        await wait(0.5)
    }

    /// The project's detail is on screen (DetailPane), whole, inside the
    /// window: beside the list at its full panel width, or in the list's place.
    private static func detailShown(_ model: AppModel, in window: NSWindow) -> Bool {
        let frame = DetailPaneProbe.frame
        let inside = (window.contentView?.bounds.width).map { frame.minX >= 0 && frame.maxX <= $0 + 0.5 } ?? false
        let wide = DetailPaneProbe.beside ? abs(frame.width - DetailPane<EmptyView, EmptyView>.panelWidth) < 0.5 : frame.width >= 280
        return model.usage.selectedProject != nil && inside && wide && frame.height > 0
    }

    /// Escape, as the keyboard sends it, to the window's controls (no focus taken).
    static func pressEscape(in window: NSWindow) -> Bool {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                                           charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) else { return false }
        return window.performKeyEquivalent(with: event)
    }

    /// Ticket 10: the app has its own color, and no accent carries an agent's or a maker's name.
    private static func colorChecks(_ usage: UsageModel) {
        let brands = ["claude", "anthropic", "codex", "openai", "chatgpt", "gpt", "gemini", "google", "copilot", "github", "opencode", "cursor", "grok"]
        let words = Theme.all.flatMap { [$0.id, $0.name] }.map { $0.lowercased() }
        check("T-10 no theme or accent color has the name of an agent's brand",
              !words.contains { word in brands.contains { word.contains($0) } })
        check("T-10 the app's own accent is the default, and a choice that is gone falls back to it",
              Theme.all.first?.id == ThemeStore.defaultID && Set(Theme.all.map(\.id)).count == Theme.all.count)
        check("T-10 each known agent has a color, and sixteen models have one each",
              [AgentID.claudeCode, .codex, .geminiCLI, .copilot, .openCode].allSatisfy { UsagePalette.agents[$0] != nil }
                  && Set(UsagePalette.models).count == 16)
        // What the next launch reads back gives every model the color it has now.
        let kept = SeenModels(ids: Preferences.defaults.stringArray(forKey: UsageModel.seenModelsKey) ?? []).places
        let shown = usage.report.models(.all).map(\.id).filter { $0 != ModelName.unknown }
        check("T-10 the next launch finds the color of every model",
              !shown.isEmpty && shown.allSatisfy { kept[$0] != nil && ModelColor.color(place: kept[$0]) == usage.color(of: $0) })
    }

    /// Ticket 03b: the columns of the projects' table that fit, the sorted one first.
    private static func projectColumnsChecks() {
        let narrow = ProjectColumns(width: ProjectColumns.base)
        let wide = ProjectColumns(width: 1000)
        check("T-03b a narrow table keeps Project, Cost and Last Used only, a wide one shows every column",
              !narrow.tokens && !narrow.responses && !narrow.sessions && wide.tokens && wide.responses && wide.sessions)
        let one = ProjectColumns(width: ProjectColumns.base + ProjectColumns.more)
        let sorted = ProjectColumns(width: ProjectColumns.base + ProjectColumns.more, sortedBy: \ProjectUsage.sessions)
        let forced = ProjectColumns(width: ProjectColumns.base, sortedBy: \ProjectUsage.responses)
        check("T-03b the column the table is sorted by shows first, even with no room",
              one.tokens && !one.sessions && sorted.sessions && !sorted.tokens && forced.responses && !forced.tokens)
    }

    private static func activityChecks() async {
        let today = Store.today
        func fresh() -> ActivityModel {
            ActivityModel(engine: PreviewEngine(today: today, playsReading: false), today: today)
        }
        // S-006: the measure is found again at the next launch.
        ActivityModel.MeasureStore.reset()
        check("S-006 the measure starts on Dollars", fresh().measure == .dollars)
        let first = fresh()
        first.measure = .tokens
        check("S-006 the chosen measure is found again by a new model", fresh().measure == .tokens)
        first.measure = .responses
        check("S-006 a second choice replaces the first", fresh().measure == .responses)
        first.measure = .dollars
        check("S-006 back on Dollars", fresh().measure == .dollars)
        check("S-006 the menu mirror follows the measure", MeasureMenuState.shared.measure == .dollars)

        // S-004, S-005: the map and its bubble follow the measure.
        let model = fresh()
        await model.refreshNow()
        check("S-004 the map has days", !model.usage.isEmpty)
        check("S-004 today is in the last column", model.data.layout.place(of: DayKey(today))?.column == 52)
        guard let day = model.data.layout.days.last(where: { model.usage[$0]?.cost ?? 0 > 0 && model.usage[$0]?.unknownPriceResponses == 0 }),
              let usage = model.usage[day] else {
            check("S-005 an active day exists", false)
            return
        }
        func says(_ amount: String) -> Bool {
            let sentence = model.sentence(for: day)
            return sentence.contains(amount) && sentence.contains(Formats.longDate(day))
        }
        check("S-005 the bubble says dollars", says(Formats.dollars(usage.cost)), model.sentence(for: day))
        model.measure = .tokens
        check("S-005 the bubble follows Tokens", says(Formats.tokens(usage.tokens)), model.sentence(for: day))
        model.measure = .responses
        check("S-005 the bubble follows Réponses", says(Formats.responses(usage.responses)), model.sentence(for: day))
        model.measure = .dollars
        check("S-004 the total is in the header words", model.data.totalText().hasSuffix(HeatmapText.span()))
        ActivityModel.MeasureStore.reset()

        // S-003: the banner.
        let reader = fresh()
        reader.collapseDelay = .milliseconds(200)
        reader.apply(.finished(sessions: 1512, unreadable: []))
        check("S-003 a silent catch-up shows no banner", reader.banner == .hidden)
        reader.apply(.reading(done: 412, total: 1512))
        check("S-003 the banner shows the sessions read", reader.banner == .reading(done: 412, total: 1512))
        check("S-003 VoiceOver value is a percentage",
              HeatmapText.percent(done: 412, total: 1512) == 0.27.formatted(.percent.precision(.fractionLength(0)).locale(Lang.current.locale)))
        reader.apply(.finished(sessions: 1512, unreadable: []))
        check("S-003 the end says how many sessions were read", reader.banner == .finished(sessions: 1512))
        try? await Task.sleep(for: .milliseconds(600))
        check("S-003 the banner folds after the delay", reader.banner == .hidden)
        reader.apply(.reading(done: 10, total: 20))
        reader.apply(.finished(sessions: 20, unreadable: ["/a/1.jsonl", "/a/2.jsonl", "/a/3.jsonl"]))
        try? await Task.sleep(for: .milliseconds(600))
        check("S-003 unreadable journals keep the banner", reader.banner == .finished(sessions: 20) && reader.unreadable.count == 3)
        reader.dismissBanner()
        check("S-003 the banner can be closed", reader.banner == .hidden)
    }

    /// P-014: the prices are the bundled table in test runs (never the
    /// network), every model of the journals has a confirmed price, and an
    /// abnormal table is refused.
    private static func priceChecks(_ model: AppModel) async {
        let offline = await model.refreshPrices()
        check("P-014 test runs' price updater never goes on the network: a refresh fails at once",
              model.pricesOffline && offline == .failed, "\(String(describing: offline))")
        let table = model.engine.priceTable
        check("P-014 the prices in use are the bundled table", table.source == "bundled",
              "\(table.source) \(table.date)")
        let models = ["claude-opus-4-1", "claude-sonnet-4-5", "claude-haiku-4-5-20251001", "claude-opus-4-6", "claude-opus-5-6",
                      "claude-sonnet-5-6", "gpt-5.1-codex-mini", "gpt-5.6-luna"]
        let unconfirmed = models.filter { table.point(for: $0)?.checked == nil }
        check("P-014 Claude 4 to 5.6 and the GPT of Codex have a price confirmed on the publisher's page", unconfirmed.isEmpty,
              unconfirmed.joined(separator: ", "))
        let folder = URL(fileURLWithPath: Store.url.path + "-prices-check", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let updater = PriceUpdater(folder: folder, fetch: { _ in Data("{}".utf8) }, isEnabled: { true })
        let result = await updater.refresh()
        var refused = false
        if case .refused = result { refused = true }
        let kept = await updater.table()
        check("P-014 an empty table is refused and the bundled one stays", refused && kept.models == PriceTable.standard.models, "\(result)")
    }

    static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(scope)\(name)" : "FAIL \(scope)\(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Said before every check while a series runs again on one agent (ticket 08).
    static var scope = ""
    /// The app's model, for the checks that need more than one of its parts.
    static weak var app: AppModel?

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
