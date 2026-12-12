import NPCore
import SwiftUI

/// The strip level with the menu bar: the site on the left, draft status and navigation on the right.
/// The hardware notch covers the middle, so nothing goes there.
struct NotchHeader: View {
    @Bindable var store: AppStore

    var body: some View {
        HStack(spacing: 0) {
            siteMenu
            Spacer(minLength: store.notch?.model.geometry.notchSize.width ?? 190)
            trailing
        }
        .padding(.horizontal, 14)
        // Looked at once each time the strip appears. Nothing polls for it.
        .task { store.refreshFollowHint() }
        .onChange(of: store.clipboard) { _, _ in store.refreshFollowHint() }
    }

    @ViewBuilder private var siteMenu: some View {
        if let site = store.site {
            Menu {
                ForEach(store.sites) { s in
                    Button { store.selectSite(s.id) } label: {
                        if s.id == site.id { Label(s.name, systemImage: "checkmark") } else { Text(s.name) }
                    }
                }
                Divider()
                Button("Add a site…") { store.services.showSettings(.sites) }
                Button("Settings…") { store.services.showSettings(nil) }
                    .keyboardShortcut(",", modifiers: .command)
            } label: {
                HStack(spacing: 6) {
                    SiteIcon(site: site, size: 16)
                    Text(site.host).font(Theme.font(12, .medium)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    if store.sites.count > 1 {
                        Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .bold)).foregroundStyle(Theme.textTertiary)
                    }
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Posting to \(site.name)")
            .accessibilityLabel("Posting to \(site.name). Change site.")
        } else {
            Button { store.services.showSettings(nil) } label: {
                Text("NotchPress").font(Theme.font(12, .semibold)).foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)
            .help("NotchPress Settings")
        }
    }

    private var trailing: some View {
        HStack(spacing: 2) {
            statusLabel
            if store.route != .welcome {
                followButton
                IconButton(symbol: "tray.full", help: "Drafts and recent posts", active: store.route == .drafts, size: 24) {
                    withAnimation(Motion.resize) { store.route = store.route == .drafts ? .composer : .drafts }
                    if store.route == .drafts { store.loadPosts() }
                }
                if store.route == .composer, store.notch?.model.phase != .peek, let title = store.trashTitle(for: store.draft) {
                    IconButton(symbol: "trash", help: title, size: 24) { store.trash(store.draft) }
                        .transition(.opacity)
                }
                IconButton(symbol: "square.and.pencil", help: "New post", size: 24) { store.newDraft() }
            }
            // The menu bar icon can hide behind the notch on a crowded menu bar, so Settings is
            // reachable from the notch itself. Left out while peeking to keep that strip quiet.
            if store.notch?.model.phase != .peek {
                IconButton(symbol: "gearshape", help: "Settings (⌘,)", size: 24) { store.services.showSettings(nil) }
            }
        }
    }

    /// Opens the Follow card. Tinted when the clipboard or the front browser tab holds a link; while
    /// the notch is only peeking, that tinted state is the only one shown.
    @ViewBuilder private var followButton: some View {
        let hint = store.follow.hintURL
        if store.route == .follow {
            IconButton(symbol: "person.crop.circle.badge.plus", help: "Back to your post", active: true, size: 24) { store.closeFollow() }
        } else if let hint {
            IconButton(symbol: "person.crop.circle.badge.plus", help: "Follow \(FollowModel.host(hint))", active: true, size: 24) { store.openFollow(prefill: hint) }
        } else if store.notch?.model.phase != .peek {
            IconButton(symbol: "person.crop.circle.badge.plus", help: "Follow a blog", size: 24) { store.openFollow() }
        }
    }

    @ViewBuilder private var statusLabel: some View {
        // Where the post lives comes first, so a draft that's only here never looks like a live post.
        let d = store.draft
        let text: String? = switch d.sync {
        case .queued: "Waiting to send"
        case .local: d.isEmpty ? nil : "Only on this Mac"
        case .synced: d.remoteID == nil ? "Saved" : d.siteStatusLabel
        case .modified: d.remoteID == nil ? "Only on this Mac" : "\(d.siteStatusLabel), edited"
        }
        if store.route == .composer, let text {
            Text(text)
                .font(Theme.font(11))
                .foregroundStyle(Theme.textTertiary)
                .padding(.trailing, 6)
                .transition(.opacity)
                .id(text)
        }
    }
}

struct SiteIcon: View {
    var site: Site
    var size: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(Theme.fillStrong)
            Text(String(site.name.prefix(1)).uppercased()).font(.system(size: size * 0.58, weight: .bold)).foregroundStyle(Theme.text)
            if let url = site.iconURL {
                AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Color.clear }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}
