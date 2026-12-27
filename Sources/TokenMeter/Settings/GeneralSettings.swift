import TokenMeterKit
import SwiftUI

/// Réglages > Général: the daily update of the prices (P-014). Opening at
/// login (S-026) joins it with the widget (ticket 13, `Features`), and the
/// check for new versions with ticket 11.
struct GeneralSettings: View {
    @AppStorage(PriceUpdater.enabledKey, store: Preferences.defaults) private var updatePrices = true

    var body: some View {
        if Features.widgetAndLogin { LoginSettings() }
        Section {
            Toggle("Update Prices Every Day", isOn: $updatePrices)
        } footer: {
            Text("Once a day, Token Meter downloads the public price table of models.dev (or LiteLLM if it fails). Nothing about you or your usage is sent.")
        }
    }
}

/// Start Token Meter at login, in the background, so the desktop widget
/// stays up to date (S-026). Only with `Features.widgetAndLogin`.
struct LoginSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var login = model.loginItem
        Section {
            Toggle("Open Token Meter at Login", isOn: $login.isOn)
            switch login.state {
            case .needsApproval:
                LabeledContent {
                    Button("Open System Settings") { login.openSystemSettings() }
                } label: {
                    Label("Allow it in System Settings > General > Login Items & Extensions", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            case .on, .off:
                EmptyView()
            }
        } footer: {
            Text("Token Meter starts with no window and no icon in the Dock, to keep the desktop widget up to date. Closing the window does not quit it either: Command-Q quits it.")
        }
        .onAppear { login.reload() }
    }
}
