import AppKit
import TokenMeterKit
import SwiftUI

/// The version of the app that runs, from its Info.plist.
enum AppVersion {
    static var number: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0" }
}

/// A newer version exists (P-031): once a day the app reads `version.json`,
/// a banner says it, and the person copies what to give to their coding agent,
/// or the command.
extension AppModel {
    /// The GitHub account of the releases; test runs have a made-up one, and never go on the network.
    static var releaseAccount: String? { Store.isOverridden ? "example" : ReleaseSource.account }

    /// The check has somewhere to look: without it, Settings shows no switch.
    static var canCheckReleases: Bool { releaseAccount != nil }

    static var updateCommand: String { ReleaseSource.command(account: releaseAccount ?? "") }

    static var updateRequest: String { ReleaseSource.request(account: releaseAccount ?? "") }

    static func makeReleaseChecker() -> ReleaseChecker {
        let defaults: @Sendable () -> UserDefaults = { Preferences.defaults }
        guard Store.isOverridden else { return ReleaseChecker(current: AppVersion.number, defaults: defaults) }
        return ReleaseChecker(account: "example", current: AppVersion.number, defaults: defaults,
                              fetch: { _ in throw URLError(.notConnectedToInternet) })
    }

    /// What is known at launch, then a look every hour: the checker asks only once a day.
    func keepReleaseCurrent() {
        Task {
            while !Task.isCancelled {
                await checkRelease()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    /// Asks when a day has passed and the switch is on, then follows what is known.
    func checkRelease() async {
        await loadRelease()
        await releases.checkIfDue()
        await loadRelease()
    }

    func loadRelease() async {
        guard !holdsRelease else { return }
        let announced = await releases.announced(), newer = await releases.newer()
        if release != announced { release = announced }
        if newerRelease != newer { newerRelease = newer }
    }

    /// « Ignorer cette version »: the banner goes, until the next version.
    func ignoreRelease() {
        guard let version = release?.version else { return }
        release = nil
        Task {
            await releases.ignore(version)
            await loadRelease()
        }
    }

    func copyUpdateRequest() { Clipboard.copy(Self.updateRequest) }

    /// The command does no harm when nothing is new (Homebrew says so): the
    /// menu item copies it at any time.
    func copyUpdateCommand() { Clipboard.copy(Self.updateCommand) }
}

/// The Mac's clipboard. A test run has its own, so it never replaces what
/// the person working on this Mac has just copied.
enum Clipboard {
    static let board: NSPasteboard = Store.isOverridden ? NSPasteboard(name: .init("org.tokenmeter.app.tests")) : .general
    static func copy(_ text: String) {
        board.clearContents()
        board.setString(text, forType: .string)
    }
}

/// A button that copies, then says « Copié » for two seconds.
struct CopyButton: View {
    let title: String
    let help: String
    let action: () -> Void
    @State private var copies = 0
    @State private var copied = false

    var body: some View {
        Button {
            action()
            copies += 1
            copied = true
            AccessibilityNotification.Announcement(Self.done).post()
        } label: {
            // Both words keep their place: the button never changes size.
            ZStack {
                Text(title).opacity(copied ? 0 : 1)
                Label(Self.done, systemImage: "checkmark").opacity(copied ? 1 : 0)
            }
        }
        .accessibilityLabel(title)
        .help(help)
        .task(id: copies) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = false }
        }
    }

    static var done: String { String(localized: "Copied", comment: "On a copy button, just after a click") }
}

/// Says, above every page, that a newer version exists: its number, what
/// changes in one sentence, and how to get it: a button that copies what to
/// give to one's coding agent, and the command for those who use Terminal. It
/// asks for nothing, so it is a banner, not an alert, and one click ignores it.
struct UpdateBanner: View {
    let release: Release
    let command: String
    let copy: () -> Void
    let ignore: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Space.md) {
            Label {
                // Never `.fixedSize` on these texts: it pushed the whole page out of the window.
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(release.title()).fontWeight(.semibold)
                    Text(release.sentence())
                    Text("In Terminal: \(command)", comment: "Banner of a new version; the hole is the command to paste in the Terminal app")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .lineLimit(nil)
            } icon: {
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(Palette.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: Space.sm) {
                CopyButton(title: UpdateText.request, help: UpdateText.requestHelp, action: copy)
                Button(UpdateText.ignore, action: ignore)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(String(localized: "Hide this banner until the next version", comment: "Hover help of Ignore This Version"))
            }
            .fixedSize()
        }
        .font(.callout)
        .padding(Space.md)
        .background(.background.secondary, in: .rect(cornerRadius: Space.sm))
        .overlay(RoundedRectangle(cornerRadius: Space.sm).strokeBorder(.separator))
        .padding(.horizontal, Space.margin)
        .padding(.top, Space.margin)
        .accessibilityElement(children: .contain)
    }
}

enum UpdateText {
    static var request: String { String(localized: "Copy for My Agent", comment: "Button: copies a sentence that asks one's coding agent to install the new version") }
    static var requestMenu: String { String(localized: "Copy Update Request for My Agent", comment: "Menu item: copies a sentence that asks one's coding agent to install the new version") }
    static var copyMenu: String { String(localized: "Copy Update Command", comment: "Menu item: copies the command that installs the new version") }
    static var ignore: String { String(localized: "Ignore This Version", comment: "Button and menu item of the banner of a new version") }
    static var requestHelp: String {
        String(localized: "Copy a sentence, then paste it in Claude Code or Codex: your agent updates Token Meter", comment: "Hover help of Copy for My Agent")
    }
}
