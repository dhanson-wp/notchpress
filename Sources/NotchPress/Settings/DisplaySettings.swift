import SwiftUI

/// Where the notch shows and how it opens.
struct DisplaySettings: View {
    @Bindable var store: AppStore

    var body: some View {
        @Bindable var settings = store.settings
        Form {
            Section {
                Toggle("Open when the pointer rests on the notch", isOn: $settings.hoverOpens)
            }
        }
        .formStyle(.grouped)
    }
}
