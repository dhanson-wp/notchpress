import NPCore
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
    @FocusState private var searchFocused: Bool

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
                if store.services.wpcomAvailable { wpcomSection }
                Section("Add a site by address") {
                    HStack {
                        TextField("Site address", text: $address, prompt: Text("yoursite.com")).onSubmit(connect)
                        Button("Connect", action: connect).disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Text("Your browser opens the site's own approve screen. Works with WordPress 5.6 and later.").font(.caption).foregroundStyle(.secondary)
                    if !store.services.wpcomAvailable {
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

    /// Who NotchPress is signed in to on WordPress.com, so the button below never reads as "you're signed out".
    @ViewBuilder private var wpcomSection: some View {
        Section {
            if store.wpcomAccounts.isEmpty {
                HStack {
                    Text("Not signed in")
                    Spacer()
                    Button("Sign in with WordPress.com…") { store.connectWPCom() }
                }
            } else {
                ForEach(store.wpcomAccounts) { account in
                    HStack(spacing: 10) {
                        AccountAvatar(account: account, size: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Signed in as \(account.displayName)")
                            Text("Used for posting to its sites and for the Reader").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Add sites…") { store.addSitesFromWPCom(account) }
                            .help("Pick more of this account's sites to post to")
                    }
                }
                Button("Sign in to another account…") { store.connectWPCom() }
                    .buttonStyle(.link)
            }
        } header: { Text("WordPress.com") } footer: {
            Text("You stay signed in. To sign out, use Fediverse > WordPress.com Reader > Forget.")
        }
    }

    @ViewBuilder private var status: some View {
        switch store.addSiteState {
        case .idle: EmptyView()
        case .working(let text), .waitingForBrowser(let text): Label(text, systemImage: "hourglass").foregroundStyle(.secondary)
        case .failed(let text): Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
        }
    }

    /// The site list is part of the Form, not a List inside it: a List nested in a grouped Form
    /// gets its own fixed-height scroll area that doesn't scroll, and long accounts were cut off.
    /// The actions stay above the list, so they're reachable without scrolling to the end.
    @ViewBuilder private var candidates: some View {
        Section("Choose the sites to post to") {
            if store.wpcomCandidates.count > 6 {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search sites", text: $filter, prompt: Text("Search \(store.wpcomCandidates.count) sites by name or address"))
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                    if !filter.isEmpty {
                        Button { filter = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain).help("Clear search")
                    }
                }
                .onAppear { searchFocused = true }
            }
            HStack {
                // Signing in is already enough for the Reader, so leaving here loses nothing.
                Button(picked.isEmpty ? "Not now, just use it for Reader" : "Cancel") { store.wpcomCandidates = []; picked = [] }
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
        let shown = store.wpcomCandidates.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) || $0.host.localizedCaseInsensitiveContains(filter) }
        Section(filter.isEmpty ? "\(store.wpcomCandidates.count) sites" : "\(shown.count) of \(store.wpcomCandidates.count) sites") {
            if shown.isEmpty { Text("No sites match \u{201C}\(filter)\u{201D}.").foregroundStyle(.secondary) }
            ForEach(shown) { site in
                let existing = store.existingSite(matching: site)
                let signedIn = existing?.kind == .wpcom
                Toggle(isOn: Binding { picked.contains(site.id) } set: { if $0 { picked.insert(site.id) } else { picked.remove(site.id) } }) {
                    HStack(spacing: 10) {
                        SiteIcon(site: site, size: 24)
                        VStack(alignment: .leading) {
                            Text(site.name)
                            Text(caption(site, existing: existing)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .opacity(signedIn ? 0.5 : 1)
                }
                .disabled(signedIn)
            }
        }
    }

    /// A site already connected with this sign-in can't be added again. One connected with an application
    /// password can be ticked: adding it switches that same site over to the WordPress.com sign-in.
    private func caption(_ site: Site, existing: Site?) -> String {
        guard let existing else { return site.host }
        if existing.kind == .wpcom { return "\(site.host) · Already connected" }
        return "\(site.host) · Connected with an application password. Tick to switch it to this sign-in."
    }

    private func connect() {
        let value = address.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return }
        store.connectSite(address: value)
    }
}

/// A WordPress.com account's Gravatar, or its first letter until one is known.
struct AccountAvatar: View {
    var account: WPComAccountRecord
    var size: CGFloat
    var body: some View {
        ZStack {
            Circle().fill(Color.secondary.opacity(0.25))
            Text(String(account.displayName.prefix(1)).uppercased()).font(.system(size: size * 0.5, weight: .semibold))
            if let url = account.avatarURL {
                AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Color.clear }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}
