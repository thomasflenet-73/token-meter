import Foundation
import Testing
@testable import TokenMeterKit

/// The file that opens Token Meter at login (P-003).
@Suite struct LoginAgentTests {
    private func agent(_ program: String = "/Applications/Token Meter.app/Contents/MacOS/TokenMeter", in folder: URL? = nil) -> LoginAgent {
        LoginAgent(folder: folder ?? URL.temporaryDirectory.appending(path: "login-\(UUID().uuidString)/LaunchAgents"),
                   program: URL(fileURLWithPath: program))
    }

    @Test func installedItRunsTheProgramAtLogin() throws {
        let agent = agent()
        defer { try? FileManager.default.removeItem(at: agent.folder.deletingLastPathComponent()) }
        #expect(!agent.isInstalled)
        try agent.install()   // the folder does not exist yet, as on a new Mac
        #expect(agent.isInstalled)
        let plist = try #require(NSDictionary(contentsOf: agent.file))
        #expect(plist["Label"] as? String == LoginAgent.label)
        #expect(plist["ProgramArguments"] as? [String] == [agent.program.path, "--login"])
        #expect(plist["RunAtLoad"] as? Bool == true)
        #expect(plist["KeepAlive"] == nil)   // quitting Token Meter quits it for real
    }

    @Test func removedItLeavesNothingAndRemovingTwiceIsFine() throws {
        let agent = agent()
        defer { try? FileManager.default.removeItem(at: agent.folder.deletingLastPathComponent()) }
        try agent.install()
        try agent.remove()
        #expect(!agent.isInstalled)
        try agent.remove()
        #expect(try FileManager.default.contentsOfDirectory(atPath: agent.folder.path).isEmpty)
    }

    @Test func itFollowsAnAppThatMovedAndNeverComesBackAlone() throws {
        let old = agent()
        defer { try? FileManager.default.removeItem(at: old.folder.deletingLastPathComponent()) }
        let moved = agent("/Users/demo/Applications/Token Meter.app/Contents/MacOS/TokenMeter", in: old.folder)
        #expect(try !moved.followApp())
        #expect(!moved.isInstalled)   // turned off: a launch never turns it on
        try old.install()
        #expect(try !old.followApp())   // already right: not written again
        #expect(try moved.followApp())
        #expect((NSDictionary(contentsOf: moved.file)?["ProgramArguments"] as? [String])?.first == moved.program.path)
    }

    @Test func openingAnotherCopyDoesNotTakeItsPlace() throws {
        let folder = URL.temporaryDirectory.appending(path: "login-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let program = folder.appending(path: "TokenMeter")
        let first = agent(program.path, in: folder)
        try first.install()
        try Data().write(to: program)   // the first copy is still there
        #expect(try !agent(in: folder).followApp())
        #expect((NSDictionary(contentsOf: first.file)?["ProgramArguments"] as? [String])?.first == program.path)
    }

    @Test func aFolderThatCannotBeWrittenFails() throws {
        let blocked = URL.temporaryDirectory.appending(path: "login-\(UUID().uuidString)")
        try Data().write(to: blocked)   // a file where the folder should be
        defer { try? FileManager.default.removeItem(at: blocked) }
        #expect(throws: (any Error).self) { try agent(in: blocked).install() }
    }
}
