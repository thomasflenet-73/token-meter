import CZstd
import Darwin
import Foundation

/// Reads a Zstandard file (`.zst`) in pieces, with the official decoder
/// embedded in the app (`Sources/CZstd`). Never holds the whole file, nor the
/// whole decompressed text, in memory: one compressed block, one decompressed
/// block and one unfinished line at a time (cahier des charges, chapter 10).
enum Zstd {
    struct DecodeError: Error, CustomStringConvertible {
        var path: String
        var reason: String
        var description: String { "\(path): \(reason)" }
    }

    /// Calls `line` with every line of the decompressed text and the byte
    /// offset where it starts in that text. A last line with no newline is
    /// given too: a compressed file is finished, nobody is still writing it.
    /// `compressedRead` counts the bytes read from disk. Throws when the file
    /// cannot be opened or is not valid Zstandard (a cut file included).
    static func lines(of fd: Int32, path: String, compressedRead: (Int) -> Void,
                      _ line: (Data, Int) -> Void) throws {
        guard let stream = ZSTD_createDStream() else { throw DecodeError(path: path, reason: "no memory") }
        defer { ZSTD_freeDStream(stream) }
        let initResult = ZSTD_initDStream(stream)
        if ZSTD_isError(initResult) != 0 { throw DecodeError(path: path, reason: "cannot start") }

        let inCapacity = ZSTD_DStreamInSize()
        let outCapacity = ZSTD_DStreamOutSize()
        let input = UnsafeMutableRawPointer.allocate(byteCount: inCapacity, alignment: 16)
        defer { input.deallocate() }
        let output = UnsafeMutableRawPointer.allocate(byteCount: outCapacity, alignment: 16)
        defer { output.deallocate() }

        var pending = Data()          // the unfinished line
        var pendingOffset = 0         // its offset in the decompressed text
        var produced = 0              // decompressed bytes so far
        var fileOffset = 0
        var lastResult: Int = 1       // 0 when a frame just ended
        var sawData = false

        func take(_ bytes: UnsafeRawBufferPointer) {
            var start = 0
            let count = bytes.count
            while start < count {
                guard let nl = memchr(bytes.baseAddress! + start, 10, count - start) else {
                    if pending.isEmpty { pendingOffset = produced + start }
                    pending.append(contentsOf: UnsafeRawBufferPointer(rebasing: bytes[start..<count]))
                    break
                }
                let end = bytes.baseAddress!.distance(to: nl)
                if pending.isEmpty {
                    if end > start {
                        line(Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: bytes.baseAddress! + start),
                                  count: end - start, deallocator: .none), produced + start)
                    }
                } else {
                    pending.append(contentsOf: UnsafeRawBufferPointer(rebasing: bytes[start..<end]))
                    line(pending, pendingOffset)
                    pending = Data()
                }
                start = end + 1
            }
            produced += count
        }

        while true {
            let n = pread(fd, input, inCapacity, off_t(fileOffset))
            if n < 0 { throw DecodeError(path: path, reason: "read error") }
            if n == 0 { break }
            compressedRead(n)
            fileOffset += n
            sawData = true
            var inBuffer = ZSTD_inBuffer(src: input, size: n, pos: 0)
            while inBuffer.pos < inBuffer.size {
                var outBuffer = ZSTD_outBuffer(dst: output, size: outCapacity, pos: 0)
                let result = ZSTD_decompressStream(stream, &outBuffer, &inBuffer)
                if ZSTD_isError(result) != 0 { throw DecodeError(path: path, reason: "not valid Zstandard") }
                lastResult = result
                if outBuffer.pos > 0 { take(UnsafeRawBufferPointer(start: output, count: outBuffer.pos)) }
            }
            // Flush what the decoder still holds for this input.
            while true {
                var empty = ZSTD_inBuffer(src: input, size: 0, pos: 0)
                var outBuffer = ZSTD_outBuffer(dst: output, size: outCapacity, pos: 0)
                let result = ZSTD_decompressStream(stream, &outBuffer, &empty)
                if ZSTD_isError(result) != 0 { throw DecodeError(path: path, reason: "not valid Zstandard") }
                // With nothing to give, the decoder only says what it waits
                // for next (a new frame's header after a finished one).
                if outBuffer.pos == 0 { break }
                lastResult = result
                take(UnsafeRawBufferPointer(start: output, count: outBuffer.pos))
            }
        }
        // A frame that did not end: the file is cut (still being written, or damaged).
        if !sawData || lastResult != 0 { throw DecodeError(path: path, reason: sawData ? "cut file" : "empty file") }
        if !pending.isEmpty { line(pending, pendingOffset) }
    }

    /// The whole decompressed text of a small file, for tests and tools.
    static func decompress(_ path: String) throws -> Data {
        let fd = open(path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw DecodeError(path: path, reason: "cannot open") }
        defer { close(fd) }
        var out = Data()
        try lines(of: fd, path: path, compressedRead: { _ in }) { line, _ in
            out.append(line); out.append(10)
        }
        return out
    }
}
