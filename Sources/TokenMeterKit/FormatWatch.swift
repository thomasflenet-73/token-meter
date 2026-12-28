import Foundation

/// An agent whose logs changed form (P-017): its figures are probably too
/// low since `since`. The window says it above every page, one sentence per
/// agent, until the lines are read again and understood.
public struct FormatAlert: Sendable, Equatable, Identifiable {
    public var agent: AgentID
    /// The first day the figures are probably too low.
    public var since: DayKey
    /// Lines with tokens the reader did not understand, in journals still on disk.
    public var unrecognizedLines: Int
    /// The newest sessions with no token reading at all, after sessions that had some.
    public var silentSessions: Int

    public var id: AgentID { agent }

    public init(agent: AgentID, since: DayKey, unrecognizedLines: Int, silentSessions: Int = 0) {
        self.agent = agent
        self.since = since
        self.unrecognizedLines = unrecognizedLines
        self.silentSessions = silentSessions
    }

    /// « Codex a changé la forme de ses journaux. Ses chiffres sont sans doute
    /// trop bas depuis le 12 décembre. » The year shows when it is not today's.
    public func message(today: DayKey, lang: Lang = .current) -> String {
        let name = AgentNames.name(agent)
        let date = since.year == today.year ? Formats.dayMonth(since, lang: lang) : Formats.dayMonthYear(since, lang: lang)
        return lang.text("\(name) changed the format of its logs. Its figures have probably been too low since \(date).",
                         comment: "Banner above every page. The first hole is an agent's name (Codex), the second a date like December 12")
    }
}

/// When an agent's logs changed form, from what the database holds (P-017).
///
/// Two signs, each on its own:
/// 1. **Lines not understood.** A day counts as touched when it holds at
///    least `minimumLines` (10) lines with tokens the reader did not
///    understand, and they are at least `minimumShare` (2 %) of that day's
///    lines with tokens (those understood are its responses). Why: a log
///    being written never counts (its last line, with no newline yet, is
///    left for the next read), and a line cut by a crash is one line at
///    most per crash, so ten in a day does not happen by accident; the
///    real logs of the Mac of departure have none. A
///    change of form, on the other hand, touches every line from then on:
///    at about 500 answers a day, ten lines are reached in the first hour.
///    The share keeps a few cut lines from warning on a busy day of
///    thousands of answers. A line with no date takes the date of the last
///    answer before it in its journal, else its journal's last change.
/// 2. **Readings gone.** The `silentSessions` (5) most recent sessions of
///    an agent, by the last change of their journal, all have no token
///    reading at all (`sessions.precision = 'incomplete'`, which a reader
///    sets when a session has none: Codex), while an older session had
///    some: the 5 sessions just before them all had readings. An agent
///    that never had a reading (the 68 `codex exec` sessions of the Mac of
///    departure), or that mixes sessions with and without, never warns. Claude Code needs no such rule: an answer without its
///    `usage` is a line not understood (`LogLine`).
///
/// The change must still be going on: the agent's last active day (answers
/// or lines not understood) has lines not understood, and so do the days
/// just before it, back to the start of the change; one of them passes the
/// threshold. A bad day followed by good ones warns no more. The date is the
/// earliest line not understood of that run of days; for readings gone, the day the oldest silent session
/// last changed. A cut agent never warns. The filter by
/// agent changes nothing: a change of form concerns an agent whichever
/// agent the window shows.
enum FormatWatch {
    static let minimumLines = 10
    static let minimumShare = 0.02
    static let silentSessions = 5

    /// Lines not understood in one 15-minute slot of one agent.
    struct UnrecognizedSlot: Sendable {
        var agent: AgentID
        var slot: Int
        var count: Int
        /// The earliest of them, seconds since 1970.
        var first: Double
    }

    /// Responses in one slot of one agent.
    struct ResponseSlot: Sendable {
        var agent: AgentID
        var slot: Int
        var count: Int
    }

    /// One session of an agent that has incomplete ones.
    struct SessionRow: Sendable {
        var agent: AgentID
        var incomplete: Bool
        var hasResponses: Bool
        /// The last change of its main journal, seconds since 1970.
        var changed: Double
    }

    static func alerts(unrecognized: [UnrecognizedSlot], responses: [ResponseSlot], sessions: [SessionRow],
                       cut: Set<AgentID>, timeZone: TimeZone) -> [FormatAlert] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func day(_ seconds: Double) -> DayKey { DayKey(Date(timeIntervalSince1970: seconds), calendar: calendar) }

        var found: [AgentID: FormatAlert] = [:]

        // 1. Lines not understood, day by day.
        struct Day { var lines = 0; var first = Double.infinity; var responses = 0 }
        var byAgent: [AgentID: [DayKey: Day]] = [:]
        for u in unrecognized where !cut.contains(u.agent) {
            var d = byAgent[u.agent, default: [:]][day(u.first)] ?? Day()
            d.lines += u.count
            d.first = min(d.first, u.first)
            byAgent[u.agent, default: [:]][day(u.first)] = d
        }
        var dayOfSlot: [Int: DayKey] = [:]
        for r in responses where byAgent[r.agent] != nil {
            let key = dayOfSlot[r.slot] ?? day(Double(r.slot) * Database.slotSeconds)
            dayOfSlot[r.slot] = key
            byAgent[r.agent, default: [:]][key, default: Day()].responses += r.count
        }
        for (agent, days) in byAgent {
            // The change is still going on: the agent's last active day (answers
            // or lines not understood) has lines not understood. A bad day
            // followed by good ones is over.
            let ordered = days.keys.sorted()
            guard let last = ordered.last, days[last]!.lines > 0 else { continue }
            // Back over the days just before with lines not understood too
            // (a change late in the evening touches the next day first).
            var start = ordered.count - 1
            while start > 0, days[ordered[start - 1]]!.lines > 0,
                  calendar.dateComponents([.day], from: ordered[start - 1].date(calendar: calendar),
                                          to: ordered[start].date(calendar: calendar)).day == 1 {
                start -= 1
            }
            let run = ordered[start...]
            guard run.contains(where: { key in
                let d = days[key]!
                return d.lines >= minimumLines && Double(d.lines) >= minimumShare * Double(d.lines + d.responses)
            }) else { continue }
            let since = day(days[ordered[start]]!.first)
            let lines = days.values.reduce(0) { $0 + $1.lines }
            found[agent] = FormatAlert(agent: agent, since: since, unrecognizedLines: lines)
        }

        // 2. Readings gone.
        let grouped = Dictionary(grouping: sessions.filter { !cut.contains($0.agent) }, by: \.agent)
        for (agent, rows) in grouped {
            let newest = rows.sorted { $0.changed > $1.changed }
            let silent = Array(newest.prefix { $0.incomplete && !$0.hasResponses })
            // The sessions just before them all had readings: a habit of
            // sessions without any (`codex exec`, sessions opened and left)
            // after a few with readings is not a change of form.
            let before = newest.dropFirst(silent.count).prefix(silentSessions)
            guard silent.count >= silentSessions, before.count == silentSessions,
                  before.allSatisfy(\.hasResponses) else { continue }
            let since = day(silent.last!.changed)
            if var known = found[agent] {
                known.silentSessions = silent.count
                known.since = min(known.since, since)
                found[agent] = known
            } else {
                found[agent] = FormatAlert(agent: agent, since: since, unrecognizedLines: 0, silentSessions: silent.count)
            }
        }
        return AgentOrder.sorted(found.keys).compactMap { found[$0] }
    }
}
