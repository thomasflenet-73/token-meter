import Foundation
import Testing
@testable import TokenMeterKit

// S-001: count each answer once.

@Test func threeLinesOfOneAnswerGiveOneResponse() {
    let line = TestLines.assistant()
    let lines = [0, 1, 2].compactMap { TestLines.parse(line, offset: $0 * 500) }
    #expect(lines.count == 3)
    let result = Dedup.unique(lines)
    #expect(result.count == 1)
    #expect(result[0].key == "msg_1|req_1")
    #expect(result[0].tokens.output == 20)
}

@Test func draftThenFinalKeepsTheFinalTokens() {
    let draft = TestLines.parse(TestLines.assistant(stop: nil, output: 5, timestamp: "2026-11-30T14:03:10.000Z"))!
    let final = TestLines.parse(TestLines.assistant(stop: "end_turn", output: 380, timestamp: "2026-11-30T14:03:20.000Z"))!
    let result = Dedup.unique([draft, final])
    #expect(result.count == 1)
    #expect(result[0].tokens.output == 380)
    #expect(result[0].stopReason == "end_turn")
}

@Test func finalThenDraftKeepsTheFinalTokens() {
    let draft = TestLines.parse(TestLines.assistant(stop: nil, output: 5, timestamp: "2026-11-30T14:03:10.000Z"))!
    let final = TestLines.parse(TestLines.assistant(stop: "end_turn", output: 380, timestamp: "2026-11-30T14:03:20.000Z"))!
    let result = Dedup.unique([final, draft])
    #expect(result.count == 1)
    #expect(result[0].tokens.output == 380)
    #expect(result[0].stopReason == "end_turn")
}

@Test func mergedTimestampIsTheOldest() {
    let early = TestLines.response(stop: nil, output: 5, at: 100)
    let late = TestLines.response(stop: "end_turn", output: 380, at: 900)
    #expect(Dedup.merge(early, late).timestamp == Date(timeIntervalSince1970: 100))
    #expect(Dedup.merge(late, early).timestamp == Date(timeIntervalSince1970: 100))
}

@Test func lineWithoutRequestIdOrMessageIdIsCountedAloneAndNeverMerged() {
    let data = TestLines.assistant(request: nil)
    let a = TestLines.parse(data, journal: "p/s.jsonl", offset: 0)!
    let b = TestLines.parse(data, journal: "p/s.jsonl", offset: 700)!
    #expect(a.key == "line:p/s.jsonl#0")
    #expect(b.key == "line:p/s.jsonl#700")
    #expect(Dedup.unique([a, b]).count == 2)

    let noMessageID = TestLines.parse(TestLines.assistant(id: nil), journal: "p/t.jsonl", offset: 42)!
    #expect(noMessageID.key == "line:p/t.jsonl#42")
}

@Test func subagentResponsesAreCountedAndAttachedToTheParentSession() {
    let data = TestLines.assistant(id: "msg_sub", request: "req_sub", sessionId: "some-other-session")
    // A reader gives the parent folder's name as session for a subagent journal.
    let r = TestLines.parse(data, journal: "p/parent-session/subagents/agent-1.jsonl", session: "parent-session", sub: true)!
    #expect(r.isSubagent)
    #expect(r.sessionID == "parent-session")
    let main = TestLines.parse(TestLines.assistant(id: "m2", request: "r2"), session: "parent-session")!
    #expect(Dedup.unique([main, r]).count == 2)
}

@Test func preferenceRules() {
    let done = TestLines.response(stop: "end_turn", output: 10)
    let draft = TestLines.response(stop: nil, output: 500)
    #expect(Dedup.prefers(done, over: draft))        // a stop_reason beats more tokens
    #expect(!Dedup.prefers(draft, over: done))
    let bigger = TestLines.response(stop: "end_turn", output: 11)
    #expect(Dedup.prefers(bigger, over: done))       // both finished: more output
    #expect(!Dedup.prefers(done, over: bigger))
    let bigDraft = TestLines.response(stop: nil, output: 501)
    #expect(Dedup.prefers(bigDraft, over: draft))    // neither finished: more output
    #expect(!Dedup.prefers(TestLines.response(output: 10), over: done)) // tie: current stays
}

@Test func mergeKeepsFirstLineIdentityAndPreferredLineCounts() {
    let first = TestLines.response(stop: nil, output: 5, session: "first", cwd: "/first", model: "claude-opus-5-5")
    let second = TestLines.response(stop: "end_turn", output: 380, session: "second", cwd: "/second",
                                    model: "claude-opus-5", fast: true, geo: "us")
    let merged = Dedup.merge(first, second)
    #expect(merged.sessionID == "first")
    #expect(merged.cwd == "/first")
    #expect(merged.key == first.key)
    #expect(merged.model == "claude-opus-5")
    #expect(merged.isFast)
    #expect(merged.inferenceGeo == "us")
    #expect(merged.tokens.output == 380)
}

@Test func uniqueKeepsFirstSeenOrder() {
    let r = [TestLines.response(key: "b|1"), TestLines.response(key: "a|1"), TestLines.response(key: "b|1")]
    #expect(Dedup.unique(r).map(\.key) == ["b|1", "a|1"])
}
