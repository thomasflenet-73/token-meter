import AppKit
import TokenMeterKit
import SwiftUI

/// Help > Report a Problem (P-035): the last errors kept on this Mac, and the
/// text the person reads, then copies. Nothing leaves the Mac by itself.
extension AppModel {
    static let problemsKey = "problems.last"

    static var problems: [Problem] {
        get { Preferences.defaults.data(forKey: problemsKey).flatMap { try? JSONDecoder().decode([Problem].self, from: $0) } ?? [] }
        set { Preferences.defaults.set(try? JSONEncoder().encode(newValue), forKey: problemsKey) }
    }

    func note(_ problem: Problem) { Self.problems = Problem.adding(problem, to: Self.problems) }

    /// Runs something the person asked for; a failure is kept for the report, then thrown on.
    func noting<T>(_ doing: Problem.Doing, _ work: () async throws -> T) async throws -> T {
        do { return try await work() } catch {
            note(Problem(error, doing: doing))
            throw error
        }
    }

    /// The reports macOS keeps when an app quits unexpectedly. A test run reads APP_CRASHES, or none.
    private static var crashFolder: URL? {
        guard Store.isOverridden else {
            return URL.homeDirectory.appending(path: "Library/Logs/DiagnosticReports", directoryHint: .isDirectory)
        }
        return ProcessInfo.processInfo.environment["APP_CRASHES"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }
    }

    func problemReport() async -> ProblemReport {
        // Not `loadAgents()`: with a database that cannot be opened, the agents come from the disk.
        let statuses = (try? await engine.agents()) ?? []
        let engine = engine
        let withLogs = await Task.detached { engine.agentsWithLogs() }.value
        let folder = Self.crashFolder
        let today = Store.today
        let crash = await Task.detached { folder.flatMap { CrashSummary.latest(in: $0, now: today) } }.value
        var hidden = [NSUserName(), NSFullUserName(), ProcessInfo.processInfo.hostName]
        for project in usage.fullReport.projects(.all) {
            hidden += [project.name, project.parent, project.path.map { ($0 as NSString).lastPathComponent }].compactMap(\.self)
        }
        return ProblemReport(version: AppVersion.number, build: AppVersion.build, system: ProblemReport.currentSystem,
                             agents: AgentOrder.sorted(statuses.map(\.info.id)).compactMap { id in statuses.first { $0.info.id == id } },
                             withLogs: withLogs, formatAlerts: usage.formatAlerts, hasUnreadableLogs: !activity.unreadable.isEmpty,
                             problems: Self.problems, crash: crash, hiddenWords: hidden)
    }
}

/// The sheet: what will be copied, word for word, and the button that copies it.
struct ReportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("Report a Problem").font(.headline)
                Text("Copy this text, open GitHub, paste it there, and add what you were doing. Anyone can read what you post on GitHub. This text holds no project name and no usage figure, and nothing is sent by itself.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .gridProbe("title", area: "report")
            ScrollView {
                Text(verbatim: text ?? "")
                    .font(.callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.md)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: 300)
            .background(.background.secondary, in: .rect(cornerRadius: Space.sm))
            .overlay(RoundedRectangle(cornerRadius: Space.sm).strokeBorder(.separator))
            .gridProbe("text", area: "report")
            HStack {
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if let account = ReleaseSource.account {
                    Button("Open GitHub") { NSWorkspace.shared.open(ReleaseSource.newIssue(account: account)) }
                        .help("Open the page where problems with Token Meter are reported. You need a GitHub account, which is free")
                }
                CopyButton(title: String(localized: "Copy", comment: "Button: copies the text of the problem report"),
                           help: String(localized: "Copy the text above, exactly as it is", comment: "Hover help of Copy")) {
                    if let text { Clipboard.copy(text) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(text == nil)
            }
        }
        .padding(Space.margin)
        .frame(width: 520)
        .gridArea("report")
        .noInitialFocus()
        .task { text = await model.problemReport().text() }
    }
}

/// The Help menu. macOS's own « Token Meter Help » would open an empty help book.
struct HelpCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Welcome to Token Meter") {
                openWindow(id: "main")
                model.showWelcome()
            }
            .disabled(model.showsNoAgent)
            Button("Report a Problem…") {
                // The sheet belongs to the main window: it may be closed, or behind Settings.
                openWindow(id: "main")
                model.showsReport = true
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
        }
    }
}
