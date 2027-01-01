import Foundation
import Testing

/// The `token-meter` command (P-030, P-034), run for real in a made-up home
/// folder. What would touch this Mac (open, trash, ps, osascript, codesign,
/// defaults) is replaced by stand-ins that write down what they were asked.
@Suite struct InstallCommandTests {
    /// A home folder, a package as Homebrew lays it out, and the stand-ins.
    private final class Mac {
        let root: URL
        var home: URL { root.appending(path: "home") }
        var package: URL { root.appending(path: "Cellar/token-meter/1.0") }
        var app: URL { home.appending(path: "Applications/Token Meter.app") }
        var support: URL { home.appending(path: "Library/Application Support/Token Meter") }
        var login: URL { home.appending(path: "Library/LaunchAgents/org.tokenmeter.app.login.plist") }
        var trash: URL { home.appending(path: ".Trash") }
        private var tools: URL { root.appending(path: "tools") }
        private var processes: URL { root.appending(path: "processes") }

        init(language: String = "en-US") throws {
            // The real path: the command prints and compares real paths (/var is a link).
            let temporary = URL.temporaryDirectory.appending(path: "command-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
            root = URL(fileURLWithPath: try #require(realpath(temporary.path, nil).map { defer { free($0) }; return String(cString: $0) }))
            for folder in [home, tools, package.appending(path: "bin"), root.appending(path: "bin")] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            let command = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appending(path: "Bundle/token-meter")
            try FileManager.default.copyItem(at: command, to: package.appending(path: "bin/token-meter"))
            // Homebrew puts a relative link in its bin folder.
            try FileManager.default.createSymbolicLink(atPath: root.appending(path: "bin/token-meter").path,
                                                       withDestinationPath: "../Cellar/token-meter/1.0/bin/token-meter")
            try pack("1.0")
            try tool("open", #"echo "open $1" >> "$LOG""#)
            try tool("trash", #"echo "trash $1" >> "$LOG"; mkdir -p "$HOME/.Trash" && mv "$1" "$HOME/.Trash/""#)
            try tool("ps", #"[ ! -e "$HOME/sandboxed" ] || exit 126; cat "$PROCESSES" 2>/dev/null || true"#)
            try tool("osascript", #"for last; do :; done; echo "quit $last" >> "$LOG"; grep -v "^$last " "$PROCESSES" > "$PROCESSES.new"; mv "$PROCESSES.new" "$PROCESSES""#)
            try tool("codesign", #"[ ! -e "$HOME/broken-signature" ]"#)
            try tool("defaults", #"if [ "$1" = read ]; then printf '(\n    "\#(language)",\n    "de-DE"\n)\n'; else echo "defaults $*" >> "$LOG"; fi"#)
        }
        deinit { try? FileManager.default.removeItem(at: root) }

        private func tool(_ name: String, _ body: String) throws {
            let file = tools.appending(path: name)
            try Data("#!/bin/sh\n\(body)\n".utf8).write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }

        /// The app inside the package: an Info.plist and a program.
        func pack(_ version: String, build: String = "1") throws {
            let contents = package.appending(path: "libexec/Token Meter/Contents")
            try? FileManager.default.removeItem(at: contents)
            try FileManager.default.createDirectory(at: contents.appending(path: "MacOS"), withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": "org.tokenmeter.app", "CFBundleShortVersionString": version, "CFBundleVersion": build]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))
            try Data(version.utf8).write(to: contents.appending(path: "MacOS/TokenMeter"))
        }

        /// The programs the stand-in of `ps` shows.
        func run(_ programs: [(pid: Int32, path: String)]) throws {
            try Data(programs.map { "\($0.pid) \($0.path)\n" }.joined().utf8).write(to: processes)
        }

        /// What was asked of the stand-ins since the last call.
        func asked() -> [String] {
            let log = root.appending(path: "log")
            defer { try? FileManager.default.removeItem(at: log) }
            return ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        }

        func write(_ url: URL, _ text: String = "x") throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }

        @discardableResult
        func command(_ arguments: String..., answer: String = "") throws -> (code: Int32, text: String) {
            try command(arguments, answer: answer)
        }

        @discardableResult
        func command(_ arguments: [String], answer: String = "") throws -> (code: Int32, text: String) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [root.appending(path: "bin/token-meter").path] + arguments
            process.environment = ["HOME": home.path, "TOKEN_METER_TEST_TOOLS": tools.path,
                                   "LOG": root.appending(path: "log").path, "PROCESSES": processes.path]
            let input = Pipe(), output = Pipe()
            process.standardInput = input
            process.standardOutput = output
            process.standardError = output
            try process.run()
            input.fileHandleForWriting.write(Data(answer.utf8))
            try input.fileHandleForWriting.close()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        }

        func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
        var installed: String? { try? String(contentsOf: app.appending(path: "Contents/MacOS/TokenMeter"), encoding: .utf8) }
        /// What is in the Applications folder, hidden files included.
        var applications: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: app.deletingLastPathComponent().path)) ?? []).sorted() }
    }

    @Test func firstTimeItCopiesTheAppAndOpensIt() throws {
        let mac = try Mac()
        let result = try mac.command()
        #expect(result.code == 0)
        #expect(result.text == "Token Meter 1.0 is in \(mac.home.path)/Applications.\n")
        #expect(mac.installed == "1.0")
        #expect(mac.asked() == ["open \(mac.app.path)"])
        #expect(mac.applications == [".localized", "Token Meter.app"])   // no leftover of the copy
    }

    @Test func sameVersionItOnlyOpens() throws {
        let mac = try Mac()
        try mac.command()
        _ = mac.asked()
        // A mark inside the installed app: a new copy would lose it.
        try mac.write(mac.app.appending(path: "mark"))
        try mac.run([(41, mac.app.path + "/Contents/MacOS/TokenMeter")])
        let result = try mac.command()
        #expect(result.code == 0 && result.text.isEmpty)
        #expect(mac.exists(mac.app.appending(path: "mark")))
        #expect(mac.asked() == ["open \(mac.app.path)"])   // the running app is not quit
    }

    @Test func newVersionReplacesTheOldOneAndStartsAgain() throws {
        let mac = try Mac()
        try mac.command()
        _ = mac.asked()
        try mac.write(mac.app.appending(path: "mark"))
        try mac.pack("1.1")
        // Another copy of Token Meter runs too: it is not ours to quit.
        try mac.run([(41, mac.app.path + "/Contents/MacOS/TokenMeter"), (42, "/elsewhere/Token Meter.app/Contents/MacOS/TokenMeter")])
        let result = try mac.command()
        #expect(result.code == 0)
        #expect(result.text == "Token Meter 1.1 replaces 1.0 in \(mac.home.path)/Applications.\n")
        #expect(mac.installed == "1.1")
        #expect(!mac.exists(mac.app.appending(path: "mark")))
        #expect(mac.asked() == ["quit 41", "open \(mac.app.path)"])
        #expect(mac.applications == [".localized", "Token Meter.app"])
    }

    @Test func sameVersionBuiltAgainIsCopied() throws {
        let mac = try Mac()
        try mac.command()
        try mac.pack("1.0", build: "2")
        try mac.write(mac.app.appending(path: "mark"))
        try mac.command()
        #expect(!mac.exists(mac.app.appending(path: "mark")))
    }

    @Test func aBadCopyLeavesTheOldAppInPlace() throws {
        let mac = try Mac()
        try mac.command()
        _ = mac.asked()
        try mac.pack("1.1")
        try mac.run([(41, mac.app.path + "/Contents/MacOS/TokenMeter")])
        try mac.write(mac.home.appending(path: "broken-signature"))
        let result = try mac.command()
        #expect(result.code == 1)
        #expect(result.text.contains("brew reinstall token-meter"))
        #expect(mac.installed == "1.0")
        #expect(mac.asked().isEmpty)   // neither quit nor opened
        #expect(mac.applications == [".localized", "Token Meter.app"])
    }

    @Test func theOldWidgetIsStopped() throws {
        let mac = try Mac()
        try mac.command()
        try mac.pack("1.1")
        let widget = Process()
        widget.executableURL = URL(fileURLWithPath: "/bin/sleep")
        widget.arguments = ["60"]
        try widget.run()
        defer { widget.terminate() }
        try mac.run([(widget.processIdentifier, mac.app.path + "/Contents/PlugIns/TokenMeterWidget.appex/Contents/MacOS/TokenMeterWidget")])
        try mac.command()
        widget.waitUntilExit()
        #expect(widget.terminationReason == .uncaughtSignal)
    }

    private func installedWithData(language: String = "en-US") throws -> Mac {
        let mac = try Mac(language: language)
        try mac.command()
        _ = mac.asked()
        try mac.write(mac.login)
        try mac.write(mac.support.appending(path: "TokenMeter.sqlite"))
        for path in ["Preferences/org.tokenmeter.app.plist", "Caches/org.tokenmeter.app/a", "HTTPStorages/org.tokenmeter.app/a"] {
            try mac.write(mac.home.appending(path: "Library/" + path))
        }
        return mac
    }

    /// The answers that keep the data: no, nothing typed, no keyboard at all, anything else.
    @Test(arguments: ["n\n", "\n", "", "maybe\n"]) func uninstallKeepsTheDataUnlessAskedTo(answer: String) throws {
        let mac = try installedWithData()
        try mac.run([(41, mac.app.path + "/Contents/MacOS/TokenMeter")])
        let result = try mac.command("uninstall", answer: answer)
        #expect(result.code == 0)
        #expect(mac.asked() == ["quit 41", "trash \(mac.app.path)"])
        #expect(!mac.exists(mac.app) && !mac.exists(mac.login))
        #expect(mac.exists(mac.support.appending(path: "TokenMeter.sqlite")))
        #expect(mac.exists(mac.home.appending(path: "Library/Preferences/org.tokenmeter.app.plist")))
        #expect(result.text.contains("The data is kept"))
        #expect(result.text.hasSuffix("brew uninstall token-meter\n"))
    }

    @Test(arguments: ["y\n", "Yes\n", "o\n", "oui\n"]) func uninstallErasesTheDataWhenAskedTo(answer: String) throws {
        let mac = try installedWithData(language: "fr-FR")
        let result = try mac.command("uninstall", answer: answer)
        #expect(result.code == 0)
        #expect(!mac.exists(mac.support))
        #expect(mac.exists(mac.trash.appending(path: "Token Meter/TokenMeter.sqlite")))   // the Trash, not gone
        for path in ["Preferences/org.tokenmeter.app.plist", "Caches/org.tokenmeter.app", "HTTPStorages/org.tokenmeter.app"] {
            #expect(!mac.exists(mac.home.appending(path: "Library/" + path)))
        }
        #expect(mac.asked().contains("defaults delete \(mac.home.path)/Library/Preferences/org.tokenmeter.app"))
        #expect(result.text.contains("Effacer aussi ces données ? [o/N]"))
    }

    /// An agent has no keyboard: it says what to do with the data, and what is typed counts for nothing.
    @Test func uninstallAsksNothingWhenToldWhatToDo() throws {
        let keeping = try installedWithData()
        let kept = try keeping.command("uninstall", "--keep-data", answer: "y\n")
        #expect(kept.code == 0 && !kept.text.contains("[y/N]") && kept.text.contains("The data is kept"))
        #expect(!keeping.exists(keeping.app) && !keeping.exists(keeping.login))
        #expect(keeping.exists(keeping.support.appending(path: "TokenMeter.sqlite")))

        let erasing = try installedWithData()
        let erased = try erasing.command("uninstall", "--erase-data", answer: "n\n")
        #expect(erased.code == 0 && !erased.text.contains("[y/N]"))
        #expect(!erasing.exists(erasing.app) && !erasing.exists(erasing.support))
        #expect(erasing.exists(erasing.trash.appending(path: "Token Meter/TokenMeter.sqlite")))
    }

    @Test func statusSaysWhatIsInstalledAndChangesNothing() throws {
        let mac = try Mac(language: "fr-FR")
        func lines(_ installed: String, _ running: String, _ history: String) -> String {
            "package: 1.1 (1)\ninstalled: \(installed)\nrunning: \(running)\napp: \(mac.app.path)\nhistory: \(history)\n"
        }
        try mac.pack("1.1")
        let before = try mac.command("status")
        #expect(before.code == 0 && before.text == lines("none", "no", "none"))
        try mac.pack("1.0")
        try mac.command()
        try mac.pack("1.1")
        try mac.write(mac.support.appending(path: "TokenMeter.sqlite"))
        _ = mac.asked()
        #expect(try mac.command("status").text == lines("1.0 (1)", "no", mac.support.path))
        try mac.run([(41, mac.app.path + "/Contents/MacOS/TokenMeter")])
        #expect(try mac.command("status").text == lines("1.0 (1)", "yes", mac.support.path))
        #expect(mac.installed == "1.0" && mac.asked().isEmpty)
    }

    /// In the sandbox of a coding agent, `ps` is refused: an open app must not be said closed, nor replaced while it runs.
    @Test func inASandboxItSaysSoAndChangesNothing() throws {
        let mac = try installedWithData()
        try mac.pack("1.1")
        try mac.write(mac.home.appending(path: "sandboxed"))
        #expect(try mac.command("status").text.contains("running: unknown"))
        for arguments in [[], ["uninstall", "--keep-data"]] {
            let result = try mac.command(arguments)
            #expect(result.code == 1 && result.text.contains("outside its sandbox"))
        }
        #expect(mac.installed == "1.0" && mac.applications.count == 2 && mac.exists(mac.login) && mac.asked().isEmpty)
    }

    /// « Token Meter » is a plain name: someone else's app may have it.
    @Test(arguments: [[], ["uninstall"]]) func anotherAppOfTheSameNameIsLeftAlone(arguments: [String]) throws {
        let mac = try Mac()
        let info = ["CFBundleIdentifier": "com.example.token-meter", "CFBundleShortVersionString": "3.0", "CFBundleVersion": "1"]
        try mac.write(mac.app.appending(path: "Contents/MacOS/TokenMeter"), "theirs")
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: mac.app.appending(path: "Contents/Info.plist"))
        try mac.run([(41, mac.app.path + "/Contents/MacOS/TokenMeter")])
        let result = arguments.isEmpty ? try mac.command() : try mac.command("uninstall", answer: "y\n")
        #expect(result.code == 1)
        #expect(result.text.contains("Another app is already named Token Meter"))
        #expect(mac.installed == "theirs")
        #expect(try mac.command("status").text.contains("installed: another app has this name\nrunning: no\n"))
        #expect(mac.asked().isEmpty)
    }

    @Test func uninstallTwiceIsFine() throws {
        let mac = try Mac()
        let result = try mac.command("uninstall")
        #expect(result.code == 0)
        #expect(result.text == "Token Meter is not in \(mac.home.path)/Applications.\nTo remove the package too, type: brew uninstall token-meter\n")
        #expect(mac.asked().isEmpty)
    }

    /// A mistyped option never removes anything.
    @Test(arguments: [["remove"], ["uninstall", "--erase"], ["uninstall", "--keep-data", "--erase-data"], ["status", "now"], [""]])
    func anythingElseShowsHowToUseIt(arguments: [String]) throws {
        let mac = try installedWithData()
        let result = try mac.command(arguments)
        #expect(result.code == 2)
        #expect(result.text.contains("token-meter uninstall"))
        #expect(mac.exists(mac.app) && mac.exists(mac.support) && mac.asked().isEmpty)
    }
}
