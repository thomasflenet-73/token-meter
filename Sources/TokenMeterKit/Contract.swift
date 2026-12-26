import Foundation

// The types the engine, the app and the widget share. The rules behind
// them are in docs/REGLES.md: change both together.

/// One answer from Claude, counted once even when the log writes it on
/// several lines (glossary: « Réponse »).
public struct Response: Sendable, Hashable {
    /// Dedup key: "<message.id>|<requestId>". When either is missing:
    /// "line:<journal path>#<byte offset of the line>", so it is never merged.
    public var key: String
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
    /// `message.usage.speed == "fast"`.
    public var isFast: Bool
    /// `message.usage.inference_geo` ("us" costs 1.1x on 4.6+ models).
    public var inferenceGeo: String?
    /// `message.stop_reason`; nil when missing or JSON null.
    public var stopReason: String?

    public init(key: String, timestamp: Date, model: String, sessionID: String, isSubagent: Bool,
                cwd: String?, tokens: TokenCounts, isFast: Bool, inferenceGeo: String?, stopReason: String?) {
        self.key = key
        self.timestamp = timestamp
        self.model = model
        self.sessionID = sessionID
        self.isSubagent = isSubagent
        self.cwd = cwd
        self.tokens = tokens
        self.isFast = isFast
        self.inferenceGeo = inferenceGeo
        self.stopReason = stopReason
    }
}

/// Token counts of one response, or sums over many.
public struct TokenCounts: Sendable, Hashable {
    /// `usage.input_tokens`
    public var input: Int
    /// `usage.output_tokens`
    public var output: Int
    /// `usage.cache_creation.ephemeral_5m_input_tokens`
    public var cacheWrite5m: Int
    /// `usage.cache_creation.ephemeral_1h_input_tokens`
    public var cacheWrite1h: Int
    /// `usage.cache_read_input_tokens`
    public var cacheRead: Int
    /// `usage.server_tool_use.web_search_requests`
    public var webSearches: Int

    public init(input: Int = 0, output: Int = 0, cacheWrite5m: Int = 0, cacheWrite1h: Int = 0,
                cacheRead: Int = 0, webSearches: Int = 0) {
        self.input = input
        self.output = output
        self.cacheWrite5m = cacheWrite5m
        self.cacheWrite1h = cacheWrite1h
        self.cacheRead = cacheRead
        self.webSearches = webSearches
    }

    /// What the glossary calls « tokens »: input, output and cache together.
    public var total: Int { input + output + cacheWrite5m + cacheWrite1h + cacheRead }

    /// The prompt length Haiku 5.5's price tier looks at: input plus cache
    /// reads and writes, output excluded.
    public var promptLength: Int { input + cacheWrite5m + cacheWrite1h + cacheRead }

    public static func + (a: TokenCounts, b: TokenCounts) -> TokenCounts {
        TokenCounts(input: a.input + b.input, output: a.output + b.output,
                    cacheWrite5m: a.cacheWrite5m + b.cacheWrite5m, cacheWrite1h: a.cacheWrite1h + b.cacheWrite1h,
                    cacheRead: a.cacheRead + b.cacheRead, webSearches: a.webSearches + b.webSearches)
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
    /// The logs folder is missing or has no journal (S-028 shows it later).
    case noLogs(folder: String)
}

/// The engine behind the window: reads the logs into Token Meter's own
/// database, keeps watching them, and answers questions about usage.
public protocol UsageEngine: Sendable {
    /// Starts the first read, or the catch-up read on a later launch, then
    /// watches the logs folder. Call once.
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
}

extension UsageEngine {
    /// Engines that only feed the map (previews) have nothing per project.
    public func usageSnapshot() async throws -> UsageSnapshot { .empty }
    public func totals(since: Date) async throws -> Totals { Totals() }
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

    public init(day: DayKey, project: String?, model: String, responses: Int, tokens: TokenCounts,
                cost: Double, unknownPriceResponses: Int) {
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

    public init(project: String?, first: Date, last: Date, firstDay: DayKey, lastDay: DayKey) {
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

    public init(day: DayKey, hour: Int, totals: Totals, first: Date, last: Date) {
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
}
