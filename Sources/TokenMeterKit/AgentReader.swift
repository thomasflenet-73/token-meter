import CryptoKit
import Darwin
import Foundation
import Synchronization

// The interface every agent's reader follows (P-011, cahier des charges
// chapter 4). A reader says where it looks, which form its files have, how
// it turns them into responses, how precise it is, and what it did not
// understand. The engine does the rest: it watches the folders, keeps the
// database, and never knows an agent's file format.

/// One file of an agent, found on disk: a journal, a database or a
/// rewritten file.
struct SourceFile: Sendable, Hashable {
    var agent: AgentID
    /// Absolute path: the file's key in the database (`journals.path`).
    var path: String
    /// Path relative to the root it was found under. Claude Code's `line:`
    /// keys use it, so the same journal under two roots gives the same keys.
    var relative: String
    var session: String
    /// The folder that groups the agent's sessions (Claude Code: the project folder name).
    var folder: String
    var isSubagent: Bool
    var size: Int
    var mtime: Double
}

/// What a look at the disk after a change found.
struct Discovery: Sendable {
    var files: [SourceFile] = []
    /// Folders (absolute, ending with "/") whose files were all listed: a
    /// known file under one of them that is not in `files` is gone.
    var rescanned: [String] = []
    /// Files the change named that no longer exist (absolute paths).
    var missing: [String] = []
}

/// What one line (or row, or reading) gave.
enum LineOutcome: Sendable {
    case response(Response)
    /// The line says again a response already given, whose key is this: it
    /// changes nothing of it, and counts as one more line of it (P-025).
    case repeated(key: String)
    /// Not a response, and nothing is lost: another kind of line, an answer
    /// with no usage, Claude Code's `<synthetic>` lines.
    case skipped
    /// It seems to carry tokens but could not be understood. Counted apart,
    /// with its date when it has one, never ignored in silence (ticket 09
    /// warns from these).
    case unrecognized(reason: String, at: Date?)
}

/// A line the reader did not understand, where it is.
struct UnrecognizedLine: Sendable, Equatable {
    /// Byte offset of the line (a row id or a reading number in the other forms).
    var offset: Int
    var at: Date?
    var reason: String
}

/// A response and the line it came from.
struct ReadResponse: Sendable {
    var response: Response
    /// Byte offset of the line (a row id or a reading number in the other forms).
    var offset: Int
}

/// A line that says again a response already given, where it is.
struct RepeatedLine: Sendable, Equatable {
    var key: String
    var offset: Int
}

/// An agent's reader. One instance per agent; readers never write to the
/// agent's files.
///
/// The three forms of sources keep their place in `JournalState` /
/// `JournalWrite`:
/// - `.growingLog`: `position` (just after the last complete line) and the
///   head and tail fingerprints; a file that shrank or whose bytes before
///   `position` changed is read again whole (`replace`). `GrowingLog` does it.
/// - `.database`: the file is opened read-only (`SQLITE_OPEN_READONLY`,
///   never `immutable`, the agent may be writing); `cursor` holds the last
///   row seen (row id or update time), `offset` of a response is its row id.
/// - `.rewrittenFile`: `cursor` holds the counters of the previous reading;
///   a response is the difference (a counter that went down started again
///   from zero, never a negative number), dated at the reading, `offset` a
///   reading number. Ticket 17 builds the last two.
protocol AgentReader: Sendable {
    var info: AgentInfo { get }
    /// The folders it looks in, settings included, existing or not. The
    /// engine watches all of them: one created later is seen when it appears.
    var roots: [URL] { get }
    /// Every file under every root.
    func discover() -> [SourceFile]
    /// The files to look at after the watcher saw changes under `root`
    /// (paths relative to it).
    func discover(changes: Set<String>, under root: URL) -> Discovery
    /// Reads what is new in one file. `state` is what the database knows,
    /// nil for a file never read. Throws when the file cannot be opened.
    func read(_ file: SourceFile, state: JournalState?) throws -> JournalWrite
    /// Bytes read for parsing since creation (fingerprints not included).
    var bytesRead: Int { get }
}

extension AgentReader {
    /// The root a database path belongs to, nil when none.
    func root(of path: String) -> URL? {
        roots.first { path.hasPrefix($0.path + "/") }
    }

    /// Makes roots comparable and unique: the same folder reached twice (a
    /// symbolic link, a repeated setting) is read once.
    static func unique(_ folders: [URL]) -> [URL] {
        var seen = Set<String>()
        var out: [URL] = []
        for folder in folders {
            let url = folder.standardizedFileURL
            let real = LogWatcher.watchedPath(url.path)
            if seen.insert(real).inserted { out.append(url) }
        }
        return out
    }
}

/// Reads a journal that only grows, in blocks, from where the last read
/// stopped (S-003, S-007). Shared by every reader of that form; the reader
/// gives the line parser.
struct GrowingLog: Sendable {
    let bytesRead = ByteCounter()

    static let fingerprintLength = 4096
    static let blockSize = 4 << 20

    struct ReadError: Error { var path: String }

    /// Reads what is new in one journal. A last line with no newline is left
    /// for the next read. Never holds more than a block and one line in memory.
    func read(_ file: SourceFile, state: JournalState?, info: AgentInfo,
              parse: (_ line: Data, _ offset: Int) -> LineOutcome) throws -> JournalWrite {
        try read(file, state: state, info: info, fresh: NoMemory(), parse: { line, offset, _ in parse(line, offset) })
    }

    /// Reads what is new in one journal, for a reader that remembers things
    /// from one line to the next (Codex: cumulative counters, the model
    /// announced higher up). The memory is kept in the journal's `cursor`
    /// (JSON) and handed back at the next read. A journal read from its start
    /// (first read, rewritten file, or a cursor this version cannot read)
    /// starts from `fresh`. `finish` sees the memory after the last line.
    func read<Memory: Codable>(_ file: SourceFile, state: JournalState?, info: AgentInfo, fresh: Memory,
                               parse: (_ line: Data, _ offset: Int, _ memory: inout Memory) -> LineOutcome,
                               finish: (_ memory: Memory, _ write: inout JournalWrite) -> Void = { _, _ in }) throws -> JournalWrite {
        let fd = open(file.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw ReadError(path: file.path) }
        defer { close(fd) }
        var st = Darwin.stat()
        guard fstat(fd, &st) == 0 else { throw ReadError(path: file.path) }
        let mtime = Self.seconds(st.st_mtimespec)
        let size = Int(st.st_size)
        let remembers = Memory.self != NoMemory.self

        // Where to start: the saved position, unless the file was rewritten
        // or its memory cannot be read back.
        var start = 0
        var replace = false
        var memory = fresh
        if let state {
            let intact = size >= state.size
                && Self.fingerprints(fd, position: state.position).map { $0.head == state.headHash && $0.tail == state.tailHash } == true
            if intact, remembers, state.position > 0 {
                if let saved = state.cursor.flatMap({ try? JSONDecoder().decode(Memory.self, from: Data($0.utf8)) }) {
                    memory = saved
                    start = state.position
                } else {
                    replace = true
                }
            } else if intact {
                start = state.position
            } else {
                replace = true
            }
        }

        var responses: [ReadResponse] = []
        var unrecognized: [UnrecognizedLine] = []
        var repeats: [RepeatedLine] = []
        var firstCwd: String?
        let position = scan(fd: fd, from: start) { line, offset in
            switch parse(line, offset, &memory) {
            case .response(let r):
                if firstCwd == nil { firstCwd = r.cwd }
                responses.append(ReadResponse(response: r, offset: offset))
            case .repeated(let key):
                repeats.append(RepeatedLine(key: key, offset: offset))
            case .unrecognized(let reason, let at):
                unrecognized.append(UnrecognizedLine(offset: offset, at: at, reason: reason))
            case .skipped:
                break
            }
        }
        // `position` never goes past what was read; size is what we saw.
        let seen = max(position.end, position.position)
        let prints = Self.fingerprints(fd, position: position.position) ?? (Data(), Data())
        var write = JournalWrite(
            agent: info.id, readerVersion: info.readerVersion,
            path: file.path, session: file.session, folder: file.folder, isSubagent: file.isSubagent,
            replace: replace, setsProject: !file.isSubagent && start == 0, firstCwd: firstCwd,
            size: seen, position: position.position, mtime: mtime,
            headHash: prints.head, tailHash: prints.tail,
            cursor: remembers ? (try? JSONEncoder().encode(memory)).map { String(decoding: $0, as: UTF8.self) } : nil,
            responses: responses, repeats: repeats, unrecognized: unrecognized)
        finish(memory, &write)
        return write
    }

    /// Reads a Zstandard-compressed journal (`.jsonl.zst`) whole, decompressed
    /// in pieces (`Zstd`). Such a file is finished: it is read again whole
    /// only when it changes (`replace`), and its last line counts even with
    /// no newline. Offsets are positions in the decompressed text; `size` and
    /// `position` are the compressed size, the fingerprints those of the
    /// compressed bytes.
    func readCompressed<Memory: Codable>(_ file: SourceFile, state: JournalState?, info: AgentInfo, fresh: Memory,
                                         parse: (_ line: Data, _ offset: Int, _ memory: inout Memory) -> LineOutcome,
                                         finish: (_ memory: Memory, _ write: inout JournalWrite) -> Void = { _, _ in }) throws -> JournalWrite {
        let fd = open(file.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw ReadError(path: file.path) }
        defer { close(fd) }
        var st = Darwin.stat()
        guard fstat(fd, &st) == 0 else { throw ReadError(path: file.path) }
        let mtime = Self.seconds(st.st_mtimespec)
        let size = Int(st.st_size)
        let prints = Self.fingerprints(fd, position: size) ?? (Data(), Data())
        if let state, state.size == size, state.position == size, state.headHash == prints.head, state.tailHash == prints.tail {
            // Unchanged (only its date moved): nothing new.
            return JournalWrite(
                agent: info.id, readerVersion: info.readerVersion, path: file.path, session: file.session,
                folder: file.folder, isSubagent: file.isSubagent, replace: false, setsProject: false, firstCwd: nil,
                size: size, position: size, mtime: mtime, headHash: prints.head, tailHash: prints.tail,
                cursor: state.cursor, responses: [])
        }
        var memory = fresh
        var responses: [ReadResponse] = []
        var unrecognized: [UnrecognizedLine] = []
        var repeats: [RepeatedLine] = []
        var firstCwd: String?
        do {
            try Zstd.lines(of: fd, path: file.path, compressedRead: { bytesRead.add($0) }) { line, offset in
                switch parse(line, offset, &memory) {
                case .response(let r):
                    if firstCwd == nil { firstCwd = r.cwd }
                    responses.append(ReadResponse(response: r, offset: offset))
                case .repeated(let key):
                    repeats.append(RepeatedLine(key: key, offset: offset))
                case .unrecognized(let reason, let at):
                    unrecognized.append(UnrecognizedLine(offset: offset, at: at, reason: reason))
                case .skipped:
                    break
                }
            }
        } catch is Zstd.DecodeError {
            throw ReadError(path: file.path)
        }
        var write = JournalWrite(
            agent: info.id, readerVersion: info.readerVersion,
            path: file.path, session: file.session, folder: file.folder, isSubagent: file.isSubagent,
            replace: state != nil, setsProject: !file.isSubagent, firstCwd: firstCwd,
            size: size, position: size, mtime: mtime, headHash: prints.head, tailHash: prints.tail,
            cursor: (try? JSONEncoder().encode(memory)).map { String(decoding: $0, as: UTF8.self) },
            responses: responses, repeats: repeats, unrecognized: unrecognized)
        finish(memory, &write)
        return write
    }

    /// The memory of a reader that needs none (Claude Code): its cursor stays empty.
    struct NoMemory: Codable {}

    /// Reads lines from `from` to the end of the file in blocks. A last line
    /// with no newline is left alone: the position stops before it.
    private func scan(fd: Int32, from: Int, _ body: (Data, Int) -> Void) -> (position: Int, end: Int) {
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
                    body(line, bufferOffset + lineStart)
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

    // MARK: Files

    /// Size and modification date of a regular file, nil otherwise.
    static func regularFile(_ path: String) -> (size: Int, mtime: Double)? {
        var st = Darwin.stat()
        guard fstatat(AT_FDCWD, path, &st, 0) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return nil }
        return (Int(st.st_size), seconds(st.st_mtimespec))
    }

    static func seconds(_ t: timespec) -> Double { Double(t.tv_sec) + Double(t.tv_nsec) / 1e9 }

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
