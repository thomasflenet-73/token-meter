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
    private let pending = Pending()
    /// What time it is: the day of a backup, the date of a repair. Tests set it.
    private let clock = Mutex<@Sendable () -> Date>({ Date() })
    /// The day of the last daily backup this engine made, found, or refused.
    private let lastBackupDay = Mutex<DayKey?>(nil)
    /// The opening or repair under way: one at a time, everyone else waits
    /// for it (the run, the pages asking for totals, the banner).
    private let gate = Mutex<Task<Void, Error>?>(nil)
    /// The writer is open and checked: no need to go through the gate.
    private let ready = Mutex(false)

    struct Control {
        var task: Task<Void, Never>?
        var running = false
    }

    /// Claude Code's journals in one folder (tests, snapshots, the self-test).
    public convenience init(logsFolder: URL, databaseURL: URL,
                            prices: PriceTable = .standard, timeZone: TimeZone = .autoupdatingCurrent) {
        self.init(readers: [ClaudeCodeReader(roots: [logsFolder])], databaseURL: databaseURL, prices: prices, timeZone: timeZone)
    }

    /// Every agent Token Meter knows, in its usual folders and those the
    /// person's environment names (`CLAUDE_CONFIG_DIR`, `CODEX_HOME`). The
    /// folders are looked up when the engine starts.
    public static func standard(databaseURL: URL, prices: PriceTable = .standard,
                                timeZone: TimeZone = .autoupdatingCurrent) -> LogEngine {
        let home = URL.homeDirectory
        let first = home.appending(path: ".claude/projects", directoryHint: .isDirectory)
        return LogEngine(makeReaders: {
            let environment = ShellEnvironment.completed(ProcessInfo.processInfo.environment,
                                                         names: ["CLAUDE_CONFIG_DIR", "CODEX_HOME"])
            return [ClaudeCodeReader(roots: ClaudeCodeReader.folders(environment: environment, home: home)),
                    CodexReader(roots: CodexReader.folders(environment: environment, home: home))]
        }, firstFolder: first, databaseURL: databaseURL, prices: prices, timeZone: timeZone)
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
        let readers = self.readers
        try await openWriter()
        let rows = try await writer.agentRows(known: readers.map(\.info.id))
        var out: [AgentStatus] = []
        for row in rows {
            let reader = readers.first { $0.info.id == row.id }
            let info = reader?.info ?? AgentInfo(id: row.id, name: row.id.rawValue, form: .growingLog, precision: .exact, readerVersion: 0)
            out.append(AgentStatus(info: info, enabled: row.enabled, folders: reader?.roots.map(\.path) ?? [],
                                   responses: row.responses, unrecognizedLines: row.unrecognized,
                                   lastUnrecognized: row.lastUnrecognized.map(Date.init(timeIntervalSince1970:)),
                                   sessions: row.sessions, incompleteSessions: row.incompleteSessions))
        }
        return out
    }

    /// Cuts an agent or brings it back. Cut: its responses leave every total
    /// at once, its folders are no longer read, nothing is deleted. Back:
    /// its history counts again, and what its files gained meanwhile is read
    /// before this returns (when the engine runs). Sends `.updated`.
    public func setAgent(_ id: AgentID, enabled: Bool) async throws {
        try await openWriter()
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
        let previous = control.withLock { $0.task }
        let task = Task { [self] in
            previous?.cancel()
            await previous?.value
            await run(events)
            control.withLock { $0.running = false }
            pending.finishWaiters()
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
        await settled()
        guard try await readerDB.open() else { return Totals() }
        var totals = Totals()
        for g in try await readerDB.groups(since: since.timeIntervalSince1970) {
            totals.responses += g.responses
            totals.tokens = totals.tokens + g.tokens
            if let cost = prices.cost(g.tokens, model: g.model, mode: g.mode, inferenceGeo: g.geo, longPrompt: g.longPrompt, at: g.date) {
                totals.cost += cost
            } else {
                totals.unknownPriceResponses += g.responses
            }
        }
        return totals
    }

    /// Prices every group, then sums by day, project and model (dated ids
    /// folded into their model, `ModelName.key`).
    static func snapshot(from groups: [ProjectGroup], spans: [(project: String?, first: Double, last: Double)],
                         prices: PriceTable, timeZone: TimeZone) -> UsageSnapshot {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        struct Key: Hashable { var day: DayKey; var project: String?; var model: String }
        var rows: [Key: UsageRow] = [:]
        var dayOfSlot: [Int: DayKey] = [:]
        var modelKey: [String: String] = [:]
        struct HourKey: Hashable { var day: DayKey; var hour: Int }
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
            let key = Key(day: day, project: item.project, model: model)
            var row = rows[key] ?? UsageRow(day: day, project: item.project, model: model, responses: 0,
                                            tokens: TokenCounts(), cost: 0, unknownPriceResponses: 0)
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
            let hourKey = HourKey(day: day, hour: hour)
            var sums = hours[hourKey] ?? HourRow(day: day, hour: hour, totals: Totals(),
                                                 first: Date(timeIntervalSince1970: item.first),
                                                 last: Date(timeIntervalSince1970: item.last))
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
                               firstDay: DayKey(first, calendar: calendar), lastDay: DayKey(last, calendar: calendar))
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
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var result: [DayKey: DayUsage] = [:]
        var dayOfSlot: [Int: DayKey] = [:]
        for g in groups {
            let day: DayKey
            if let known = dayOfSlot[g.slot] { day = known } else {
                day = DayKey(Date(timeIntervalSince1970: Double(g.slot) * Database.slotSeconds), calendar: calendar)
                dayOfSlot[g.slot] = day
            }
            var usage = result[day] ?? DayUsage()
            usage.responses += g.responses
            usage.tokens += g.tokens.total
            if let cost = prices.cost(g.tokens, model: g.model, mode: g.mode, inferenceGeo: g.geo, longPrompt: g.longPrompt, at: g.date) {
                usage.cost += cost
            } else {
                usage.unknownPriceResponses += g.responses
            }
            result[day] = usage
        }
        return result
    }

    // MARK: Keeping the history (P-015, P-016)

    /// Tests: another clock.
    func setClock(_ now: @escaping @Sendable () -> Date) { clock.withLock { $0 = now } }
    private var now: Date { clock.withLock { $0 }() }

    /// The copies in the `Backups` folder next to the database, daily ones newest first.
    public func backups() -> [BackupFile] { Backups(database: databaseURL).all() }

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
        _ = try? await backUpToday()
    }

    /// What the app should tell the person after a damaged database was
    /// replaced, until `dismissRepairNotice`.
    public func repairNotice() async -> RepairNotice? {
        guard (try? await openWriter()) != nil else { return nil }
        return RepairNotice.from(json: try? await writer.meta(RepairNotice.metaKey))
    }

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
        try await writer.open()
        try await keepPendingNotice()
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

    private func run(_ events: AsyncStream<EngineEvent>.Continuation) async {
        let readers = makeReaders()
        currentReaders.withLock { $0 = readers }
        let everything = readers.flatMap { $0.discover() }
        guard !everything.isEmpty else {
            // The folder named on the empty screen: Claude Code's usual one.
            let shown = readers.first(where: { $0.info.id == .claudeCode })?.roots.last ?? logsFolder
            events.yield(.noLogs(folder: shown.path))
            return
        }
        do {
            try await openWriter()
            _ = try await writer.agentRows(known: readers.map(\.info.id))
        } catch {
            // No usable database: nothing can be kept. Not a journal problem.
            events.yield(.finished(sessions: Set(everything.map { Self.group($0) }).count, unreadable: []))
            return
        }
        let found = ((try? await enabled(readers)) ?? readers).flatMap { $0.discover() }
        let sessionCount = Set(found.map { Self.group($0) }).count
        // Watch before the first read, so nothing written meanwhile is missed.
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
        do {
            let first = try await pass(readers, changes: nil, progress: showProgress ? events : nil)
            sessions = first.sessions
            unreadable = first.unreadable
            if !initialFlagSet { try await writer.setMeta(Self.initialReadKey, "1"); initialFlagSet = true }
        } catch {
            if Task.isCancelled { return }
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
                    if !initialFlagSet { try await writer.setMeta(Self.initialReadKey, "1"); initialFlagSet = true }
                    changed = outcome.changed
                } catch {
                    if Task.isCancelled { break }
                    if Self.isDamage(error) {
                        try? await repairNow()
                        if !wokeAfterRepair {
                            pending.wake()
                            wokeAfterRepair = true
                        }
                    }
                    needsRetry = true
                }
                await backUpIfDue()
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
        // Never in the way of the reading: a first-format file that cannot be
        // imported stays where it is, and is tried again at the next launch.
        if let aside = await writer.setAsideFirstFormatURL ?? existingFirstFormat(),
           (try? await writer.wasImported(source: aside.path)) == false {
            _ = try? await importCopy(of: aside)
        }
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
        for ref in refs {
            allSessions.insert(Self.group(ref))
            if let s = states[ref.path], !s.absent, s.size == ref.size, s.mtime == ref.mtime { continue }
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
                            result.writes.append(try reader.read(ref, state: states[ref.path]))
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
                    if result.writes.contains(where: { !$0.responses.isEmpty || $0.replace }) { outcome.changed = true }
                }
                outcome.unreadable += result.unreadable
                done += 1
                progress?.yield(.reading(done: done, total: total))
                try Task.checkCancellation()
                launch()
            }
        }
        try await writer.markAbsent(paths: gone)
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
        state.withLock { $0.everything = true; $0.announce = $0.announce || announce; $0.waiters.append(waiter) }
        continuation.yield()
    }

    func take() -> Batch {
        state.withLock { s in
            defer { s = State() }
            return Batch(everything: s.everything, announce: s.announce, waiters: s.waiters)
        }
    }

    func finishWaiters() {
        take().resume()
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
