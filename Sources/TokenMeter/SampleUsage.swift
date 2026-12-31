import Foundation
import TokenMeterKit

/// Made-up figures for the snapshots only: five agents and fifteen models over
/// 30 days, the same at every run, to see that each model keeps its segment
/// and stays readable (P-024). Never shown to people, never written anywhere.
struct SampleUsage {
    let today: DayKey
    let snapshot: UsageSnapshot
    let statuses: [AgentStatus]

    /// What each agent uses, and its cost on an ordinary day.
    private static let uses: [(agent: AgentID, model: String, cost: Double)] = [
        (.claudeCode, "claude-opus-5-6", 21), (.claudeCode, "claude-sonnet-5-6", 11), (.claudeCode, "claude-fable-5-2", 8),
        (.claudeCode, "claude-opus-5-5", 13), (.claudeCode, "claude-haiku-5-5", 4), (.claudeCode, "claude-opus-5-1", 6),
        (.codex, "gpt-5.1-codex", 12), (.codex, "gpt-5.6-luna", 9), (.codex, "gpt-5.1-codex-mini", 4),
        (.copilot, "claude-sonnet-5-6", 4), (.copilot, "gpt-5-mini", 3), (.copilot, "grok-code-fast-1", 3),
        (.openCode, "deepseek-v3.2", 3), (.openCode, "claude-opus-5-6", 3),
        (.geminiCLI, "gemini-3.1-pro-preview", 8), (.geminiCLI, "gemini-3.1-flash-lite-preview", 3), (.geminiCLI, "gemini-omni-1.2-flash", 4),
    ]

    init(today: DayKey, calendar: Calendar) {
        self.today = today
        var rows: [UsageRow] = [], sessions: [SessionSpan] = [], hours: [HourRow] = []
        var state: UInt64 = 7
        func random() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 40) / Double(1 << 24)
        }
        let now = today.date(calendar: calendar)
        for back in 0..<30 {
            let date = calendar.date(byAdding: .day, value: -back, to: now)!, day = DayKey(date, calendar: calendar)
            let weekend = calendar.isDateInWeekend(date) ? 0.3 : 1
            for (index, use) in Self.uses.enumerated() {
                let cost = use.cost * weekend * (0.35 + 1.1 * random())
                let tokens = TokenCounts(input: Int(cost * 9_000), output: Int(cost * 14_000), cacheRead: Int(cost * 900_000))
                let project = "/Users/demo/Dev/" + ["Atlas", "Lumen", "Orbit"][index % 3]
                rows.append(UsageRow(day: day, project: project, model: use.model, responses: max(1, Int(cost * 9)), tokens: tokens,
                                     cost: cost, unknownPriceResponses: 0, agent: use.agent))
                sessions.append(SessionSpan(project: project, first: date, last: date, firstDay: day, lastDay: day, agent: use.agent))
                hours.append(HourRow(day: day, hour: 9 + index % 9, totals: Totals(responses: max(1, Int(cost * 9)), cost: cost),
                                     first: date, last: date, agent: use.agent))
            }
        }
        let counts = Dictionary(grouping: rows, by: \.agent).mapValues { $0.reduce(0) { $0 + $1.responses } }
        snapshot = UsageSnapshot(rows: rows, sessions: sessions, hours: hours)
        statuses = snapshot.agentsWithResponses.map { agent in
            AgentStatus(info: AgentInfo(id: agent, name: AgentNames.name(agent), form: .growingLog, precision: .exact, readerVersion: 1,
                                        verified: agent == .claudeCode),
                        enabled: true, folders: [], responses: counts[agent] ?? 0, unrecognizedLines: 0, lastUnrecognized: nil, sessions: 30)
        }
    }
}
