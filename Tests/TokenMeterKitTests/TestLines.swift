import Foundation
@testable import TokenMeterKit

/// Builds journal lines in the real format (field names of Claude Code's logs).
enum TestLines {
    static func assistant(
        id: String? = "msg_1", request: String? = "req_1", model: String = "claude-opus-5-5",
        stop: String? = "end_turn", input: Int = 10, output: Int = 20, write5m: Int = 0, write1h: Int = 0,
        read: Int = 0, searches: Int = 0, speed: String = "standard", geo: String = "not_available",
        timestamp: String = "2026-11-30T14:03:12.345Z", cwd: String = "/Users/demo/proj",
        sessionId: String = "line-session", legacyCacheOnly: Int? = nil
    ) -> Data {
        var message = "\"model\":\"\(model)\""
        if let id { message += ",\"id\":\"\(id)\"" }
        message += ",\"type\":\"message\",\"role\":\"assistant\",\"content\":[{\"type\":\"text\",\"text\":\"hello\"}]"
        message += ",\"stop_reason\":" + (stop.map { "\"\($0)\"" } ?? "null") + ",\"stop_sequence\":null"
        var usage = "\"input_tokens\":\(input),\"cache_creation_input_tokens\":\(legacyCacheOnly ?? (write5m + write1h)),\"cache_read_input_tokens\":\(read),\"output_tokens\":\(output)"
        usage += ",\"server_tool_use\":{\"web_search_requests\":\(searches),\"web_fetch_requests\":0},\"service_tier\":\"standard\""
        if legacyCacheOnly == nil {
            usage += ",\"cache_creation\":{\"ephemeral_1h_input_tokens\":\(write1h),\"ephemeral_5m_input_tokens\":\(write5m)}"
        }
        usage += ",\"inference_geo\":\"\(geo)\",\"iterations\":[],\"speed\":\"\(speed)\""
        var line = "{\"parentUuid\":\"p\",\"isSidechain\":false,\"message\":{\(message),\"usage\":{\(usage)}}"
        if let request { line += ",\"requestId\":\"\(request)\"" }
        line += ",\"type\":\"assistant\",\"uuid\":\"u\",\"timestamp\":\"\(timestamp)\",\"cwd\":\"\(cwd)\",\"sessionId\":\"\(sessionId)\",\"version\":\"1\"}"
        return Data(line.utf8)
    }

    static func parse(_ data: Data, journal: String = "p/s.jsonl", offset: Int = 0,
                      session: String = "s", sub: Bool = false) -> Response? {
        LogLine.parse(data, journal: journal, offset: offset, sessionID: session, isSubagent: sub)
    }

    static func response(key: String = "a|b", stop: String? = "end_turn", output: Int = 20, input: Int = 10,
                         at seconds: TimeInterval = 1_000, session: String = "s", cwd: String? = "/c",
                         model: String = "claude-opus-5-5", fast: Bool = false, geo: String? = nil) -> Response {
        Response(key: key, timestamp: Date(timeIntervalSince1970: seconds), model: model, sessionID: session,
                 isSubagent: false, cwd: cwd, tokens: TokenCounts(input: input, output: output), isFast: fast,
                 inferenceGeo: geo, stopReason: stop)
    }
}
