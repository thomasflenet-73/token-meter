import AppKit
import TokenMeterKit
import SwiftUI

/// What is on this Mac: the agents Token Meter can read, with their sessions,
/// and the installed ones it cannot. For the first launch (P-020).
struct AgentLook: Equatable {
    var found: [AgentFound]
    var unreadable: [UnreadableAgent]
    var at: Date

    var withSessions: [AgentFound] { found.filter { $0.sessions > 0 } }
    var sessions: Int { found.reduce(0) { $0 + $1.sessions } }
}

/// The welcome shows once, over the pages that fill in behind it.
enum Welcome {
    static let seenKey = "welcome.seen"
    static var seen: Bool {
        get { Preferences.defaults.bool(forKey: seenKey) }
        set { Preferences.defaults.set(newValue, forKey: seenKey) }
    }

    /// A test run shows it only when asked to: a sheet would cover what it checks.
    static var showsByItself: Bool { !Store.isOverridden || ProcessInfo.processInfo.environment["APP_WELCOME"] == "1" }
}

extension AppModel {
    /// No journal of any agent and nothing in the database: every page would
    /// be empty, so `NoAgentView` takes their place until a journal appears.
    var showsNoAgent: Bool {
        if let sampleLook { return sampleLook.sessions == 0 }
        return activity.noLogs && usage.loaded && !usage.agentStatuses.contains { $0.responses > 0 }
    }

    /// Looks again at what is on this Mac. Lists files, opens none.
    func lookForAgents() async {
        if let sampleLook { look = sampleLook; return }
        let engine = engine
        // Test runs never look at the apps of this Mac: what they show must not depend on it.
        let (found, unreadable) = await Task.detached {
            (engine.survey(), Store.isOverridden ? [] : UnreadableAgent.installed())
        }.value
        let order = AgentOrder.sorted(found.map(\.id))
        look = AgentLook(found: order.compactMap { id in found.first { $0.id == id } }, unreadable: unreadable, at: Store.today)
    }

    /// The first window of the first launch: the welcome, over the pages
    /// already filling in. With no session anywhere, `NoAgentView` says more.
    func welcomeIfNeeded() async {
        guard Welcome.showsByItself, !Welcome.seen, sheet == nil, !Background.firstWindowGoesAway else { return }
        await lookForAgents()
        guard !Welcome.seen, sheet == nil, (look?.sessions ?? 0) > 0 else { return }
        sheet = .welcome
    }

    /// Help > Welcome to Token Meter.
    func showWelcome() {
        guard !showsNoAgent else { return }
        Task { await lookForAgents() }
        sheet = .welcome
    }

    /// « Réessayer » of `NoAgentView`.
    func tryAgain() async {
        activity.restart()
        await activity.waitForRead()
        await lookForAgents()
    }
}

/// The welcome (P-020): what was found, what cannot be read, what is kept,
/// and one button. One large figure: the sessions of the agents listed under it.
struct WelcomeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xxl) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Welcome to Token Meter")
                            .font(TextStyle.section)
                            .accessibilityAddTraits(.isHeader)
                        Text("How many tokens your coding agents use, and what that would cost at API prices.")
                            .foregroundStyle(.secondary)
                    }
                    .gridProbe("title", area: "welcome")
                    found
                        .gridProbe("found", area: "welcome")
                    Divider().frame(height: 0)   // grid: ok the line takes no room, the gaps stay on the grid
                    // Before the agents it cannot read: their number varies, and
                    // these four must be seen without scrolling.
                    PrivacyNotes()
                        .gridProbe("notes", area: "welcome")
                    if let others = model.look?.unreadable, !others.isEmpty {
                        Divider().frame(height: 0)   // grid: ok the line takes no room, the gaps stay on the grid
                        VStack(alignment: .leading, spacing: Space.md) {
                            UnreadableTitle()
                            UnreadableAgents(agents: others)
                        }
                        .gridProbe("unreadable", area: "welcome")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(Space.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fitsContent(max: 660)
            Divider()
            HStack {
                Spacer()
                Button("Get Started") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(Space.margin)
        }
        .frame(width: 560)
        .gridArea("welcome")
        .noInitialFocus()
        // Escape, like every sheet; the one button answers to Return.
        .background {
            Button(action: { dismiss() }) { Color.clear }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityHidden(true)
                .focusable(false)
        }
        // Command-Q quits, even before « Commencer »: a sheet refuses it otherwise.
        .letsAppQuit()
    }

    @ViewBuilder private var found: some View {
        if let look = model.look {
            VStack(alignment: .leading, spacing: Space.md) {
                FigureBlock(title: String(localized: "Sessions Found on This Mac", comment: "Welcome: above the number of sessions of every agent"),
                            value: Formats.integer(look.sessions), size: .page)
                if look.withSessions.isEmpty {
                    Text("Token Meter has not found a session of any agent on this Mac.")
                        .foregroundStyle(.secondary)
                }
                ForEach(look.withSessions) { agent in
                    FoundAgentRow(agent: agent, note: note(agent))
                }
            }
        } else {
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text("Looking for your agents…").foregroundStyle(.secondary)
            }
        }
    }

    /// What the number of sessions does not say: the agent is cut, or nothing
    /// in its sessions can be counted.
    private func note(_ agent: AgentFound) -> String? {
        guard let status = model.usage.agentStatuses.first(where: { $0.info.id == agent.id }) else { return nil }
        if !status.enabled { return String(localized: "Turned off in Settings > Agents: it counts in no total.", comment: "Welcome: under the name of an agent") }
        guard model.usage.loadedAfterRead, status.responses == 0 else { return nil }
        return String(localized: "None of its sessions has a token reading: Token Meter shows nothing for it.", comment: "Welcome: under the name of an agent")
    }
}

/// "Claude Code … 1,512 sessions"
private struct FoundAgentRow: View {
    let agent: AgentFound
    let note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Circle()
                    .fill(UsagePalette.agents[agent.id] ?? .secondary)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(agent.name)
                Spacer(minLength: Space.lg)
                Text(HeatmapText.sessions(agent.sessions))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if let note {
                Text(note)
                    .font(TextStyle.note)
                    .foregroundStyle(.secondary)
                    .padding(.leading, Space.lg)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Installed, but Not Readable"
struct UnreadableTitle: View {
    var body: some View {
        Text("Installed, but Not Readable")
            .font(TextStyle.cardTitle)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The installed agents Token Meter cannot read, each with its reason.
struct UnreadableAgents: View {
    let agents: [UnreadableAgent]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.lg, verticalSpacing: Space.sm) {
            ForEach(agents) { agent in
                GridRow {
                    Text(agent.name)
                    Text(agent.reason())
                        .font(TextStyle.note)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// What a person must know before the first figure: what leaves the Mac, what
/// is kept, what an amount is, and that closing the window does not quit.
struct PrivacyNotes: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            note("lock", Text("Nothing About You Leaves This Mac"),
                 AppModel.canCheckReleases
                 ? Text("Token Meter goes online only to download the public price table and to look for a new version.")
                 : Text("Token Meter goes online only to download the public price table."))
            note("list.bullet.rectangle", Text("Nothing You Write Is Kept"),
                 Text("Token Meter reads the logs without changing them. Of each response, it keeps the tokens, the model, the date, the session and the project’s folder. Never your sign-in details, nor what the agent answers."))
            note("dollarsign.circle", Text("An Amount Is Not a Bill"),
                 Text("It is what your tokens would cost at API prices, even if you pay for a subscription."))
            note("macwindow", Text("Closing the Window Does Not Quit"),
                 Text("Token Meter stays in the background for its desktop widgets. To add one, Control-click the desktop, then Edit Widgets. Command-Q quits."))
        }
    }

    private func note(_ symbol: String, _ title: Text, _ detail: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.md) {
            Image(systemName: symbol)
                .foregroundStyle(Palette.accentText)
                .frame(width: Space.xxl)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                title.font(TextStyle.cardTitle)
                detail
                    .font(TextStyle.note)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
