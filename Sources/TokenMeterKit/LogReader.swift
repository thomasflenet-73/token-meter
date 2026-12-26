import CryptoKit
import Darwin
import Foundation
import Synchronization

/// A journal file found under the logs folder.
struct JournalRef: Sendable, Hashable {
    /// Path relative to the logs folder: `<project>/<session>.jsonl` or
    /// `<project>/<session>/subagents/<file>.jsonl`.
    var path: String
    var session: String
    var folder: String
    var isSubagent: Bool
    var size: Int
    var mtime: Double
}

/// Finds journals and reads them in blocks, from where the last read stopped
/// (S-003, S-007). Files are opened read-only and never written.
struct LogReader: Sendable {
    let root: URL
    /// Put in front of every project folder name, so journals of another
    /// source never share a path with this Mac's in the database. "" for
    /// this Mac's logs.
    let folderPrefix: String
    /// Journal bytes read for parsing, since creation (fingerprint reads not
    /// included). Tests use it to prove a grown journal is read from its
    /// position only.
    let bytesRead = ByteCounter()

    static let fingerprintLength = 4096
    static let blockSize = 4 << 20

    init(root: URL, folderPrefix: String = "") {
        self.root = root
        self.folderPrefix = folderPrefix
    }

    /// True when a path (or a project folder) of the database belongs to this reader.
    func owns(_ path: String) -> Bool { folderPrefix.isEmpty || path.hasPrefix(folderPrefix) }

    /// The file on disk of a path of the database.
    func file(_ path: String) -> String { root.path + "/" + path.dropFirst(folderPrefix.count) }

    // MARK: Discovery

    /// The layout of a path relative to the root, nil when it is not a
    /// journal: only `<project>/<x>.jsonl` and `<project>/<session>/subagents/<x>.jsonl`.
    static func layout(of relative: [String]) -> (session: String, folder: String, isSubagent: Bool)? {
        guard let last = relative.last, last.hasSuffix(".jsonl"), last.count > 6, !last.hasPrefix(".") else { return nil }
        if relative.count == 2 {
            return (String(last.dropLast(6)), relative[0], false)
        }
        // Anywhere under `subagents/`, workflow folders included.
        if relative.count >= 4, relative[2] == "subagents" {
            return (relative[1], relative[0], true)
        }
        return nil
    }

    /// Every journal under the root (or under one project folder).
    func discover(project: String? = nil) -> [JournalRef] {
        let fm = FileManager.default
        var refs: [JournalRef] = []
        let projects: [String]
        if let project {
            guard owns(project) else { return [] }
            projects = [String(project.dropFirst(folderPrefix.count))]
        } else {
            projects = ((try? fm.contentsOfDirectory(atPath: root.path)) ?? []).sorted()
        }
        for physical in projects where !physical.hasPrefix(".") {
            let pdir = root.path + "/" + physical
            let p = folderPrefix + physical
            guard let entries = try? fm.contentsOfDirectory(atPath: pdir) else { continue }
            for e in entries.sorted() {
                if e.hasSuffix(".jsonl") {
                    add([p, e], to: &refs)
                } else if !e.contains(".") {
                    // A session folder: look for `subagents/` only.
                    let sdir = pdir + "/" + e + "/subagents"
                    guard fm.fileExists(atPath: sdir) else { continue }
                    discoverBelow(sdir, parts: [p, e, "subagents"], into: &refs)
                }
            }
        }
        return refs
    }

    private func discoverBelow(_ dir: String, parts: [String], into refs: inout [JournalRef]) {
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return }
        for f in entries.sorted() {
            if f.hasSuffix(".jsonl") {
                add(parts + [f], to: &refs)
            } else if f != ".DS_Store" {
                discoverBelow(dir + "/" + f, parts: parts + [f], into: &refs)
            }
        }
    }

    /// One journal by relative path, nil when it is not one or does not exist.
    func ref(forRelativePath path: String) -> JournalRef? {
        guard owns(path) else { return nil }
        var refs: [JournalRef] = []
        add(path.split(separator: "/").map(String.init), to: &refs)
        return refs.first
    }

    private func add(_ parts: [String], to refs: inout [JournalRef]) {
        guard let layout = Self.layout(of: parts) else { return }
        let path = parts.joined(separator: "/")
        var st = stat()
        guard stat(file(path), &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return }
        refs.append(JournalRef(path: path, session: layout.session, folder: layout.folder, isSubagent: layout.isSubagent,
                               size: Int(st.st_size), mtime: Self.seconds(st.st_mtimespec)))
    }

    static func seconds(_ t: timespec) -> Double { Double(t.tv_sec) + Double(t.tv_nsec) / 1e9 }

    // MARK: Reading

    struct ReadError: Error { var path: String }

    /// Reads what is new in one journal. `state` is what the database knows
    /// (nil for a journal never read). Throws `ReadError` when it cannot be
    /// opened. Never holds more than a block and one line in memory.
    func read(_ ref: JournalRef, state: JournalState?) throws -> JournalWrite {
        let fd = open(file(ref.path), O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw ReadError(path: ref.path) }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0 else { throw ReadError(path: ref.path) }
        let mtime = Self.seconds(st.st_mtimespec)
        let size = Int(st.st_size)

        // Where to start: the saved position, unless the file was rewritten.
        var start = 0
        var replace = false
        if let state {
            let intact = size >= state.size
                && Self.fingerprints(fd, position: state.position).map { $0.head == state.headHash && $0.tail == state.tailHash } == true
            if intact { start = state.position } else { replace = true }
        }

        var responses: [Response] = []
        var firstCwd: String?
        let position = scan(fd: fd, from: start, ref: ref) { response in
            if firstCwd == nil { firstCwd = response.cwd }
            responses.append(response)
        }
        // `position` never goes past what was read; size is what we saw.
        let seen = max(position.end, position.position)
        let prints = Self.fingerprints(fd, position: position.position) ?? (Data(), Data())
        return JournalWrite(
            path: ref.path, session: ref.session, folder: ref.folder, isSubagent: ref.isSubagent,
            replace: replace, setsProject: !ref.isSubagent && start == 0, firstCwd: firstCwd,
            size: seen, position: position.position, mtime: mtime,
            headHash: prints.head, tailHash: prints.tail, responses: responses)
    }

    /// Reads lines from `from` to the end of the file in blocks. A last line
    /// with no newline is left alone: the position stops before it.
    private func scan(fd: Int32, from: Int, ref: JournalRef, _ body: (Response) -> Void) -> (position: Int, end: Int) {
        var capacity = Self.blockSize
        var buffer = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 16)
        defer { buffer.deallocate() }
        var filled = 0            // bytes in the buffer
        var consumed = 0          // start of the first unprocessed byte
        var bufferOffset = from   // file offset of buffer[0]
        var end = from
        while true {
            if filled == capacity {
                // One line bigger than the buffer: grow it.
                let bigger = UnsafeMutableRawPointer.allocate(byteCount: capacity * 2, alignment: 16)
                bigger.copyMemory(from: buffer, byteCount: filled)
                buffer.deallocate()
                buffer = bigger
                capacity *= 2
            }
            let n = pread(fd, buffer + filled, capacity - filled, off_t(bufferOffset + filled))
            if n <= 0 { break }
            bytesRead.add(n)
            let searchFrom = filled
            filled += n
            end = bufferOffset + filled
            // Complete lines in the new bytes.
            var lineStart = consumed
            var scanAt = max(searchFrom, consumed)
            while scanAt < filled, let nl = memchr(buffer + scanAt, 10, filled - scanAt) {
                let nlIndex = buffer.distance(to: nl)
                let length = nlIndex - lineStart
                if length > 0 {
                    let line = Data(bytesNoCopy: buffer + lineStart, count: length, deallocator: .none)
                    if let r = LogLine.parse(line, journal: ref.path, offset: bufferOffset + lineStart,
                                             sessionID: ref.session, isSubagent: ref.isSubagent) {
                        body(r)
                    }
                }
                lineStart = nlIndex + 1
                scanAt = lineStart
            }
            consumed = lineStart
            // Keep only the unfinished line at the front of the buffer.
            if consumed > 0 {
                let rest = filled - consumed
                if rest > 0 { memmove(buffer, buffer + consumed, rest) }
                bufferOffset += consumed
                filled = rest
                consumed = 0
            }
        }
        return (bufferOffset, end)
    }

    // MARK: Fingerprints

    /// SHA-256 of the first and of the last `min(4096, position)` bytes
    /// before `position`. nil when the file is shorter than `position`.
    static func fingerprints(_ fd: Int32, position: Int) -> (head: Data, tail: Data)? {
        let n = min(fingerprintLength, position)
        func hash(at offset: Int) -> Data? {
            var bytes = [UInt8](repeating: 0, count: n)
            var got = 0
            while got < n {
                let r = bytes.withUnsafeMutableBytes { pread(fd, $0.baseAddress! + got, n - got, off_t(offset + got)) }
                if r <= 0 { return nil }
                got += r
            }
            return Data(SHA256.hash(data: bytes))
        }
        guard let head = hash(at: 0), let tail = hash(at: position - n) else { return nil }
        return (head, tail)
    }
}

/// A byte counter shared between tasks.
final class ByteCounter: Sendable {
    private let value = Mutex(0)
    func add(_ n: Int) { value.withLock { $0 += n } }
    var total: Int { value.withLock { $0 } }
}
