import Foundation
import Synchronization
import Testing
@testable import TokenMeterKit

/// P-035: the report says the versions, the agents and the last errors, and
/// never a project, a path, the account or a usage figure.
@Suite struct ProblemReportTests {
    static let at = PriceTableTests.date("2026-12-01T17:00:00Z")

    static func agent(_ id: AgentID, enabled: Bool = true, responses: Int = 48213, sessions: Int = 917, unrecognized: Int = 0) -> AgentStatus {
        AgentStatus(info: AgentInfo(id: id, name: id.rawValue, form: .growingLog, precision: .exact, readerVersion: 1), enabled: enabled,
                    folders: ["/Users/demo/.claude/projects"], responses: responses, unrecognizedLines: unrecognized,
                    lastUnrecognized: nil, sessions: sessions)
    }

    @Test func theWholeReportInFrench() {
        let report = ProblemReport(version: "1.0", build: "42", system: "27.0.1 (26A434)",
                                   agents: [Self.agent(.claudeCode), Self.agent(.codex, responses: 0, sessions: 0)],
                                   problems: [Problem(at: Self.at, doing: .readingLogs, detail: "SQLite 13: database or disk is full")])
        #expect(report.text(lang: Langs.fr) == """
        Token Meter 1.0 (42)
        macOS 27.0.1 (26A434)

        Agents
        Claude Code\u{a0}: trouvé
        Codex\u{a0}: aucun journal sur ce Mac

        Dernières erreurs
        Lecture des journaux, 1 déc. 2026 à 18:00
        SQLite 13: database or disk is full
        """)
    }

    @Test func anAgentSaysHowItIsWithoutAnyFigure() {
        func line(_ agent: AgentStatus, _ alerts: [FormatAlert] = []) -> String {
            ProblemReport(version: "1", build: "1", system: "27", agents: [agent], formatAlerts: alerts).text(lang: Langs.enUS)
        }
        #expect(line(Self.agent(.codex, enabled: false)).contains("Codex: turned off"))
        #expect(line(Self.agent(.codex, unrecognized: 7341)).contains("Codex: found, some lines are not recognized"))
        let alert = FormatAlert(agent: .codex, since: DayKey(year: 2026, month: 11, day: 24), unrecognizedLines: 7341)
        let changed = line(Self.agent(.codex, unrecognized: 7341), [alert])
        #expect(changed.contains("Codex: found, the format of its logs changed on Nov 24, 2026"))
        for figure in ["48213", "48,213", "917", "7341", "7,341", ".claude"] { #expect(!changed.contains(figure)) }
        #expect(changed.contains("No error recorded."))
    }

    @Test func pathsNamesAndAddressesAreTakenOut() {
        let words = ["Carnets de route", "Agenda", "demo", "api"]
        for (dirty, clean) in [
            ("unable to open /Users/demo/Projets/Carnets de route/x.jsonl: denied", "unable to open […]"),
            ("file:///Users/demo/a b/c", "[…]"),
            ("“~/Projets/Agenda” is missing", "“[…]"),
            ("Clients/api failed", "[…]"),
            ("in /Users/demo/Projets/L'Atelier Martin/db.sqlite", "in […]"),
            ("'/Users/demo/Client: Dupont SA/x'", "'[…]"),
            ("at /Users/demo/a «b» Secret/x\nnext line", "at […]\nnext line"),
            ("folder -Users-demo-Projets-Agenda gone", "folder […] gone"),
            ("write to someone" + "@" + "example.org now", "write to […] now"),
            ("AGENDA and api, not capital", "[…] and […], not capital"),
            ("SQLite 13: database or disk is full", "SQLite 13: database or disk is full"),
        ] { #expect(PersonalTraces.clean(dirty, words: words) == clean) }
    }

    @Test func anErrorKeepsItsKindNotWhatItNames() {
        let path = "/Users/demo/Projets/Agenda/a.sqlite"
        #expect(Problem.describe(DatabaseError(code: 13, message: "database or disk is full")) == "SQLite 13: database or disk is full")
        #expect(Problem.describe(DatabaseError(code: 14, message: "cannot open \(path)")) == "SQLite 14: cannot open […]")
        #expect(Problem.describe(DataControlError.eraseIncomplete([path])) == "DataControlError.eraseIncomplete")
        #expect(Problem.describe(DataControlError.unusableBackup) == "DataControlError.unusableBackup")
        #expect(Problem.describe(Zstd.DecodeError(path: path, reason: "cut file")) == "Zstandard: cut file")
        var thrown: Error?
        do { _ = try Data(contentsOf: URL(fileURLWithPath: path)) } catch { thrown = error }
        #expect(thrown.map(Problem.describe) == "NSCocoaErrorDomain 260 (NSPOSIXErrorDomain 2)")
        for case let error? in [thrown] { #expect(!Problem.describe(error).contains("sqlite")) }
    }

    /// The database cannot be opened: the agents still show, from the logs on the Mac.
    @Test func withoutADatabaseTheAgentsComeFromTheDisk() {
        let text = ProblemReport(version: "1", build: "1", system: "27", withLogs: [.claudeCode]).text(lang: Langs.enUS)
        #expect(text.contains("Claude Code: found\nCodex: no logs on this Mac"))
        // A first read that failed: nothing in the database yet, but logs on the Mac.
        let empty = ProblemReport(version: "1", build: "1", system: "27", agents: [Self.agent(.codex, responses: 0, sessions: 0)], withLogs: [.codex])
        #expect(empty.text(lang: Langs.enUS).contains("Codex: found"))
    }

    @Test func theLastThreeProblemsAreKept() {
        var list: [Problem] = []
        for i in 0..<5 { list = Problem.adding(Problem(at: Self.at.addingTimeInterval(Double(i)), doing: .readingLogs, detail: "\(i)"), to: list) }
        #expect(list.map(\.detail) == ["2", "3", "4"])
        // The same one again: once, with its new date.
        let again = Problem(at: Self.at.addingTimeInterval(60), doing: .readingLogs, detail: "3")
        #expect(Problem.adding(again, to: list).map(\.detail) == ["2", "4", "3"])
    }

    @Test func aCrashGivesItsKindAndOurFunctionsOnly() throws {
        let folder = Workspace.fixtures.appending(path: "crash")
        let crash = try #require(CrashSummary.latest(in: folder, now: Self.at))
        #expect(crash.version == "0.1")
        #expect(crash.kind == "EXC_BREAKPOINT SIGTRAP")
        #expect(crash.functions == ["TokenMeter: LogEngine.pass(_:changes:progress:)", "TokenMeter: closure #1 in LogEngine.start()"])
        let text = ProblemReport(version: "1", build: "1", system: "27", crash: crash).text(lang: Langs.fr)
        #expect(text.contains("Token Meter 0.1 a quitté de façon imprévue, 30 nov. 2026 à 09:41"))
        for trace in ["demo", "Users", "Carnets", "Agenda", "carnets_hook"] { #expect(!text.contains(trace)) }
        // Nothing of ours but `main`: the system's functions say more.
        let file = try Data(contentsOf: folder.appending(path: "TokenMeter-2026-11-30-094107.ips"))
        let onlyMain = String(decoding: file, as: UTF8.self).replacing("LogEngine.pass(_:changes:progress:)", with: "main")
            .replacing("closure #1 in LogEngine.start()", with: "main")
        #expect(CrashSummary.read(Data(onlyMain.utf8))?.functions == ["libswiftCore.dylib: _assertionFailure(_:_:file:line:flags:)"])
        // Too old, or no report at all.
        #expect(CrashSummary.latest(in: folder, now: Self.at.addingTimeInterval(40 * 86400)) == nil)
        #expect(CrashSummary.latest(in: folder.appending(path: "none"), now: Self.at) == nil)
        #expect(CrashSummary.read(Data("not a report".utf8)) == nil)
    }

    /// A database that cannot be opened reaches the report, without its path.
    @Test func theEngineTellsWhatFailed() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "tokenmeter-problem-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        // A folder where the database should be: SQLite cannot open it.
        let database = folder.appending(path: "Agenda.sqlite")
        try FileManager.default.createDirectory(at: database.appending(path: "x"), withIntermediateDirectories: true)
        let engine = LogEngine(logsFolder: Workspace.fixtures.appending(path: "claude/projects"), databaseURL: database)
        let heard = Mutex<[Problem]>([])
        engine.onProblem { problem in heard.withLock { $0.append(problem) } }
        for await event in engine.start() { if case .finished = event { break } }
        let problems = heard.withLock { $0 }
        #expect(engine.agentsWithLogs() == [.claudeCode])
        #expect(problems.contains { $0.doing == .openingDatabase && !$0.detail.isEmpty })
        #expect(!problems.contains { $0.detail.contains("Agenda") || $0.detail.contains("/") })
        await engine.close()
    }
}
