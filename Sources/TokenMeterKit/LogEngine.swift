import Foundation
import Synchronization

/// The engine behind the window: reads every agent's files into Token
/// Meter's own SQLite database, keeps watching them, and answers questions
/// about usage (S-003, S-007, S-008, S-009, P-011).
///
/// ```swift
/// let engine = LogEngine.standard(databaseURL: storeURL)   // every agent, in its usual folders
/// for await event in engine.start() { ... }                 // .reading, .finished, .updated, .noLogs
/// let days = try await engine.dailyUsage()
/// ```
///
/// Each agent has its reader (`AgentReader`); the engine never knows a file
/// format. Files are only ever opened for reading. A journal that grows is
/// read from where the last read stopped; one that shrinks or whose beginning
/// changed is read again whole; one that disappears keeps its responses. The
/// cost is never stored: totals apply the `PriceTable` to raw token sums at
/// call time. A cut agent is neither read nor counted; its history stays.
public final class LogEngine: UsageEngine, Sendable {
    /// The first folder of the first reader (`.noLogs` names it).
    public let logsFolder: URL
    public let databaseURL: URL
    /// The price table of the moment: `setPrices` replaces it (a refresh, a correction).
    let priceStore: PriceStore
    var prices: PriceTable { priceStore.table }
    let timeZone: TimeZone
    /// Makes the readers when the engine starts: finding the folders may
    /// take a moment (`ShellEnvironment`), and never on the caller's thread.
    private let makeReaders: @Sendable () -> [any AgentReader]
    private let currentReaders: Mutex<[any AgentReader]>
    /// The one connection that writes (used only by its actor).
    let writer: Database
    /// A second, read-only connection, so totals never wait for a write.
    let readerDB: Database
    private let control = Mutex(Control())
    /// The wake-ups of the run under way: a new one for every run, so a
    /// restart never inherits a stream the run before has used up.
    private let pendingBox = Mutex(Pending())
    private var pending: Pending { pendingBox.withLock { $0 } }
    /// What time it is: the day of a backup, the date of a repair. Tests set it.
    private let clock = Mutex<@Sendable () -> Date>({ Date() })
    /// The day of the last daily backup this engine made, found, or refused.
    private let lastBackupDay = Mutex<DayKey?>(nil)
    /// The opening or repair under way: one at a time, everyone else waits
    /// for it (the run, the pages asking for totals, the banner).
    private let gate = Mutex<Task<Void, Error>?>(nil)
    /// The writer is open and checked: no need to go through the gate.
    private let ready = Mutex(false)
    /// Told of every failure the pages do not show (P-035, « Signaler un problème »).
    private let problemHandler = Mutex<(@Sendable (Problem) -> Void)?>(nil)

    public func onProblem(_ handler: @escaping @Sendable (Problem) -> Void) { problemHandler.withLock { $0 = handler } }

    private func note(_ error: Error, _ doing: Problem.Doing) {
        if error is CancellationError || Task.isCancelled { return }
        problemHandler.withLock { $0 }?(Problem(error, doing: doing))
    }

    struct Control {
        var task: Task<Void, Never>?
        var running = false
        /// Which run `running` speaks of: a run that ends after a newer one
        /// started never marks the engine stopped.
        var generation = 0
    }

    /// Claude Code's journals in one folder (tests, snapshots, the self-test).
    public convenience init(logsFolder: URL, databaseURL: URL,
                            prices: PriceTable = .standard, timeZone: TimeZone = .autoupdatingCurrent) {
        self.init(readers: [ClaudeCodeReader(roots: [logsFolder])], databaseURL: databaseURL, prices: prices, timeZone: timeZone)
    }

    /// Every agent Token Meter knows, in its usual folders and those the
    /// person's environment names (`CLAUDE_CONFIG_DIR`, `CODEX_HOME`). The
    /// folders are looked up when the engine starts.
    /// `chosen` gives the folder the person chose for an agent in Réglages >
    /// Agents (nil: the folders found); it is asked at every start, so a
    /// restart (`start()` again) reads the new folder.
    public static func standard(databaseURL: URL, prices: PriceTable = .standard,
                                timeZone: TimeZone = .autoupdatingCurrent,
                                chosen: @escaping @Sendable (AgentID) -> URL? = { _ in nil }) -> LogEngine {
        let home = URL.homeDirectory
        let first = home.appending(path: ".claude/projects", directoryHint: .isDirectory)
        return LogEngine(makeReaders: {
            let environment = ShellEnvironment.completed(ProcessInfo.processInfo.environment,
                                                         names: ["CLAUDE_CONFIG_DIR", "CODEX_HOME"])
            return [ClaudeCodeReader(roots: chosen(.claudeCode).map { AgentFolders.roots(for: .claudeCode, chosen: $0) }
                                     ?? ClaudeCodeReader.folders(environment: environment, home: home)),
                    CodexReader(roots: chosen(.codex).map { AgentFolders.roots(for: .codex, chosen: $0) }
                                ?? CodexReader.folders(environment: environment, home: home))]
        }, firstFolder: first, databaseURL: databaseURL, prices: prices, timeZone: timeZone)
    }

    /// The folders found on this Mac for each agent, without any chosen
    /// folder (Réglages > Agents shows them, and goes back to them).
    public static func foundFolders(home: URL = URL.homeDirectory) -> [AgentID: [URL]] {
        let environment = ShellEnvironment.completed(ProcessInfo.processInfo.environment, names: ["CLAUDE_CONFIG_DIR", "CODEX_HOME"])
        return [.claudeCode: ClaudeCodeReader.folders(environment: environment, home: home),
                .codex: CodexReader.folders(environment: environment, home: home)]
    }

    /// Claude Code and Codex in given folders, each replaced by the folder
    /// the person chose (the app's test runs: fake logs, a fake Codex home).
    public static func fixed(claudeLogs: URL, codexHome: URL, databaseURL: URL, prices: PriceTable = .standard,
                             timeZone: TimeZone = .autoupdatingCurrent,
                             chosen: @escaping @Sendable (AgentID) -> URL? = { _ in nil }) -> LogEngine {
        LogEngine(makeReaders: {
            [ClaudeCodeReader(roots: chosen(.claudeCode).map { AgentFolders.roots(for: .claudeCode, chosen: $0) } ?? [claudeLogs]),
             CodexReader(roots: chosen(.codex).map { AgentFolders.roots(for: .codex, chosen: $0) }
                         ?? CodexReader.folders(environment: ["CODEX_HOME": codexHome.path], home: codexHome))]
        }, firstFolder: claudeLogs, databaseURL: databaseURL, prices: prices, timeZone: timeZone)
    }

    /// Tests: readers made again at every start, from a closure.
    convenience init(databaseURL: URL, timeZone: TimeZone = .autoupdatingCurrent,
                     makeReaders: @escaping @Sendable () -> [any AgentReader]) {
        self.init(makeReaders: makeReaders, firstFolder: URL(fileURLWithPath: "/"), databaseURL: databaseURL,
                  prices: .standard, timeZone: timeZone)
    }

    /// Claude Code's journals in one folder and Codex's in one home (its
    /// `sessions` and `archived_sessions`): the self-test and snapshots, when
    /// they read the fake Codex logs too (`APP_CODEX_HOME`).
    public convenience init(logsFolder: URL, codexHome: URL, databaseURL: URL,
                            prices: PriceTable = .standard, timeZone: TimeZone = .autoupdatingCurrent) {
        self.init(readers: [ClaudeCodeReader(roots: [logsFolder]),
                            CodexReader(roots: CodexReader.folders(environment: ["CODEX_HOME": codexHome.path], home: codexHome))],
                  databaseURL: databaseURL, prices: prices, timeZone: timeZone)
    }

    convenience init(readers: [any AgentReader], databaseURL: URL,
         prices: PriceTable = .standard, timeZone: TimeZone = .autoupdatingCurrent) {
        self.init(makeReaders: { readers }, firstFolder: readers.first?.roots.first ?? URL(fileURLWithPath: "/"),
                  databaseURL: databaseURL, prices: prices, timeZone: timeZone)
        currentReaders.withLock { $0 = readers }
    }

    private init(makeReaders: @escaping @Sendable () -> [any AgentReader], firstFolder: URL, databaseURL: URL,
                 prices: PriceTable, timeZone: TimeZone) {
        self.makeReaders = makeReaders
        currentReaders = Mutex([])
        logsFolder = firstFolder
        self.databaseURL = databaseURL
        let store = PriceStore(prices)
        priceStore = store
        self.timeZone = timeZone
        let rule: @Sendable (String, Int, Double) -> Bool = { model, length, seconds in
            store.table.isLongPrompt(model: model, promptLength: length, at: Date(timeIntervalSince1970: seconds))
        }
        let version: @Sendable () -> Int = { store.version }
        writer = Database(url: databaseURL, readOnly: false, longPrompt: rule, priceVersion: version)
        readerDB = Database(url: databaseURL, readOnly: true, longPrompt: rule, priceVersion: version)
    }

    /// The readers of the current run (empty before the first start of an engine made by `standard`).
    var readers: [any AgentReader] { currentReaders.withLock { $0 } }

    /// Bytes read for parsing since this engine was created.
    var bytesRead: Int { readers.reduce(0) { $0 + $1.bytesRead } }

    // MARK: Agents

    /// Every agent: those the engine reads, and those that only have a
    /// history in the database. Cut agents included.
    public func agents() async throws -> [AgentStatus] {
        // Before the first read has made its readers (a new database, the
        // first seconds): the same readers, made here, so no agent is missing.
        let current = self.readers
        let readers = current.isEmpty ? makeReaders() : current
        try await openWriter()
        let rows = try await writer.agentRows(known: readers.map(\.info.id))
        var out: [AgentStatus] = []
        for row in rows {
            let reader = readers.first { $0.info.id == row.id }
            let info = reader?.info ?? AgentInfo(id: row.id, name: row.id.rawValue, form: .growingLog, precision: .exact, readerVersion: 0)
            out.append(AgentStatus(info: info, enabled: row.enabled, folders: reader?.roots.map(\.path) ?? [],
                                   responses: row.responses, unrecognizedLines: row.unrecognized,
                                   lastUnrecognized: row.lastUnrecognized.map(Date.init(timeIntervalSince1970:)),
                                   sessions: row.sessions, incompleteSessions: row.incompleteSessions,
                                   lastJournalChange: row.lastJournalChange.map(Date.init(timeIntervalSince1970:))))
        }
        return out
    }

    /// The agents with at least one journal on the Mac, without the
    /// database: the problem report must say them when it cannot be opened.
    public func agentsWithLogs() -> Set<AgentID> {
        let current = self.readers
        return Set((current.isEmpty ? makeReaders() : current).filter { !$0.discover().isEmpty }.map(\.info.id))
    }

    /// What is on this Mac for each agent Token Meter can read, without the
    /// database (P-020, the first launch): the folders it looks in, and the
    /// sessions found there. Lists files only, opens none; asking the shell
    /// for the folders may take a moment.
    public func survey() -> [AgentFound] {
        let current = self.readers
        return (current.isEmpty ? makeReaders() : current).map { reader in
            AgentFound(id: reader.info.id, name: reader.info.name, folders: reader.roots.map(\.path),
                       sessions: Set(reader.discover().map(\.session)).count)
        }
    }

    /// The agents whose logs changed form, with the day their figures are
    /// probably too low since (P-017, `FormatWatch`). Cut agents never show.
    public func formatAlerts() async throws -> [FormatAlert] {
        await settled()
        guard try await readerDB.open() else { return [] }
        let unrecognized = try await readerDB.unrecognizedSlots()
        let responses = try await readerDB.responseSlots(agents: Set(unrecognized.map(\.agent)))
        let sessions = try await readerDB.sessionsOfAgentsWithIncomplete()
        let cut = try await readerDB.disabledAgents()
        return FormatWatch.alerts(unrecognized: unrecognized, responses: responses, sessions: sessions, cut: cut, timeZone: timeZone)
    }

    /// Cuts an agent or brings it back. Cut: its responses leave every total
    /// at once, its folders are no longer read, nothing is deleted. Back:
    /// its history counts again, and what its files gained meanwhile is read
    /// before this returns (when the engine runs). Sends `.updated`.
    public func setAgent(_ id: AgentID, enabled: Bool) async throws {
        try await openWriter()
        // The file first: it outlives the database (an erase, a restore).
        var cut: Set<AgentID>
        if let kept = CutAgents.read(databaseURL) { cut = kept } else { cut = try await writer.disabledAgents() }
        if enabled { cut.remove(id) } else { cut.insert(id) }
        try CutAgents.write(cut, databaseURL)
        try await writer.setAgent(id, enabled: enabled)
        if control.withLock({ $0.running }) {
            await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                pending.request(waiter, announce: true)
            }
        }
    }

    // MARK: Prices (P-014)

    /// Uses another price table from now on (a refresh, a correction): every
    /// total is computed again with it, the past included, each response at
    /// the price of its own day. When the engine runs, it says `.updated`.
    public func setPrices(_ table: PriceTable) async {
        priceStore.replace(table)
        if control.withLock({ $0.running }) {
            await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                pending.request(waiter, announce: true)
            }
        }
    }

    /// The price table in use.
    public var priceTable: PriceTable { priceStore.table }

    // MARK: UsageEngine

    /// Starts the first read, or the catch-up read of a later launch, then
    /// watches the folder. Calling it again restarts the engine (a retry
    /// after `.noLogs`); the previous stream ends.
    public func start() -> AsyncStream<EngineEvent> {
        let (stream, events) = AsyncStream.makeStream(of: EngineEvent.self)
        let (previous, generation) = control.withLock { c -> (Task<Void, Never>?, Int) in
            c.generation += 1
            return (c.task, c.generation)
        }
        let task = Task { [self] in
            previous?.cancel()
            await previous?.value
            // Fresh wake-ups for this run; a request made to the old one meanwhile is answered.
            let wakes = Pending()
            let old = pendingBox.withLock { box -> Pending in
                let old = box
                box = wakes
                return old
            }
            old.close()
            await run(events, pending: wakes)
            control.withLock { if $0.generation == generation { $0.running = false } }
            wakes.close()
            events.finish()
        }
        control.withLock { $0.task = task; $0.running = true }
        events.onTermination = { _ in task.cancel() }
        return stream
    }

    /// Stops watching and reading.
    public func stop() {
        control.withLock { $0.task }?.cancel()
    }

    /// Stops watching and reading, and waits for the run to end.
    private func stopRun() async {
        let task = control.withLock { c -> Task<Void, Never>? in
            c.running = false
            return c.task
        }
        task?.cancel()
        await task?.value
    }

    /// Stops, waits for the run to end, and closes both connections: the
    /// database is then whole in its one file (a restore, a test).
    public func close() async {
        let task = control.withLock { $0.task }
        task?.cancel()
        await task?.value
        try? await exclusive { [self] in
            ready.withLock { $0 = false }
            await writer.close()
            await readerDB.close()
        }
    }

    /// Runs a catch-up read of every journal now and returns when it is over.
    /// Does nothing when the engine is not running. The watcher does the same
    /// by itself within a second; this is for tests and a manual refresh.
    public func refresh() async {
        guard control.withLock({ $0.running }) else { return }
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            pending.request(waiter)
        }
    }

    public func dailyUsage() async throws -> [DayKey: DayUsage] {
        await settled()
        guard try await readerDB.open() else { return [:] }
        let groups = try await readerDB.usageGroups()
        return Self.days(from: groups, prices: prices, timeZone: timeZone)
    }

    public func usageSnapshot() async throws -> UsageSnapshot {
        await settled()
        guard try await readerDB.open() else { return .empty }
        let (groups, spans) = try await readerDB.projectGroups()
        return Self.snapshot(from: groups, spans: spans, prices: prices, timeZone: timeZone)
    }

    public func totals(since: Date) async throws -> Totals {
        try await totalsByAgent(since: since).values.reduce(into: Totals()) { $0.add($1) }
    }

    public func dailyUsageByAgent() async throws -> [AgentID: [DayKey: DayUsage]] {
        await settled()
        guard try await readerDB.open() else { return [:] }
        let groups = try await readerDB.usageGroups()
        return Self.daysByAgent(from: groups, prices: prices, timeZone: timeZone)
    }

    public func totalsByAgent(since: Date) async throws -> [AgentID: Totals] {
        await settled()
        guard try await readerDB.open() else { return [:] }
        var result: [AgentID: Totals] = [:]
        for g in try await readerDB.groups(since: since.timeIntervalSince1970) {
            var totals = result[g.agent] ?? Totals()
            totals.responses += g.responses
            totals.tokens = totals.tokens + g.tokens
            if let cost = prices.cost(g.tokens, model: g.model, mode: g.mode, inferenceGeo: g.geo, longPrompt: g.longPrompt, at: g.date) {
                totals.cost += cost
            } else {
                totals.unknownPriceResponses += g.responses
            }
            result[g.agent] = totals
        }
        return result
    }

    public func origin(of scope: AmountScope) async throws -> AmountOrigin {
        await settled()
        guard try await readerDB.open() else { return AmountOrigin() }
        do {
            return try await readerDB.origin(of: scope, prices: prices, timeZone: timeZone)
        } catch {
            note(error, .explaining)
            throw error
        }
    }

    /// Prices every group, then sums by day, project and model (dated ids
    /// folded into their model, `ModelName.key`).
    static func snapshot(from groups: [ProjectGroup], spans: [SessionSpanRow],
                         prices: PriceTable, timeZone: TimeZone) -> UsageSnapshot {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        struct Key: Hashable { var day: DayKey; var project: String?; var model: String; var agent: AgentID }
        var rows: [Key: UsageRow] = [:]
        var dayOfSlot: [Int: DayKey] = [:]
        var modelKey: [String: String] = [:]
        struct HourKey: Hashable { var day: DayKey; var hour: Int; var agent: AgentID }
        var hours: [HourKey: HourRow] = [:]
        var hourOfSlot: [Int: Int] = [:]
        for item in groups {
            let g = item.group
            let day: DayKey
            if let known = dayOfSlot[g.slot] { day = known } else {
                day = DayKey(Date(timeIntervalSince1970: Double(g.slot) * Database.slotSeconds), calendar: calendar)
                dayOfSlot[g.slot] = day
            }
            let model: String
            if let known = modelKey[g.model] { model = known } else {
                model = ModelName.key(g.model)
                modelKey[g.model] = model
            }
            let key = Key(day: day, project: item.project, model: model, agent: g.agent)
            var row = rows[key] ?? UsageRow(day: day, project: item.project, model: model, responses: 0,
                                            tokens: TokenCounts(), cost: 0, unknownPriceResponses: 0, agent: g.agent)
            let cost = prices.cost(g.tokens, model: g.model, mode: g.mode, inferenceGeo: g.geo, longPrompt: g.longPrompt, at: g.date)
            row.responses += g.responses
            row.tokens = row.tokens + g.tokens
            if let cost {
                row.cost += cost
            } else {
                row.unknownPriceResponses += g.responses
            }
            rows[key] = row
            // A slot never straddles an hour of any real time zone: its start says the hour.
            let hour: Int
            if let known = hourOfSlot[g.slot] { hour = known } else {
                hour = calendar.component(.hour, from: Date(timeIntervalSince1970: Double(g.slot) * Database.slotSeconds))
                hourOfSlot[g.slot] = hour
            }
            let hourKey = HourKey(day: day, hour: hour, agent: g.agent)
            var sums = hours[hourKey] ?? HourRow(day: day, hour: hour, totals: Totals(),
                                                 first: Date(timeIntervalSince1970: item.first),
                                                 last: Date(timeIntervalSince1970: item.last), agent: g.agent)
            sums.totals.responses += g.responses
            sums.totals.tokens = sums.totals.tokens + g.tokens
            if let cost {
                sums.totals.cost += cost
            } else {
                sums.totals.unknownPriceResponses += g.responses
            }
            sums.first = min(sums.first, Date(timeIntervalSince1970: item.first))
            sums.last = max(sums.last, Date(timeIntervalSince1970: item.last))
            hours[hourKey] = sums
        }
        let sessions = spans.map { span in
            let first = Date(timeIntervalSince1970: span.first), last = Date(timeIntervalSince1970: span.last)
            return SessionSpan(project: span.project, first: first, last: last,
                               firstDay: DayKey(first, calendar: calendar), lastDay: DayKey(last, calendar: calendar), agent: span.agent)
        }
        return UsageSnapshot(rows: Array(rows.values), sessions: sessions, hours: Array(hours.values))
    }

    /// Raw token sums over everything stored, for checks.
    func rawTotals() async throws -> (responses: Int, tokens: TokenCounts) {
        await settled()
        guard try await readerDB.open() else { return (0, TokenCounts()) }
        let groups = try await readerDB.usageGroups()
        return (groups.reduce(0) { $0 + $1.responses }, groups.reduce(TokenCounts()) { $0 + $1.tokens })
    }

    static func days(from groups: [UsageGroup], prices: PriceTable, timeZone: TimeZone) -> [DayKey: DayUsage] {
        var result: [DayKey: DayUsage] = [:]
        for byDay in daysByAgent(from: groups, prices: prices, timeZone: timeZone).values {
            result.merge(byDay) { $0.adding($1) }
        }
        return result
    }

    /// Totals per agent and day: what `days` sums.
    static func daysByAgent(from groups: [UsageGroup], prices: PriceTable, timeZone: TimeZone) -> [AgentID: [DayKey: DayUsage]] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var result: [AgentID: [DayKey: DayUsage]] = [:]
        var dayOfSlot: [Int: DayKey] = [:]
        for g in groups {
            let day: DayKey
            if let known = dayOfSlot[g.slot] { day = known } else {
                day = DayKey(Date(timeIntervalSince1970: Double(g.slot) * Database.slotSeconds), calendar: calendar)
                dayOfSlot[g.slot] = day
            }
            var usage = result[g.agent]?[day] ?? DayUsage()
            usage.responses += g.responses
            usage.tokens += g.tokens.total
            if let cost = prices.cost(g.tokens, model: g.model, mode: g.mode, inferenceGeo: g.geo, longPrompt: g.longPrompt, at: g.date) {
                usage.cost += cost
            } else {
                usage.unknownPriceResponses += g.responses
            }
            result[g.agent, default: [:]][day] = usage
        }
        return result
    }

    // MARK: Keeping the history (P-015, P-016)

    /// Tests: another clock.
    func setClock(_ now: @escaping @Sendable () -> Date) { clock.withLock { $0 = now } }
    private var now: Date { clock.withLock { $0 }() }

    /// The copies in the `Backups` folder next to the database, daily ones newest first.
    public func backups() -> [BackupFile] { Backups(database: databaseURL).all() }

    /// The copies with the responses each holds, nil for one that cannot be
    /// used (damaged, unknown format). Opens every copy: call it off the main thread.
    public func backupDetails() -> [(file: BackupFile, responses: Int?)] {
        backups().map { ($0, Backups.healthyResponses($0.url).map(Int.init)) }
    }

    /// Today's backup, made now unless it exists; the seven newest daily
    /// copies are kept. The copy is made through its own read-only
    /// connection: reading and writing go on meanwhile.
    @discardableResult
    public func backUpToday() async throws -> URL? {
        try await backUp(again: false)
    }

    private func backUp(again: Bool) async throws -> URL? {
        try await openWriter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = DayKey(now, calendar: calendar)
        let outcome = try Backups(database: databaseURL).makeDaily(day: day, again: again)
        switch outcome {
        case .made(let url):
            lastBackupDay.withLock { $0 = day }
            return url
        case .already:
            lastBackupDay.withLock { $0 = day }
            return Backups(database: databaseURL).dailyURL(day)
        case .skippedSmaller:
            // Not tried again after every pass today: the check of the last copy costs.
            lastBackupDay.withLock { $0 = day }
            return nil
        }
    }

    /// Once a day, after a pass: never stops the reading when it fails.
    private func backUpIfDue() async {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = DayKey(now, calendar: calendar)
        guard lastBackupDay.withLock({ $0 }) != day else { return }
        do { _ = try await backUpToday() } catch { note(error, .backingUp) }
    }

    /// What the app should tell the person after a damaged database was
    /// replaced, until `dismissRepairNotice`.
    public func repairNotice() async -> RepairNotice? {
        guard (try? await openWriter()) != nil else { return nil }
        return RepairNotice.from(json: try? await writer.meta(RepairNotice.metaKey))
    }

    /// The files an erase cut short still could not delete (each opening
    /// tries again); empty when no erase waits.
    public func unfinishedErase() -> [String] { Erase.leftOver(databaseURL) ?? [] }

    public func dismissRepairNotice() async {
        guard (try? await openWriter()) != nil else { return }
        try? await writer.setMeta(RepairNotice.metaKey, nil)
    }

    /// Imports Compteur's history (P-016): its database is opened read-only
    /// and copied, and the copy's responses are added, each once. Importing
    /// again adds nothing. Today's backup is made again, so it holds the
    /// imported days. The engine, when it runs, says `.updated`.
    @discardableResult
    public func importCompteur(from source: URL = CompteurImport.defaultSource) async throws -> CompteurImportResult {
        try TestSafety.check(databaseURL)
        try await openWriter()
        let result = try await importCopy(of: source)
        if result.added > 0 { _ = try? await backUp(again: true) }
        if control.withLock({ $0.running }) {
            await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                pending.request(waiter, announce: true)
            }
        }
        return result
    }

    private func importCopy(of source: URL) async throws -> CompteurImportResult {
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent("tokenmeter-import-\(UUID().uuidString).sqlite")
        defer { for suffix in ["", "-journal", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: copy.path + suffix) } }
        try CompteurImport.copySource(source, to: copy)
        return try await writer.importCompteur(copy: copy, source: source.path, at: now)
    }

    /// Every import recorded in the database, the newest first.
    public func imports() async throws -> [ImportRecord] {
        try await openWriter()
        return try await writer.imports()
    }

    // MARK: Réglages > Données (ticket 07)

    /// « Sauvegarder maintenant »: today's copy made again with what the
    /// database holds now. nil when the database holds far fewer responses
    /// than the newest copy (the copies are kept, nothing is replaced).
    @discardableResult
    public func backUpNow() async throws -> URL? {
        try TestSafety.check(databaseURL)
        return try await backUp(again: true)
    }

    /// Puts a backup in place of the database. The database of the moment
    /// is copied first (`…-before-restore.sqlite`, in the backups): restoring
    /// that copy undoes the restore. The engine stops; `start()` reads the
    /// logs again from the restored day on. Today's copy is made again from
    /// the restored database. A cut at any moment leaves a whole database.
    @discardableResult
    public func restore(from backup: URL) async throws -> URL {
        try TestSafety.check(databaseURL)
        guard Backups.healthyResponses(backup) != nil else { throw DataControlError.unusableBackup }
        // An erase not finished would delete the restored database at the next opening.
        if let left = Erase.leftOver(databaseURL) { throw DataControlError.eraseIncomplete(left) }
        await stopRun()
        let backups = Backups(database: databaseURL)
        let keep = backups.beforeRestoreURL(at: now)
        let database = databaseURL
        let day = DayKey(now, calendar: { var c = Calendar(identifier: .gregorian); c.timeZone = timeZone; return c }())
        try await exclusive { [self] in
            ready.withLock { $0 = false }
            let fm = FileManager.default
            let restoring = Repair.restoringURL(database)
            try? fm.removeItem(at: restoring)
            // The chosen copy first: it may be the one about to be replaced (undoing a restore).
            try fm.copyItem(at: backup, to: restoring)
            var keptAside = false
            do {
                if fm.fileExists(atPath: database.path) { try backups.copy(to: keep) }
            } catch {
                // A database that could not be copied but holds something (a full
                // disk, a newer format…): nothing changes, the restore stops. Only a
                // database SQLite cannot read, or one with nothing in it, is kept
                // aside as it is, like a repair.
                func stop() -> DataControlError {
                    try? fm.removeItem(at: restoring)
                    ready.withLock { $0 = true }
                    return .cannotKeepCurrent
                }
                guard Backups.isUnreadableOrEmpty(database) else { throw stop() }
                let aside = database.path + ".damaged"
                do {
                    for suffix in ["", "-wal", "-shm"] { try? fm.removeItem(atPath: aside + suffix) }
                    for suffix in ["", "-wal", "-shm"] where fm.fileExists(atPath: database.path + suffix) {
                        try fm.moveItem(atPath: database.path + suffix, toPath: aside + suffix)
                    }
                } catch {
                    throw stop()
                }
                keptAside = true
            }
            await writer.close()
            await readerDB.close()
            // Closed: the log is in the file. What is left of it belongs to the database being replaced.
            for suffix in ["-wal", "-shm", "-journal"] { try? fm.removeItem(atPath: database.path + suffix) }
            try Backups.moveInPlace(restoring.path, database.path)
            // A question asked meanwhile may have opened the old file again.
            await readerDB.close()
            // Today's copy is the restored database: the copies of tomorrow compare with it.
            // Not when the old database was unreadable: today's copy may be its last good state.
            if !keptAside { _ = try? backups.copy(to: backups.dailyURL(day)) }
            backups.pruneBeforeRestore(keeping: keep)
            // Opened again at once, the agents cut since this copy was made
            // cut again: no page reads it before.
            if (try? await openWriterNow()) != nil { ready.withLock { $0 = true } }
        }
        lastBackupDay.withLock { $0 = day }
        return keep
    }

    /// What « Tout effacer » would lose for good: the responses no journal
    /// on this Mac gives any more (the agents deleted them, or they came
    /// from an import), and their days.
    public func erasePreview() async throws -> ErasePreview {
        try await openWriter()
        let present = try await writer.presentJournals()
        let fm = FileManager.default
        let onDisk = Set(present.filter { fm.fileExists(atPath: $0.path) }.map(\.id))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var lostDays = Set<DayKey>()
        var lost = 0, total = 0
        var dayOfSlot: [Int: DayKey] = [:]
        for source in try await writer.responseSources() {
            total += 1
            guard !source.journals.contains(where: onDisk.contains) else { continue }
            lost += 1
            let day = dayOfSlot[source.slot] ?? DayKey(Date(timeIntervalSince1970: Double(source.slot) * Database.slotSeconds), calendar: calendar)
            dayOfSlot[source.slot] = day
            lostDays.insert(day)
        }
        return ErasePreview(lostDays: lostDays.count, lostResponses: lost, responses: total, backups: backups().count)
    }

    /// « Tout effacer »: deletes the database, its backups, its repair files
    /// and `alsoFiles` (the prices), and nothing else: no agent's log is
    /// ever touched. The engine stops; `start()` then reads the logs left on
    /// the Mac like a first launch. A crash in the middle is finished at the
    /// next opening (`Erase`).
    public func eraseEverything(alsoFiles extra: [URL] = []) async throws {
        try TestSafety.check(databaseURL)
        await stopRun()
        let database = databaseURL
        try await exclusive { [self] in
            ready.withLock { $0 = false }
            await writer.close()
            await readerDB.close()
            do {
                try Erase.begin(database, alsoFiles: extra)
            } catch {
                // Nothing was deleted: the database opens again as it was.
                throw DataControlError.eraseNotStarted
            }
            let left = Erase.finishInterrupted(database) ?? []
            // A question asked meanwhile may have opened the old file again.
            await readerDB.close()
            if !left.isEmpty { throw DataControlError.eraseIncomplete(left) }
        }
        lastBackupDay.withLock { $0 = nil }
    }

    private static func isDamage(_ error: Error) -> Bool {
        guard let e = error as? DatabaseError else { return false }
        return e.code == 11 || e.code == 26 // SQLITE_CORRUPT, SQLITE_NOTADB
    }

    /// Replaces the damaged database by the newest healthy backup (or a new
    /// one when there is none) and opens it; the next pass completes it
    /// from the logs. Called inside the gate.
    private func repair() async throws {
        await writer.close()
        await readerDB.close()
        try Repair.replace(databaseURL, now: now)
        problemHandler.withLock { $0 }?(Problem(at: Date(), doing: .repairingDatabase, detail: ""))
        try await writer.open()
        try await keepPendingNotice()
        // The copy put back may read an agent the person cut since.
        try await applyCutAgents()
        // A page that opened the old file meanwhile reads the new one from now on.
        await readerDB.close()
    }

    /// A damaged database found by a pass: repaired through the gate, so
    /// nothing reads or writes the file while it is replaced.
    private func repairNow() async throws {
        try await exclusive { [self] in
            ready.withLock { $0 = false }
            try await repair()
            ready.withLock { $0 = true }
        }
    }

    /// The notice of a database rebuilt without a backup waits in a file
    /// next to it until the new database holds it: a cut in between loses nothing.
    private func keepPendingNotice() async throws {
        let file = Repair.pendingNoticeURL(databaseURL)
        guard let data = FileManager.default.contents(atPath: file.path) else { return }
        try await writer.setMeta(RepairNotice.metaKey, String(decoding: data, as: UTF8.self))
        try? FileManager.default.removeItem(at: file)
    }

    /// Runs `work` after every opening or repair before it, never two at once.
    private func exclusive(_ work: @escaping @Sendable () async throws -> Void) async throws {
        let task = gate.withLock { previous -> Task<Void, Error> in
            let before = previous
            let next = Task { _ = try? await before?.value; try await work() }
            previous = next
            return next
        }
        try await task.value
    }

    /// Waits for an opening or repair under way, if any.
    private func settled() async {
        let task = gate.withLock { $0 }
        _ = try? await task?.value
    }

    // MARK: The run

    private static let initialReadKey = "initial_read_complete"

    private func run(_ events: AsyncStream<EngineEvent>.Continuation, pending: Pending) async {
        let readers = makeReaders()
        currentReaders.withLock { $0 = readers }
        // An erase cut short is finished at once, logs or not: the pages
        // must not go on showing what was erased.
        if Erase.leftOver(databaseURL) != nil { _ = try? await openWriter() }
        // Watch before the first look, so nothing written meanwhile is missed.
        // Every folder of every reader, cut or not: a pass skips the cut ones.
        let watcher = LogWatcher(roots: readers.flatMap(\.roots))
        let forward = Task { [pending] in
            guard let watcher else { return }
            for await _ in watcher.wake { pending.wake() }
        }
        defer {
            watcher?.stop()
            forward.cancel()
        }
        let everything = readers.flatMap { $0.discover() }
        // No journal at all: said once, then the folders stay watched, so the
        // first one written shows without a new launch (P-020).
        var waitsForFirstLog = everything.isEmpty
        if waitsForFirstLog {
            // The folder named on the empty screen: Claude Code's usual one.
            let shown = readers.first(where: { $0.info.id == .claudeCode })?.roots.last ?? logsFolder
            events.yield(.noLogs(folder: shown.path))
        }
        do {
            try await openWriter()
            _ = try await writer.agentRows(known: readers.map(\.info.id))
        } catch {
            // No usable database: nothing can be kept. Not a journal problem.
            note(error, .openingDatabase)
            if !waitsForFirstLog { events.yield(.finished(sessions: Set(everything.map { Self.group($0) }).count, unreadable: [])) }
            return
        }
        let found = ((try? await enabled(readers)) ?? readers).flatMap { $0.discover() }
        let sessionCount = Set(found.map { Self.group($0) }).count
        // A pass that fails to write is rolled back, and tried again at the
        // next event or catch-up, with a look at every journal.
        var needsRetry = false
        // After a repair, one read at once to complete the copy put in place.
        // Damaged again before any read succeeds: no more waking by itself,
        // the next change of a file tries again (never a loop).
        var wokeAfterRepair = false
        var initialFlagSet = (try? await writer.meta(Self.initialReadKey)) == "1"
        let showProgress = !initialFlagSet
        var sessions = sessionCount
        var unreadable: [String] = []
        if !waitsForFirstLog {
            do {
                let first = try await pass(readers, changes: nil, progress: showProgress ? events : nil)
                sessions = first.sessions
                unreadable = first.unreadable
                if !initialFlagSet { try await writer.setMeta(Self.initialReadKey, "1"); initialFlagSet = true }
            } catch {
                if Task.isCancelled { return }
                note(error, .readingLogs)
                if Self.isDamage(error) {
                    // The copy put in place is completed at once, then shown.
                    try? await repairNow()
                    pending.wake()
                    wokeAfterRepair = true
                }
                needsRetry = true
            }
            events.yield(.finished(sessions: sessions, unreadable: unreadable))
            await backUpIfDue()
        }
        // Watching: the stream of wake-ups ends when the task is cancelled.
        for await _ in pending.stream {
            if Task.isCancelled { break }
            let batch = pending.take()
            var changes = watcher?.take() ?? WatchedChanges()
            if batch.everything || needsRetry { changes.everything = true }
            var changed = false
            if !changes.isEmpty {
                do {
                    let outcome = try await pass(readers, changes: changes.everything ? nil : changes, progress: nil)
                    needsRetry = false
                    wokeAfterRepair = false
                    // Logs of a cut agent are logs too: this Mac is no longer without any.
                    let arrived = !waitsForFirstLog || outcome.sessions > 0 || readers.contains { !$0.discover().isEmpty }
                    if !initialFlagSet, arrived { try await writer.setMeta(Self.initialReadKey, "1"); initialFlagSet = true }
                    changed = outcome.changed
                    // The first journal of this Mac: a read is over, whatever it holds.
                    if waitsForFirstLog, arrived {
                        waitsForFirstLog = false
                        events.yield(.finished(sessions: outcome.sessions, unreadable: outcome.unreadable))
                    }
                } catch {
                    // Stopped in the middle (a restart, a restore, an erase): who waits is answered.
                    if Task.isCancelled { batch.resume(); break }
                    note(error, .readingLogs)
                    if Self.isDamage(error) {
                        try? await repairNow()
                        if !wokeAfterRepair {
                            pending.wake()
                            wokeAfterRepair = true
                        }
                    }
                    needsRetry = true
                }
                if !waitsForFirstLog { await backUpIfDue() }
            }
            if changed || batch.announce { events.yield(.updated) }
            batch.resume()
        }
    }

    /// The readers of the agents that are not cut.
    private func enabled(_ readers: [any AgentReader]) async throws -> [any AgentReader] {
        let cut = try await writer.disabledAgents()
        return readers.filter { !cut.contains($0.info.id) }
    }

    /// The files of one session are read and written together.
    private static func group(_ file: SourceFile) -> String { file.agent.rawValue + "\u{1F}" + file.session }

    /// Opens the database, once. A replacement cut in the middle is
    /// finished first. A damaged database (SQLite cannot open it, or its own
    /// check finds a fault) is replaced by the newest healthy backup, which
    /// the next pass completes from the logs, and the app says so
    /// (`repairNotice`). A database of the first format is imported.
    private func openWriter() async throws {
        if ready.withLock({ $0 }) { return }
        try await exclusive { [self] in
            if ready.withLock({ $0 }) { return }
            try await openWriterNow()
            ready.withLock { $0 = true }
        }
    }

    private func openWriterNow() async throws {
        // A test never opens a database outside a temporary folder (the person's real one above all).
        try TestSafety.check(databaseURL)
        // « Tout effacer » cut by a crash is finished before anything is written;
        // a question asked before may have opened the old file to read it.
        if let left = Erase.finishInterrupted(databaseURL) {
            await readerDB.close()
            if !left.isEmpty { throw DataControlError.eraseIncomplete(left) }
        }
        Repair.finishInterrupted(databaseURL)
        Backups(database: databaseURL).sweepPartials()
        // Emptied, gone, or with a header no format writes, while a healthy
        // copy waits: SQLite would take it for a new database and the
        // history would be lost in silence.
        var damaged = Repair.looksLost(databaseURL)
        if !damaged {
            do {
                try await writer.open()
                damaged = try !(await writer.quickCheck())
            } catch {
                guard Self.isDamage(error) else { throw error }
                damaged = true
            }
        }
        if damaged {
            try await repair()
        } else {
            try await keepPendingNotice()
        }
        try await applyCutAgents()
        // Never in the way of the reading: a first-format file that cannot be
        // imported stays where it is, and is tried again at the next launch.
        if let aside = await writer.setAsideFirstFormatURL ?? existingFirstFormat(),
           (try? await writer.wasImported(source: aside.path)) == false {
            _ = try? await importCopy(of: aside)
        }
    }

    /// The agents cut stay cut whatever database is open: a new one after
    /// « Tout effacer », an old copy after a restore. The file beside the
    /// database decides; without it (an older app), the database writes it.
    private func applyCutAgents() async throws {
        let inBase = try await writer.disabledAgents()
        guard let cut = CutAgents.read(databaseURL) else {
            if !inBase.isEmpty { try? CutAgents.write(inBase, databaseURL) }
            return
        }
        for id in cut.subtracting(inBase) { try await writer.setAgent(id, enabled: false) }
        for id in inBase.subtracting(cut) { try await writer.setAgent(id, enabled: true) }
    }

    /// A first-format database set aside by an earlier launch that stopped before importing it.
    private func existingFirstFormat() -> URL? {
        let aside = URL(fileURLWithPath: databaseURL.path + ".format1")
        return FileManager.default.fileExists(atPath: aside.path) ? aside : nil
    }

    // MARK: One pass

    struct PassOutcome {
        var changed = false
        var sessions = 0
        var unreadable: [String] = []
    }

    private struct SessionOutcome: Sendable {
        var writes: [JournalWrite] = []
        var unreadable: [String] = []
    }

    /// Reads one file. A file an older version of its reader read is read
    /// again whole, from its first byte and with a fresh memory, and what
    /// that older read gave makes way for it (`replace`), in the same
    /// transaction as the new read: a cut leaves either the old read or the
    /// new one, never half of each. Responses imported from Compteur, and
    /// those only a file gone from the disk still gives, stay (ticket 09).
    static func read(_ file: SourceFile, with reader: any AgentReader, state: JournalState?) throws -> JournalWrite {
        guard let state, state.readerVersion < reader.info.readerVersion else { return try reader.read(file, state: state) }
        var write = try reader.read(file, state: nil)
        write.replace = true
        write.setsProject = !file.isSubagent
        return write
    }

    /// Reads what is new. `changes` nil: look at every file. Otherwise only
    /// the files the watcher named. `progress`: send `.reading`. Cut agents
    /// are skipped, and their files are never marked absent.
    private func pass(_ all: [any AgentReader], changes: WatchedChanges?,
                      progress: AsyncStream<EngineEvent>.Continuation?) async throws -> PassOutcome {
        let readers = try await enabled(all)
        let active = Set(readers.map(\.info.id))
        let states = try await writer.journalStates()
        var refs: [SourceFile] = []
        var gone: [String] = []

        if let changes {
            for (root, paths) in changes.byRoot.sorted(by: { $0.key < $1.key }) {
                guard let reader = readers.first(where: { $0.roots.contains { $0.path == root } }) else { continue }
                let found = reader.discover(changes: paths, under: URL(fileURLWithPath: root, isDirectory: true))
                refs += found.files
                let seen = Set(found.files.map(\.path))
                for prefix in found.rescanned {
                    for (path, s) in states where !s.absent && path.hasPrefix(prefix) && !seen.contains(path) { gone.append(path) }
                }
                for path in found.missing where states[path].map({ !$0.absent }) == true { gone.append(path) }
            }
        } else {
            refs = readers.flatMap { $0.discover() }
            let seen = Set(refs.map(\.path))
            for (path, s) in states where !s.absent && active.contains(s.agent) && !seen.contains(path) { gone.append(path) }
        }

        // Which files need a look, grouped by session (main journal first).
        var bySession: [String: [SourceFile]] = [:]
        var allSessions = Set<String>()
        let versionOf = Dictionary(readers.map { ($0.info.id, $0.info.readerVersion) }, uniquingKeysWith: { a, _ in a })
        for ref in refs {
            allSessions.insert(Self.group(ref))
            if let s = states[ref.path], !s.absent, s.size == ref.size, s.mtime == ref.mtime,
               s.readerVersion >= versionOf[ref.agent, default: 0] { continue }
            bySession[Self.group(ref), default: []].append(ref)
        }
        let work = bySession.values
            .map { $0.sorted { ($0.isSubagent ? 1 : 0, $0.path) < ($1.isSubagent ? 1 : 0, $1.path) } }
            .sorted { ($0.first?.path ?? "") < ($1.first?.path ?? "") }
        let total = allSessions.count
        var done = total - work.count
        var outcome = PassOutcome()
        outcome.sessions = total
        progress?.yield(.reading(done: done, total: total))

        var byAgent: [AgentID: any AgentReader] = [:]
        for r in readers { byAgent[r.info.id] = r }
        let readerOf = byAgent
        let width = max(2, ProcessInfo.processInfo.activeProcessorCount)
        try await withThrowingTaskGroup(of: SessionOutcome.self) { group in
            var next = 0
            func launch() {
                guard next < work.count else { return }
                let files = work[next]
                next += 1
                group.addTask {
                    var result = SessionOutcome()
                    for ref in files {
                        if Task.isCancelled { break }
                        guard let reader = readerOf[ref.agent] else { continue }
                        do {
                            result.writes.append(try Self.read(ref, with: reader, state: states[ref.path]))
                        } catch {
                            result.unreadable.append(ref.path)
                        }
                    }
                    return result
                }
            }
            for _ in 0..<min(width, work.count) { launch() }
            while let result = try await group.next() {
                if !result.writes.isEmpty {
                    try await writer.apply(result.writes)
                    // Lines not understood alone change the banner of ticket 09: the pages hear of them too.
                    if result.writes.contains(where: { !$0.responses.isEmpty || $0.replace || !$0.unrecognized.isEmpty }) { outcome.changed = true }
                }
                outcome.unreadable += result.unreadable
                done += 1
                progress?.yield(.reading(done: done, total: total))
                try Task.checkCancellation()
                launch()
            }
        }
        try await writer.markAbsent(paths: gone)
        // A journal gone takes its lines not understood out of the banner.
        if !gone.isEmpty { outcome.changed = true }
        outcome.unreadable.sort()
        return outcome
    }
}

/// Requests for a catch-up read: a wake-up per batch, and the callers that
/// wait for the read to be over.
private final class Pending: Sendable {
    let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation
    private let state = Mutex(State())

    struct State {
        var everything = false
        /// Send `.updated` after this read even if it found nothing new (an agent was cut or brought back).
        var announce = false
        var waiters: [CheckedContinuation<Void, Never>] = []
        /// Closed with its run: a request is answered at once.
        var closed = false
    }

    /// What `take()` hands out: resume the waiters when the read is over.
    struct Batch: Sendable {
        var everything: Bool
        var announce: Bool
        var waiters: [CheckedContinuation<Void, Never>]
        func resume() { for w in waiters { w.resume() } }
    }

    init() {
        (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    }

    func wake() { continuation.yield() }

    func request(_ waiter: CheckedContinuation<Void, Never>, announce: Bool = false) {
        let closed = state.withLock { s -> Bool in
            if s.closed { return true }
            s.everything = true; s.announce = s.announce || announce; s.waiters.append(waiter)
            return false
        }
        if closed { waiter.resume() } else { continuation.yield() }
    }

    func take() -> Batch {
        state.withLock { s in
            defer { let closed = s.closed; s = State(); s.closed = closed }
            return Batch(everything: s.everything, announce: s.announce, waiters: s.waiters)
        }
    }

    /// The run is over: every waiter is answered, and so is every request made from now on.
    func close() {
        let waiters = state.withLock { s -> Batch in
            s.closed = true
            defer { s.waiters = []; s.everything = false; s.announce = false }
            return Batch(everything: s.everything, announce: s.announce, waiters: s.waiters)
        }
        waiters.resume()
        continuation.finish()
    }
}

/// The price table an engine uses, replaced in one go; `version` changes
/// with it so the database's cached totals are made again.
final class PriceStore: Sendable {
    private let state: Mutex<(table: PriceTable, version: Int)>
    init(_ table: PriceTable) { state = Mutex((table, 0)) }
    var table: PriceTable { state.withLock { $0.table } }
    var version: Int { state.withLock { $0.version } }
    func replace(_ table: PriceTable) { state.withLock { $0 = (table, $0.version + 1) } }
}
