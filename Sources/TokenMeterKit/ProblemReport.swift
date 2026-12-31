import Foundation

/// Something that failed, kept for « Signaler un problème » (P-035): when,
/// what Token Meter was doing, and the error's code. Never a file name, a
/// path or a figure.
public struct Problem: Sendable, Equatable, Codable {
    public enum Doing: String, Sendable, Codable, CaseIterable {
        case openingDatabase, repairingDatabase, readingLogs, backingUp, restoring, importing, erasing, explaining, settingLogin
    }

    public var at: Date
    public var doing: Doing
    /// "SQLite 13: database or disk is full", "NSCocoaErrorDomain 640 (NSPOSIXErrorDomain 28)".
    public var detail: String

    public init(at: Date, doing: Doing, detail: String) {
        self.at = at
        self.doing = doing
        self.detail = detail
    }

    public init(_ error: Error, doing: Doing, at: Date = Date()) {
        self.init(at: at, doing: doing, detail: Self.describe(error))
    }

    /// What an error is, without what it is about: the system's own sentences
    /// (`localizedDescription`) name files, so only names of kinds and codes
    /// are kept. SQLite's message is kept, cleaned of any path.
    static func describe(_ error: Error) -> String {
        if let error = error as? DatabaseError { return PersonalTraces.clean(error.description) }
        if let error = error as? Zstd.DecodeError { return "Zstandard: \(error.reason)" }
        let type = String(describing: type(of: error))
        let mirror = Mirror(reflecting: error)
        if mirror.displayStyle == .enum {
            // The case's name; what it carries (often a path) is left out.
            let name = mirror.children.first?.label ?? String(describing: error)
            return "\(type).\(name)"
        }
        let ns = error as NSError
        if mirror.displayStyle == .struct, ns.domain.hasSuffix(type) { return type }
        var text = "\(ns.domain) \(ns.code)"
        if let under = ns.userInfo[NSUnderlyingErrorKey] as? NSError { text += " (\(under.domain) \(under.code))" }
        return PersonalTraces.clean(text)
    }

    /// How many are kept.
    public static let kept = 3

    /// The last problems with this one added; the same one again only moves its date.
    public static func adding(_ problem: Problem, to list: [Problem]) -> [Problem] {
        Array((list.filter { $0.doing != problem.doing || $0.detail != problem.detail } + [problem]).suffix(kept))
    }

    func sentence(lang: Lang) -> String {
        let date = Formats.dateAndTime(at, lang: lang)
        return switch doing {
        case .openingDatabase: lang.text("Opening the database, \(date)", comment: "Problem report: what failed, then when")
        case .repairingDatabase: lang.text("The database was damaged and replaced, \(date)", comment: "Problem report: what happened, then when")
        case .readingLogs: lang.text("Reading the logs, \(date)", comment: "Problem report: what failed, then when")
        case .backingUp: lang.text("Making a backup, \(date)", comment: "Problem report: what failed, then when")
        case .restoring: lang.text("Restoring a backup, \(date)", comment: "Problem report: what failed, then when")
        case .importing: lang.text("Importing Compteur’s history, \(date)", comment: "Problem report: what failed, then when")
        case .erasing: lang.text("Erasing the data, \(date)", comment: "Problem report: what failed, then when")
        case .explaining: lang.text("Explaining an amount, \(date)", comment: "Problem report: what failed, then when")
        case .settingLogin: lang.text("Changing Open Token Meter at Login, \(date)", comment: "Problem report: what failed, then when")
        }
    }
}

/// Takes out of a text what tells who someone is or what they work on.
public enum PersonalTraces {
    static let mark = "[…]"

    /// From the first word with a slash to the end of its line (a folder's name
    /// can hold spaces, quotes and colons: nothing says where a path ends),
    /// folder names as Claude Code writes them (`-Users-…`), e-mail addresses,
    /// and `words` (project names, the account's name) as whole words, case ignored.
    public static func clean(_ text: String, words: [String] = []) -> String {
        var out = text
        for pattern in [#"[^\s"“”«»'(]*/[^\n]*"#, #"-Users-\S*"#, #"[^\s@]+@[^\s@]+"#] {
            out = replace(pattern, in: out)
        }
        let known = Set(words.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count >= 2 })
        for word in known.sorted(by: { ($0.count, $0) > ($1.count, $1) }) {
            out = replace(#"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: word) + #"(?![\p{L}\p{N}])"#, in: out)
        }
        return out
    }

    private static func replace(_ pattern: String, in text: String) -> String {
        text.replacingOccurrences(of: pattern, with: NSRegularExpression.escapedTemplate(for: mark),
                                  options: [.regularExpression, .caseInsensitive])
    }
}

/// The last time Token Meter stopped by accident, from the report macOS
/// keeps on the Mac (`~/Library/Logs/DiagnosticReports`). Only its date, the
/// version, the kind of crash and the names of a few functions are taken:
/// the report itself also names the account and the folders.
public struct CrashSummary: Sendable, Equatable {
    public var at: Date
    public var version: String
    public var kind: String
    public var functions: [String]

    static let bundleID = "org.tokenmeter.app"
    static let program = "TokenMeter"
    /// Older crashes say nothing of the problem of the day.
    static let maxAge: TimeInterval = 30 * 24 * 3600

    /// The newest report of Token Meter in `folder`, nil when there is none.
    public static func latest(in folder: URL, now: Date = Date()) -> CrashSummary? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix(program + "-") && $0.pathExtension == "ips" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }.prefix(5).lazy
            .compactMap { (try? Data(contentsOf: $0)).flatMap(read) }
            .first { $0.at > now.addingTimeInterval(-maxAge) }
    }

    /// A macOS report: one line of JSON, then a JSON object.
    static func read(_ data: Data) -> CrashSummary? {
        guard let end = data.firstIndex(of: UInt8(ascii: "\n")),
              let head = try? JSONSerialization.jsonObject(with: data[..<end]) as? [String: Any],
              let body = try? JSONSerialization.jsonObject(with: data[data.index(after: end)...]) as? [String: Any],
              head["bundleID"] as? String == bundleID,
              let version = (head["app_version"] as? String).flatMap(VersionNumber.init),
              let at = (head["timestamp"] as? String).flatMap(date) else { return nil }
        let exception = body["exception"] as? [String: Any]
        let kind = ["type", "signal"].compactMap { exception?[$0] as? String }.map { word($0) }.joined(separator: " ")
        let images = body["usedImages"] as? [[String: Any]] ?? []
        let threads = body["threads"] as? [[String: Any]] ?? []
        var frames = body["lastExceptionBacktrace"] as? [[String: Any]] ?? []
        if frames.isEmpty, let i = body["faultingThread"] as? Int, threads.indices.contains(i) {
            frames = threads[i]["frames"] as? [[String: Any]] ?? []
        }
        // Our own functions when there are some, else the system's. Never those of
        // another program loaded in the app: its name could tell something.
        func named(_ own: Bool) -> [String] {
            frames.compactMap { frame -> String? in
                guard let i = frame["imageIndex"] as? Int, images.indices.contains(i), let symbol = frame["symbol"] as? String,
                      let name = images[i]["name"] as? String, let path = images[i]["path"] as? String else { return nil }
                // `main` is in every crash and says nothing.
                guard own ? name == program && !["main", "$main"].contains(symbol) : path.hasPrefix("/System/") || path.hasPrefix("/usr/lib/") else { return nil }
                return PersonalTraces.clean("\(name): \(String(symbol.prefix(160)))")
            }
        }
        let ours = named(true)
        return CrashSummary(at: at, version: version.description, kind: kind.isEmpty ? "?" : kind,
                            functions: Array((ours.isEmpty ? named(false) : ours).prefix(5)))
    }

    /// Capital letters, digits and "_" only: "EXC_CRASH", "SIGABRT".
    private static func word(_ text: String) -> String { text.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") } }

    /// "2026-12-27 15:38:46.00 +0100"
    private static func date(_ text: String) -> Date? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd HH:mm:ss.SS Z"
        return parser.date(from: text)
    }
}

/// The text of Help > Report a Problem (P-035): the versions, the agents
/// found, the last errors. The window shows this very text, then copies it.
/// No project, no path, no count of tokens, responses or dollars.
public struct ProblemReport: Sendable, Equatable {
    public var version: String
    public var build: String
    /// "27.0.1 (26A434)"
    public var system: String
    /// What the database says of each agent; empty when it cannot be opened.
    public var agents: [AgentStatus]
    /// The agents with logs on the Mac, whatever the database holds.
    public var withLogs: Set<AgentID>
    public var formatAlerts: [FormatAlert]
    /// Journals the last read could not open.
    public var hasUnreadableLogs: Bool
    public var problems: [Problem]
    public var crash: CrashSummary?
    /// Words that must not show, whatever an error says: project names, the account's name.
    public var hiddenWords: [String]

    public init(version: String, build: String, system: String, agents: [AgentStatus] = [], withLogs: Set<AgentID> = [], formatAlerts: [FormatAlert] = [],
                hasUnreadableLogs: Bool = false, problems: [Problem] = [], crash: CrashSummary? = nil, hiddenWords: [String] = []) {
        self.version = version
        self.build = build
        self.system = system
        self.agents = agents
        self.withLogs = withLogs
        self.formatAlerts = formatAlerts
        self.hasUnreadableLogs = hasUnreadableLogs
        self.problems = problems
        self.crash = crash
        self.hiddenWords = hiddenWords
    }

    /// macOS's version and build, for `system`.
    public static var currentSystem: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let number = v.patchVersion == 0 ? "\(v.majorVersion).\(v.minorVersion)" : "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        var size = 0
        sysctlbyname("kern.osversion", nil, &size, nil, 0)
        var bytes = [UInt8](repeating: 0, count: max(size, 1))
        guard size > 0, sysctlbyname("kern.osversion", &bytes, &size, nil, 0) == 0 else { return number }
        return "\(number) (\(String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)))"
    }

    public func text(lang: Lang = .current) -> String {
        var blocks = [["Token Meter \(version) (\(build))", "macOS \(system)"].joined(separator: "\n")]

        blocks.append(([lang.text("Agents", comment: "Problem report: title above the list of agents")]
                       + agents.map { agentLine($0, lang: lang) }
                       + AgentOrder.readable.filter { id in !agents.contains { $0.info.id == id } }
                           .map { foundLine($0, found: withLogs.contains($0), lang: lang) }).joined(separator: "\n"))

        var errors: [String] = []
        if hasUnreadableLogs { errors.append(lang.text("Some logs could not be opened.", comment: "Problem report")) }
        for problem in problems.sorted(by: { $0.at > $1.at }) {
            errors.append(problem.sentence(lang: lang))
            let detail = PersonalTraces.clean(problem.detail, words: hiddenWords)
            if !detail.isEmpty { errors.append(detail) }
        }
        if errors.isEmpty { errors.append(lang.text("No error recorded.", comment: "Problem report")) }
        blocks.append(([lang.text("Last errors", comment: "Problem report: title above the list of errors")] + errors).joined(separator: "\n"))

        if let crash {
            let title = lang.text("Token Meter \(crash.version) quit unexpectedly, \(Formats.dateAndTime(crash.at, lang: lang))",
                                  comment: "Problem report. The holes: a version number, then a date and time")
            blocks.append(([title, crash.kind] + crash.functions).joined(separator: "\n"))
        }
        return blocks.joined(separator: "\n\n")
    }

    private func agentLine(_ agent: AgentStatus, lang: Lang) -> String {
        let name = AgentNames.name(agent.info.id)
        if !agent.enabled { return lang.text("\(name): turned off", comment: "Problem report; the hole is an agent's name") }
        let found = agent.sessions > 0 || agent.responses > 0 || withLogs.contains(agent.info.id)
        guard found else { return foundLine(agent.info.id, found: false, lang: lang) }
        if let alert = formatAlerts.first(where: { $0.agent == agent.info.id }) {
            let date = Formats.shortDate(alert.since, lang: lang)
            return lang.text("\(name): found, the format of its logs changed on \(date)", comment: "Problem report; the holes are an agent's name and a date")
        }
        if agent.unrecognizedLines > 0 {
            return lang.text("\(name): found, some lines are not recognized", comment: "Problem report; the hole is an agent's name")
        }
        return foundLine(agent.info.id, found: true, lang: lang)
    }

    private func foundLine(_ id: AgentID, found: Bool, lang: Lang) -> String {
        let name = AgentNames.name(id)
        return found ? lang.text("\(name): found", comment: "Problem report; the hole is an agent's name")
                     : lang.text("\(name): no logs on this Mac", comment: "Problem report; the hole is an agent's name")
    }
}
