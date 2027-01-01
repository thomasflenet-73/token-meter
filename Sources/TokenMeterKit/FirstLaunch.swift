import Foundation

// The first launch (P-020): what Token Meter finds on this Mac before it has
// read anything, and the agents it cannot read.

/// An agent Token Meter can read, and what it has on this Mac (`LogEngine.survey`).
public struct AgentFound: Sendable, Equatable, Identifiable {
    public var id: AgentID
    public var name: String
    /// The folders Token Meter looks in, existing or not.
    public var folders: [String]
    public var sessions: Int

    public init(id: AgentID, name: String, folders: [String], sessions: Int) {
        self.id = id
        self.name = name
        self.folders = folders
        self.sessions = sessions
    }
}

/// An agent people may have whose tokens Token Meter cannot show. It is
/// named, with the reason, so nobody takes its absence for a zero.
public enum UnreadableAgent: String, CaseIterable, Sendable, Identifiable {
    case cursor, warp, kiro, devin, windsurf, amp

    public var id: String { rawValue }

    /// A proper name, the same in every language.
    public var name: String {
        switch self {
        case .cursor: "Cursor"
        case .warp: "Warp"
        case .kiro: "Kiro"
        case .devin: "Devin"
        case .windsurf: "Windsurf"
        case .amp: "Amp"
        }
    }

    /// Why, in one sentence. Each agent has its own reason
    /// (docs/REGLES.md, « Les agents que Token Meter ne lit pas »).
    public func reason(_ lang: Lang = .current) -> String {
        switch self {
        case .cursor: lang.text("Its token counts stay on Cursor’s servers.", comment: "Why Token Meter cannot read Cursor")
        case .warp: lang.text("It writes a total per conversation, not the tokens of each response.", comment: "Why Token Meter cannot read Warp")
        case .kiro: lang.text("It counts credits, not tokens.", comment: "Why Token Meter cannot read Kiro")
        case .amp: lang.text("Its recent versions keep their conversations online.", comment: "Why Token Meter cannot read Amp")
        case .devin, .windsurf: lang.text("Token Meter does not know how to read it yet.", comment: "Why Token Meter cannot read Devin or Windsurf")
        }
    }

    /// Where its app or its command is when it is installed. Never a settings
    /// folder: other tools write in `~/.cursor`, and one outlives its agent.
    func places(home: URL) -> [URL] {
        func apps(_ name: String) -> [URL] {
            [URL(fileURLWithPath: "/Applications/\(name).app"), home.appending(path: "Applications/\(name).app")]
        }
        func commands(_ name: String) -> [URL] {
            [home.appending(path: ".local/bin/\(name)"), URL(fileURLWithPath: "/opt/homebrew/bin/\(name)"), URL(fileURLWithPath: "/usr/local/bin/\(name)")]
        }
        return switch self {
        case .cursor: apps("Cursor") + commands("cursor-agent")
        case .warp: apps("Warp")
        case .kiro: apps("Kiro") + commands("kiro-cli")
        case .devin: apps("Devin") + commands("devin")
        case .windsurf: apps("Windsurf")
        case .amp: apps("Amp") + commands("amp") + [home.appending(path: ".amp/bin/amp")]
        }
    }

    /// Those installed on this Mac.
    public static func installed(home: URL = URL.homeDirectory,
                                 exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> [UnreadableAgent] {
        allCases.filter { $0.places(home: home).contains { exists($0.path) } }
    }
}
