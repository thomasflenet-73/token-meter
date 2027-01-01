import TokenMeterKit
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            // Above the page, in its column: the page moves down, nothing is covered.
            VStack(spacing: 0) {
                if let file = model.unfinishedErase.first {
                    EraseBanner(file: file)
                } else if let notice = model.repairNotice {
                    RepairBanner(notice: notice) { model.dismissRepairNotice() }
                }
                // Ticket 09: an agent changed the format of its logs, whatever the filter.
                if !model.usage.formatAlerts.isEmpty {
                    FormatBanner(alerts: model.usage.formatAlerts, today: DayKey(Store.today)) {
                        model.showFormatAlerts()
                    }
                }
                // P-031: the quietest of the banners comes last.
                if let release = model.release {
                    UpdateBanner(release: release, command: AppModel.updateCommand,
                                 copy: { model.copyUpdateCommand() }, ignore: { model.ignoreRelease() })
                }
                if model.showsNoAgent {
                    NoAgentView()
                } else {
                    switch model.sidebar ?? .vueEnsemble {
                    case .vueEnsemble:
                        OverviewView()
                    case .activite:
                        ActivityView()
                    case .projets:
                        ProjectsView()
                    case .agents:
                        AgentsView()
                    case .modeles:
                        ModelsView()
                    }
                }
            }
            // P-027: the sign stays in the title bar, under the page's name, so it
            // shows even with the sidebar hidden.
            .navigationSubtitle(model.discreet ? String(localized: "Discreet Mode", comment: "Window subtitle while project names are hidden") : "")
            // Ticket 08: the filter by agent, at the same place on every page, with two agents or more.
            .toolbar {
                if model.showsAgentFilter {
                    ToolbarItem(placement: .primaryAction) { AgentFilter() }
                }
            }
        }
        .sheet(item: Binding(get: { model.sheet }, set: { model.sheet = $0 })) { sheet in
            Group {
                switch sheet {
                case .report: ReportSheet()
                case let .origin(scope): OriginSheet(scope: scope, sample: model.sampleOrigin)
                case .welcome: WelcomeSheet()
                }
            }
            .themed()
        }
        .task {
            model.activity.start()
            SelfTest.runIfRequested(model: model, openSettings: openSettings)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
            await model.welcomeIfNeeded()
        }
        // Started at login, the first window goes away unseen: the next one shows the welcome.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            Task { await model.welcomeIfNeeded() }
        }
    }

    private var sidebar: some View {
        @Bindable var model = model
        return List(SidebarItem.allCases, selection: $model.sidebar) { page in
            Label(page.title, systemImage: page.symbol)
                .tag(page)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
            // P-027: a quiet sign that the names are hidden, so nobody thinks the projects are lost.
            if model.discreet {
                Button { model.discreet = false } label: {
                    Label("Discreet Mode", systemImage: "eye.slash")
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.lg)
                .padding(.top, Space.md)
                .help("Project names are replaced by numbers. Click, or press Shift-Command-D, to show them again.")
                .accessibilityLabel("Discreet Mode is on")
                .accessibilityHint("Shows the project names again")
            }
            if let loadedAt = model.usage.loadedAt, !model.showsNoAgent {
                // When the figures were last read, so a number never passes for fresher than it is.
                Label("Up to date at \(Formats.clock(loadedAt))", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Space.lg)
                    .padding(.vertical, Space.md)
                    .help("Token Meter reads the agents’ logs again as soon as they change")
            }
            }
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 212)
    }
}
