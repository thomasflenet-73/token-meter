import Foundation
import Testing
@testable import TokenMeterKit

/// Speed of `LogLine.parse` on the biggest real journals (read only, nothing
/// printed but counts and timings). Runs only with TOKENMETER_BENCH=1.
@Test(.enabled(if: ProcessInfo.processInfo.environment["TOKENMETER_BENCH"] == "1"))
func parseThroughputOnRealJournals() throws {
    let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    let keys: [URLResourceKey] = [.fileSizeKey]
    var files: [(URL, Int)] = []
    if let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys) {
        for case let url as URL in e where url.pathExtension == "jsonl" {
            files.append((url, (try? url.resourceValues(forKeys: Set(keys)).fileSize) ?? 0))
        }
    }
    files.sort { $0.1 > $1.1 }
    var chosen: [(URL, Int)] = []
    var bytes = 0
    for f in files where bytes < 200_000_000 { chosen.append(f); bytes += f.1 }

    let start = ContinuousClock.now
    var lines = 0, answers = 0
    var all: [Response] = []
    for (url, _) in chosen {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        var from = data.startIndex
        let session = url.deletingPathExtension().lastPathComponent
        while from < data.endIndex {
            guard let nl = data[from...].firstIndex(of: 10) else { break }
            lines += 1
            if let r = LogLine.parse(data[from..<nl], journal: url.path, offset: from - data.startIndex, sessionID: session, isSubagent: false) {
                answers += 1
                all.append(r)
            }
            from = nl + 1
        }
    }
    let parseTime = ContinuousClock.now - start
    let dedupStart = ContinuousClock.now
    let unique = Dedup.unique(all).count
    let dedupTime = ContinuousClock.now - dedupStart
    let seconds = Double(parseTime.components.seconds) + Double(parseTime.components.attoseconds) / 1e18
    let mb = Double(bytes) / 1_000_000
    print("BENCH \(chosen.count) journals, \(Int(mb)) MB, \(lines) lines, \(answers) answers, \(unique) unique; parse \(String(format: "%.2f", seconds)) s = \(String(format: "%.0f", mb / seconds)) MB/s; dedup \(dedupTime)")
    #expect(answers > 0)
}
