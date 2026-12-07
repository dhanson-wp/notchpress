import AppKit
import NPCore
import SwiftUI

/// Where the notch shows and how it opens.
struct DisplaySettings: View {
    @Bindable var store: AppStore
    var onChange: () -> Void
    @State private var displays: [DisplayDescription] = []

    var body: some View {
        @Bindable var settings = store.settings
        let inUse = Set(settings.displays.resting(on: displays).map(\.display.id))
        let primary = DisplayPreferences.primary(of: displays)?.id
        Form {
            Section {
                Picker("Show NotchPress on", selection: $settings.displays.showOn) {
                    Text("Every display").tag(NotchDisplays.allDisplays)
                    Text(displays.contains(where: \.hasNotch) ? "The display with the notch" : "The main display").tag(NotchDisplays.builtIn)
                }
                Text("On every display, NotchPress opens on whichever one the pointer is on.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Displays") {
                ForEach(displays) { display in
                    let used = settings.displays.showOn == .allDisplays || display.id == primary
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(display.name)
                            Text(display.hasNotch ? "Has a notch" : "No notch").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if display.hasNotch {
                            Picker("Style", selection: .constant(0)) { Text("Notch").tag(0) }
                                .labelsHidden().fixedSize().disabled(true)
                        } else {
                            Picker("Style", selection: styleBinding(display)) {
                                Text("Small notch").tag(NoNotchStyle.pill)
                                Text("Hidden at the top edge").tag(NoNotchStyle.hiddenEdge)
                                Text("From the menu bar icon").tag(NoNotchStyle.menuBar)
                                Text("Off").tag(NoNotchStyle.off)
                            }
                            .labelsHidden().fixedSize().disabled(!used)
                        }
                    }
                    .opacity(used || inUse.contains(display.id) ? 1 : 0.6)
                }
                Text("Small notch draws a notch at the top center. Hidden leaves the menu bar as it is, and pushing the pointer against the top center still opens it. From the menu bar icon opens it below the icon, or with your shortcut.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Open when the pointer rests on the notch", isOn: $settings.hoverOpens)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in reload() }
        .onChange(of: settings.displays) { _, _ in onChange() }
    }

    private func styleBinding(_ display: DisplayDescription) -> Binding<NoNotchStyle> {
        Binding { store.settings.displays.style(for: display) } set: { store.settings.displays.styles[display.id] = $0 }
    }

    private func reload() { displays = NSScreen.screens.map(NotchGeometry.describe) }
}
