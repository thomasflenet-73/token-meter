import AppKit
import TokenMeterKit
import SwiftUI

/// In the place of every page while no agent has left a journal on this Mac
/// (P-020): where Token Meter looked, how to give it another folder, and the
/// same notes as the welcome. The figures take its place by themselves as
/// soon as a journal appears.
struct NoAgentView: View {
    @Environment(AppModel.self) private var model
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("No Agent Found on This Mac")
                        .font(TextStyle.section)
                        .accessibilityAddTraits(.isHeader)
                    Text("The figures show up by themselves as soon as one of these agents has worked.")
                        .foregroundStyle(.secondary)
                }
                .gridProbe("title", area: "page")
                if let look = model.look {
                    Card(String(localized: "Where Token Meter Looked", comment: "Card shown when no agent is found"),
                         note: String(localized: "at \(Formats.clock(look.at))", comment: "After the title of a card: when Token Meter last looked for the agents"), fills: false) {
                        Button("Try Again") { run { await model.tryAgain() } }
                            .disabled(busy)
                            .help("Look for the agents’ logs again")
                    } content: {
                        VStack(alignment: .leading, spacing: Space.lg) {
                            ForEach(look.found) { agent in
                                place(agent)
                                if agent.id != look.found.last?.id { Divider() }
                            }
                        }
                    }
                    .gridProbe("places", area: "page")
                    if !look.unreadable.isEmpty {
                        Card(String(localized: "Installed, but Not Readable", comment: "Title of the agents Token Meter cannot read"), fills: false) {
                            UnreadableAgents(agents: look.unreadable)
                        }
                        .gridProbe("unreadable", area: "page")
                    }
                }
                Card(fills: false) { PrivacyNotes() }
                    .gridProbe("notes", area: "page")
            }
            .padding(Space.margin)
            .frame(maxWidth: 720, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .top)
            .gridArea("page")
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle((model.sidebar ?? .vueEnsemble).title)
        .task {
            await model.lookForAgents()
            // The same notes as the welcome: seen here, it does not come later.
            if !Background.firstWindowGoesAway { Welcome.seen = true }
        }
    }

    private func place(_ agent: AgentFound) -> some View {
        let chosen = Store.chosenFolder(agent.id)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Space.lg) {
                folders(agent)
                Spacer(minLength: Space.lg)
                buttons(agent, chosen: chosen)
            }
            VStack(alignment: .leading, spacing: Space.sm) {
                folders(agent)
                buttons(agent, chosen: chosen)
            }
        }
    }

    /// Hidden in discreet mode, like in Settings: a path gives the account's name.
    private func folders(_ agent: AgentFound) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(agent.name)
            if model.discreet {
                Text("Hidden in Discreet Mode")
                    .font(TextStyle.note)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(agent.folders, id: \.self) { path in
                    Text(PathText.short(path))
                        .font(TextStyle.note)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(path)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func buttons(_ agent: AgentFound, chosen: URL?) -> some View {
        HStack(spacing: Space.sm) {
            if chosen != nil {
                Button("Use Original Folders") { change(agent.id, to: nil) }
                    .accessibilityLabel(Text("Use Original Folders, \(agent.name)", comment: "VoiceOver: the button, then the agent it is for"))
            }
            Button("Choose Folder…") {
                let start = chosen ?? agent.folders.first { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
                if let url = FolderPanel.choose(for: agent.name, startingAt: model.discreet ? nil : start) { change(agent.id, to: url) }
            }
            .accessibilityLabel(Text("Choose Folder…, \(agent.name)", comment: "VoiceOver: the button, then the agent it is for"))
        }
        .fixedSize()
        .disabled(busy)
    }

    private func change(_ id: AgentID, to folder: URL?) {
        run {
            await model.chooseFolder(id, folder)
            await model.lookForAgents()
        }
    }

    private func run(_ work: @escaping () async -> Void) {
        busy = true
        Task {
            await work()
            busy = false
        }
    }
}

/// The panel that gives an agent another folder (Settings > Agents, and the
/// screen of a Mac without agents).
enum FolderPanel {
    static func choose(for agent: String, startingAt folder: URL?) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        // The agents' folders start with a dot.
        panel.showsHiddenFiles = true
        panel.prompt = String(localized: "Choose", comment: "Button of the folder panel")
        panel.message = String(localized: "Choose the folder of \(agent)’s logs.", comment: "The hole is an agent's name")
        panel.directoryURL = folder ?? URL.homeDirectory
        return panel.runModal() == .OK ? panel.url : nil
    }
}
