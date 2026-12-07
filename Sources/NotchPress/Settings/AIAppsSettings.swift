import AppKit
import NPAI
import SwiftUI

/// AI apps that connect over MCP, then the optional provider for AI actions inside the composer.
struct AIAppsSettings: View {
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
            Section("AI apps on this Mac") {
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
            Section {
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
            } header: {
                Text("Advanced")
            } footer: {
                Text("Powers the AI actions inside the composer. NotchPress has no AI of its own. It uses the key, local model, or on-device model you choose here, and sends your text only to that provider.")
                    .font(.caption).foregroundStyle(.secondary)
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
