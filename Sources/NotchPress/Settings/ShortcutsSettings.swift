import KeyboardShortcuts
import SwiftUI

/// Global keyboard shortcuts.
struct ShortcutsSettings: View {
    var body: some View {
        Form {
            Section {
                KeyboardShortcuts.Recorder("Open or close the notch", name: .toggleNotch)
                KeyboardShortcuts.Recorder("Grab the current browser tab", name: .grabTab)
                KeyboardShortcuts.Recorder("New post from the clipboard", name: .newFromClipboard)
            }
        }
        .formStyle(.grouped)
    }
}
