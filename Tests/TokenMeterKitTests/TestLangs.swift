import Foundation
@testable import TokenMeterKit

/// Fixed languages and regions for tests, so no test depends on the Mac it runs on.
///
/// The catalog `Localization/Localizable.xcstrings` is compiled once, with
/// `xcstringstool`, into a temporary folder. Each `Lang` reads one `.lproj`
/// from there, on the Paris clock.
enum Langs {
    /// French words, French region: "12,40 $", "mardi 1 décembre 2026", weeks from Monday.
    static let fr = make(language: "fr", locale: "fr_FR")
    /// English words, American region: "$12.40", "Tuesday, December 1, 2026", weeks from Sunday.
    static let enUS = make(language: "en", locale: "en_US")
    /// English words, French region: "$12,40", "Tuesday 1 December 2026", weeks from Monday.
    static let enFR = make(language: "en", locale: "en_FR")

    static let paris = TimeZone(identifier: "Europe/Paris")!

    private static let compiled: URL = {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let catalog = root.appending(path: "Localization/Localizable.xcstrings")
        let out = FileManager.default.temporaryDirectory
            .appending(path: "TokenMeter-test-strings-\(ProcessInfo.processInfo.processIdentifier)")
        try? FileManager.default.removeItem(at: out)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["xcstringstool", "compile", catalog.path, "--output-directory", out.path]
        try? process.run()
        process.waitUntilExit()
        precondition(process.terminationStatus == 0, "the catalog of words does not compile")
        return out
    }()

    private static func make(language: String, locale: String) -> Lang {
        let folder = compiled.appending(path: "\(language).lproj")
        guard let bundle = Bundle(path: folder.path) else { fatalError("no \(language).lproj in the compiled catalog") }
        let lang = Lang(bundle: bundle, locale: Locale(identifier: locale))
        return lang.with(timeZone: paris)
    }

    /// The same language with its calendar: for code that takes a `Calendar`.
    static func calendar(_ lang: Lang) -> Calendar { lang.calendar }
}
