import NPCore
import SwiftUI

/// How new posts start.
struct WritingSettings: View {
    @Bindable var store: AppStore

    var body: some View {
        @Bindable var settings = store.settings
        Form {
            Section {
                Picker("Start new posts as", selection: $settings.defaultFormat) {
                    ForEach([PostFormat.status, .link, .standard, .image, .quote, .aside]) { Text($0.label).tag($0) }
                }
            }
        }
        .formStyle(.grouped)
    }
}
