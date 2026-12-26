import Foundation
import Testing
@testable import TokenMeterKit

/// The folder watcher (FSEvents). Stopping it while a change is being
/// delivered once crashed the whole test run (signal 11, about one run in
/// ten): the delivery used the watcher's memory after it was freed.
@Suite struct LogWatcherTests {
    private func folder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "tokenmeter-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// Keeps the folder busy, so FSEvents always has something to deliver.
    private func busy(_ root: URL) -> Task<Void, Never> {
        Task.detached {
            var i = 0
            while !Task.isCancelled {
                try? Data("x\n".utf8).write(to: root.appending(path: "f\(i % 40).jsonl"))
                i += 1
            }
        }
    }

    @Test func aWrittenJournalWakesTheWatcher() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let watcher = try #require(LogWatcher(root: root, latency: 0.05))
        defer { watcher.stop() }
        try Data("x\n".utf8).write(to: root.appending(path: "a.jsonl"))
        var iterator = watcher.wake.makeAsyncIterator()
        let woke = await iterator.next()
        #expect(woke != nil)
        #expect(watcher.take().paths.contains("a.jsonl"))
    }

    @Test func stoppingEndsTheWakes() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let watcher = try #require(LogWatcher(root: root, latency: 0.05))
        watcher.stop()
        var iterator = watcher.wake.makeAsyncIterator()
        #expect(await iterator.next() == nil)
    }

    /// Hundreds of watchers stopped, or simply dropped, while changes keep
    /// arriving: none may crash the process.
    @Test func stoppingWhileChangesArriveDoesNotCrash() async throws {
        let root = try folder()
        defer { try? FileManager.default.removeItem(at: root) }
        let writer = busy(root)
        defer { writer.cancel() }
        for round in 0..<1500 {
            var watcher = LogWatcher(root: root, latency: 0)
            #expect(watcher != nil)
            try await Task.sleep(for: .microseconds(Int.random(in: 0...3000)))
            if round.isMultiple(of: 2) { watcher?.stop() }
            watcher = nil
        }
    }
}
