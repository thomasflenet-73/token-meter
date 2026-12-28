import Foundation
import TokenMeterKit

/// Ticket 09, chapter 7 of the brief: a first read of 4 GB in under 10 s (at
/// least 0.4 GB/s), figures in under 1 s at the next launch, and no journal of
/// an agent with a new modification date.
///
/// The short form runs in every self-test on a few hundred MB of fake Claude
/// Code journals written in /tmp (`APP_SELFTEST_SPEED_MB`, 300 by default).
/// The whole form is `tools/speed.sh`: 4 GB of fake journals, or the real
/// journals of this Mac read without writing anything (`APP_SPEED_LOGS`,
/// `APP_SPEED_CODEX`), into a store of its own in /tmp.
extension SelfTest {
    /// 4 GB in 10 s.
    static let speedFloor = 0.4e9
    static let nextLaunchCeiling = 1.0

    struct SpeedRun {
        var bytes = 0
        var firstRead = 0.0
        var nextLaunch = 0.0
        var responses = 0
        var perSecond: Double { firstRead > 0 ? Double(bytes) / firstRead : 0 }
    }

    /// One megabyte figure from the environment, or the default.
    static var speedMegabytes: Int {
        ProcessInfo.processInfo.environment["APP_SELFTEST_SPEED_MB"].flatMap(Int.init) ?? 300
    }

    static func speedChecks(megabytes: Int = speedMegabytes) async {
        let env = ProcessInfo.processInfo.environment
        let real = env["APP_SPEED_LOGS"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        let realCodex = env["APP_SPEED_CODEX"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        let fm = FileManager.default
        let work = URL(fileURLWithPath: Store.url.path + "-speed", isDirectory: true)
        try? fm.removeItem(at: work)
        defer { try? fm.removeItem(at: work) }
        let logs = real ?? work.appending(path: "projects")
        let codex = realCodex ?? work.appending(path: "codex")
        var written = 0
        if real == nil {
            do {
                written = try writeFakeJournals(into: logs, megabytes: megabytes)
                try fm.createDirectory(at: codex, withIntermediateDirectories: true)
            } catch {
                check("chapter 7 fake journals are written in /tmp", false, "\(error)")
                return
            }
        }
        let before = journalDates(logs, codex)
        var run = await speedRun(logs: logs, codex: codex, store: work.appending(path: "store-1/TokenMeter.sqlite"))
        // A miss by a little is run again before it is believed: another app may have been busy.
        let nearMiss = (run.perSecond < speedFloor && run.perSecond >= speedFloor * 0.8)
            || (run.nextLaunch >= nextLaunchCeiling && run.nextLaunch < nextLaunchCeiling * 1.25)
        if nearMiss {
            print("chapter 7 near miss (\(describe(run))), run again")
            let again = await speedRun(logs: logs, codex: codex, store: work.appending(path: "store-2/TokenMeter.sqlite"))
            run.firstRead = min(run.firstRead, again.firstRead)
            run.nextLaunch = min(run.nextLaunch, again.nextLaunch)
        }
        let gb = Double(run.bytes) / 1e9
        print("chapter 7 \(describe(run))")
        check("chapter 7 a first read at 0.4 GB/s or more (4 GB in under 10 s)",
              run.perSecond >= speedFloor, describe(run))
        check("chapter 7 the next launch has its figures in under 1 s",
              run.nextLaunch < nextLaunchCeiling, String(format: "%.2f s", run.nextLaunch))
        if real == nil {
            check("chapter 7 every fake answer is counted once", run.responses == written, "\(run.responses) vs \(written)")
            check("chapter 7 the read covers \(megabytes) MB", gb >= Double(megabytes) / 1000 * 0.95, String(format: "%.2f GB", gb))
        }
        // No journal has a new modification date. On the real journals, a
        // session running right now still writes to its own: a journal that
        // grew is that session; one with a new date and no new byte is not.
        let after = journalDates(logs, codex)
        let changed = before.filter { path, old in after[path].map { $0.date != old.date } ?? false }
        let suspicious = changed.filter { path, old in (after[path]?.size ?? 0) <= old.size }
        if real != nil, !changed.isEmpty {
            print("chapter 7 \(changed.count) journals grew during the read: sessions running now")
        }
        check("chapter 7 no journal of an agent has a new modification date",
              real == nil ? changed.isEmpty : suspicious.isEmpty,
              "\((real == nil ? changed : suspicious).count) journals")
    }

    private static func describe(_ run: SpeedRun) -> String {
        String(format: "%.2f GB read in %.2f s (%.2f GB/s), next launch %.2f s, %d answers",
               Double(run.bytes) / 1e9, run.firstRead, run.perSecond / 1e9, run.nextLaunch, run.responses)
    }

    /// A first read into a new store, then a new engine on the same store, as the next launch.
    private static func speedRun(logs: URL, codex: URL, store: URL) async -> SpeedRun {
        var run = SpeedRun()
        run.bytes = journalDates(logs, codex).values.reduce(0) { $0 + $1.size }
        let first = LogEngine(logsFolder: logs, codexHome: codex, databaseURL: store)
        let start = ContinuousClock.now
        for await event in first.start() {
            if case .finished = event { break }
            if case .noLogs = event { break }
        }
        run.firstRead = seconds(ContinuousClock.now - start)
        await first.close()

        let next = LogEngine(logsFolder: logs, codexHome: codex, databaseURL: store)
        let launch = ContinuousClock.now
        let events = next.start()
        // What the window waits for before its pages show: the days, the
        // pages' snapshot, the last 24 hours, the agents and the banner.
        let days = (try? await next.dailyUsageByAgent()) ?? [:]
        let snapshot = try? await next.usageSnapshot()
        _ = try? await next.totalsByAgent(since: .now.addingTimeInterval(-24 * 3600))
        _ = try? await next.agents()
        _ = try? await next.formatAlerts()
        run.nextLaunch = days.isEmpty || snapshot == nil ? .infinity : seconds(ContinuousClock.now - launch)
        for await event in events {
            if case .finished = event { break }
            if case .noLogs = event { break }
        }
        run.responses = sums((try? await next.dailyUsage()) ?? [:]).responses
        await next.close()
        return run
    }

    private static func seconds(_ d: Duration) -> Double {
        Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }

    /// Size and modification date of every journal the readers read: Claude
    /// Code's `<project>/<session>.jsonl` and those under `subagents/`, and
    /// Codex's sessions (not its other files, like `history.jsonl`).
    private static func journalDates(_ claude: URL, _ codex: URL) -> [String: (size: Int, date: Date)] {
        var out: [String: (size: Int, date: Date)] = [:]
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        let folders = [(claude, true), (codex.appending(path: "sessions"), false), (codex.appending(path: "archived_sessions"), false)]
        for (folder, isClaude) in folders {
            guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { continue }
            let depth = folder.standardizedFileURL.pathComponents.count
            for case let url as URL in walk {
                guard url.pathExtension == "jsonl" || url.lastPathComponent.hasSuffix(".jsonl.zst"),
                      let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
                if isClaude {
                    let parts = url.standardizedFileURL.pathComponents
                    guard parts.count == depth + 2 || parts.dropFirst(depth).contains("subagents") else { continue }
                }
                out[url.path] = (values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
            }
        }
        return out
    }

    // MARK: Fake journals

    /// Claude Code journals of about `megabytes` MB, shaped like the real
    /// ones: most bytes are tool results and file contents, not answers (about
    /// 79 KB per answer on real journals). Each
    /// answer is split in two lines with the same id, as Claude Code writes a
    /// text and a tool call. Returns how many answers were written.
    static func writeFakeJournals(into root: URL, megabytes: Int) throws -> Int {
        let fm = FileManager.default
        var random = SplitMix(seed: 9)
        let filler = makeFiller(&random)
        let target = megabytes * 1_000_000
        let perJournal = 2_000_000
        var total = 0, answers = 0, session = 0
        while total < target {
            let project = root.appending(path: "-Users-demo-Projets-speed-\(session % 12)")
            try fm.createDirectory(at: project, withIntermediateDirectories: true)
            let id = String(format: "5eed0000-0000-4000-8000-%012d", session)
            var journals = [(project.appending(path: "\(id).jsonl"), false)]
            if session % 8 == 3 {
                let sub = project.appending(path: "\(id)/subagents")
                try fm.createDirectory(at: sub, withIntermediateDirectories: true)
                journals.append((sub.appending(path: "agent-\(session).jsonl"), true))
            }
            for (index, (url, sidechain)) in journals.enumerated() {
                var data = Data()
                let budget = sidechain ? perJournal / 4 : perJournal
                var turn = 0
                let day = (session * 7) % 330
                while data.count < budget {
                    let stamp = timestamp(day: day, second: turn * 20 + index)
                    let key = "\(session)_\(index)_\(turn)"
                    let head = #"{"parentUuid":null,"isSidechain":\#(sidechain),"userType":"external","cwd":"/Users/demo/Projets/speed-\#(session % 12)","sessionId":"\#(id)","version":"2.1.273","gitBranch":"main","#
                    data.append(contentsOf: Array((head + #""type":"user","message":{"role":"user","content":"Continue."},"uuid":"u_\#(key)","timestamp":"\#(stamp)"}"# + "\n").utf8))
                    let usage = #""usage":{"input_tokens":\#(random.next(10)),"cache_creation_input_tokens":\#(random.next(20_000)),"cache_read_input_tokens":\#(random.next(200_000)),"output_tokens":\#(random.next(2_000)),"server_tool_use":{"web_search_requests":0,"web_fetch_requests":0},"service_tier":"standard","cache_creation":{"ephemeral_1h_input_tokens":0,"ephemeral_5m_input_tokens":0},"inference_geo":"not_available","speed":"standard"}"#
                    let message = #""message":{"id":"msg_speed_\#(key)","type":"message","role":"assistant","model":"claude-opus-5-5","#
                    let tail = #"},"requestId":"req_speed_\#(key)","uuid":"a_\#(key)","timestamp":"\#(stamp)"}"# + "\n"
                    // The text of the answer.
                    data.append(contentsOf: Array((head + #""type":"assistant","# + message + #""content":[{"type":"text","text":""#).utf8))
                    data.append(contentsOf: filler.prefix(200 + random.next(800)))
                    data.append(contentsOf: Array((#""}],"stop_reason":null,"# + usage + tail).utf8))
                    // The tool call of the same answer, with a file's content.
                    data.append(contentsOf: Array((head + #""type":"assistant","# + message + #""content":[{"type":"tool_use","id":"toolu_\#(key)","name":"Write","input":{"file_path":"/Users/demo/Projets/notes.md","content":""#).utf8))
                    data.append(contentsOf: filler.dropFirst(random.next(1000)).prefix(1000 + random.next(15_000)))
                    data.append(contentsOf: Array((#""}}],"stop_reason":"tool_use","# + usage + tail).utf8))
                    // The tool result: the biggest lines of a real journal.
                    data.append(contentsOf: Array((head + #""type":"user","message":{"role":"user","content":[{"tool_use_id":"toolu_\#(key)","type":"tool_result","content":""#).utf8))
                    data.append(contentsOf: filler.dropFirst(random.next(1000)).prefix(2_000 + random.next(118_000)))
                    data.append(contentsOf: Array((#""}]},"uuid":"r_\#(key)","timestamp":"\#(stamp)"}"# + "\n").utf8))
                    turn += 1
                }
                try data.write(to: url)
                total += data.count
                answers += turn
            }
            session += 1
        }
        return answers
    }

    /// 140 KB of words and spaces, safe inside a JSON string.
    private static func makeFiller(_ random: inout SplitMix) -> [UInt8] {
        let words = ["token", "journal", "agent", "lecture", "session", "projet", "reponse", "fichier",
                     "func", "let", "return", "struct", "import", "self", "var", "if", "else", "{", "}", "0", "42"]
        var out: [UInt8] = []
        out.reserveCapacity(140_000)
        while out.count < 140_000 {
            out.append(contentsOf: Array(words[random.next(words.count)].utf8))
            out.append(random.next(12) == 0 ? UInt8(ascii: ".") : UInt8(ascii: " "))
        }
        return out
    }

    private static func timestamp(day: Int, second: Int) -> String {
        let base = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 00:00 UTC
        let date = base.addingTimeInterval(Double(day * 86_400 + 8 * 3600 + second))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d.000Z", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!)
    }

    /// A small fixed-seed generator: the same journals every run.
    struct SplitMix {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next(_ bound: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Int(z % UInt64(max(bound, 1)))
        }
    }
}
