import AppKit
import TokenMeterKit
import SwiftUI

/// Réglages > Agents (P-026): each agent read or cut, and the folders it is
/// read in. A folder the person chooses comes before the folders found;
/// « Revenir aux dossiers d'origine » goes back to them. The history stays in
/// both cases, and a response read in two folders counts once.
struct AgentsSettings: View {
    @Environment(AppModel.self) private var model
    @State private var busy: AgentID?

    /// The agents load in SettingsView, when the tab opens: a task here would
    /// hang on the rows, and there is no row before the list is loaded.
    var body: some View {
        ForEach(model.agents, id: \.info.id) { agent in
            section(agent)
        }
        if let others = model.look?.unreadable, !others.isEmpty {
            Section("Installed, but Not Readable") {
                ForEach(others) { agent in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(agent.name)
                        Text(agent.reason())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var found: [AgentID: [URL]] { model.agentFoldersFound }

    @ViewBuilder
    private func section(_ agent: AgentStatus) -> some View {
        let id = agent.info.id
        let chosen = Store.chosenFolder(id)
        Section {
            Toggle(isOn: Binding(get: { agent.enabled }, set: { on in Task { await model.setAgent(id, enabled: on) } })) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(agent.info.name)
                    Text(Formats.responses(agent.responses))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .help(agent.enabled
                  ? String(localized: "Turn off to stop reading this agent and leave it out of every total. Its history stays.", comment: "Help of an agent's switch")
                  : String(localized: "Turn back on to read this agent again and count it in every total.", comment: "Help of a cut agent's switch"))
            LabeledContent(chosen == nil ? String(localized: "Folders Found", comment: "Settings > Agents: the folders found on the Mac")
                                          : String(localized: "Chosen Folder", comment: "Settings > Agents: the folder the person chose")) {
                folders(agent, chosen: chosen)
            }
            HStack {
                Spacer()
                if chosen != nil {
                    Button("Use Original Folders") { Task { await change(id, to: nil) } }
                        .disabled(busy != nil)
                        .help(String(localized: "Read this agent in the folders found on this Mac again", comment: "Help"))
                }
                Button("Choose Folder…") { pick(agent, current: chosen) }
                    .disabled(busy != nil)
                    .help(String(localized: "Read this agent in another folder, instead of the folders found on this Mac", comment: "Help"))
            }
        } header: {
            Text(agent.info.name)
        } footer: {
            if !agent.enabled {
                Text("Turned off: Token Meter no longer reads its logs and leaves it out of every total. Its history stays.")
            } else if busy == id {
                Text("Reading the logs of the new folder…")
            }
        }
    }

    /// The folders read, or a sentence. Hidden in discreet mode: a path
    /// gives the account's name, and a chosen folder may name a project.
    @ViewBuilder
    private func folders(_ agent: AgentStatus, chosen: URL?) -> some View {
        if model.discreet {
            Text("Hidden in Discreet Mode")
                .foregroundStyle(.secondary)
        } else {
            let shown = chosen.map { [$0] } ?? existing(found[agent.info.id] ?? agent.folders.map { URL(fileURLWithPath: $0) })
            if shown.isEmpty {
                Text("None on This Mac")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .trailing, spacing: Space.xs) {
                    ForEach(shown, id: \.path) { url in
                        Text(PathText.short(url.path))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(url.path)
                    }
                }
                .foregroundStyle(.secondary)
            }
        }
    }

    private func existing(_ urls: [URL]) -> [URL] {
        urls.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func pick(_ agent: AgentStatus, current: URL?) {
        // In discreet mode the panel opens on the home folder: the agent's folder
        // lists every project's path.
        let start = model.discreet ? nil : current ?? existing(found[agent.info.id] ?? []).first
        guard let url = FolderPanel.choose(for: agent.info.name, startingAt: start) else { return }
        Task { await change(agent.info.id, to: url) }
    }

    private func change(_ id: AgentID, to folder: URL?) async {
        busy = id
        await model.chooseFolder(id, folder)
        busy = nil
    }
}
