import AppKit
import SwiftUI

@main
enum NotchPressMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let notch = NotchController()
    func applicationDidFinishLaunching(_ notification: Notification) {
        let notch = self.notch
        let model = notch.model
        notch.install(root: NotchRootView(model: model, expandedWidth: 580, onDismiss: { notch.close() }, header: {
            HStack { Text("derekhanson.blog").font(Theme.label).foregroundStyle(Theme.textSecondary); Spacer(); Text("Draft").font(Theme.label).foregroundStyle(Theme.textTertiary) }
                .padding(.horizontal, 18)
        }, content: {
            SpikeComposer(engage: { notch.engage() })
        }))
        if CommandLine.arguments.contains("--focus-test") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { notch.open(.hotkey) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                let key = NSApp.keyWindow
                let responder = key?.firstResponder
                print("keyWindow=\(key.map { String(describing: type(of: $0)) } ?? "nil") firstResponder=\(responder.map { String(describing: type(of: $0)) } ?? "nil") appActive=\(NSApp.isActive) frontmost=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?")")
                if let tv = responder as? NSTextView { tv.insertText("typed", replacementRange: tv.selectedRange()); print("text=\(tv.string)") }
                exit(0)
            }
        }
    }
}

private struct SpikeComposer: View {
    var engage: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("What's on your mind?", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(Theme.body)
                .foregroundStyle(Theme.text)
                .lineLimit(3...8)
                .focused($focused)
            HStack { Spacer(); Text("Publish").font(Theme.label).padding(.horizontal, 14).padding(.vertical, 7).background(Theme.accent, in: Capsule()).foregroundStyle(.white) }
        }
        .padding(20)
        .onAppear { focused = true }
        .simultaneousGesture(TapGesture().onEnded { engage() })
    }
}
