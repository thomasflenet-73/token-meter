import Foundation
import Testing
@testable import TokenMeterKit

// Ticket 08 (P-022, P-023): the filter by agent and the Agents page, on the
// fake journals of both agents together (Fixtures/claude and Fixtures/codex,
// whose project Agenda both worked on). The agents' sums are the totals of
// every page; each agent alone gives its own reference.json.

@Suite(.serialized) struct AgentFilterTests {
    /// Both agents' fake journals read into one store, today 2026-12-01 in Paris.
    final class Both: @unchecked Sendable {
        let ws: Workspace
        let engine: LogEngine
        let snapshot: UsageSnapshot
        let report: UsageReport
        let today = DayKey(year: 2026, month: 12, day: 1)

        init() async throws {
            ws = try Workspace()
            let home = ws.root.appendingPathComponent("codex")
            try FileManager.default.copyItem(at: Workspace.fixtures.appendingPathComponent("codex/home"), to: home)
            engine = LogEngine(logsFolder: ws.logs, codexHome: home, databaseURL: ws.database,
                               timeZone: TimeZone(identifier: "Europe/Paris")!)
            for await event in engine.start() { if case .finished = event { break } }
            snapshot = try await engine.usageSnapshot()
            report = UsageReport(snapshot: snapshot, today: today, home: "/Users/demo", lang: Langs.fr)
        }

        deinit { engine.stop() }
    }

    static func reference(_ agent: String) throws -> [String: Any] {
        let data = try Data(contentsOf: Workspace.fixtures.appendingPathComponent("\(agent)/reference.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// Two sets of totals are the same, cost to the millionth of a cent.
    static func same(_ a: Totals, _ b: Totals) -> Bool {
        a.responses == b.responses && a.tokens == b.tokens && a.unknownPriceResponses == b.unknownPriceResponses
            && abs(a.cost - b.cost) < 1e-9
    }

    static func sum(_ list: [Totals]) -> Totals { list.reduce(into: Totals()) { $0.add($1) } }

    // MARK: [unit] Two agents, one project, one day

    @Test func theFakeJournalsHaveAProjectAndADayOfBothAgents() async throws {
        let both = try await Both()
        #expect(both.snapshot.agentsWithResponses == [.claudeCode, .codex])
        let agenda = try #require(both.report.projects(.all).first { $0.path == "/Users/demo/Documents/Claude_Code/Agenda" })
        #expect(agenda.agents == [.claudeCode, .codex])
        let days = Set(both.snapshot.rows.filter { $0.agent == .claudeCode }.map(\.day))
            .intersection(both.snapshot.rows.filter { $0.agent == .codex }.map(\.day))
        #expect(!days.isEmpty)
        // Projects of one agent only name it alone.
        #expect(both.report.projects(.all).allSatisfy { !$0.agents.isEmpty })
    }

    // MARK: [unit] Each agent alone gives its own reference

    @Test func eachAgentAloneGivesItsReference() async throws {
        let both = try await Both()
        for (agent, name) in [(AgentID.claudeCode, "claude"), (.codex, "codex")] {
            let ref = try Self.reference(name)
            let totals = both.report.only(agent).totals(.all)
            #expect(totals.responses == ref["responses"] as? Int, "\(name)")
            #expect(totals.unknownPriceResponses == ref["unknownPriceResponses"] as? Int, "\(name)")
            #expect(totals.tokens.total == (ref["tokens"] as? [String: Any])?["total"] as? Int, "\(name)")
            #expect(abs(totals.cost - (ref["knownCost"] as? Double ?? -1)) < 1e-5, "\(name)")
            // Day by day, on the map's numbers too.
            let byAgent = try await both.engine.dailyUsageByAgent()
            let days = try #require(ref["days"] as? [String: [String: Any]])
            let mine = byAgent[agent] ?? [:]
            #expect(mine.count == days.count, "\(name)")
            for (day, usage) in mine {
                let expected = try #require(days[day.description], "\(name) \(day)")
                #expect(usage.responses == expected["responses"] as? Int && usage.tokens == expected["tokens"] as? Int
                        && abs(usage.cost - ((expected["cost"] as? NSNumber)?.doubleValue ?? -1)) < 1e-5, "\(name) \(day)")
            }
        }
        // Codex's session with no reading is in no page; its projects are its own.
        let codexSessions = both.report.only(.codex).snapshot.sessions.count
        let ref = try Self.reference("codex")
        #expect(codexSessions == (ref["sessions"] as? Int ?? 0) - 1)
        let codexProjects = Set(both.report.only(.codex).projects(.all).compactMap(\.path))
        #expect(codexProjects == Set((ref["projects"] as? [String: Any] ?? [:]).keys))
    }

    // MARK: [unit] The agents add up to the total of every page

    @Test func theAgentsAddUpToEveryPage() async throws {
        let both = try await Both()
        let report = both.report
        let agents = both.snapshot.agentsWithResponses
        let parts = agents.map { report.only($0) }
        for period in Period.allCases {
            // Projets, Modèles, Agents: the line on top.
            #expect(Self.same(Self.sum(parts.map { $0.totals(period) }), report.totals(period)), "\(period)")
            // Projets: every project, Agenda included, and its sessions.
            for project in report.projects(period) {
                let pieces = parts.compactMap { $0.projects(period).first { $0.id == project.id } }
                #expect(Self.same(Self.sum(pieces.map(\.totals)), project.totals), "\(period) \(project.name)")
                #expect(pieces.reduce(0) { $0 + $1.sessions } == project.sessions, "\(period) \(project.name) sessions")
                #expect(pieces.count == project.agents.count, "\(period) \(project.name) agents")
                // Its detail: bars, models and agents.
                let bars = parts.flatMap { $0.series(project: project.id, period: period) }
                #expect(abs(bars.reduce(0) { $0 + $1.totals.cost } - project.cost) < 1e-9)
                let models = parts.flatMap { $0.models(project: project.id, period: period) }
                #expect(models.reduce(0) { $0 + $1.responses } == project.responses)
                let shares = report.agentShares(project: project.id, period: period)
                #expect(Self.same(Self.sum(shares.map(\.totals)), project.totals))
            }
            // Modèles: every model, and the stacked bars.
            for model in report.models(period) {
                let pieces = parts.compactMap { $0.models(period).first { $0.id == model.id } }
                #expect(Self.same(Self.sum(pieces.map(\.totals)), model.totals), "\(period) \(model.id)")
            }
            let bars = report.modelSeries(period)
            let barParts = parts.flatMap { $0.modelSeries(period) }
            #expect(abs(bars.reduce(0) { $0 + $1.totals.cost } - barParts.reduce(0) { $0 + $1.totals.cost }) < 1e-9)
            // Mes habitudes: each hour, each day of the week.
            for hour in 0..<24 {
                let all = report.hours(period)[hour].totals
                #expect(Self.same(Self.sum(parts.map { $0.hours(period)[hour].totals }), all), "\(period) \(hour) h")
            }
            for (index, day) in report.weekdays(period).enumerated() {
                #expect(Self.same(Self.sum(parts.map { $0.weekdays(period)[index].totals }), day.totals), "\(period) \(day.weekday)")
            }
            // Agents: the lines add up to the page, their shares to the whole.
            let lines = report.agents(period, statuses: try await both.engine.agents())
            #expect(Self.same(Self.sum(lines.map(\.totals)), report.totals(period)), "\(period) agents")
            let shares = lines.compactMap(\.share)
            if report.totals(period).cost > 0 { #expect(abs(shares.reduce(0, +) - 1) < 1e-9) }
        }
        // Vue d'ensemble: the figures, their base, the bars of 30 days, the projects and models.
        let overview = report.overview(last24h: Totals())
        let pieces = parts.map { $0.overview(last24h: Totals()) }
        #expect(Self.same(Self.sum(pieces.map(\.last7Days)), overview.last7Days))
        #expect(Self.same(Self.sum(pieces.map(\.last30Days)), overview.last30Days))
        #expect(Self.same(Self.sum(pieces.map(\.previous7Days)), overview.previous7Days))
        #expect(Self.same(Self.sum(pieces.map(\.previous30Days)), overview.previous30Days))
        for bar in overview.daily {
            let same = pieces.compactMap { $0.daily.first { $0.start == bar.start } }
            #expect(Self.same(Self.sum(same.map(\.totals)), bar.totals), "\(bar.start)")
        }
        #expect(abs(pieces.flatMap(\.models).reduce(0) { $0 + $1.cost } - overview.models.reduce(0) { $0 + $1.cost }) < 1e-9)
        let shares = report.agentShares(from: Period.days30.firstDay(today: both.today))
        #expect(Self.same(Self.sum(shares.map(\.totals)), overview.last30Days))
        // The 24 last hours, to the second.
        let since = both.today.date().addingTimeInterval(-36 * 3600)
        let byAgent = try await both.engine.totalsByAgent(since: since)
        #expect(Self.same(Self.sum(Array(byAgent.values)), try await both.engine.totals(since: since)))
        // Activité: the map, day by day, and its year.
        let all = try await both.engine.dailyUsage()
        let split = try await both.engine.dailyUsageByAgent()
        for (day, usage) in all {
            let parts = split.values.compactMap { $0[day] }
            #expect(parts.reduce(0) { $0 + $1.responses } == usage.responses && parts.reduce(0) { $0 + $1.tokens } == usage.tokens
                    && abs(parts.reduce(0) { $0 + $1.cost } - usage.cost) < 1e-9, "\(day)")
        }
        #expect(split.values.reduce(0) { $0 + $1.count } >= all.count)
    }

    @Test func theDetailOfADayBothAgentsWorkedAddsUp() async throws {
        let both = try await Both()
        let days = Set(both.snapshot.rows.filter { $0.agent == .claudeCode }.map(\.day))
            .intersection(both.snapshot.rows.filter { $0.agent == .codex }.map(\.day))
        let day = try #require(days.max())
        let detail = both.report.dayDetail(day)
        let parts = [AgentID.claudeCode, .codex].map { both.report.only($0).dayDetail(day) }
        #expect(parts.allSatisfy { !$0.isEmpty })
        #expect(Self.same(Self.sum(parts.map(\.totals)), detail.totals))
        #expect(parts.reduce(0) { $0 + $1.projects.count } >= detail.projects.count)
        #expect(abs(parts.flatMap(\.projects).reduce(0) { $0 + $1.cost } - detail.totals.cost) < 1e-9)
        #expect(parts.flatMap(\.models).reduce(0) { $0 + $1.responses } == detail.totals.responses)
        #expect(detail.first == parts.compactMap(\.first).min() && detail.last == parts.compactMap(\.last).max())
    }

    @Test func theRecordsFollowTheFilter() async throws {
        let both = try await Both()
        let codex = both.report.only(.codex)
        // Codex alone has its own active days, streaks and sessions: a subset of every agent's.
        #expect(codex.activeDays.isSubset(of: both.report.activeDays))
        #expect(codex.activeDays.count == (try Self.reference("codex")["days"] as? [String: Any])?.count)
        #expect((codex.streaks.longest?.length ?? 0) <= (both.report.streaks.longest?.length ?? 0))
        #expect(codex.snapshot.sessions.allSatisfy { $0.agent == .codex })
        #expect(codex.snapshot.hours.allSatisfy { $0.agent == .codex })
    }

    // MARK: [unit] The Agents page

    @Test func theAgentsPageListsEveryAgentWithItsPrecision() async throws {
        let both = try await Both()
        let lines = both.report.agents(.all, statuses: try await both.engine.agents())
        #expect(lines.map(\.id) == [.claudeCode, .codex])
        let claude = try #require(lines.first { $0.id == .claudeCode })
        let codex = try #require(lines.first { $0.id == .codex })
        #expect(claude.precision == .exact && claude.verified)
        // One Codex session has no reading: « Incomplet », « Pas encore vérifié ».
        #expect(codex.precision == .incomplete && !codex.verified && codex.incompleteSessions == 1)
        #expect(codex.hasReadings && !codex.figuresUnknown)
        #expect(claude.lastDay == both.today)
        #expect(codex.lastDay == DayKey(year: 2026, month: 11, day: 26))
        #expect(codex.allSessions == (try Self.reference("codex")["sessions"] as? Int))
        #expect(AgentText.precisionHelp(codex, lang: Langs.fr).contains("1 session"))
        #expect(AgentText.precisionHelp(codex, lang: Langs.fr).contains(AgentText.notVerifiedHelp(lang: Langs.fr)))
        #expect(!AgentText.precisionHelp(claude, lang: Langs.fr).contains(AgentText.notVerifiedHelp(lang: Langs.fr)))
    }

    /// The Mac of departure today: Codex has sessions and no reading at all.
    @Test func anAgentWithSessionsAndNoReadingIsIncompleteNeverZero() {
        let row = UsageRow(day: DayKey(year: 2026, month: 11, day: 30), project: "/Users/demo/a", model: "claude-opus-5-5",
                           responses: 3, tokens: TokenCounts(input: 10), cost: 1, unknownPriceResponses: 0)
        let report = UsageReport(snapshot: UsageSnapshot(rows: [row], sessions: []), today: DayKey(year: 2026, month: 12, day: 1), lang: Langs.fr)
        let changed = DayKey(year: 2026, month: 11, day: 12).date(calendar: Langs.fr.calendar)
        let statuses = [
            AgentStatus(info: ClaudeCodeReader.info, enabled: true, folders: [], responses: 3, unrecognizedLines: 0, lastUnrecognized: nil, sessions: 1),
            AgentStatus(info: CodexReader.info, enabled: true, folders: [], responses: 0, unrecognizedLines: 0, lastUnrecognized: nil,
                        sessions: 68, incompleteSessions: 68, lastJournalChange: changed),
        ]
        let lines = report.agents(.days30, statuses: statuses)
        let codex = lines.first { $0.id == .codex }
        #expect(codex?.figuresUnknown == true && codex?.precision == .incomplete && codex?.share == nil)
        #expect(codex?.allSessions == 68 && codex?.lastDay == DayKey(year: 2026, month: 11, day: 12))
        #expect(AgentText.unknownHelp(codex!, lang: Langs.fr).contains("68"))
        // One agent with responses: no filter, no share, no column (P-022).
        #expect(report.snapshot.agentsWithResponses == [.claudeCode])
        // An agent with no session at all is not listed.
        let none = AgentStatus(info: CodexReader.info, enabled: true, folders: [], responses: 0, unrecognizedLines: 0, lastUnrecognized: nil)
        #expect(report.agents(.all, statuses: [statuses[0], none]).map(\.id) == [.claudeCode])
    }

    @Test func aCutAgentLeavesTheFilterAndTheTotals() async throws {
        let both = try await Both()
        let before = both.report.only(.claudeCode).totals(.all)
        try await both.engine.setAgent(.codex, enabled: false)
        let snapshot = try await both.engine.usageSnapshot()
        #expect(snapshot.agentsWithResponses == [.claudeCode])
        let report = UsageReport(snapshot: snapshot, today: both.today, lang: Langs.fr)
        #expect(Self.same(report.totals(.all), before))
        #expect(try await both.engine.dailyUsageByAgent().keys.sorted() == [.claudeCode])
        let lines = report.agents(.all, statuses: try await both.engine.agents())
        // Still listed (its history is kept), last, out of every total and share.
        #expect(lines.map(\.id) == [.claudeCode, .codex])
        #expect(lines.last?.enabled == false && lines.last?.totals == Totals() && lines.last?.share == nil)
        #expect(lines.first?.share.map { abs($0 - 1) < 1e-9 } == true)
        try await both.engine.setAgent(.codex, enabled: true)
        #expect(try await both.engine.usageSnapshot().agentsWithResponses == [.claudeCode, .codex])
    }

    @Test func agentNamesAndListsAreWrittenInBothLanguages() {
        #expect(AgentText.list([.claudeCode, .codex], lang: Langs.fr) == "Claude Code, Codex")
        #expect(AgentText.list([.claudeCode, .codex], lang: Langs.enUS) == "Claude Code, Codex")
        #expect(AgentText.precision(.incomplete, lang: Langs.fr) == "Incomplet")
        #expect(AgentText.notVerified(lang: Langs.fr) == "Pas encore vérifié")
        #expect(AgentText.all(lang: Langs.enUS) == "All Agents")
        #expect(AgentOrder.sorted([AgentID.codex, .claudeCode, "aider"]) == ["claude-code", "aider", .codex])
    }
}
