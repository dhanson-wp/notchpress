import AppKit
import SwiftUI

/// The sections of the Settings window, in sidebar order.
enum SettingsTab: String, CaseIterable, Identifiable, Hashable {
    case sites, writing, capture, fediverse, aiApps, display, shortcuts, about

    var id: Self { self }

    var title: String {
        switch self {
        case .sites: "Sites"
        case .writing: "Writing"
        case .capture: "Capture"
        case .fediverse: "Fediverse"
        case .aiApps: "AI apps"
        case .display: "Notch and displays"
        case .shortcuts: "Shortcuts"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .sites: "globe"
        case .writing: "square.and.pencil"
        case .capture: "camera.viewfinder"
        case .fediverse: "point.3.connected.trianglepath.dotted"
        case .aiApps: "sparkles"
        case .display: "display"
        case .shortcuts: "keyboard"
        case .about: "info.circle"
        }
    }
}

final class SettingsWindowController {
    private let window: NSWindow
    private let selection = SettingsSelection()

    init(store: AppStore, onChange: @escaping () -> Void) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 680),
                          styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        window.title = "NotchPress Settings"
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        window.contentMinSize = NSSize(width: 760, height: 480)
        window.contentView = NSHostingView(rootView: SettingsView(store: store, selection: selection, onChange: onChange))
        window.center()
    }

    /// Shows the window on `tab`, or on the pane last shown when nil.
    func show(_ tab: SettingsTab?) {
        if let tab { selection.tab = tab }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

@Observable final class SettingsSelection { var tab: SettingsTab = .sites }

struct SettingsView: View {
    @Bindable var store: AppStore
    @Bindable var selection: SettingsSelection
    var onChange: () -> Void

    var body: some View {
        NavigationSplitView {
            List(SettingsTab.allCases, selection: Binding<SettingsTab?>(get: { selection.tab }, set: { if let tab = $0 { selection.tab = tab } })) { tab in
                Label(tab.title, systemImage: tab.symbol).tag(tab)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 210, max: 240)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            pane(selection.tab)
                .navigationTitle(selection.tab.title)
        }
        .frame(minWidth: 760, minHeight: 480)
    }

    @ViewBuilder private func pane(_ tab: SettingsTab) -> some View {
        switch tab {
        case .sites: SitesSettings(store: store)
        case .writing: WritingSettings(store: store)
        case .capture: CaptureSettings(store: store, onChange: onChange)
        case .fediverse: FediverseSettings(store: store)
        case .aiApps: AIAppsSettings(store: store, onChange: onChange)
        case .display: DisplaySettings(store: store, onChange: onChange)
        case .shortcuts: ShortcutsSettings()
        case .about: AboutSettings()
        }
    }
}
