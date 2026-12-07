import NPCore
import NPFediverse
import SwiftUI

/// Following blogs: the WordPress.com account the Reader uses, and whether the active site can
/// follow on the fediverse.
struct FediverseSettings: View {
    @Bindable var store: AppStore
    /// Nil while the active site is being asked.
    @State private var handOff: FollowAvailability?

    var body: some View {
        Form {
            Section {
                Text("Drop a blog's link on the notch, or press the Follow button at the top of the notch, and NotchPress finds the blog's fediverse account and its feed. One press follows it in your WordPress.com Reader and opens your own site so you can confirm the fediverse follow there.")
                    .foregroundStyle(.secondary)
            } header: { Text("Follow a blog") }

            Section {
                if store.wpcomAccounts.isEmpty && !hasWPComSite {
                    if store.services.wpcomAvailable {
                        HStack {
                            Text("Not signed in")
                            Spacer()
                            Button("Sign in with WordPress.com…") { store.connectWPCom() }
                        }
                        Text("Signing in doesn't add or change any site. You can skip the list of sites it offers afterward.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("This build can't sign in to WordPress.com yet").foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(store.wpcomAccounts) { account in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(account.displayName)
                                Text(usedBySite(account) ? "Also used by a connected site" : "Used for the Reader only").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Forget") { store.forgetWPComAccount(account) }
                                .help(usedBySite(account) ? "Forgets the account here. Its sites stay connected until you remove them in Sites." : "Signs NotchPress out of this WordPress.com account.")
                        }
                    }
                    if store.wpcomAccounts.isEmpty {
                        Text("Using the WordPress.com account of a connected site.").foregroundStyle(.secondary)
                    }
                }
            } header: { Text("WordPress.com Reader") } footer: {
                Text("Follows go to the account, not to a site, so this works even when the site you post to is self-hosted.")
            }

            Section {
                if let site = store.site {
                    HStack {
                        Text(site.host)
                        Spacer()
                        switch handOff {
                        case nil: ProgressView().controlSize(.small)
                        case .available: Label("Can follow", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        case .unavailable: Text("Can't follow yet").foregroundStyle(.secondary)
                        }
                    }
                    switch handOff {
                    case .available(let hint?):
                        Text(hint).font(.caption).foregroundStyle(.orange)
                    case .available(nil):
                        Text("Following opens your site's own Follow screen with the account filled in. You press Follow there.").font(.caption).foregroundStyle(.secondary)
                    case .unavailable:
                        Text("This site doesn't offer a fediverse follow. It needs the ActivityPub plugin.").font(.caption).foregroundStyle(.secondary)
                    case nil:
                        EmptyView()
                    }
                } else {
                    Text("Connect a site first.").foregroundStyle(.secondary)
                }
            } header: { Text("Fediverse") }
        }
        .formStyle(.grouped)
        .task(id: store.site?.id) {
            handOff = nil
            guard let site = store.site else { return }
            handOff = await store.services.follower.availability(for: site)
        }
    }

    private var hasWPComSite: Bool { store.sites.contains { $0.kind == .wpcom } }
    private func usedBySite(_ account: WPComAccountRecord) -> Bool { store.sites.contains { $0.credentialKey == account.credentialKey } }
}
