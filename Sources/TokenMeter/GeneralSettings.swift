import SwiftUI

/// Réglages > Général : start Token Meter at login, in the background, so the
/// desktop widget stays up to date (S-026).
struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var login = model.loginItem
        Section {
            Toggle("Ouvrir Token Meter à la connexion", isOn: $login.isOn)
            switch login.state {
            case .needsApproval:
                LabeledContent {
                    Button("Ouvrir les Réglages Système") { login.openSystemSettings() }
                } label: {
                    Label("À autoriser dans Réglages Système > Général > Ouverture", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            case .on, .off:
                EmptyView()
            }
        } footer: {
            Text("Token Meter démarre sans fenêtre ni icône dans le Dock, pour tenir le widget du bureau à jour. Fermer la fenêtre ne le quitte pas non plus : Commande-Q le quitte.")
        }
        .onAppear { login.reload() }
    }
}
