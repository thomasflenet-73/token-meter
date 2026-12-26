import Foundation
import Synchronization

/// The engine behind the window: reads Claude Code's journals into Token Meter's
/// own SQLite database, keeps watching them, and answers questions about
/// usage (S-003, S-007, S-008, S-009).
///
/// ```swift
/// let engine = LogEngine(logsFolder: logsURL, databaseURL: storeURL)
/// for await event in engine.start() { ... }   // .reading, .finished, .updated, .noLogs
/// let days = try await engine.dailyUsage()
/// ```
///
/// Journals are only ever opened for reading. A journal that grows is read
/// from where the last read stopped; one that shrinks or whose beginning
/// changed is read again whole and its responses replaced; one that
/// disappears keeps its responses. The cost is never stored: `dailyUsage()`
/// applies the `PriceTable` to raw token sums at call time.
public final class LogEngine: UsageEngine, Sendable {
    public let logsFolder: URL
    public let databaseURL: URL
    let prices: PriceTable
    let timeZone: TimeZone
    let reader: LogReader
    /// Every reader of the engine: this Mac's Claude Code logs for now.
    let readers: [LogReader]
    /// The one connection that writes (used only by its actor).
    let writer: Database
    /// A second, read-only connection, so totals never wait for a write.
    let readerDB: Database
    private let control = Mutex(Control())
    private let pending = Pending()

    struct Control {
        var task: Task<Void, Never>?
        var running = false
    }

    public init(logsFolder: URL, databaseURL: URL,
                prices: PriceTable = .standard, timeZone: TimeZone = .autoupdatingCurrent) {
        self.logsFolder = logsFolder
        self.databaseURL = databaseURL
        self.prices = prices
        self.timeZone = timeZone
        reader = LogReader(root: logsFolder)
        readers = [reader]
        writer = Database(url: databaseURL, readOnly: false)
        readerDB = Database(url: databaseURL, readOnly: true)
    }

    /// Journal bytes read for parsing since this engine was created.
    var bytesRead: Int { readers.reduce(0) { $0 + $1.bytesRead.total } }

    /// Every journal of every source.
    private func discoverAll() -> [JournalRef] { readers.flatMap { $0.discover() } }

    /// The reader of a path (or project folder) of the database.
    private func reader(for path: String) -> LogReader { Self.reader(for: path, in: readers) }

    static func reader(for path: String, in readers: [LogReader]) -> LogReader {
        readers.dropFirst().first { $0.owns(path) } ?? readers[0]
    }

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
        guard try await readerDB.open() else { return [:] }
        let groups = try await readerDB.usageGroups()
        return Self.days(from: groups, prices: prices, timeZone: timeZone)
    }

    public func usageSnapshot() async throws -> UsageSnapshot {
        guard try await readerDB.open() else { return .empty }
        let (groups, spans) = try await readerDB.projectGroups()
        return Self.snapshot(from: groups, spans: spans, prices: prices, timeZone: timeZone)
    }

    public func totals(since: Date) async throws -> Totals {
        guard try await readerDB.open() else { return Totals() }
        var totals = Totals()
        for g in try await readerDB.groups(since: since.timeIntervalSince1970) {
            totals.responses += g.responses
            totals.tokens = totals.tokens + g.tokens
            if let cost = prices.cost(g.tokens, model: g.model, isFast: g.isFast, inferenceGeo: g.geo, longPrompt: g.longPrompt) {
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
            let cost = prices.cost(g.tokens, model: g.model, isFast: g.isFast, inferenceGeo: g.geo, longPrompt: g.longPrompt)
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
            if let cost = prices.cost(g.tokens, model: g.model, isFast: g.isFast, inferenceGeo: g.geo, longPrompt: g.longPrompt) {
                usage.cost += cost
            } else {
                usage.unknownPriceResponses += g.responses
            }
            result[day] = usage
        }
        return result
    }

    // MARK: The run

    private static let initialReadKey = "initial_read_complete"

    private func run(_ events: AsyncStream<EngineEvent>.Continuation) async {
        let found = discoverAll()
        guard !found.isEmpty else {
            events.yield(.noLogs(folder: logsFolder.path))
            return
        }
        let sessionCount = Set(found.map(\.session)).count
        do {
            try await openWriter()
        } catch {
            // No usable database: nothing can be kept. Not a journal problem.
            events.yield(.finished(sessions: sessionCount, unreadable: []))
            return
        }
        // Watch before the first read, so nothing written meanwhile is missed.
        let watcher = LogWatcher(root: logsFolder)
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
        var initialFlagSet = (try? await writer.meta(Self.initialReadKey)) == "1"
        let showProgress = !initialFlagSet
        var sessions = sessionCount
        var unreadable: [String] = []
        do {
            let first = try await pass(changes: nil, progress: showProgress ? events : nil)
            sessions = first.sessions
            unreadable = first.unreadable
            if !initialFlagSet { try await writer.setMeta(Self.initialReadKey, "1"); initialFlagSet = true }
        } catch {
            if Task.isCancelled { return }
            needsRetry = true
        }
        events.yield(.finished(sessions: sessions, unreadable: unreadable))
        // Watching: the stream of wake-ups ends when the task is cancelled.
        for await _ in pending.stream {
            if Task.isCancelled { break }
            let batch = pending.take()
            var changes = watcher?.take() ?? WatchedChanges()
            if batch.everything || needsRetry { changes.everything = true }
            if !changes.isEmpty {
                do {
                    let outcome = try await pass(changes: changes.everything ? nil : changes, progress: nil)
                    needsRetry = false
                    if !initialFlagSet { try await writer.setMeta(Self.initialReadKey, "1"); initialFlagSet = true }
                    if outcome.changed { events.yield(.updated) }
                } catch {
                    if Task.isCancelled { break }
                    needsRetry = true
                }
            }
            batch.resume()
        }
    }

    /// Opens the database; a file that is not a database is set aside and
    /// started again (the journals are the source of truth).
    private func openWriter() async throws {
        do {
            try await writer.open()
        } catch let error as DatabaseError where error.code == 26 || error.code == 11 { // NOTADB, CORRUPT
            let aside = databaseURL.deletingLastPathComponent()
                .appendingPathComponent(databaseURL.lastPathComponent + ".corrupt-\(Int(Date().timeIntervalSince1970))")
            try? FileManager.default.moveItem(at: databaseURL, to: aside)
            for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: databaseURL.path + suffix) }
            try await writer.open()
        }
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

    /// Reads what is new. `changes` nil: look at every journal. Otherwise
    /// only the journals the watcher named. `progress`: send `.reading`.
    private func pass(changes: WatchedChanges?, progress: AsyncStream<EngineEvent>.Continuation?) async throws -> PassOutcome {
        let states = try await writer.journalStates()
        var refs: [JournalRef] = []
        var gone: [String] = []

        if let changes {
            var projects = Set<String>()
            var files: [String] = []
            for path in changes.paths {
                let parts = path.split(separator: "/").map(String.init)
                guard let first = parts.first else { continue }
                if parts.last?.hasSuffix(".jsonl") == true, LogReader.layout(of: parts) != nil {
                    files.append(path)
                } else if parts.count <= 3 || (parts.count > 3 && parts[2] == "subagents") {
                    projects.insert(first)
                }
            }
            for project in projects {
                let found = reader(for: project).discover(project: project)
                refs += found
                let seen = Set(found.map(\.path))
                for (path, s) in states where !s.absent && path.hasPrefix(project + "/") && !seen.contains(path) { gone.append(path) }
            }
            for path in files where !projects.contains(path.split(separator: "/").first.map(String.init) ?? "") {
                if let ref = reader(for: path).ref(forRelativePath: path) { refs.append(ref) } else if let s = states[path], !s.absent { gone.append(path) }
            }
        } else {
            refs = discoverAll()
            let seen = Set(refs.map(\.path))
            for (path, s) in states where !s.absent && !seen.contains(path) { gone.append(path) }
        }

        // Which journals need a look, grouped by session (main journal first).
        var bySession: [String: [JournalRef]] = [:]
        var allSessions = Set<String>()
        for ref in refs {
            allSessions.insert(ref.session)
            if let s = states[ref.path], !s.absent, s.size == ref.size, s.mtime == ref.mtime { continue }
            bySession[ref.session, default: []].append(ref)
        }
        let work = bySession.values
            .map { $0.sorted { ($0.isSubagent ? 1 : 0, $0.path) < ($1.isSubagent ? 1 : 0, $1.path) } }
            .sorted { ($0.first?.path ?? "") < ($1.first?.path ?? "") }
        let total = allSessions.count
        var done = total - work.count
        var outcome = PassOutcome()
        outcome.sessions = total
        progress?.yield(.reading(done: done, total: total))

        let readers = self.readers
        let width = max(2, ProcessInfo.processInfo.activeProcessorCount)
        try await withThrowingTaskGroup(of: SessionOutcome.self) { group in
            var next = 0
            func launch() {
                guard next < work.count else { return }
                let journals = work[next]
                next += 1
                group.addTask {
                    var result = SessionOutcome()
                    for ref in journals {
                        if Task.isCancelled { break }
                        let reader = Self.reader(for: ref.path, in: readers)
                        do {
                            result.writes.append(try reader.read(ref, state: states[ref.path]))
                        } catch {
                            result.unreadable.append(reader.file(ref.path))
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
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    /// What `take()` hands out: resume the waiters when the read is over.
    struct Batch: Sendable {
        var everything: Bool
        var waiters: [CheckedContinuation<Void, Never>]
        func resume() { for w in waiters { w.resume() } }
    }

    init() {
        (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    }

    func wake() { continuation.yield() }

    func request(_ waiter: CheckedContinuation<Void, Never>) {
        state.withLock { $0.everything = true; $0.waiters.append(waiter) }
        continuation.yield()
    }

    func take() -> Batch {
        state.withLock { s in
            defer { s = State() }
            return Batch(everything: s.everything, waiters: s.waiters)
        }
    }

    func finishWaiters() {
        take().resume()
    }
}
