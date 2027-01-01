import Foundation

// Ticket 08 without any drawing: the Agents page (P-023), the share of each
// agent on Vue d'ensemble and the agents of each project (chapter 6), the
// precision labels and their explanations (P-013).

/// One line of the Agents page, and the head of its detail.
public struct AgentUsage: Sendable, Equatable, Identifiable {
    public var id: AgentID
    /// « Claude Code », « Codex »: plain text, no logo.
    public var name: String
    /// Sums of its responses in the period (nothing when it is cut).
    public var totals: Totals
    /// Share of the known cost of the period, every agent that counts
    /// together (0 to 1); nil when it has no known cost or nothing has one.
    public var share: Double?
    /// Sessions with at least one response in the period.
    public var sessions: Int
    /// Every session Token Meter knows for it, with or without readings.
    public var allSessions: Int
    /// Sessions whose journal has no token reading at all (Codex).
    public var incompleteSessions: Int
    public var precision: Precision
    /// False: « Pas encore vérifié » next to its precision (P-013).
    public var verified: Bool
    /// False when it is cut in Réglages > Agents: in no total, history kept.
    public var enabled: Bool
    /// At least one response, all periods together. False for an agent whose
    /// sessions have no reading: its cost and tokens are unknown, never 0 $.
    public var hasReadings: Bool
    /// The newest day it has a response, else the day its newest journal changed.
    public var lastDay: DayKey?
    /// Lines with tokens it did not understand, in journals still on disk (ticket 09).
    public var unrecognizedLines: Int = 0

    /// True when the page writes « Inconnu » instead of its figures.
    public var figuresUnknown: Bool { enabled && !hasReadings }

    /// The sessions the page shows: those with a response in the period; for an
    /// agent with no reading at all (its figures « Inconnu »), every session it has.
    public var shownSessions: Int { enabled && hasReadings ? sessions : allSessions }

    // Sort keys for the table's columns.
    public var cost: Double { totals.cost }
    public var tokenTotal: Int { totals.tokens.total }
    public var responses: Int { totals.responses }
    public var shareSort: Double { share ?? -1 }
    public var lastDaySort: String { lastDay?.description ?? "" }
    public var sortName: String { name.lowercased() }
}

/// What one agent made in a span, for the share of Vue d'ensemble and a
/// project's split by agent.
public struct AgentShare: Sendable, Equatable, Identifiable {
    public var id: AgentID
    public var name: String
    public var totals: Totals
    /// Share of the known cost of the span (0 to 1); nil without known cost.
    public var share: Double?
}

extension UsageReport {
    /// The agents of the Agents page: every agent Token Meter knows a session
    /// or a response of, cut ones included (last), the most expensive first.
    /// `statuses` comes from the engine (`UsageEngine.agents()`); the report
    /// must be built on every agent (not filtered).
    public func agents(_ period: Period, statuses: [AgentStatus]) -> [AgentUsage] {
        let first = period.firstDay(today: today)
        var totals: [AgentID: Totals] = [:]
        for row in rows(from: first) { totals[row.agent, default: Totals()].add(row) }
        var lastDays: [AgentID: DayKey] = [:]
        for row in snapshot.rows where row.responses > 0 && row.day <= today {
            if lastDays[row.agent].map({ $0 < row.day }) ?? true { lastDays[row.agent] = row.day }
        }
        var sessions: [AgentID: Int] = [:]
        for s in snapshot.sessions where s.lastDay >= (first ?? s.lastDay) && s.firstDay <= today {
            sessions[s.agent, default: 0] += 1
        }
        let knownCost = totals.values.reduce(0) { $0 + $1.cost }
        var byID: [AgentID: AgentStatus] = [:]
        for status in statuses { byID[status.info.id] = status }
        let ids = Set(statuses.filter { $0.sessions > 0 || $0.responses > 0 }.map(\.info.id)).union(snapshot.agentsWithResponses)
        return ids.map { id in
            let status = byID[id]
            let enabled = status?.enabled ?? true
            let sums = enabled ? totals[id] ?? Totals() : Totals()
            let hasReadings = (status?.responses ?? 0) > 0 || lastDays[id] != nil
            let journalDay = status?.lastJournalChange.map { DayKey($0, calendar: lang.calendar) }
            return AgentUsage(
                id: id, name: AgentNames.name(id), totals: sums,
                share: enabled && sums.cost > 0 && knownCost > 0 ? sums.cost / knownCost : nil,
                sessions: enabled ? sessions[id] ?? 0 : 0, allSessions: status?.sessions ?? 0,
                incompleteSessions: status?.incompleteSessions ?? 0,
                precision: status?.shownPrecision ?? .exact, verified: status?.info.verified ?? false,
                enabled: enabled, hasReadings: hasReadings,
                lastDay: lastDays[id] ?? journalDay.map { min($0, today) },
                unrecognizedLines: status?.unrecognizedLines ?? 0)
        }
        .sorted(by: Self.agentOrder)
    }

    /// Cut agents last, then cost, then tokens, then Claude Code first and names.
    static func agentOrder(_ a: AgentUsage, _ b: AgentUsage) -> Bool {
        if a.enabled != b.enabled { return a.enabled }
        if a.cost != b.cost { return a.cost > b.cost }
        if a.tokenTotal != b.tokenTotal { return a.tokenTotal > b.tokenTotal }
        return AgentOrder.sorted([a.id, b.id]).first == a.id && a.id != b.id
    }

    /// What each agent made from `first` (nil: the beginning) to today, the
    /// most expensive first: the share of Vue d'ensemble (30 days).
    public func agentShares(from first: DayKey?) -> [AgentShare] {
        shares(of: rows(from: first))
    }

    /// What each agent made in one project over the period (its detail).
    public func agentShares(project id: String, period: Period) -> [AgentShare] {
        shares(of: rows(from: period.firstDay(today: today)).filter { ($0.project ?? "") == id })
    }

    func shares(of rows: [UsageRow]) -> [AgentShare] {
        var sums: [AgentID: Totals] = [:]
        for row in rows { sums[row.agent, default: Totals()].add(row) }
        let knownCost = sums.values.reduce(0) { $0 + $1.cost }
        return sums.map { id, totals in
            AgentShare(id: id, name: AgentNames.name(id), totals: totals,
                       share: totals.cost > 0 && knownCost > 0 ? totals.cost / knownCost : nil)
        }
        .sorted { a, b in
            if a.totals.cost != b.totals.cost { return a.totals.cost > b.totals.cost }
            if a.totals.tokens.total != b.totals.tokens.total { return a.totals.tokens.total > b.totals.tokens.total }
            return AgentOrder.sorted([a.id, b.id]).first == a.id && a.id != b.id
        }
    }

    /// Cost, tokens and responses per day or week over the period, every
    /// response of the report together (an agent's detail).
    public func series(_ period: Period) -> [SeriesPoint] {
        var sums: [DayKey: Totals] = [:]
        let bucket = period.bucket, first = lang.firstWeekday
        for row in rows(from: period.firstDay(today: today)) {
            sums[bucket.start(of: row.day, first: first), default: Totals()].add(row)
        }
        return sums.map { SeriesPoint(start: $0.key, model: nil, totals: $0.value) }.sorted { $0.start < $1.start }
    }

    /// The days with at least one response in the period.
    public func activeDays(in period: Period) -> Int {
        Set(rows(from: period.firstDay(today: today)).lazy.filter { $0.responses > 0 }.map(\.day)).count
    }

    /// The same report, on one agent's responses only (nil: every agent).
    public func only(_ agent: AgentID?) -> UsageReport {
        guard let agent else { return self }
        var report = UsageReport(snapshot: snapshot.only(agent), today: today, home: home, lang: lang, numbers: numbers)
        // Two projects named alike keep their parent folder, even when one agent worked only one of them.
        report.sharedNames = sharedNames
        return report
    }
}

// MARK: Words

/// The sentences of the Agents page, the filter and the precision (P-013).
public enum AgentText {
    /// Under an agent's precision, in its detail (ticket 09): its lines not
    /// understood, and its newest sessions without any reading when their
    /// readings are gone. Empty when there is nothing to say.
    public static func formatDetails(_ agent: AgentUsage, alert: FormatAlert?, lang: Lang = .current) -> [String] {
        var out: [String] = []
        let lines = agent.unrecognizedLines
        if lines > 0 {
            out.append(lang.text("\(lines) unrecognized lines", comment: "In an agent's detail: lines of its logs with tokens Token Meter could not read"))
        }
        if let silent = alert?.silentSessions, silent > 0 {
            out.append(lang.text("Its \(silent) latest sessions have no token reading", comment: "In an agent's detail, when its readings are gone; the hole is a count of sessions"))
        }
        return out
    }

    /// « Exact », « Par session », « Incomplet », « Pas lisible » (cahier des charges, chapter 4).
    public static func precision(_ precision: Precision, lang: Lang = .current) -> String {
        switch precision {
        case .exact: lang.text("Exact", comment: "Accuracy of an agent: every response has its tokens and its date")
        case .perSession: lang.text("Per Session", comment: "Accuracy of an agent: right totals, split by day approximate")
        case .incomplete: lang.text("Incomplete", comment: "Accuracy of an agent: some responses are not in its logs")
        case .unreadable: lang.text("Unreadable", comment: "Accuracy of an agent: nothing of it can be shown")
        }
    }

    /// What a precision means, for the bubble on hover.
    public static func precisionHelp(_ agent: AgentUsage, lang: Lang = .current) -> String {
        let meaning: String
        switch agent.precision {
        case .exact:
            meaning = lang.text("Exact: every response has its tokens and its date in the logs.", comment: "Help of the accuracy Exact")
        case .perSession:
            meaning = lang.text("Per session: the totals of each session are right, their split by day is approximate.",
                                comment: "Help of the accuracy Per Session")
        case .incomplete:
            let count = agent.incompleteSessions
            meaning = count > 0
                ? lang.text("Incomplete: \(count) sessions have no token reading in their logs. They count in no total.",
                            comment: "Help of the accuracy Incomplete; the hole is a count of sessions")
                : lang.text("Incomplete: some responses are not in the logs.", comment: "Help of the accuracy Incomplete")
        case .unreadable:
            meaning = lang.text("Unreadable: Token Meter cannot read the tokens of this agent, and shows nothing for it.",
                                comment: "Help of the accuracy Unreadable")
        }
        guard !agent.verified else { return meaning }
        let unverified = notVerifiedHelp(lang: lang)
        return lang.text("\(meaning) \(unverified)", comment: "Two sentences of help one after the other: the accuracy, then why it is not yet verified")
    }

    /// « Pas encore vérifié » (P-013).
    public static func notVerified(lang: Lang = .current) -> String {
        lang.text("Not Yet Verified", comment: "Next to an agent's accuracy: never checked on real logs")
    }

    public static func notVerifiedHelp(lang: Lang = .current) -> String {
        lang.text("Not yet verified: Token Meter reads this agent as its documentation and other tools describe it, but has never been checked on real logs with token readings.",
                  comment: "Help of Not Yet Verified")
    }

    /// The cell of a cost or a count Token Meter cannot know: never 0 $.
    public static func unknown(lang: Lang = .current) -> String {
        lang.text("Unknown", comment: "A cell of the Agents page: no reading, so no cost and no tokens (never 0 dollars)")
    }

    /// Why the figures of an agent are unknown.
    public static func unknownHelp(_ agent: AgentUsage, lang: Lang = .current) -> String {
        let count = agent.incompleteSessions
        return lang.text("None of its \(count) sessions has a token reading: its cost and its tokens are not known.",
                         comment: "Help of an agent with no reading; the hole is a count of sessions")
    }

    /// « Coupé », for an agent turned off in Réglages > Agents.
    public static func turnedOff(lang: Lang = .current) -> String {
        lang.text("Turned Off", comment: "An agent turned off in Settings > Agents, on the Agents page")
    }

    public static func turnedOffHelp(lang: Lang = .current) -> String {
        lang.text("Turned off in Settings > Agents: it is not read and counts in no total. Its history is kept.",
                  comment: "Help of an agent turned off, on the Agents page")
    }

    /// "12 active days"
    public static func activeDays(_ count: Int, lang: Lang = .current) -> String {
        lang.text("\(count) active days", comment: "A count of days with at least one response, in an agent's detail")
    }

    /// A cost of totals: « Prix inconnu » when every response has no price (never 0 $).
    public static func cost(_ totals: Totals, lang: Lang = .current) -> String {
        totals.responses > 0 && totals.unknownPriceResponses == totals.responses
            ? lang.text("Unknown price", comment: "A model with no price") : Formats.dollars(totals.cost, lang: lang)
    }

    /// « Tous les agents », the filter's first choice.
    public static func all(lang: Lang = .current) -> String {
        lang.text("All Agents", comment: "The filter by agent: every agent together")
    }

    /// "Claude Code, Codex": the agents of a project.
    public static func list(_ agents: [AgentID], lang: Lang = .current) -> String {
        agents.map { AgentNames.name($0) }.formatted(.list(type: .and, width: .narrow).locale(lang.locale))
    }
}
