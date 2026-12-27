import Foundation

/// Counts each answer once (S-001). Claude Code writes one answer on one to
/// three lines, and a resumed session copies lines of another one.
public enum Dedup {
    /// True when `candidate` should replace `current` (same key): the one
    /// with a `stop_reason` wins; if both or neither have one, the one with
    /// more output tokens; on a tie, `current` stays.
    public static func prefers(_ candidate: Response, over current: Response) -> Bool {
        let candidateDone = candidate.stopReason != nil
        let currentDone = current.stopReason != nil
        if candidateDone != currentDone { return candidateDone }
        return candidate.tokens.output > current.tokens.output
    }

    /// Merges two lines of the same answer. Tokens, `stop_reason`, mode, geo,
    /// model, provider and announced cost come from the preferred line; the
    /// timestamp is the older one, and the session and `isSubagent` go with
    /// it (those of `current` on equal dates); key, agent, machine and `cwd`
    /// stay those of `current` (the first line read). Same result whichever order the lines come in,
    /// as far as the counted fields go.
    public static func merge(_ current: Response, _ candidate: Response) -> Response {
        var result = current
        let equal = (candidate.stopReason != nil) == (current.stopReason != nil) && candidate.tokens.output == current.tokens.output
        if !prefers(candidate, over: current), equal, candidate.timestamp < current.timestamp {
            // Two equal lines: what describes the response comes from the older one.
            result.mode = candidate.mode
            result.inferenceGeo = candidate.inferenceGeo
            result.model = candidate.model
            result.provider = candidate.provider
            result.reportedCost = candidate.reportedCost
        }
        if prefers(candidate, over: current) {
            result.tokens = candidate.tokens
            result.stopReason = candidate.stopReason
            result.mode = candidate.mode
            result.inferenceGeo = candidate.inferenceGeo
            result.model = candidate.model
            result.provider = candidate.provider
            result.reportedCost = candidate.reportedCost
        }
        // The session goes with the oldest timestamp (a copy dated later
        // never takes its parent's response); on equal dates, the first read.
        if candidate.timestamp < current.timestamp {
            result.sessionID = candidate.sessionID
            result.isSubagent = candidate.isSubagent
        }
        result.timestamp = min(current.timestamp, candidate.timestamp)
        return result
    }

    /// Dedups lines read in order, across all journals. Keeps the order in
    /// which each key first appeared.
    public static func unique(_ lines: some Sequence<Response>) -> [Response] {
        var result: [Response] = []
        var index: [String: Int] = [:]
        for line in lines {
            if let at = index[line.key] {
                result[at] = merge(result[at], line)
            } else {
                index[line.key] = result.count
                result.append(line)
            }
        }
        return result
    }
}
