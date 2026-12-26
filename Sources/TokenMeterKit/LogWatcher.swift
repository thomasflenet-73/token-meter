import CoreServices
import Foundation
import Synchronization

/// What the watcher noticed since the engine last asked.
struct WatchedChanges: Sendable, Equatable {
    /// For each watched folder (its path as given), the paths under it,
    /// relative to it, that changed.
    var byRoot: [String: Set<String>] = [:]
    /// Something was lost or too big to list: look at everything.
    var everything = false
    var isEmpty: Bool { byRoot.isEmpty && !everything }
    /// Every changed path, all folders together (tests).
    var paths: Set<String> { byRoot.values.reduce(into: Set<String>()) { $0.formUnion($1) } }
}

/// Watches the agents' folders with FSEvents (per-file events, about half a
/// second of latency so bursts arrive together). It does nothing else: no
/// timer, nothing runs while the logs are quiet. Changes pile up until the
/// engine takes them with `take()`; `wake` fires once per batch.
final class LogWatcher: Sendable {
    private let box: Box
    private let streamHolder = Mutex<StreamRef?>(nil)
    private let queue = DispatchQueue(label: "tokenmeter.logwatcher", qos: .utility)
    /// Marks `queue`, so `stop()` knows whether it runs on it.
    private static let queueKey = DispatchSpecificKey<Bool>()
    /// One element per batch of changes.
    let wake: AsyncStream<Void>

    /// The FSEvents stream, touched only to start and stop it.
    struct StreamRef: @unchecked Sendable { let ref: FSEventStreamRef }

    final class Box: Sendable {
        let pending = Mutex(WatchedChanges())
        /// (real path, path as given) of every folder, longest first.
        let roots: [(real: String, given: String)]
        let continuation: AsyncStream<Void>.Continuation
        init(roots: [(real: String, given: String)], continuation: AsyncStream<Void>.Continuation) {
            self.roots = roots.sorted { $0.real.count > $1.real.count }
            self.continuation = continuation
        }
    }

    /// `root` is the logs folder. Returns nil when the stream cannot start.
    convenience init?(root: URL, latency: TimeInterval = 0.5) {
        self.init(roots: [root], latency: latency)
    }

    /// Watches every folder of `roots`, even one that does not exist yet:
    /// FSEvents follows a path, so a folder created later (an agent that
    /// starts writing in `~/.config/claude`) is seen when it appears, as a
    /// change of the folder itself. Returns nil when `roots` is empty or the
    /// stream cannot start.
    init?(roots: [URL], latency: TimeInterval = 0.5) {
        let pairs = roots.map { url in (real: Self.watchedPath(url.path), given: url.path) }
        guard !pairs.isEmpty else { return nil }
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        wake = stream
        box = Box(roots: pairs, continuation: continuation)

        queue.setSpecific(key: Self.queueKey, value: true)
        // The stream keeps its own reference to the box: a change delivered
        // while the watcher goes away must never reach freed memory (it did,
        // about one test run in ten, signal 11).
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(box).toOpaque(),
            retain: { info in
                guard let info else { return nil }
                _ = Unmanaged<Box>.fromOpaque(info).retain()
                return info
            },
            release: { info in
                guard let info else { return }
                Unmanaged<Box>.fromOpaque(info).release()
            },
            copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let box = Unmanaged<Box>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: CFArray.self) as? [String] ?? []
            var changes = WatchedChanges()
            for i in 0..<min(count, list.count) {
                let lost = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs
                    | kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped
                    | kFSEventStreamEventFlagRootChanged)
                if flags[i] & lost != 0 { changes.everything = true; continue }
                let p = list[i]
                for root in box.roots {
                    if p == root.real { changes.everything = true; break }
                    if p.hasPrefix(root.real + "/") {
                        changes.byRoot[root.given, default: []].insert(String(p.dropFirst(root.real.count + 1)))
                        break
                    }
                }
            }
            if !changes.isEmpty {
                box.pending.withLock {
                    for (root, paths) in changes.byRoot { $0.byRoot[root, default: []].formUnion(paths) }
                    $0.everything = $0.everything || changes.everything
                }
                box.continuation.yield()
            }
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
            | kFSEventStreamCreateFlagWatchRoot)
        guard let ref = FSEventStreamCreate(
            kCFAllocatorDefault, callback, &context, pairs.map(\.real) as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags) else { return nil }
        FSEventStreamSetDispatchQueue(ref, queue)
        guard FSEventStreamStart(ref) else {
            FSEventStreamInvalidate(ref)
            FSEventStreamRelease(ref)
            return nil
        }
        streamHolder.withLock { $0 = StreamRef(ref: ref) }
    }

    /// The changes since the last call.
    func take() -> WatchedChanges {
        box.pending.withLock { value in
            defer { value = WatchedChanges() }
            return value
        }
    }

    func stop() {
        let holder = streamHolder.withLock { holder -> StreamRef? in
            defer { holder = nil }
            return holder
        }
        guard let ref = holder?.ref else { return }
        FSEventStreamStop(ref)
        FSEventStreamInvalidate(ref)
        // A delivery may still be running on the queue: let it end before the
        // stream goes away. (On the queue itself, it is the one running.)
        if DispatchQueue.getSpecific(key: Self.queueKey) == nil { queue.sync {} }
        FSEventStreamRelease(ref)
        box.continuation.finish()
    }

    deinit { stop() }

    /// The path with every symbolic link resolved (FSEvents reports real
    /// paths: `/private/var/...` for a folder in `/var/...`).
    static func watchedPath(_ path: String) -> String {
        if let real = realPath(path) { return real }
        // Not there yet: resolve the part that exists (`/tmp` is `/private/tmp`).
        var head = (path as NSString).standardizingPath
        var tail: [String] = []
        while head != "/" && !head.isEmpty {
            if let real = realPath(head) { return ([real] + tail.reversed()).joined(separator: "/") }
            tail.append((head as NSString).lastPathComponent)
            head = (head as NSString).deletingLastPathComponent
        }
        return "/" + tail.reversed().joined(separator: "/")
    }

    /// The path with every symbolic link resolved, nil when it does not exist.
    static func realPath(_ path: String) -> String? {
        guard let p = realpath(path, nil) else { return nil }
        defer { free(p) }
        return String(cString: p)
    }
}
