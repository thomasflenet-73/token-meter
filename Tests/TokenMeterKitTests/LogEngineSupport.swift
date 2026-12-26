import Foundation
import Synchronization
import Testing
@testable import TokenMeterKit

/// A temporary folder with a copy of the fake journals and a database path.
/// The tests never touch `Fixtures/` itself.
final class Workspace: @unchecked Sendable {
    let root: URL
    let logs: URL
    let database: URL

    static let fixtures: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    init(copyFixtures: Bool = true) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("tokenmeter-test-\(UUID().uuidString)")
        logs = root.appendingPathComponent("projects")
        database = root.appendingPathComponent("store/TokenMeter.sqlite")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if copyFixtures {
            try FileManager.default.copyItem(at: Self.fixtures.appendingPathComponent("claude/projects"), to: logs)
        } else {
            try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        }
    }

    deinit {
        // Put permissions back so the folder can go.
        if let e = FileManager.default.enumerator(atPath: root.path) {
            for case let p as String in e { chmod(root.appendingPathComponent(p).path, 0o755) }
        }
        try? FileManager.default.removeItem(at: root)
    }

    func engine(prices: PriceTable = .standard, timeZone: String = "Europe/Paris") -> LogEngine {
        LogEngine(logsFolder: logs, databaseURL: database, prices: prices, timeZone: TimeZone(identifier: timeZone)!)
    }

    /// Writes a journal (creating folders) and returns its URL.
    @discardableResult
    func write(_ relative: String, _ lines: [Data], endWithNewline: Bool = true) throws -> URL {
        let url = logs.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var data = Data()
        for (i, line) in lines.enumerated() {
            data.append(line)
            if i < lines.count - 1 || endWithNewline { data.append(10) }
        }
        try data.write(to: url)
        return url
    }

    func append(_ relative: String, _ data: Data) throws {
        let handle = try FileHandle(forWritingTo: logs.appendingPathComponent(relative))
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }
}

/// Collects what an engine says, so a test can wait for it.
final class EventLog: Sendable {
    private final class Store: Sendable { let events = Mutex<[EngineEvent]>([]) }
    private let store = Store()
    private let task: Task<Void, Never>

    init(_ stream: AsyncStream<EngineEvent>) {
        let store = store
        task = Task { for await e in stream { store.events.withLock { $0.append(e) } } }
    }

    deinit { task.cancel() }

    var events: [EngineEvent] { store.events.withLock { $0 } }

    /// Waits until the predicate is true of the events; false on timeout.
    func wait(seconds: Double = 60, _ predicate: @Sendable ([EngineEvent]) -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < deadline {
            if predicate(events) { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return predicate(events)
    }

    func waitForFinished(seconds: Double = 120) async -> Bool {
        await wait(seconds: seconds) { $0.contains { if case .finished = $0 { return true } else { return false } } }
    }

    var finished: (sessions: Int, unreadable: [String])? {
        for e in events { if case let .finished(s, u) = e { return (s, u) } }
        return nil
    }

    var readingCount: Int { events.filter { if case .reading = $0 { return true } else { return false } }.count }
    var updatedCount: Int { events.filter { $0 == .updated }.count }
}

/// `Fixtures/<agent>/reference.json`, read when the test runs: no total is
/// written in the tests.
struct Reference {
    let json: [String: Any]

    init(agent: String = "claude") throws {
        let data = try Data(contentsOf: Workspace.fixtures.appendingPathComponent("\(agent)/reference.json"))
        json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func int(_ key: String) -> Int { (json[key] as? NSNumber)?.intValue ?? -1 }
    var knownCost: Double { (json["knownCost"] as? NSNumber)?.doubleValue ?? -1 }
    var tokens: [String: Any] { json["tokens"] as? [String: Any] ?? [:] }
    var days: [String: [String: Any]] { json["days"] as? [String: [String: Any]] ?? [:] }
    var projects: [String: [String: Any]] { json["projects"] as? [String: [String: Any]] ?? [:] }
}

/// Every journal under a folder, as the engine should see them, parsed
/// outside the engine (whole files, complete lines only).
func parseAllJournals(under folder: URL) throws -> [Response] {
    let reader = ClaudeCodeReader(roots: [folder])
    var all: [Response] = []
    for ref in reader.discover() {
        let data = try Data(contentsOf: URL(fileURLWithPath: ref.path))
        var from = 0
        while let nl = data[from...].firstIndex(of: 10) {
            if nl > from, let r = LogLine.parse(data[from..<nl], journal: ref.relative, offset: from,
                                                sessionID: ref.session, isSubagent: ref.isSubagent) {
                all.append(r)
            }
            from = nl + 1
        }
    }
    return all
}

/// Size and modification date of every file under a folder.
func fileFingerprints(_ folder: URL) -> [String: String] {
    var out: [String: String] = [:]
    guard let e = FileManager.default.enumerator(atPath: folder.path) else { return out }
    for case let p as String in e {
        var st = stat()
        if stat(folder.appendingPathComponent(p).path, &st) == 0 {
            out[p] = "\(st.st_size)|\(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec)"
        }
    }
    return out
}

/// A new answer line for hand-made journals.
func answerLine(_ id: String, output: Int = 20, timestamp: String = "2026-11-30T14:03:12.345Z",
                cwd: String = "/Users/demo/proj", model: String = "claude-opus-5-5") -> Data {
    TestLines.assistant(id: "msg_\(id)", request: "req_\(id)", model: model, output: output, timestamp: timestamp, cwd: cwd)
}
