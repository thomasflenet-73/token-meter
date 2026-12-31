import Foundation

/// The file that opens Token Meter at login (P-003): a classic launch agent in
/// `~/Library/LaunchAgents`, written and removed by the app.
///
/// Not Apple's `SMAppService`: for an app signed without a certificate, macOS
/// keeps the fingerprint of the version that was registered and refuses to
/// start the next one ("Launch Constraint Violation"), even registered again.
/// This file names the program by its path, so it keeps working after an update.
///
/// Writing it starts nothing, and removing it stops nothing: macOS reads it at
/// the next login. It runs `TokenMeter --login`, which opens the app without a
/// window and quits (`LoginRelay`).
public struct LoginAgent: Sendable {
    public static let label = "org.tokenmeter.app.login"
    public static let argument = "--login"
    public static let standardFolder = URL.libraryDirectory.appending(path: "LaunchAgents", directoryHint: .isDirectory)

    /// Where the file goes: `standardFolder`, or a test's own folder.
    public let folder: URL
    /// The program inside the app.
    public let program: URL

    public init(folder: URL, program: URL) {
        self.folder = folder
        self.program = program
    }

    public var file: URL { folder.appending(path: Self.label + ".plist", directoryHint: .notDirectory) }

    public var isInstalled: Bool { FileManager.default.fileExists(atPath: file.path) }

    private var content: [String: Any] {
        ["Label": Self.label,
         "ProgramArguments": [program.path, Self.argument],
         "RunAtLoad": true,
         "LimitLoadToSessionType": "Aqua",
         // System Settings then shows it under the app's name.
         "AssociatedBundleIdentifiers": "org.tokenmeter.app"]
    }

    public func install() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: content, format: .xml, options: 0).write(to: file, options: .atomic)
    }

    public func remove() throws {
        guard isInstalled else { return }
        try FileManager.default.removeItem(at: file)
    }

    /// The app moved since the file was written: the file follows it. Does
    /// nothing when the file is right, absent (the person's choice), or names
    /// another copy of the app that is still there.
    @discardableResult
    public func followApp() throws -> Bool {
        let written = NSDictionary(contentsOf: file)
        guard isInstalled, written != content as NSDictionary else { return false }
        if let other = (written?["ProgramArguments"] as? [String])?.first, other != program.path,
           FileManager.default.fileExists(atPath: other) { return false }
        try install()
        return true
    }
}
