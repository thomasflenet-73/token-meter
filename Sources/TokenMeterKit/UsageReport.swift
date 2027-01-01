import Foundation

// M2 without any drawing: what Vue d'ensemble, Projets and Modèles show
// (S-011 to S-015), computed from a `UsageSnapshot` and "today". Pure
// functions: the same snapshot and day always give the same numbers.

// MARK: Days

extension DayKey {
    /// Civil-date math on a UTC calendar: no time zone or clock change can move a day.
    private static let civil: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    private var civilDate: Date { date(calendar: Self.civil) }

    /// The day `days` later (earlier when negative).
    public func adding(days: Int) -> DayKey {
        DayKey(Self.civil.date(byAdding: .day, value: days, to: civilDate)!, calendar: Self.civil)
    }

    /// 1 = Monday … 7 = Sunday.
    public var weekday: Int {
        (Self.civil.component(.weekday, from: civilDate) + 5) % 7 + 1
    }

    /// The first day of this day's week, when weeks start on `first`
    /// (1 = Monday … 7 = Sunday, `Lang.firstWeekday`).
    public func weekStart(first: Int) -> DayKey { adding(days: -((weekday - first + 7) % 7)) }

    /// The 1st of this day's month.
    public var monthStart: DayKey { DayKey(year: year, month: month, day: 1) }

    /// Whole days from this day to `other` (positive when `other` is later).
    public func days(to other: DayKey) -> Int {
        Self.civil.dateComponents([.day], from: civilDate, to: other.civilDate).day!
    }
}

// MARK: Period (S-015)

/// The period of the Projets and Modèles pages. Like the carte de chaleur,
/// a period ends today and counts today: « 7 jours » is today and the 6 days
/// before, « 12 mois » the 365 last days. The raw values are kept in the
/// preferences: never translate them.
public enum Period: String, CaseIterable, Sendable {
    case days7 = "7j"
    case days30 = "30j"
    case months12 = "12m"
    case all = "tout"

    public static let standard = Period.days30

    /// "7 days", "30 days", "12 months", "All": the picker and the menu.
    public var title: String { title(lang: .current) }

    public func title(lang: Lang = .current) -> String {
        switch self {
        case .days7: HabitText.days(7, lang: lang)
        case .days30: HabitText.days(30, lang: lang)
        case .months12: lang.text("\(12) months", comment: "A count of months, on the period picker")
        case .all: lang.text("All", comment: "The period picker: since the beginning")
        }
    }

    /// The first day counted, nil for everything.
    public func firstDay(today: DayKey) -> DayKey? {
        switch self {
        case .days7: today.adding(days: -6)
        case .days30: today.adding(days: -29)
        case .months12: today.adding(days: -364)
        case .all: nil
        }
    }

    /// Bars of the charts: one per day up to 30 days, one per week beyond.
    public var bucket: Bucket { self == .days7 || self == .days30 ? .day : .week }
}

public enum Bucket: Sendable {
    case day, week

    /// The day a bar starts: the day itself, or the first day of its week
    /// (`first`: 1 = Monday … 7 = Sunday, the region's `Lang.firstWeekday`).
    public func start(of day: DayKey, first: Int) -> DayKey { self == .day ? day : day.weekStart(first: first) }
}

// MARK: Results

/// Sums of a set of responses.
public struct Totals: Sendable, Equatable {
    public var responses = 0
    public var tokens = TokenCounts()
    /// Dollars, known prices only.
    public var cost = 0.0
    /// Responses whose model has no price.
    public var unknownPriceResponses = 0

    public init(responses: Int = 0, tokens: TokenCounts = TokenCounts(), cost: Double = 0, unknownPriceResponses: Int = 0) {
        self.responses = responses
        self.tokens = tokens
        self.cost = cost
        self.unknownPriceResponses = unknownPriceResponses
    }

    mutating func add(_ row: UsageRow) {
        responses += row.responses
        tokens = tokens + row.tokens
        cost += row.cost
        unknownPriceResponses += row.unknownPriceResponses
    }
}

/// One line of the Projets page (S-012) and the head of its detail (S-013).
public struct ProjectUsage: Sendable, Equatable, Identifiable {
    /// The path, or "" for responses with no known project.
    public var id: String { path ?? "" }
    public var path: String?
    /// The last folder of the path (« Projet inconnu » without one).
    public var name: String
    /// The parent folder, `~` for the home folder, set only when another
    /// project has the same name.
    public var parent: String?
    public var totals: Totals
    /// Sessions with at least one response in the period.
    public var sessions: Int
    /// The project's first and last response, all periods together.
    public var firstUsed: Date?
    public var lastUsed: Date?
    /// Mode discret (P-027): the number that replaces the name, nil when the
    /// mode is off. The name is then « Projet 3 », and no path is shown.
    public var number: Int? = nil
    /// The agents with a response in it over the period, Claude Code first
    /// (ticket 08: the Agents column of Projets).
    public var agents: [AgentID] = []

    /// The path the page may show: none in discreet mode (it names the project and the account).
    public var shownPath: String? { number == nil ? path : nil }

    // Sort keys for the table's columns.
    public var cost: Double { totals.cost }
    public var tokenTotal: Int { totals.tokens.total }
    public var responses: Int { totals.responses }
    public var lastUsedSort: Date { lastUsed ?? .distantPast }
    /// By name; in discreet mode by number (« Projet 2 » before « Projet 10 »).
    public var sortName: String {
        if let number { return String(format: "%09d", number) }
        return name.lowercased() + "\u{0}" + (parent ?? "")
    }
}

/// One line of the Modèles page (S-014), or of a project's split by model (S-013).
public struct ModelUsage: Sendable, Equatable, Identifiable {
    /// The model id without its date (`ModelName.key`).
    public var id: String
    /// « Opus 5.5 » (`ModelName.display`).
    public var name: String
    public var totals: Totals
    /// Share of the known cost of the same responses (0 to 1); nil for a model
    /// with no price at all, or when nothing has a cost.
    public var share: Double?

    /// False: the page says « Prix inconnu » instead of a cost. Only when no
    /// response has a price, like an agent (`AgentText.cost`): a mode without a
    /// price never hides the known cost of the other responses.
    public var hasPrice: Bool { totals.responses == 0 || totals.unknownPriceResponses < totals.responses }

    // Sort keys for the table's columns.
    public var cost: Double { totals.cost }
    public var tokenTotal: Int { totals.tokens.total }
    public var input: Int { totals.tokens.input }
    public var output: Int { totals.tokens.output }
    public var cacheWrite: Int { totals.tokens.cacheWrite5m + totals.tokens.cacheWrite1h }
    public var cacheRead: Int { totals.tokens.cacheRead }
    public var responses: Int { totals.responses }
    public var shareSort: Double { share ?? -1 }
}

/// One bar, or one piece of a stacked bar.
public struct SeriesPoint: Sendable, Equatable, Identifiable {
    public var id: String { "\(start)|\(model ?? "")" }
    /// The day, or the first day of the week.
    public var start: DayKey
    /// nil for the total of every model.
    public var model: String?
    public var totals: Totals
}

/// The three figures of Vue d'ensemble and its top projects (S-011). Rolling
/// periods: the 24 last hours, the 7 and the
/// 30 last days (today and the days before, like the period « 7 jours »).
public struct Overview: Sendable, Equatable {
    /// To the second, from the engine (`UsageEngine.totals(since:)`).
    public var last24h: Totals
    public var last7Days: Totals
    public var last30Days: Totals
    /// The five projects that cost the most in the 30 last days.
    public var topProjects: [ProjectUsage]
    /// Responses with no price in the 30 last days (which hold the other two figures).
    public var unknownPriceResponses: Int
    /// The same spans just before, to say whether each figure goes up or down:
    /// the 24 hours before the 24 last, the 7 days before the 7 last, the 30 before the 30 last.
    public var previous24h = Totals()
    public var previous7Days = Totals()
    public var previous30Days = Totals()
    /// One bar per day of the 30 last days, every model together (days with no response have none).
    public var daily: [SeriesPoint] = []
    /// What each model cost in the 30 last days, the most expensive first.
    public var models: [ModelUsage] = []

    /// How many top projects Vue d'ensemble and the large widget show.
    public static let topCount = 5

    /// "+12%" or "-8%" against the span before; nil when that span cost
    /// nothing (no base to compare with) or when nothing changed to the percent.
    public static func trend(_ now: Totals, before: Totals, lang: Lang = .current) -> (text: String, up: Bool)? {
        guard before.cost > 0 else { return nil }
        let change = (now.cost - before.cost) / before.cost
        guard Int((abs(change) * 100).rounded()) > 0 else { return nil }
        return (Formats.change(change, lang: lang), change > 0)
    }
}

// MARK: The report

/// Turns a snapshot into the numbers of the M2 pages.
public struct UsageReport: Sendable {
    public let snapshot: UsageSnapshot
    public let today: DayKey
    let home: String
    /// Names shared by more than one project: those show their parent folder.
    /// Kept by `only(_:)`: a project's name does not change with the filter by agent.
    var sharedNames: Set<String>
    private let projectSpans: [String: (first: Date, last: Date)]
    /// The first day of the week of every day that has a row: weekly bars
    /// look it up instead of asking the calendar for every row.
    private let weekStarts: [DayKey: DayKey]
    /// The words of the report (« Projet inconnu ») and the first day of the week.
    public let lang: Lang
    /// Mode discret (P-027): every project is named by its number. nil: names shown.
    public let numbers: ProjectNumbers?

    public init(snapshot: UsageSnapshot, today: DayKey, home: String = NSHomeDirectory(), lang: Lang = .current,
                numbers: ProjectNumbers? = nil) {
        self.snapshot = snapshot
        self.numbers = numbers
        self.today = today
        self.home = home
        self.lang = lang
        var spans: [String: (first: Date, last: Date)] = [:]
        for s in snapshot.sessions {
            let key = s.project ?? ""
            if let known = spans[key] {
                spans[key] = (min(known.first, s.first), max(known.last, s.last))
            } else {
                spans[key] = (s.first, s.last)
            }
        }
        projectSpans = spans
        var weekStarts: [DayKey: DayKey] = [:]
        let first = lang.firstWeekday
        for day in Set(snapshot.rows.map(\.day)) { weekStarts[day] = day.weekStart(first: first) }
        self.weekStarts = weekStarts
        var paths = Set(snapshot.rows.compactMap(\.project))
        paths.formUnion(snapshot.sessions.compactMap(\.project))
        var count: [String: Int] = [:]
        for path in paths { count[Self.nameKey(of: path), default: 0] += 1 }
        sharedNames = Set(count.filter { $0.value > 1 }.keys)
    }

    public static let empty = UsageReport(snapshot: .empty, today: DayKey(.now))

    // MARK: Ranges

    /// The first day of a period. For « Tout », the first day with a response
    /// (today when there is none).
    public func firstDay(of period: Period) -> DayKey {
        period.firstDay(today: today) ?? snapshot.rows.map(\.day).min() ?? today
    }

    func rows(from first: DayKey?) -> [UsageRow] {
        guard let first else { return snapshot.rows.filter { $0.day <= today } }
        return snapshot.rows.filter { $0.day >= first && $0.day <= today }
    }

    /// Sums of the responses from `first` (nil: the beginning) to today.
    public func totals(from first: DayKey?) -> Totals {
        var totals = Totals()
        for row in rows(from: first) { totals.add(row) }
        return totals
    }

    public func totals(_ period: Period) -> Totals { totals(from: period.firstDay(today: today)) }

    // MARK: Vue d'ensemble (S-011)

    public func overview(last24h: Totals, previous24h: Totals = Totals()) -> Overview {
        let month = totals(.days30)
        var daily: [DayKey: Totals] = [:]
        for row in rows(from: Period.days30.firstDay(today: today)) {
            daily[row.day, default: Totals()].add(row)
        }
        return Overview(
            last24h: last24h,
            last7Days: totals(.days7),
            last30Days: month,
            topProjects: Array(projects(.days30).prefix(Overview.topCount)),
            unknownPriceResponses: month.unknownPriceResponses,
            previous24h: previous24h,
            previous7Days: totals(from: today.adding(days: -13), to: today.adding(days: -7)),
            previous30Days: totals(from: today.adding(days: -59), to: today.adding(days: -30)),
            daily: daily.map { SeriesPoint(start: $0.key, model: nil, totals: $0.value) }.sorted { $0.start < $1.start },
            models: models(.days30))
    }

    /// Sums of the responses from `first` to `last`, both included.
    public func totals(from first: DayKey, to last: DayKey) -> Totals {
        var totals = Totals()
        for row in snapshot.rows where row.day >= first && row.day <= last { totals.add(row) }
        return totals
    }

    // MARK: Projets (S-012, S-013)

    /// Projects with at least one response in the period, the most expensive first.
    public func projects(_ period: Period) -> [ProjectUsage] { projects(from: period.firstDay(today: today)) }

    /// Projects with at least one response from `first` (nil: the beginning) to today.
    public func projects(from first: DayKey?) -> [ProjectUsage] {
        projects(rows(from: first), from: first, to: today)
    }

    /// Projects of the given rows; sessions counted between `first` (nil: the beginning) and `last`.
    func projects(_ rows: [UsageRow], from first: DayKey?, to last: DayKey) -> [ProjectUsage] {
        var totals: [String: Totals] = [:]
        var paths: [String: String?] = [:]
        var agents: [String: Set<AgentID>] = [:]
        for row in rows {
            let key = row.project ?? ""
            totals[key, default: Totals()].add(row)
            paths[key] = row.project
            if row.responses > 0 { agents[key, default: []].insert(row.agent) }
        }
        var sessions: [String: Int] = [:]
        for s in snapshot.sessions where s.lastDay >= (first ?? s.lastDay) && s.firstDay <= last {
            sessions[s.project ?? "", default: 0] += 1
        }
        return totals.map { key, sums in
            let span = projectSpans[key]
            var project = named(paths[key] ?? nil)
            project.totals = sums
            project.sessions = sessions[key] ?? 0
            project.firstUsed = span?.first
            project.lastUsed = span?.last
            project.agents = AgentOrder.sorted(agents[key] ?? [])
            return project
        }
        .sorted(by: Self.costOrder)
    }

    /// A project as every page names it, without figures. In discreet mode: a
    /// number, never the name, the parent or the path; a project the numbers
    /// do not know yet still hides its name.
    public func named(_ path: String?) -> ProjectUsage {
        if let numbers, let path {
            let number = numbers.number(of: path) ?? 0
            return ProjectUsage(
                path: path, name: lang.text("Project \(number)", comment: "Discreet mode: a project's name replaced by its number"),
                parent: nil, totals: Totals(), sessions: 0, firstUsed: nil, lastUsed: nil, number: number)
        }
        return ProjectUsage(
            path: path, name: path.map(Self.name(of:)) ?? lang.text("Unknown project", comment: "Responses whose project folder is not known"),
            parent: path.flatMap { sharedNames.contains(Self.nameKey(of: $0)) ? parentText(of: $0) : nil },
            totals: Totals(), sessions: 0, firstUsed: nil, lastUsed: nil)
    }

    /// One project, whatever the period (for the detail when the period hides it).
    public func project(_ id: String, period: Period) -> ProjectUsage? {
        projects(period).first { $0.id == id }
    }

    /// The bars of a project's detail: cost, tokens and responses per day or week.
    public func series(project id: String, period: Period) -> [SeriesPoint] {
        var sums: [DayKey: Totals] = [:]
        for row in rows(from: period.firstDay(today: today)) where (row.project ?? "") == id {
            sums[barStart(row.day, period.bucket), default: Totals()].add(row)
        }
        return sums.map { SeriesPoint(start: $0.key, model: nil, totals: $0.value) }.sorted { $0.start < $1.start }
    }

    /// What each model cost in one project.
    public func models(project id: String, period: Period) -> [ModelUsage] {
        models(rows(from: period.firstDay(today: today)).filter { ($0.project ?? "") == id })
    }

    // MARK: Modèles (S-014)

    /// Every model with a response in the period, the most expensive first;
    /// models with no price last, by tokens.
    public func models(_ period: Period) -> [ModelUsage] {
        models(rows(from: period.firstDay(today: today)))
    }

    func models(_ rows: [UsageRow]) -> [ModelUsage] {
        var sums: [String: Totals] = [:]
        for row in rows { sums[row.model, default: Totals()].add(row) }
        let knownCost = sums.values.reduce(0) { $0 + $1.cost }
        return sums.map { id, totals in
            let priced = totals.unknownPriceResponses < totals.responses
            return ModelUsage(id: id, name: ModelName.display(id), totals: totals,
                              share: priced && knownCost > 0 ? totals.cost / knownCost : nil)
        }
        .sorted { a, b in
            if a.hasPrice != b.hasPrice { return a.hasPrice }
            if a.cost != b.cost { return a.cost > b.cost }
            if a.tokenTotal != b.tokenTotal { return a.tokenTotal > b.tokenTotal }
            return a.id < b.id
        }
    }

    /// The stacked bars of the Modèles page: each model's totals per day or week.
    public func modelSeries(_ period: Period) -> [SeriesPoint] {
        var sums: [DayKey: [String: Totals]] = [:]
        for row in rows(from: period.firstDay(today: today)) {
            sums[barStart(row.day, period.bucket), default: [:]][row.model, default: Totals()].add(row)
        }
        return sums.flatMap { start, byModel in
            byModel.map { SeriesPoint(start: start, model: $0.key, totals: $0.value) }
        }
        .sorted { ($0.start, $0.model ?? "") < ($1.start, $1.model ?? "") }
    }

    private func barStart(_ day: DayKey, _ bucket: Bucket) -> DayKey {
        bucket == .day ? day : (weekStarts[day] ?? day.weekStart(first: lang.firstWeekday))
    }

    // MARK: Names

    /// "/Users/demo/Projets/api" -> "api"
    static func name(of path: String) -> String {
        let last = (path as NSString).lastPathComponent
        return last.isEmpty || last == "/" ? path : last
    }

    /// The key that finds projects sharing a name (they show their parent folder).
    static func nameKey(of path: String) -> String {
        name(of: path)
    }

    /// "/Users/demo/Projets/api" -> "~/Projets" (with /Users/demo as home).
    func parentText(of path: String) -> String {
        let parent = (path as NSString).deletingLastPathComponent
        if parent == home { return "~" }
        if !home.isEmpty, parent.hasPrefix(home + "/") { return "~" + parent.dropFirst(home.count) }
        return parent
    }

    /// Cost first, then tokens, then name: the order never depends on hashing.
    static func costOrder(_ a: ProjectUsage, _ b: ProjectUsage) -> Bool {
        if a.cost != b.cost { return a.cost > b.cost }
        if a.tokenTotal != b.tokenTotal { return a.tokenTotal > b.tokenTotal }
        return a.id < b.id
    }
}

// MARK: Model names

public enum ModelName {
    /// The id kept for a response whose journal names no model (Codex's
    /// oldest journals): shown as « Modèle inconnu », and it has no price.
    public static let unknown = "unknown"

    /// The id without a trailing `-YYYYMMDD`: "claude-haiku-4-5-20251001" -> "claude-haiku-4-5".
    public static func key(_ id: String) -> String {
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count > 1, let last = parts.last, last.count == 8, last.allSatisfy(\.isASCIIDigit) else { return id }
        return parts.dropLast().joined(separator: "-")
    }

    /// The id without the service it went through: "anthropic/claude-opus-5-5"
    /// and "us.anthropic.claude-opus-5-5-20260110-v1:0" -> "claude-opus-5-5".
    public static func bare(_ key: String) -> String {
        let last = key.split(separator: "/").last.map(String.init) ?? key
        guard let range = last.range(of: "anthropic.") else { return last }
        let id = String(last[range.upperBound...])
        return Self.key(id.replacing(/-v[0-9]+(:[0-9]+)?$/, with: ""))
    }

    /// "claude-opus-5-5" -> "Opus 5.5", "claude-nova-1" -> "Nova 1",
    /// "gpt-5.1-codex-mini" -> "GPT-5.1 Codex Mini", "gemini-3.1-pro-preview" ->
    /// "Gemini 3.1 Pro Preview". A Claude id of another shape and a model whose
    /// publisher is not known stay as they are.
    public static func display(_ key: String, lang: Lang = .current) -> String {
        if key == unknown { return lang.text("Unknown model", comment: "A response whose log names no model") }
        let id = bare(key)
        guard id.hasPrefix("claude-") else { return ModelProvider(model: key) == .other ? key : title(id) }
        let parts = id.dropFirst("claude-".count).split(separator: "-").map(String.init)
        guard let family = parts.first, !family.isEmpty, family.allSatisfy(\.isLetter),
              parts.dropFirst().allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCIIDigit) }) else { return id }
        let version = parts.dropFirst().joined(separator: ".")
        let title = family.prefix(1).uppercased() + family.dropFirst()
        return version.isEmpty ? title : "\(title) \(version)"
    }

    /// Words written in capitals, or with their own capitals.
    private static let words = ["gpt": "GPT", "chatgpt": "ChatGPT", "glm": "GLM", "deepseek": "DeepSeek", "minimax": "MiniMax",
                                "qwq": "QwQ", "vl": "VL", "cli": "CLI", "fim": "FIM", "er": "ER", "api": "API", "it": "IT"]

    /// The readable name of a model that is not a Claude: each word with its
    /// capital, "5-2" written 5.2, and the number after GPT or GLM tied by a hyphen.
    private static func title(_ id: String) -> String {
        // "o3", "o4-mini": OpenAI writes them in lowercase.
        if id.first == "o", id.dropFirst().first?.isASCIIDigit == true { return id }
        // A dated version keeps its date, apart from the version number:
        // "gpt-5-2025-08-07" is GPT-5 2025-08-07, "…-preview-05-20" is … Preview 05-20.
        if let date = id.firstMatch(of: /-((?:[0-9]{4}-)?[0-9]{2}-[0-9]{2})$/) {
            return title(String(id[..<date.range.lowerBound])) + " " + date.1
        }
        var out: [String] = []
        for part in id.split(separator: "-").map(String.init) {
            let short = part.count <= 2 && part.allSatisfy(\.isASCIIDigit)
            if short, let last = out.last, last.count <= 2, last.allSatisfy(\.isASCIIDigit) {
                out[out.count - 1] = last + "." + part
            } else if let word = words[part.lowercased()] {
                out.append(word)
            } else if part.first?.isASCIIDigit == true {
                // "4o" stays, "32b" is a size: 32B.
                out.append(part.last == "b" ? part.uppercased() : part)
            } else {
                out.append(part.prefix(1).uppercased() + part.dropFirst())
            }
        }
        if out.count > 1, ["GPT", "GLM"].contains(out[0]), out[1].first?.isASCIIDigit == true {
            out[0] += "-" + out.remove(at: 1)
        }
        return out.joined(separator: " ")
    }

    /// "opus", "fable", "sonnet", "haiku", or nil: the charts color a model by its family.
    public static func family(_ key: String) -> String? {
        guard key.hasPrefix("claude-") else { return nil }
        let family = key.dropFirst("claude-".count).split(separator: "-").first.map(String.init)
        return family.flatMap { ["opus", "fable", "sonnet", "haiku"].contains($0) ? $0 : nil }
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}

// MARK: Words

/// The sentences of the M2 pages that depend on numbers.
public enum UsageText {
    /// "12.3K tokens · 84 responses"
    public static func detail(_ totals: Totals, lang: Lang = .current) -> String {
        Formats.tokens(totals.tokens.total, lang: lang) + Formats.separator + Formats.responses(totals.responses, lang: lang)
    }

    /// "Unknown cost for 42 responses", nil when every response has a price.
    public static func unknown(_ count: Int, lang: Lang = .current) -> String? {
        count > 0 ? lang.text("Unknown cost for \(count) responses", comment: "Responses of a model with no price") : nil
    }

    /// "Unknown cost for 42 responses over the last 30 days"
    public static func unknownLast30Days(_ count: Int, lang: Lang = .current) -> String {
        lang.text("Unknown cost for \(count) responses over the last 30 days", comment: "Under the Overview: responses of a model with no price")
    }

    /// The cost of a model, or « Prix inconnu ».
    public static func cost(_ model: ModelUsage, lang: Lang = .current) -> String {
        model.hasPrice ? Formats.dollars(model.cost, lang: lang) : lang.text("Unknown price", comment: "A model with no price")
    }

    /// The share of a model, "" when it has none.
    public static func share(_ model: ModelUsage, lang: Lang = .current) -> String {
        model.share.map { Formats.percent($0, lang: lang) } ?? ""
    }

    /// "$12.40 on Tuesday, November 3, 2026", "No responses in the week of Nov 3, 2026"
    public static func bar(_ totals: Totals?, start: DayKey, bucket: Bucket, lang: Lang = .current) -> String {
        switch bucket {
        case .day:
            let date = Formats.longDate(start, lang: lang)
            guard let totals, totals.responses > 0 else {
                return lang.text("No responses on \(date)", comment: "Bubble of a bar; the hole is a long date")
            }
            if totals.cost <= 0 { return lang.text("No known cost on \(date)", comment: "Bubble of a day; the hole is a long date") }
            let amount = Formats.dollars(totals.cost, lang: lang)
            return lang.text("\(amount) on \(date)", comment: "Bubble of a day or a bar: an amount, then a long date")
        case .week:
            let date = Formats.shortDate(start, lang: lang)
            guard let totals, totals.responses > 0 else {
                return lang.text("No responses in the week of \(date)", comment: "Bubble of a week bar; the hole is the first day of the week")
            }
            if totals.cost <= 0 {
                return lang.text("No known cost in the week of \(date)", comment: "Bubble of a week bar; the hole is the first day of the week")
            }
            let amount = Formats.dollars(totals.cost, lang: lang)
            return lang.text("\(amount) in the week of \(date)", comment: "Bubble of a week bar: an amount, then the first day of the week")
        }
    }

    /// "Cost per Day" or "Cost per Week"
    public static func chartTitle(_ bucket: Bucket, lang: Lang = .current) -> String {
        bucket == .day ? lang.text("Cost per Day", comment: "Title of a chart") : lang.text("Cost per Week", comment: "Title of a chart")
    }

    /// "Cost per Day, by Model" or "Cost per Week, by Model"
    public static func chartTitleByModel(_ bucket: Bucket, lang: Lang = .current) -> String {
        bucket == .day ? lang.text("Cost per Day, by Model", comment: "Title of the stacked chart of the Models page")
            : lang.text("Cost per Week, by Model", comment: "Title of the stacked chart of the Models page")
    }

    /// Above a figure: "Last 30 Days", "Last 12 Months", "Since the Beginning"
    public static func title(_ period: Period, lang: Lang = .current) -> String {
        switch period {
        case .days7: lang.text("Last 7 Days", comment: "Above a figure: what it covers")
        case .days30: lang.text("Last 30 Days", comment: "Above a figure: what it covers")
        case .months12: lang.text("Last \(12) Months", comment: "Above a figure: what it covers")
        case .all: lang.text("Since the Beginning", comment: "Above a figure: what it covers")
        }
    }

    /// Above the figure of the heatmap: "Last 365 Days"
    public static func lastDaysTitle(_ count: Int, lang: Lang = .current) -> String {
        lang.text("Last \(count) Days", comment: "Above the figure of the heatmap: what it covers")
    }

    /// Under a chart whose bars are weeks; nil for days, which need no word.
    public static func barMeaning(_ bucket: Bucket, lang: Lang = .current) -> String? {
        bucket == .week ? lang.text("One bar per week", comment: "Under a chart of costs over a long period") : nil
    }

    /// "over the last 30 days", "over the last 12 months", "since the beginning"
    public static func span(_ period: Period, lang: Lang = .current) -> String {
        switch period {
        case .days7: lastDays(7, lang: lang)
        case .days30: lastDays(30, lang: lang)
        case .months12: lang.text("over the last \(12) months", comment: "A period, after a figure: $16.03 over the last 12 months")
        case .all: lang.text("since the beginning", comment: "A period, after a figure: $16.03 since the beginning")
        }
    }

    /// "No responses over the last 30 days. Choose a longer period."
    public static func noResponses(_ period: Period, lang: Lang = .current) -> String {
        // On All there is no longer period to choose.
        if period == .all { return noResponsesShort(period, lang: lang) }
        let span = span(period, lang: lang)
        return lang.text("No responses \(span). Choose a longer period.", comment: "An empty page or chart; the hole is a period, as in: over the last 30 days")
    }

    /// "No responses over the last 30 days."
    public static func noResponsesShort(_ period: Period, lang: Lang = .current) -> String {
        let span = span(period, lang: lang)
        return lang.text("No responses \(span).", comment: "An empty card; the hole is a period, as in: over the last 30 days")
    }

    /// "over the last 365 days"
    public static func lastDays(_ count: Int, lang: Lang = .current) -> String {
        lang.text("over the last \(count) days", comment: "A period, after a figure: $16.03 over the last 30 days")
    }
}
