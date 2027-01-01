import Foundation

/// Where new versions are announced (P-031). The account of the two public
/// repositories is written here and nowhere else.
public enum ReleaseSource {
    /// The GitHub account that holds `token-meter` and `homebrew-apps`.
    /// With nil, the app asks nothing, and Settings shows no switch for a check
    /// that cannot work.
    public static let account: String? = "thomasflenet-73"

    /// `version.json`, beside the Homebrew formula.
    public static func url(account: String) -> URL {
        URL(string: "https://raw.githubusercontent.com/\(account)/homebrew-apps/HEAD/version.json")!
    }

    /// What the person pastes in Terminal. `brew upgrade` alone updates
    /// Homebrew's copy, not the one in the Applications folder: `token-meter`
    /// puts it there and opens it. Never read from the network.
    public static func command(account: String) -> String {
        "brew update && brew upgrade \(account)/apps/token-meter && token-meter"
    }

    /// Where a problem is reported: a new public issue, empty. The person pastes
    /// the text themselves (P-035), nothing goes in the address.
    public static func newIssue(account: String) -> URL {
        URL(string: "https://github.com/\(account)/token-meter/issues/new")!
    }

    /// What the person gives to their coding agent, which updates the app for
    /// them: most people who have Token Meter never open Terminal. The guide
    /// says the rest, so the sentence stays true for the versions to come.
    public static func request(account: String, lang: Lang = .current) -> String {
        lang.text("Update Token Meter on my Mac by following this guide: \("https://github.com/\(account)/token-meter/blob/main/INSTALL.md")",
                  comment: "Copied by the button of the banner of a new version, for the person to paste in their coding agent (Claude Code, Codex). The hole is a web address")
    }
}

/// A version number, compared number by number: 1.10 comes after 1.9, and 1.0 is 1.
public struct VersionNumber: Sendable, Comparable, CustomStringConvertible {
    public let description: String
    private let parts: [Int]

    /// Digits and dots only ("1", "1.2", "1.2.3"), nil for anything else.
    public init?(_ text: String) {
        let pieces = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(pieces.count),
              pieces.allSatisfy({ (1...6).contains($0.count) && $0.allSatisfy { ("0"..."9").contains($0) } }) else { return nil }
        description = text
        parts = pieces.map { Int($0)! }
    }

    private func part(_ i: Int) -> Int { i < parts.count ? parts[i] : 0 }

    public static func < (a: Self, b: Self) -> Bool {
        for i in 0..<4 where a.part(i) != b.part(i) { return a.part(i) < b.part(i) }
        return false
    }
    public static func == (a: Self, b: Self) -> Bool { !(a < b) && !(b < a) }
}

/// What `version.json` says of the newest version:
///
///     {"version": "1.1", "date": "2027-01-15",
///      "summary": {"en": "Reads Copilot.", "fr": "Lit Copilot."}}
///
/// `tools/release.sh` writes it (ticket 15). Unknown keys are ignored, so
/// an old app reads a newer file.
public struct Release: Sendable, Equatable, Codable {
    public var version: String
    /// The day it came out, `yyyy-MM-dd`.
    public var date: String
    /// What changes, one sentence per language.
    public var summary: [String: String]

    public init(version: String, date: String, summary: [String: String]) {
        self.version = version
        self.date = date
        self.summary = summary
    }

    /// The longest sentence shown: the file comes from the network.
    static let longestSummary = 240

    /// Reads the file; throws when it has no version, no date or no English sentence.
    public static func read(_ data: Data) throws -> Release {
        var release = try JSONDecoder().decode(Release.self, from: data)
        guard VersionNumber(release.version) != nil, release.day != nil else { throw PriceSourceError(reason: "bad release") }
        release.summary = release.summary.compactMapValues { text in
            // Not `isWhitespace`: French keeps its non-breaking space before a colon.
            let line = text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0.isNewline }).joined(separator: " ")
                .filter { !$0.unicodeScalars.contains { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format } }
            return line.isEmpty || line.count > longestSummary ? nil : line
        }
        guard release.summary["en"] != nil else { throw PriceSourceError(reason: "bad release") }
        return release
    }

    public var day: DayKey? { Backups.day(date) }

    /// What changes, in French for a French reader, in English for everyone else.
    public func sentence(lang: Lang = .current) -> String {
        (lang.locale.language.languageCode?.identifier == "fr" ? summary["fr"] : nil) ?? summary["en"] ?? ""
    }

    /// « Token Meter 1.1 est disponible »
    public func title(lang: Lang = .current) -> String {
        lang.text("Token Meter \(version) is available", comment: "Banner above every page, and Settings > General. The hole is a version number, like 1.1")
    }
}

/// Reads `version.json` once a day and says which version to announce
/// (P-031). Without a connection, or with a file it cannot read, it says
/// nothing and what it knew stays. The request is the price table's: a plain
/// download with fixed headers, nothing about the person.
public actor ReleaseChecker {
    /// `UserDefaults` key of the switch in Settings > General (on when absent).
    public static let enabledKey = "updates.autoCheck"
    static let stateKey = "updates.state"
    static let ignoredKey = "updates.ignored"
    public static let interval: TimeInterval = 24 * 3600
    public static let retry: TimeInterval = 3600
    static let maxBytes = 64 << 10

    struct State: Codable {
        var lastAttempt: Date?
        var lastSuccess: Date?
        var latest: Release?
    }

    private let account: String?
    private let current: String
    private let fetch: PriceUpdater.Fetch
    private let now: @Sendable () -> Date
    private let defaults: @Sendable () -> UserDefaults

    /// `current` is the version of the app that runs.
    public init(account: String? = ReleaseSource.account, current: String, defaults: @escaping @Sendable () -> UserDefaults,
                fetch: @escaping PriceUpdater.Fetch = PriceUpdater.download, now: @escaping @Sendable () -> Date = { Date() }) {
        self.account = account
        self.current = current
        self.defaults = defaults
        self.fetch = fetch
        self.now = now
    }

    public var isEnabled: Bool { account != nil && defaults().object(forKey: Self.enabledKey) as? Bool ?? true }

    private var state: State {
        get { defaults().data(forKey: Self.stateKey).flatMap { try? JSONDecoder.prices.decode(State.self, from: $0) } ?? State() }
        set { defaults().set(try? JSONEncoder.prices.encode(newValue), forKey: Self.stateKey) }
    }

    /// A day after the last good read, an hour after any try. A date in the
    /// future (the Mac's clock was wrong) never holds a check back.
    public func isDue() -> Bool {
        let state = state, date = now()
        func recent(_ moment: Date?, _ span: TimeInterval) -> Bool {
            moment.map { (0..<span).contains(date.timeIntervalSince($0)) } ?? false
        }
        return !recent(state.lastSuccess, Self.interval) && !recent(state.lastAttempt, Self.retry)
    }

    /// Reads the file when it is due and allowed.
    public func checkIfDue() async {
        guard isEnabled, let account, isDue() else { return }
        state.lastAttempt = now()
        guard let data = try? await fetch(ReleaseSource.url(account: account)), data.count <= Self.maxBytes,
              let release = try? Release.read(data) else { return }
        var state = state
        state.latest = release
        state.lastSuccess = now()
        self.state = state
    }

    /// The version online when it is newer than this one, ignored or not
    /// (Settings > General still gives its command); nil when the check is off.
    public func newer() -> Release? {
        guard isEnabled, let latest = state.latest, let online = VersionNumber(latest.version),
              let mine = VersionNumber(current), online > mine else { return nil }
        return latest
    }

    /// The version the banner announces: newer, and newer than the last one ignored.
    public func announced() -> Release? {
        guard let latest = newer(), let online = VersionNumber(latest.version) else { return nil }
        if let ignored = defaults().string(forKey: Self.ignoredKey).flatMap(VersionNumber.init), online <= ignored { return nil }
        return latest
    }

    /// The banner no longer speaks of this version; it will of the next one.
    public func ignore(_ version: String) {
        defaults().set(version, forKey: Self.ignoredKey)
    }
}
