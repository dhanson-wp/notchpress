import AppKit
import KeyboardShortcuts
import NPAI
import NPCore
import ServiceManagement
import SwiftUI

final class SettingsWindowController {
    private let window: NSWindow
    private let selection = SettingsSelection()

    init(store: AppStore, onChange: @escaping () -> Void) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 520), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        window.title = "NotchPress Settings"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(store: store, selection: selection, onChange: onChange))
        window.center()
    }

    func show(_ tab: SettingsTab) {
        selection.tab = tab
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
        TabView(selection: $selection.tab) {
            SitesSettings(store: store).tabItem { Label("Sites", systemImage: "globe") }.tag(SettingsTab.sites)
            GeneralSettings(store: store, onChange: onChange).tabItem { Label("General", systemImage: "gearshape") }.tag(SettingsTab.general)
            AISettings(store: store, onChange: onChange).tabItem { Label("AI", systemImage: "sparkles") }.tag(SettingsTab.ai)
            AboutSettings().tabItem { Label("About", systemImage: "info.circle") }.tag(SettingsTab.about)
        }
        .frame(width: 620, height: 520)
    }
}

// MARK: Sites

private struct SitesSettings: View {
    @Bindable var store: AppStore
    @State private var address = ""
    @State private var showManual = false
    @State private var username = ""
    @State private var password = ""
    @State private var picked: Set<UUID> = []
    @State private var filter = ""

    var body: some View {
        Form {
            if !store.wpcomCandidates.isEmpty { candidates } else {
                Section("Connected sites") {
                    if store.sites.isEmpty { Text("No sites yet.").foregroundStyle(.secondary) }
                    ForEach(store.sites) { site in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(site.name)
                                Text("\(site.host) · \(site.kind == .wpcom ? "WordPress.com sign-in" : "Application password")\(site.capabilities.hasJetpack ? " · Jetpack" : "")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.siteBusy.contains(site.id) { ProgressView().controlSize(.small) }
                            Button("Refresh") { store.refreshCapabilities(site) }.help("Read again what this site supports")
                            Button("Remove", role: .destructive) { store.remove(site) }
                        }
                    }
                }
                Section("Add a site") {
                    HStack {
                        TextField("Site address", text: $address, prompt: Text("yoursite.com")).onSubmit(connect)
                        Button("Connect", action: connect).disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Text("Your browser opens the site's own approve screen. Works with WordPress 5.6 and later.").font(.caption).foregroundStyle(.secondary)
                    if store.services.wpcomAvailable {
                        Button("Sign in with WordPress.com…") { store.connectWPCom() }
                    } else {
                        Text("WordPress.com sign-in isn't set up in this build. Sites on WordPress.com and Jetpack sites can still connect by address when application passwords are on.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    DisclosureGroup("Paste an application password instead", isExpanded: $showManual) {
                        TextField("Username", text: $username)
                        SecureField("Application password", text: $password)
                        Button("Connect with this password") {
                            store.connectManually(address: address, username: username, password: password)
                            password = ""
                        }
                        .disabled(address.isEmpty || username.isEmpty || password.isEmpty)
                    }
                    status
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var status: some View {
        switch store.addSiteState {
        case .idle: EmptyView()
        case .working(let text), .waitingForBrowser(let text): Label(text, systemImage: "hourglass").foregroundStyle(.secondary)
        case .failed(let text): Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
        }
    }

    private var candidates: some View {
        Section("Choose the sites to post to") {
            TextField("Filter", text: $filter)
            let shown = store.wpcomCandidates.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) || $0.host.localizedCaseInsensitiveContains(filter) }
            List(shown) { site in
                Toggle(isOn: Binding { picked.contains(site.id) } set: { if $0 { picked.insert(site.id) } else { picked.remove(site.id) } }) {
                    VStack(alignment: .leading) { Text(site.name); Text(site.host).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .frame(height: 280)
            HStack {
                Button("Cancel") { store.wpcomCandidates = []; picked = [] }
                Spacer()
                status
                Button("Add \(picked.count) site\(picked.count == 1 ? "" : "s")") {
                    store.addWPComSites(store.wpcomCandidates.filter { picked.contains($0.id) })
                    picked = []
                }
                .keyboardShortcut(.defaultAction)
                .disabled(picked.isEmpty)
            }
        }
    }

    private func connect() {
        let value = address.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return }
        store.connectSite(address: value)
    }
}

// MARK: General

private struct GeneralSettings: View {
    @Bindable var store: AppStore
    var onChange: () -> Void
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        @Bindable var settings = store.settings
        Form {
            Section("Notch") {
                Toggle("Open when the pointer rests on the notch", isOn: $settings.hoverOpens)
                KeyboardShortcuts.Recorder("Open or close the notch", name: .toggleNotch)
                KeyboardShortcuts.Recorder("Grab the current browser tab", name: .grabTab)
                KeyboardShortcuts.Recorder("New post from the clipboard", name: .newFromClipboard)
            }
            Section("Writing") {
                Picker("Start new posts as", selection: $settings.defaultFormat) {
                    ForEach([PostFormat.status, .link, .standard, .image, .quote, .aside]) { Text($0.label).tag($0) }
                }
                Toggle("Keep recent clipboard items in the notch", isOn: $settings.clipboardTray)
                Text("Held in memory only. Items marked private by password managers are skipped.").font(.caption).foregroundStyle(.secondary)
                Toggle("Offer new macOS screenshots in the notch", isOn: $settings.watchScreenshots)
                Text("Watches your screenshot folder. macOS asks for permission to read it. Not needed if PressShot sends captures over.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Mac") {
                Toggle("Open NotchPress at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                        catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                    }
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.clipboardTray) { _, _ in onChange() }
        .onChange(of: settings.watchScreenshots) { _, _ in onChange() }
    }
}

// MARK: AI

private struct AISettings: View {
    @Bindable var store: AppStore
    var onChange: () -> Void
    @State private var kind: AIProviderKind?
    @State private var model = ""
    @State private var baseURL = ""
    @State private var key = ""
    @State private var models: [String] = []
    @State private var message = ""
    @State private var copied = false

    var body: some View {
        @Bindable var settings = store.settings
        Form {
            Section("In the composer") {
                Picker("Provider", selection: $kind) {
                    Text("None").tag(AIProviderKind?.none)
                    ForEach(AIProviderKind.allCases) { Text($0.displayName).tag(AIProviderKind?.some($0)) }
                }
                if let kind {
                    if kind.requiresAPIKey {
                        SecureField("API key", text: $key, prompt: Text(store.services.aiKey(for: kind) == nil ? "Paste your key" : "Saved in your Keychain"))
                    }
                    if kind != .appleOnDevice {
                        HStack {
                            TextField("Model", text: $model, prompt: Text(kind.defaultModel))
                            if !models.isEmpty {
                                Menu("Choose") { ForEach(models, id: \.self) { m in Button(m) { model = m } } }.fixedSize()
                            }
                            Button("Load list") { loadModels(kind) }
                        }
                    }
                    if kind.isLocal, kind != .appleOnDevice {
                        TextField("Server address", text: $baseURL, prompt: Text(kind.defaultBaseURL?.absoluteString ?? ""))
                    }
                    HStack {
                        Button("Save") { save(kind) }.keyboardShortcut(.defaultAction)
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("NotchPress has no AI of its own. It uses the key, local model, or on-device model you choose here, and sends your text only to that provider.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("AI apps (MCP)") {
                Toggle("Let AI apps on this Mac draft into NotchPress", isOn: $settings.mcpEnabled)
                Toggle("Ask me in the notch before an AI app publishes", isOn: $settings.aiNeedsApproval)
                if let port = store.mcpPort {
                    Text("Listening on this Mac only, port \(port).").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button(copied ? "Copied" : "Copy setup for Claude Desktop") {
                        let path = Bundle.main.executablePath ?? "/Applications/NotchPress.app/Contents/MacOS/NotchPress"
                        let json = "{\n  \"mcpServers\": {\n    \"notchpress\": {\n      \"command\": \"\(path)\",\n      \"args\": [\"--mcp\"]\n    }\n  }\n}"
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(json, forType: .string)
                        copied = true
                    }
                    Text("Claude, ChatGPT, Cursor, and other MCP apps can connect. See docs/mcp.md.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: load)
        .onChange(of: kind) { _, new in
            models = []; message = ""; key = ""
            if new == nil { store.services.aiConfig = nil }
            else if new != store.services.aiConfig?.kind { model = ""; baseURL = "" }
        }
        .onChange(of: settings.mcpEnabled) { _, _ in onChange() }
    }

    private func load() {
        let config = store.services.aiConfig
        kind = config?.kind
        model = config?.model ?? ""
        baseURL = config?.baseURL?.absoluteString ?? ""
    }

    private func save(_ kind: AIProviderKind) {
        if !key.isEmpty {
            try? store.services.credentials.saveSecret(key, for: Services.aiKeyName(kind))
            key = ""
        }
        store.services.aiConfig = AIProviderConfig(kind: kind, model: model.isEmpty ? nil : model, baseURL: URL(string: baseURL).flatMap { $0.scheme == nil ? nil : $0 })
        message = "Saved."
    }

    private func loadModels(_ kind: AIProviderKind) {
        message = "Loading…"
        let typed = key
        Task {
            do {
                let apiKey = typed.isEmpty ? store.services.aiKey(for: kind) : typed
                models = try await AIProviderFactory.listModels(kind: kind, apiKey: apiKey, baseURL: URL(string: baseURL).flatMap { $0.scheme == nil ? nil : $0 })
                message = "\(models.count) models."
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

private struct AboutSettings: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "rectangle.topthird.inset.filled").font(.system(size: 44)).foregroundStyle(.tint)
            Text("NotchPress").font(.title2.bold())
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")").foregroundStyle(.secondary)
            Text("Draft and publish to any WordPress site from your MacBook notch.").multilineTextAlignment(.center)
            Text("Open source under the MIT license.").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(30)
    }
}
