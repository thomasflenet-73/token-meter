import Foundation
import Testing
@testable import TokenMeterKit

/// P-020: the agents Token Meter cannot read, found by their app or command.
struct FirstLaunchTests {
    private let home = URL(fileURLWithPath: "/Users/demo", isDirectory: true)

    @Test func anInstalledAgentIsFoundByItsAppOrItsCommand() {
        func found(_ paths: Set<String>) -> [UnreadableAgent] { UnreadableAgent.installed(home: home) { paths.contains($0) } }
        #expect(found([]).isEmpty)
        #expect(found(["/Applications/Cursor.app"]) == [.cursor])
        #expect(found(["/Users/demo/Applications/Kiro.app", "/Users/demo/.amp/bin/amp"]) == [.kiro, .amp])
        #expect(found(["/opt/homebrew/bin/devin", "/Applications/Warp.app", "/Applications/Windsurf.app"]) == [.warp, .devin, .windsurf])
        // A settings folder left behind, or written by another tool, is not the agent.
        #expect(found(["/Users/demo/.cursor", "/Users/demo/.config/amp"]).isEmpty)
    }

    @Test func eachOneHasItsReasonInBothLanguages() {
        for agent in UnreadableAgent.allCases {
            let french = agent.reason(Langs.fr), english = agent.reason(Langs.enUS)
            #expect(french != english && french.hasSuffix(".") && english.hasSuffix("."))
        }
    }
}
