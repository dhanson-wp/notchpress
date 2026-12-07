import SwiftUI

/// What NotchPress picks up from the rest of the Mac: the clipboard and new screenshots.
struct CaptureSettings: View {
    @Bindable var store: AppStore
    var onChange: () -> Void

    var body: some View {
        @Bindable var settings = store.settings
        Form {
            Section {
                Toggle("Keep recent clipboard items in the notch", isOn: $settings.clipboardTray)
                Text("Held in memory only. Items marked private by password managers are skipped.").font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Offer new macOS screenshots in the notch", isOn: $settings.watchScreenshots)
                Text("Watches your screenshot folder. macOS asks for permission to read it. Not needed if PressShot sends captures over.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.clipboardTray) { _, _ in onChange() }
        .onChange(of: settings.watchScreenshots) { _, _ in onChange() }
    }
}
