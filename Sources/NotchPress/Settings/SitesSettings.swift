import SwiftUI

/// Connected sites, and adding one by address, WordPress.com sign-in, or application password.
struct SitesSettings: View {
    @Bindable var store: AppStore
    @State private var address = ""
    @State private var showManual = false
    @State private var username = ""
    @State private var password = ""
    @State private var picked: Set<UUID> = []
    @State private var filter = ""

    var body: some View {
        // The site picker sits outside the Form: a List nested in a grouped Form doesn't scroll on macOS,
        // which left most of a long WordPress.com site list out of reach.
        if !store.wpcomCandidates.isEmpty { candidates } else { connectedAndAdd }
    }

    private var connectedAndAdd: some View {
        Form {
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
        let shown = store.wpcomCandidates.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) || $0.host.localizedCaseInsensitiveContains(filter) }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Choose the sites to post to").font(.headline)
            Text("\(store.wpcomCandidates.count) site\(store.wpcomCandidates.count == 1 ? "" : "s") on this WordPress.com account. Sites you already connected stay as they are.")
                .font(.caption).foregroundStyle(.secondary)
            TextField("Filter", text: $filter, prompt: Text("Filter by name or address"))
                .textFieldStyle(.roundedBorder)
            List(shown) { site in
                Toggle(isOn: Binding { picked.contains(site.id) } set: { if $0 { picked.insert(site.id) } else { picked.remove(site.id) } }) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(site.name)
                            Text(site.host).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let note = alreadyConnected(site) { Text(note).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .frame(maxHeight: .infinity)
            .overlay { if shown.isEmpty { Text("No sites match “\(filter)”.").foregroundStyle(.secondary) } }
            HStack {
                // Signing in is already enough for the Reader, so leaving here loses nothing.
                Button(picked.isEmpty ? "Not now, just use it for Reader" : "Cancel") { store.wpcomCandidates = []; picked = []; filter = "" }
                Spacer()
                status
                Button("Add \(picked.count) site\(picked.count == 1 ? "" : "s")") {
                    store.addWPComSites(store.wpcomCandidates.filter { picked.contains($0.id) })
                    picked = []
                    filter = ""
                }
                .keyboardShortcut(.defaultAction)
                .disabled(picked.isEmpty)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Says when a WordPress.com site is already in the app, so nobody adds it twice by accident.
    private func alreadyConnected(_ candidate: Site) -> String? {
        if store.sites.contains(where: { $0.kind == .wpcom && $0.wpcomSiteID == candidate.wpcomSiteID }) { return "Already added" }
        if store.sites.contains(where: { $0.kind != .wpcom && $0.host.caseInsensitiveCompare(candidate.host) == .orderedSame }) { return "Connected by password" }
        return nil
    }

    private func connect() {
        let value = address.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return }
        store.connectSite(address: value)
    }
}
