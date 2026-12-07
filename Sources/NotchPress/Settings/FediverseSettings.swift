import SwiftUI

/// Placeholder until fediverse following lands.
struct FediverseSettings: View {
    @Bindable var store: AppStore

    var body: some View {
        ContentUnavailableView("Fediverse settings are coming.", systemImage: "point.3.connected.trianglepath.dotted",
                               description: Text("Following people and replying from the notch will live here."))
    }
}
