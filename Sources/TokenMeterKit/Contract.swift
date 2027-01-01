import Foundation

// The types the engine, the app and the widget share. The rules behind
// them are in docs/REGLES.md: change both together.

// MARK: Agents (P-011)

/// A coding agent Token Meter reads (glossary: « Agent »). The raw value is
/// stored in the database: never change one.
public struct AgentID: RawRepresentable, Hashable, Comparable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public init(stringLiteral value: String) { rawValue = value }
    public var description: String { rawValue }
    public static func < (a: AgentID, b: AgentID) -> Bool { a.rawValue < b.rawValue }

    public static let claudeCode: AgentID = "claude-code"
    public static let codex: AgentID = "codex"
    // Agents whose reader comes with a later ticket: their name and their color are ready.
    public static let copilot: AgentID = "copilot"
    public static let openCode: AgentID = "opencode"
    public static let geminiCLI: AgentID = "gemini-cli"
    /// A small fake agent the tests use to prove two readers never mix.
    public static let testAgent: AgentID = "test-agent"
}

/// How an agent keeps its numbers on disk (cahier des charges, chapter 4:
/// the three forms of sources). The raw value is stored.
public enum SourceForm: String, Sendable, CaseIterable {
    /// Journals that only grow (Claude Code, Codex): read from where the
    /// last read stopped; a journal rewritten from the start is read again.
    case growingLog = "growing-log"
    /// An SQLite database the agent writes (OpenCode, Copilot in VS Code):
    /// opened read-only, rows after the last one seen.
    case database
    /// A file the agent rewrites whole, with counters that only add up: a
    /// response is the difference with the previous reading.
    case rewrittenFile = "rewritten-file"
}

/// How far an agent's numbers can be trusted (glossary: « Précision »).
/// The raw value is stored on every response.
public enum Precision: String, Sendable, CaseIterable {
    /// Every response has its tokens and its date.
    case exact
    /// Session totals are right; their split by day is approximate (on the
    /// day of the last activity).
    case perSession = "per-session"
    /// Some responses are not in the logs.
    case incomplete
    /// The agent keeps its numbers online: nothing to show.
    case unreadable
}

/// What a reader says about itself.
public struct AgentInfo: Sendable, Equatable {
    public var id: AgentID
    /// The name people know it by, e.g. "Claude Code".
    public var name: String
    public var form: SourceForm
    public var precision: Precision
    /// Goes up when the reader changes the way it counts. Stored with every
    /// journal and response, so the journals read by an older reader can be
    /// read again (ticket 09).
    public var readerVersion: Int
    /// True once the reader's totals were checked on real journals with
    /// readings (P-013). False: the app says « Pas encore vérifié » next to
    /// its precision, and so does the notice.
    public var verified: Bool

    public init(id: AgentID, name: String, form: SourceForm, precision: Precision, readerVersion: Int, verified: Bool = false) {
        self.id = id
        self.name = name
        self.form = form
        self.precision = precision
        self.readerVersion = readerVersion
        self.verified = verified
    }
}

/// One agent as the engine sees it now.
public struct AgentStatus: Sendable, Equatable {
    public var info: AgentInfo
    /// False when the agent is cut: not read, not in any total, history kept.
    public var enabled: Bool
    /// The folders the reader looks in, settings included.
    public var folders: [String]
    /// Responses kept in the database, cut or not.
    public var responses: Int
    /// Lines with tokens that the reader did not understand: counted and
    /// reported, never ignored in silence.
    public var unrecognizedLines: Int
    /// Date of the newest unrecognized line that has one.
    public var lastUnrecognized: Date?
    /// Sessions the agent has on disk or in the history, with or without responses.
    public var sessions: Int
    /// Sessions whose journal has no token reading at all (Codex): shown as
    /// « Incomplet », never at zero, and in no total (the Agents page, ticket 08).
    public var incompleteSessions: Int
    /// When the newest of its journals still on disk last changed: the
    /// Agents page's « dernier jour lu » for an agent with no response.
    public var lastJournalChange: Date?

    /// The precision the Agents page shows: the reader's, unless some
    /// sessions have no token reading at all (« Incomplet »).
    public var shownPrecision: Precision { incompleteSessions > 0 && info.precision == .exact ? .incomplete : info.precision }

    public init(info: AgentInfo, enabled: Bool, folders: [String], responses: Int, unrecognizedLines: Int, lastUnrecognized: Date?,
                sessions: Int = 0, incompleteSessions: Int = 0, lastJournalChange: Date? = nil) {
        self.info = info
        self.enabled = enabled
        self.folders = folders
        self.responses = responses
        self.unrecognizedLines = unrecognizedLines
        self.lastUnrecognized = lastUnrecognized
        self.sessions = sessions
        self.incompleteSessions = incompleteSessions
        self.lastJournalChange = lastJournalChange
    }
}

/// The machine a response was made on. Only this Mac for now; other Macs
/// and servers come with tickets 04 and 21.
public enum Machine {
    public static let local = "local"
    /// The server whose logs Compteur copied: its history comes with the
    /// import of Compteur's database (ticket 04), under this machine.
    public static let compteurServer = "serveur"
    /// Its name, as Compteur showed it. A proper name, the same in every language.
    public static let compteurServerName = "Serveur"
}

/// One answer from a model, counted once even when the log writes it on
/// several lines (glossary: « Réponse »).
public struct Response: Sendable, Hashable {
    /// Dedup key, global across agents. Claude Code: "<message.id>|<requestId>",
    /// or "line:<journal path relative to the projects folder>#<byte offset
    /// of the line>" when either is missing, so it is never merged (the same
    /// keys as before multi-agent reading). Every other agent starts its keys
    /// with "<agent id>:", so two agents never merge by accident.
    public var key: String
    public var agent: AgentID
    /// `Machine.local` for this Mac.
    public var machine: String
    /// Who serves the model, as models.dev names it ("anthropic", "openai"…). nil when unknown.
    public var provider: String?
    /// The line's `timestamp`, an absolute instant.
    public var timestamp: Date
    /// Exact model id from `message.model`, e.g. "claude-opus-5-5".
    public var model: String
    /// The session the journal belongs to: the journal's file name without
    /// ".jsonl" for a main journal, the parent folder's name for a journal in
    /// `<session>/subagents/`. Not the line's `sessionId` field.
    public var sessionID: String
    public var isSubagent: Bool
    /// The line's `cwd`. The project of a response is its session's project
    /// (the first `cwd` of the main journal), never this per-line value.
    public var cwd: String?
    public var tokens: TokenCounts
    /// The service mode when it changes the price: "fast" for Claude's
    /// `usage.speed == "fast"`; Codex also records "flex" and "ultrafast"
    /// (its old "priority" is read as "fast"). nil = standard. Any other
    /// value is kept as it is and has no price.
    public var mode: String?
    /// `message.usage.inference_geo` ("us" costs 1.1x on 4.6+ models).
    public var inferenceGeo: String?
    /// `message.stop_reason`; nil when missing or JSON null.
    public var stopReason: String?
    /// Dollars the agent itself announces for this response, nil when it says nothing.
    public var reportedCost: Double?
    public var precision: Precision

    public init(key: String, timestamp: Date, model: String, sessionID: String, isSubagent: Bool,
                cwd: String?, tokens: TokenCounts, isFast: Bool = false, mode: String? = nil,
                inferenceGeo: String?, stopReason: String?,
                agent: AgentID = .claudeCode, machine: String = Machine.local, provider: String? = "anthropic",
                reportedCost: Double? = nil, precision: Precision = .exact) {
        self.key = key
        self.agent = agent
        self.machine = machine
        self.provider = provider
        self.timestamp = timestamp
        self.model = model
        self.sessionID = sessionID
        self.isSubagent = isSubagent
        self.cwd = cwd
        self.tokens = tokens
        self.mode = mode ?? (isFast ? "fast" : nil)
        self.inferenceGeo = inferenceGeo
        self.stopReason = stopReason
        self.reportedCost = reportedCost
        self.precision = precision
    }

    /// Claude's fast mode.
    public var isFast: Bool {
        get { mode == "fast" }
        set { mode = newValue ? "fast" : nil }
    }
}

/// Token counts of one response, or sums over many. Input never includes
/// the cache: a reader whose agent mixes them subtracts (chapter 4).
public struct TokenCounts: Sendable, Hashable {
    /// `usage.input_tokens`
    public var input: Int
    /// `usage.output_tokens`. Reasoning is inside it.
    public var output: Int
    /// `usage.cache_creation.ephemeral_5m_input_tokens`
    public var cacheWrite5m: Int
    /// `usage.cache_creation.ephemeral_1h_input_tokens`
    public var cacheWrite1h: Int
    /// `usage.cache_read_input_tokens`
    public var cacheRead: Int
    /// `usage.server_tool_use.web_search_requests`
    public var webSearches: Int
    /// Reasoning tokens, shown but never added: they are part of `output`.
    /// 0 when the agent does not tell them apart (Claude Code).
    public var reasoning: Int

    public init(input: Int = 0, output: Int = 0, cacheWrite5m: Int = 0, cacheWrite1h: Int = 0,
                cacheRead: Int = 0, webSearches: Int = 0, reasoning: Int = 0) {
        self.input = input
        self.output = output
        self.cacheWrite5m = cacheWrite5m
        self.cacheWrite1h = cacheWrite1h
        self.cacheRead = cacheRead
        self.webSearches = webSearches
        self.reasoning = reasoning
    }

    /// What the glossary calls « tokens »: input, output and cache together.
    /// Reasoning is not added (it is in the output).
    public var total: Int { input + output + cacheWrite5m + cacheWrite1h + cacheRead }

    /// The prompt length a price tier looks at: input plus cache reads and
    /// writes, output excluded.
    public var promptLength: Int { input + cacheWrite5m + cacheWrite1h + cacheRead }

    public static func + (a: TokenCounts, b: TokenCounts) -> TokenCounts {
        TokenCounts(input: a.input + b.input, output: a.output + b.output,
                    cacheWrite5m: a.cacheWrite5m + b.cacheWrite5m, cacheWrite1h: a.cacheWrite1h + b.cacheWrite1h,
                    cacheRead: a.cacheRead + b.cacheRead, webSearches: a.webSearches + b.webSearches,
                    reasoning: a.reasoning + b.reasoning)
    }
}

/// What the heatmap counts (glossary: « Mesure »).
public enum Measure: String, CaseIterable, Sendable {
    case dollars, tokens, responses
}

/// A calendar day in the Mac's time zone.
public struct DayKey: Hashable, Comparable, Sendable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    /// Noon of that day, a safe instant for date math and formatting.
    public func date(calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    public static func < (a: DayKey, b: DayKey) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    /// "2026-12-01"
    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }
}

/// One day's totals.
public struct DayUsage: Sendable, Equatable {
    public var responses: Int
    /// TokenCounts.total, summed.
    public var tokens: Int
    /// Dollars, known prices only. Responses of a model with no price are not in it.
    public var cost: Double
    /// Responses whose model has no price (glossary: « Prix inconnu »).
    public var unknownPriceResponses: Int

    public init(responses: Int = 0, tokens: Int = 0, cost: Double = 0, unknownPriceResponses: Int = 0) {
        self.responses = responses
        self.tokens = tokens
        self.cost = cost
        self.unknownPriceResponses = unknownPriceResponses
    }

    public func value(_ measure: Measure) -> Double {
        switch measure {
        case .dollars: cost
        case .tokens: Double(tokens)
        case .responses: Double(responses)
        }
    }
    /// The sums of two sets of responses (two agents on the same day).
    public func adding(_ other: DayUsage) -> DayUsage {
        DayUsage(responses: responses + other.responses, tokens: tokens + other.tokens, cost: cost + other.cost,
                 unknownPriceResponses: unknownPriceResponses + other.unknownPriceResponses)
    }
}

/// What the engine tells the window while it works.
public enum EngineEvent: Sendable, Equatable {
    /// Reading the logs: sessions done out of the total. A session is a main
    /// journal plus the journals in its `subagents/` folder.
    case reading(done: Int, total: Int)
    /// A read is over. `unreadable` lists journals that could not be opened
    /// (paths), skipped.
    case finished(sessions: Int, unreadable: [String])
    /// New responses arrived after the first read (S-008). Ask dailyUsage() again.
    case updated
    /// No agent has a journal on this Mac. The engine keeps watching: the first
    /// journal written sends `.finished`, then `.updated` (P-020).
    case noLogs(folder: String)
}

/// The engine behind the window: reads the logs into Token Meter's own
/// database, keeps watching them, and answers questions about usage.
public protocol UsageEngine: Sendable {
    /// Starts the first read, or the catch-up read on a later launch, then
    /// watches the logs folder. Calling it again starts a new run (a folder
    /// changed, a restore): the stream of the run before ends.
    func start() -> AsyncStream<EngineEvent>
    /// Totals per day, every day that has at least one response. Costs come
    /// from PriceTable at call time, never from the database.
    func dailyUsage() async throws -> [DayKey: DayUsage]
    /// Totals per day, project and model, and the span of every session
    /// (M2: Vue d'ensemble, Projets, Modèles). Costs come from PriceTable at
    /// call time. `UsageReport` turns it into what the pages show.
    func usageSnapshot() async throws -> UsageSnapshot
    /// Sums of the responses from `since` on, to the second (the 24 last hours
    /// of Vue d'ensemble). Costs from PriceTable at call time.
    func totals(since: Date) async throws -> Totals
    /// `dailyUsage`, split by agent (ticket 08: the filter by agent). The
    /// agents' days add up to `dailyUsage`'s.
    func dailyUsageByAgent() async throws -> [AgentID: [DayKey: DayUsage]]
    /// `totals(since:)`, split by agent.
    func totalsByAgent(since: Date) async throws -> [AgentID: Totals]
    /// Every agent the engine knows, cut ones included (the Agents page).
    func agents() async throws -> [AgentStatus]
    /// The agents whose logs changed form (P-017, ticket 09).
    func formatAlerts() async throws -> [FormatAlert]
    /// What an amount is made of (P-025, ticket 12). Its total is the amount
    /// the pages show for the same scope. Costs from PriceTable at call time.
    func origin(of scope: AmountScope) async throws -> AmountOrigin
}

extension UsageEngine {
    /// Engines that only feed the map (previews) have nothing per project.
    public func usageSnapshot() async throws -> UsageSnapshot { .empty }
    public func totals(since: Date) async throws -> Totals { Totals() }
    /// Engines with one agent (previews): everything is Claude Code's.
    public func dailyUsageByAgent() async throws -> [AgentID: [DayKey: DayUsage]] {
        let days = try await dailyUsage()
        return days.isEmpty ? [:] : [.claudeCode: days]
    }
    public func totalsByAgent(since: Date) async throws -> [AgentID: Totals] {
        let totals = try await totals(since: since)
        return totals.responses == 0 ? [:] : [.claudeCode: totals]
    }
    public func agents() async throws -> [AgentStatus] { [] }
    public func formatAlerts() async throws -> [FormatAlert] { [] }
    public func origin(of scope: AmountScope) async throws -> AmountOrigin { AmountOrigin() }
}

// MARK: M2: where the usage goes (S-011 to S-015)

/// The totals of one day, one project and one model.
public struct UsageRow: Sendable, Equatable {
    public var day: DayKey
    /// The project's full path (its session's first `cwd`). nil when the
    /// session has no known project.
    public var project: String?
    /// The model id without a trailing `-YYYYMMDD`: `claude-haiku-4-5-20251001`
    /// is counted as `claude-haiku-4-5` (`ModelName.key`).
    public var model: String
    public var responses: Int
    public var tokens: TokenCounts
    /// Dollars, known prices only.
    public var cost: Double
    /// Responses whose model has no price.
    public var unknownPriceResponses: Int
    /// The agent that made these responses (ticket 08): two agents on the
    /// same day, project and model are two rows.
    public var agent: AgentID

    public init(day: DayKey, project: String?, model: String, responses: Int, tokens: TokenCounts,
                cost: Double, unknownPriceResponses: Int, agent: AgentID = .claudeCode) {
        self.agent = agent
        self.day = day
        self.project = project
        self.model = model
        self.responses = responses
        self.tokens = tokens
        self.cost = cost
        self.unknownPriceResponses = unknownPriceResponses
    }
}

/// A session with at least one response: when it started and when it last answered.
public struct SessionSpan: Sendable, Equatable {
    public var project: String?
    /// Oldest and newest response of the session.
    public var first: Date
    public var last: Date
    /// The days of `first` and `last` in the engine's time zone.
    public var firstDay: DayKey
    public var lastDay: DayKey
    public var agent: AgentID

    public init(project: String?, first: Date, last: Date, firstDay: DayKey, lastDay: DayKey, agent: AgentID = .claudeCode) {
        self.agent = agent
        self.project = project
        self.first = first
        self.last = last
        self.firstDay = firstDay
        self.lastDay = lastDay
    }
}

// MARK: M3: my habits (S-016 to S-019)

/// The totals of one hour of one day, in the engine's time zone (M3).
public struct HourRow: Sendable, Equatable {
    public var day: DayKey
    /// 0 to 23, the hour on the Mac's clock. On the night the clocks go back,
    /// both 2 a.m. hours land in 2.
    public var hour: Int
    public var totals: Totals
    /// Oldest and newest response of that hour.
    public var first: Date
    public var last: Date
    /// One row per agent: the habits add them up.
    public var agent: AgentID

    public init(day: DayKey, hour: Int, totals: Totals, first: Date, last: Date, agent: AgentID = .claudeCode) {
        self.agent = agent
        self.day = day
        self.hour = hour
        self.totals = totals
        self.first = first
        self.last = last
    }
}

/// Everything the M2 and M3 pages are computed from.
public struct UsageSnapshot: Sendable, Equatable {
    public var rows: [UsageRow]
    public var sessions: [SessionSpan]
    /// Every hour that has at least one response (M3).
    public var hours: [HourRow]

    public init(rows: [UsageRow], sessions: [SessionSpan], hours: [HourRow] = []) {
        self.rows = rows
        self.sessions = sessions
        self.hours = hours
    }

    public static let empty = UsageSnapshot(rows: [], sessions: [])

    /// What one agent made (ticket 08: the filter); nil keeps every agent.
    /// Every page computed from it follows the filter: totals, sessions,
    /// projects, models, habits, streaks.
    public func only(_ agent: AgentID?) -> UsageSnapshot {
        guard let agent else { return self }
        return UsageSnapshot(rows: rows.filter { $0.agent == agent }, sessions: sessions.filter { $0.agent == agent },
                             hours: hours.filter { $0.agent == agent })
    }

    /// The agents with at least one response, in a stable order: Claude Code,
    /// then the others by id. The filter shows when there are two or more.
    public var agentsWithResponses: [AgentID] {
        var seen = Set<AgentID>()
        for row in rows where row.responses > 0 { seen.insert(row.agent) }
        return AgentOrder.sorted(seen)
    }
}

/// The order agents are listed in, everywhere: Claude Code first (the agent
/// most people have), then the others by name.
public enum AgentOrder {
    /// Every agent Token Meter has a reader for, in the order of the menu
    /// Présentation > Agent (⌃⌥⌘1, ⌃⌥⌘2…). A new reader adds its agent here:
    /// a shortcut keeps its agent, whichever agents have responses.
    public static let readable: [AgentID] = [.claudeCode, .codex]

    public static func sorted(_ agents: some Sequence<AgentID>) -> [AgentID] {
        agents.sorted { a, b in
            if (a == .claudeCode) != (b == .claudeCode) { return a == .claudeCode }
            return AgentNames.name(a).localizedStandardCompare(AgentNames.name(b)) == .orderedAscending
        }
    }
}

/// The name people know an agent by, in plain text (no logo). A proper
/// name, the same in every language.
public enum AgentNames {
    public static func name(_ id: AgentID) -> String {
        switch id {
        case .claudeCode: ClaudeCodeReader.info.name
        case .codex: CodexReader.info.name
        case .copilot: "Copilot"
        case .openCode: "OpenCode"
        case .geminiCLI: "Gemini CLI"
        case .testAgent: TestAgentReader.info.name
        default: id.rawValue
        }
    }
}
