import SwiftUI

/// Réglages > Général : start Token Meter at login, in the background, so the
/// desktop widget stays up to date (S-026).
struct GeneralSettings: View {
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
