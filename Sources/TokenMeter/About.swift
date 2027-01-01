import AppKit
import SwiftUI

/// Token Meter > About Token Meter: the version, the license, the projects it
/// builds on, and that it has no link with the publishers it names.
struct AboutView: View {
    @State private var showsTexts = false
    /// Read from the app itself, so the texts are the ones it ships with.
    private let texts = LicenseText.all()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.lg) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(verbatim: "Token Meter")
                        .font(TextStyle.section)
                        .accessibilityAddTraits(.isHeader)
                    Text("Version \(AppVersion.number) (\(AppVersion.build)), MIT License")
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            .padding(Space.margin)
            .gridProbe("title", area: "about")
            Text("Not affiliated with Anthropic, OpenAI, Google, GitHub or the other publishers named.")
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Space.margin)
                .padding(.bottom, Space.margin)
                .gridProbe("link", area: "about")
            Divider()
            ScrollView {
                Group { if showsTexts { licenses } else { credits } }
                    .padding(Space.margin)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: 320)
            Divider()
            HStack {
                Spacer()
                Button(showsTexts ? String(localized: "Show Credits", comment: "About: button back to the credits")
                                  : String(localized: "Show Licenses", comment: "About: button that shows the text of the licenses")) { showsTexts.toggle() }
            }
            .padding(Space.margin)
        }
        .frame(width: 480)
        .gridArea("about")
        .noInitialFocus()
    }

    private var credits: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Token Meter Builds On")
                .font(TextStyle.cardTitle)
                .accessibilityAddTraits(.isHeader)
            ForEach(Credit.all) { credit in
                VStack(alignment: .leading, spacing: Space.xs) {
                    // Outside the sentence under it: a link inside a combined element would be lost.
                    Link(credit.name, destination: credit.page)
                        .foregroundStyle(Palette.accentText)
                        .pointerStyle(.link)
                        .help(credit.page.absoluteString)
                        .accessibilityHint(credit.page.host() ?? "")
                    Text(credit.what)
                        .font(TextStyle.note)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var licenses: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            ForEach(texts) { license in
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text(verbatim: license.name)
                        .font(TextStyle.cardTitle)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: license.text)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
        }
    }
}

/// A project Token Meter builds on, as `CREDITS.md` says it in full.
private struct Credit: Identifiable {
    let name: String
    let page: URL
    let what: String
    var id: String { name }

    static let all = [
        Credit(name: "BAMA", page: URL(string: "https://github.com/daveebbelaar/bama")!,
               what: String(localized: "By Dave Ebbelaar, MIT License. The way the project is laid out, built and checked.", comment: "About: credit")),
        Credit(name: "ccusage", page: URL(string: "https://github.com/ryoppippi/ccusage")!,
               what: String(localized: "By ryoppippi, MIT License. The rules for reading the logs of Claude Code and Codex, written again in Swift.", comment: "About: credit")),
        Credit(name: "Codex", page: URL(string: "https://github.com/openai/codex")!,
               what: String(localized: "By OpenAI, Apache 2.0 License. Its code says how its logs are written. None of it is copied.", comment: "About: credit")),
        Credit(name: "Zstandard", page: URL(string: "https://github.com/facebook/zstd")!,
               what: String(localized: "By Meta, BSD License. Its decoder comes with the app, to read compressed logs.", comment: "About: credit")),
        Credit(name: "models.dev", page: URL(string: "https://github.com/sst/models.dev")!,
               what: String(localized: "MIT License. The price table, downloaded once a day.", comment: "About: credit")),
        Credit(name: "LiteLLM", page: URL(string: "https://github.com/BerriAI/litellm")!,
               what: String(localized: "By Berri AI, MIT License. The prices models.dev does not have.", comment: "About: credit")),
    ]
}

/// The text of a license that must travel with the app.
struct LicenseText: Identifiable {
    let name: String
    let text: String
    var id: String { name }

    static func all(in bundle: Bundle = .main) -> [LicenseText] {
        func read(_ file: String) -> String? {
            bundle.resourceURL.flatMap { try? String(contentsOf: $0.appending(path: file), encoding: .utf8) }?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // BAMA's own text is the first one CREDITS.md quotes.
        let bama = read("CREDITS.md").map { $0.components(separatedBy: "```") }.flatMap { $0.count > 2 ? $0[1] : nil }?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return [("Token Meter", read("LICENSE.txt")), ("BAMA", bama), ("Zstandard", read("Zstandard-LICENSE.txt"))]
            .compactMap { name, text in text.map { LicenseText(name: name, text: $0) } }
    }
}

/// Token Meter > About Token Meter, in the place of macOS's own panel.
struct AboutCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Token Meter") { openWindow(id: AboutCommands.window) }
        }
    }

    static let window = "about"
}
