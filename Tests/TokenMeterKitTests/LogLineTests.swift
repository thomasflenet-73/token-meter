import Foundation
import Testing
@testable import TokenMeterKit

@Test func parsesAnAssistantLineWithEveryField() throws {
    let data = TestLines.assistant(model: "claude-fable-5-2", stop: "tool_use", input: 7, output: 11,
                                   write5m: 100, write1h: 200, read: 300, searches: 2, speed: "fast", geo: "us",
                                   timestamp: "2026-11-30T14:03:12.345Z", cwd: "/Users/demo/p")
    let r = try #require(TestLines.parse(data, journal: "p/s.jsonl", offset: 12, session: "s"))
    #expect(r.key == "msg_1|req_1")
    #expect(r.model == "claude-fable-5-2")
    #expect(r.sessionID == "s")
    #expect(!r.isSubagent)
    #expect(r.cwd == "/Users/demo/p")
    #expect(r.tokens == TokenCounts(input: 7, output: 11, cacheWrite5m: 100, cacheWrite1h: 200, cacheRead: 300, webSearches: 2))
    #expect(r.isFast)
    #expect(r.inferenceGeo == "us")
    #expect(r.stopReason == "tool_use")
    #expect(r.timestamp == Date(timeIntervalSince1970: 1_796_047_392.345))
}

@Test func missingStopReasonIsNil() throws {
    let r = try #require(TestLines.parse(TestLines.assistant(stop: nil)))
    #expect(r.stopReason == nil)
}

@Test func syntheticModelIsNotCounted() {
    #expect(TestLines.parse(TestLines.assistant(model: "<synthetic>")) == nil)
}

@Test func brokenJSONIsIgnored() {
    let good = String(decoding: TestLines.assistant(), as: UTF8.self)
    let cut = Data(good.prefix(good.count / 2).utf8)
    #expect(TestLines.parse(cut) == nil)
    #expect(TestLines.parse(Data("{\"type\":\"assistant\",\"usage\" nonsense".utf8)) == nil)
    #expect(TestLines.parse(Data()) == nil)
}

@Test func linesThatAreNotAssistantAnswersAreIgnored() {
    let user = Data(#"{"type":"user","message":{"role":"user","content":"say \"assistant\" and \"usage\""},"timestamp":"2026-11-30T14:03:12.345Z"}"#.utf8)
    #expect(TestLines.parse(user) == nil)
    let attachment = Data(#"{"type":"attachment","attachment":{"type":"x"},"timestamp":"2026-11-30T14:03:12.345Z"}"#.utf8)
    #expect(TestLines.parse(attachment) == nil)
    // An answer without usage gives no response; it is counted apart (next test).
    let noUsage = Data(#"{"type":"assistant","message":{"model":"claude-opus-5-5","id":"m","content":[]},"requestId":"r","timestamp":"2026-11-30T14:03:12.345Z"}"#.utf8)
    #expect(TestLines.parse(noUsage) == nil)
    // a line that mentions both words but whose type is something else
    let other = Data(#"{"type":"system","note":{"role":"assistant","usage":{"input_tokens":1}},"timestamp":"2026-11-30T14:03:12.345Z"}"#.utf8)
    #expect(TestLines.parse(other) == nil)
}

@Test func cacheWritesWithoutDetailCountAsFiveMinutes() throws {
    let r = try #require(TestLines.parse(TestLines.assistant(legacyCacheOnly: 900)))
    #expect(r.tokens.cacheWrite5m == 900)
    #expect(r.tokens.cacheWrite1h == 0)
}

@Test func timestampsWithoutFractionOrWithOffsetParse() {
    #expect(LogLine.parseTimestamp("2026-12-01T00:00:00Z") == Date(timeIntervalSince1970: 1_796_083_200))
    #expect(LogLine.parseTimestamp("2026-12-01T01:00:00+01:00") == Date(timeIntervalSince1970: 1_796_083_200))
    #expect(LogLine.parseTimestamp("2026-02-29T00:00:00Z") != nil) // not validated against the calendar
    #expect(LogLine.parseTimestamp("garbage") == nil)
    #expect(LogLine.parseTimestamp("2026-12-01") == nil)
}

@Test func lineWithoutReadableTimestampIsIgnored() {
    #expect(TestLines.parse(TestLines.assistant(timestamp: "yesterday")) == nil)
}

@Test func emptyIdsCountAsMissing() throws {
    let r = try #require(TestLines.parse(TestLines.assistant(id: "", request: "r"), journal: "j", offset: 3))
    #expect(r.key == "line:j#3")
}

/// Ticket 09: an answer of a real model without any `usage` is a line with
/// tokens the reader no longer finds (a renamed field): unrecognized, with
/// its date. A `<synthetic>` answer, or a user line quoting the word, stays skipped.
@Test func anAnswerWithoutUsageIsUnrecognizedNotSkipped() {
    func outcome(_ text: String) -> String {
        switch LogLine.classify(Data(text.utf8), journal: "j", offset: 0, sessionID: "s", isSubagent: false) {
        case .response: "response"
        case .skipped: "skipped"
        case .repeated: "repeated"
        case .unrecognized(let reason, let at): "\(reason) \(at.map { String(Int($0.timeIntervalSince1970)) } ?? "no date")"
        }
    }
    #expect(outcome(#"{"type":"assistant","message":{"model":"claude-opus-5-5","id":"m","content":[],"token_usage":{"input_tokens":3}},"requestId":"r","timestamp":"2026-12-01T00:00:00Z"}"#)
            == "no usage 1796083200")
    #expect(outcome(#"{"type":"assistant","message":{"model":"<synthetic>","content":[]},"timestamp":"2026-12-01T00:00:00Z"}"#) == "skipped")
    #expect(outcome(#"{"type":"user","message":{"role":"user","content":"\"type\":\"assistant\""},"timestamp":"2026-12-01T00:00:00Z"}"#) == "skipped")
    #expect(outcome(#"{"type":"assistant","message":"text","timestamp":"2026-12-01T00:00:00Z"}"#) == "skipped")
}
