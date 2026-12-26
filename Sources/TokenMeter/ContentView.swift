import TokenMeterKit
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            switch model.sidebar ?? .vueEnsemble {
            case .vueEnsemble:
                OverviewView()
            case .activite:
                ActivityView()
            case .projets:
                ProjectsView()
            case .modeles:
                ModelsView()
            }
        }
        .task {
            model.activity.start()
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }

    private var sidebar: some View {
        @Bindable var model = model
        return List(SidebarItem.allCases, selection: $model.sidebar) { page in
            Label(page.title, systemImage: page.symbol)
                .tag(page)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let loadedAt = model.usage.loadedAt {
                // When the figures were last read, so a number never passes for fresher than it is.
                Label("À jour à \(Formats.clock(loadedAt))", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Space.lg)
                    .padding(.vertical, Space.md)
                    .help("Token Meter relit les journaux de Claude Code dès qu'ils changent")
            }
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 212)
    }
}
