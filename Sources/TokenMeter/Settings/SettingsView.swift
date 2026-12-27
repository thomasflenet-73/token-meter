import SwiftUI

/// The Settings window (Command-Comma). One tab per topic, at most about
/// six. Each tab is a grouped Form that sizes to its content, so the
/// window grows to fit and shows no scroll bar it does not need.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            ForEach(SettingsTab.shown) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .appearance: AppearanceSettings()
            case .agents: AgentsSettings()
            case .prices: PricesSettings()
            case .data: DataSettings()
            }
        }
        .formStyle(.grouped)
        .task(id: tab) {
            if tab == .agents { await model.loadAgentsTab() }
        }
        .fitsContent()
        .frame(width: 520)
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
/// In the order of the cahier des charges: Général, Apparence, Agents, Prix,
/// (Machines, ticket 21), Données. A tab whose function does not exist yet is not here.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case appearance
    case agents
    case prices
    case data

    var id: String { rawValue }

    /// The tabs the app shows: every one. Général holds the price update;
    /// the login switch joins it with ticket 13 (`Features`).
    static var shown: [SettingsTab] { allCases }

    var title: String {
        switch self {
        case .general: String(localized: "General", comment: "Settings tab")
        case .appearance: String(localized: "Appearance", comment: "Settings tab")
        case .agents: String(localized: "Agents", comment: "Settings tab")
        case .prices: String(localized: "Prices", comment: "Settings tab")
        case .data: String(localized: "Data", comment: "Settings tab")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .agents: "terminal"
        case .prices: "dollarsign.circle"
        case .data: "externaldrive"
        }
    }
}
