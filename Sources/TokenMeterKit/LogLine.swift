import Foundation

/// Reads one line of a Claude Code journal (S-001).
public enum LogLine {
    /// nil when the line is not a counted answer: not an assistant line, no
    /// `message.usage`, model `<synthetic>`, broken JSON, or no readable
    /// timestamp. `line` has no trailing newline; `offset` is the position of
    /// its first byte in the journal. Never throws.
    public static func parse(_ line: Data, journal: String, offset: Int, sessionID: String, isSubagent: Bool) -> Response? {
        if case .response(let r) = classify(line, journal: journal, offset: offset, sessionID: sessionID, isSubagent: isSubagent) {
            return r
        }
        return nil
    }

    /// What a line gives. A line is unrecognized when it seems to carry
    /// tokens (it says `"assistant"` and `"usage"`) and is broken JSON, or is
    /// an assistant answer with a usage but no model, no readable timestamp,
    /// or a usage of an unknown shape. Other lines are skipped: they never
    /// held tokens (a user line, an answer with no usage, `<synthetic>`).
    static func classify(_ line: Data, journal: String, offset: Int, sessionID: String, isSubagent: Bool) -> LineOutcome {
        // Cheap byte searches first: most lines (user, attachment, system...)
        // and the biggest ones are not answers, and never reach the decoder.
        guard contains(line, assistantMarker) else { return .skipped }
        guard contains(line, usageMarker) else { return answerWithoutUsage(line) }
        guard let raw = try? decoder.decode(RawLine.self, from: line) else {
            // Valid JSON of another shape (a line whose `message` is text, say)
            // is not an answer. Broken JSON may have been one.
            if let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                return object["type"] as? String == "assistant"
                    ? .unrecognized(reason: "unknown shape", at: (object["timestamp"] as? String).flatMap(parseTimestamp))
                    : .skipped
            }
            return .unrecognized(reason: "broken JSON", at: nil)
        }
        guard raw.type == "assistant", let message = raw.message, let usage = message.usage else { return .skipped }
        guard message.model != "<synthetic>" else { return .skipped }
        let timestamp = raw.timestamp.flatMap(parseTimestamp)
        guard let model = message.model, !model.isEmpty else { return .unrecognized(reason: "no model", at: timestamp) }
        guard let timestamp else { return .unrecognized(reason: "no timestamp", at: nil) }
        // Ticket 09: a usage with none of the counters Token Meter knows is a
        // usage whose fields were renamed, not an answer of 0 tokens.
        guard usage.input_tokens != nil || usage.output_tokens != nil
                || usage.cache_creation_input_tokens != nil || usage.cache_read_input_tokens != nil else {
            return .unrecognized(reason: "unknown usage", at: timestamp)
        }

        let key: String
        if let id = message.id, !id.isEmpty, let request = raw.requestId, !request.isEmpty {
            key = "\(id)|\(request)"
        } else {
            key = "line:\(journal)#\(offset)"
        }

        // `cache_creation` splits the writes by lifetime. Without it, the
        // whole `cache_creation_input_tokens` is a 5-minute write.
        let write5m: Int
        let write1h: Int
        if let split = usage.cache_creation {
            write5m = split.ephemeral_5m_input_tokens ?? 0
            write1h = split.ephemeral_1h_input_tokens ?? 0
        } else {
            write5m = usage.cache_creation_input_tokens ?? 0
            write1h = 0
        }
        let tokens = TokenCounts(
            input: usage.input_tokens ?? 0,
            output: usage.output_tokens ?? 0,
            cacheWrite5m: write5m,
            cacheWrite1h: write1h,
            cacheRead: usage.cache_read_input_tokens ?? 0,
            webSearches: usage.server_tool_use?.web_search_requests ?? 0)

        return .response(Response(
            key: key, timestamp: timestamp, model: model, sessionID: sessionID, isSubagent: isSubagent,
            cwd: raw.cwd, tokens: tokens, isFast: usage.speed == "fast",
            inferenceGeo: usage.inference_geo, stopReason: message.stop_reason,
            agent: .claudeCode, machine: Machine.local, provider: "anthropic", precision: .exact))
    }

    // MARK: Decoding

    private struct RawLine: Decodable {
        var type: String?
        var timestamp: String?
        var requestId: String?
        var cwd: String?
        var message: RawMessage?
    }

    private struct RawMessage: Decodable {
        var id: String?
        var model: String?
        var stop_reason: String?
        var usage: RawUsage?
    }

    private struct RawUsage: Decodable {
        var input_tokens: Int?
        var output_tokens: Int?
        var cache_creation_input_tokens: Int?
        var cache_read_input_tokens: Int?
        var cache_creation: RawCacheCreation?
        var server_tool_use: RawServerToolUse?
        var speed: String?
        var inference_geo: String?
    }

    private struct RawCacheCreation: Decodable {
        var ephemeral_5m_input_tokens: Int?
        var ephemeral_1h_input_tokens: Int?
    }

    private struct RawServerToolUse: Decodable {
        var web_search_requests: Int?
    }

    private static let decoder = JSONDecoder()
    private static let assistantMarker = Array("\"assistant\"".utf8)
    private static let assistantTypeMarker = Array("\"type\":\"assistant\"".utf8)

    /// An answer of Claude Code with no `usage` at all (ticket 09). On the
    /// real journals of the Mac of departure, every answer has
    /// one: an answer without it is the sign that the
    /// tokens moved elsewhere, so it is unrecognized, never skipped in
    /// silence. Only an assistant line whose `message` is an object, from a
    /// real model, counts; the rest (a user line that quotes the word) is
    /// skipped. Decoded only when the cheap search finds `"type":"assistant"`.
    private static func answerWithoutUsage(_ line: Data) -> LineOutcome {
        guard contains(line, assistantTypeMarker),
              let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "assistant",
              let message = object["message"] as? [String: Any],
              message["model"] as? String != "<synthetic>" else { return .skipped }
        return .unrecognized(reason: "no usage", at: (object["timestamp"] as? String).flatMap(parseTimestamp))
    }
    private static let usageMarker = Array("\"usage\"".utf8)

    private static func contains(_ data: Data, _ needle: [UInt8]) -> Bool {
        data.withUnsafeBytes { hay -> Bool in
            needle.withUnsafeBytes { n -> Bool in
                guard let h = hay.baseAddress, let p = n.baseAddress, hay.count >= n.count else { return false }
                return memmem(h, hay.count, p, n.count) != nil
            }
        }
    }

    // MARK: Timestamps

    /// "2026-11-30T14:03:12.345Z" (the fraction is optional) to an instant.
    /// Hand-written: the ISO formatter is the slowest part of a parse.
    static func parseTimestamp(_ text: String) -> Date? {
        var s = text
        return s.withUTF8 { b -> Date? in
            func num(_ from: Int, _ count: Int) -> Int? {
                guard from + count <= b.count else { return nil }
                var v = 0
                for i in from..<(from + count) {
                    let c = Int(b[i]) - 48
                    guard c >= 0, c <= 9 else { return nil }
                    v = v * 10 + c
                }
                return v
            }
            guard b.count >= 20, b[4] == 45, b[7] == 45, b[10] == 84, b[13] == 58, b[16] == 58,
                  let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2),
                  let h = num(11, 2), let mi = num(14, 2), let sec = num(17, 2),
                  (1...12).contains(mo), (1...31).contains(d), h < 24, mi < 60, sec < 61
            else { return nil }
            var i = 19
            var fraction = 0.0
            if i < b.count, b[i] == 46 {
                i += 1
                var scale = 0.1
                while i < b.count, b[i] >= 48, b[i] <= 57 {
                    fraction += Double(b[i] - 48) * scale
                    scale /= 10
                    i += 1
                }
            }
            var offsetSeconds = 0
            if i < b.count {
                if b[i] == 90 {
                    i += 1
                } else if b[i] == 43 || b[i] == 45 {
                    let sign = b[i] == 45 ? -1 : 1
                    guard let oh = num(i + 1, 2) else { return nil }
                    let om = (i + 3 < b.count && b[i + 3] == 58) ? num(i + 4, 2) : num(i + 3, 2)
                    offsetSeconds = sign * (oh * 3600 + (om ?? 0) * 60)
                    i = b.count
                }
            }
            guard i == b.count || offsetSeconds != 0 else { return nil }
            // Days from civil (Howard Hinnant).
            let yy = mo <= 2 ? y - 1 : y
            let era = (yy >= 0 ? yy : yy - 399) / 400
            let yoe = yy - era * 400
            let doy = (153 * (mo + (mo > 2 ? -3 : 9)) + 2) / 5 + d - 1
            let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
            let days = era * 146_097 + doe - 719_468
            let seconds = Double(days * 86_400 + h * 3600 + mi * 60 + sec - offsetSeconds)
            return Date(timeIntervalSince1970: seconds + fraction)
        }
    }
}
