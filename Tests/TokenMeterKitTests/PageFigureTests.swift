import Foundation
import Testing
@testable import TokenMeterKit

/// The rule of every page: its large figure is the total of the drawing beside
/// it, over the same period (docs/REGLES.md, « La hiérarchie d'une page »).
@Suite struct PageFigureTests {
    private static let today = DayKey(year: 2026, month: 12, day: 1)

    /// 400 days, three projects, three models of two agents, some days empty,
    /// some responses with no price.
    private static let snapshot: UsageSnapshot = {
        let rows = (0..<400).filter { $0 % 4 != 3 }.map { back in
            let codex = back % 5 == 0, unknown = back % 11 == 0
            return UsageRow(day: today.adding(days: -back), project: "/p/\(back % 3)",
                            model: codex ? "gpt-5.6-luna" : back % 2 == 0 ? "claude-opus-5-5" : "claude-sonnet-5-5",
                            responses: back % 7 + 1, tokens: TokenCounts(input: 100 + back), cost: unknown ? 0 : Double(back % 13) * 0.37 + 0.11,
                            unknownPriceResponses: unknown ? 1 : 0, agent: codex ? .codex : .claudeCode)
        }
        return UsageSnapshot(rows: rows, sessions: [])
    }()
    private static let report = UsageReport(snapshot: snapshot, today: today, home: "/home", lang: Langs.fr)

    private func same(_ figure: Double, _ drawing: [Double]) -> Bool {
        figure > 0 && abs(figure - drawing.reduce(0, +)) < 1e-6
    }

    @Test(arguments: [AgentID?.none, .claudeCode, .codex])
    func overview(agent: AgentID?) {
        let report = Self.report.only(agent), overview = report.overview(last24h: Totals())
        #expect(same(overview.last30Days.cost, overview.daily.map(\.totals.cost)))
        #expect(same(overview.last30Days.cost, overview.models.map(\.cost)))
        // « Où part l'argent » covers the same 30 days: every agent together makes the figure.
        let shares = Self.report.agentShares(from: Period.days30.firstDay(today: Self.today))
        #expect(same(Self.report.overview(last24h: Totals()).last30Days.cost, shares.map(\.totals.cost)))
    }

    @Test(arguments: Period.allCases)
    func projectsModelsAndAgents(period: Period) {
        let report = Self.report, total = report.totals(period).cost
        #expect(same(total, report.projects(period).map(\.cost)))
        #expect(same(total, report.models(period).map(\.cost)))
        #expect(same(total, report.modelSeries(period).map(\.totals.cost)))
        #expect(same(total, report.agents(period, statuses: []).map(\.cost)))
        // The detail of a project and of an agent: their figure over their own bars.
        for project in report.projects(period) {
            #expect(same(project.cost, report.series(project: project.id, period: period).map(\.totals.cost)))
        }
        for agent in [AgentID.claudeCode, .codex] {
            #expect(same(report.only(agent).totals(period).cost, report.only(agent).series(period).map(\.totals.cost)))
        }
    }

    /// The 12 weeks of Vue d'ensemble: the sum of the cases drawn, and the span
    /// its panel explains (`AmountScope.lastDays`) starts on the first case.
    @Test(arguments: [Measure.dollars, .tokens, .responses])
    func twelveWeeks(measure: Measure) {
        var usage: [DayKey: DayUsage] = [:]
        for row in Self.snapshot.rows {
            let day = DayUsage(responses: row.responses, tokens: row.tokens.total, cost: row.cost)
            usage[row.day] = usage[row.day].map { $0.adding(day) } ?? day
        }
        for lang in [Langs.fr, Langs.enUS] {   // weeks from Monday, then from Sunday
            let layout = HeatmapLayout(today: Self.today, columns: 12, calendar: lang.calendar)
            let data = HeatmapData(layout: layout, usage: usage, measure: measure)
            #expect(same(data.total, layout.days.map { usage[$0]?.value(measure) ?? 0 }))
            #expect(layout.days.first == Self.today.adding(days: 1 - layout.days.count))
        }
    }

    @Test func words() {
        #expect(Period.allCases.map { UsageText.title($0, lang: Langs.fr) }
            == ["7 derniers jours", "30 derniers jours", "12 derniers mois", "Depuis le début"])
        #expect(Period.allCases.map { UsageText.title($0, lang: Langs.enUS) }
            == ["Last 7 Days", "Last 30 Days", "Last 12 Months", "Since the Beginning"])
        #expect(UsageText.lastDaysTitle(365, lang: Langs.fr) == "365 derniers jours")
        #expect(UsageText.barMeaning(.day, lang: Langs.fr) == nil)
        #expect(UsageText.barMeaning(.week, lang: Langs.fr) == "Une barre par semaine")
    }
}
