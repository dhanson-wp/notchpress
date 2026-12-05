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
            Text("NotchPress").font(Theme.font(12, .semibold)).foregroundStyle(Theme.textSecondary)
        }
    }

    private var trailing: some View {
        HStack(spacing: 2) {
            statusLabel
            if store.route == .composer || store.route == .drafts || store.route == .clipboard {
                IconButton(symbol: "tray.full", help: "Drafts and recent posts", active: store.route == .drafts, size: 24) {
                    withAnimation(Motion.resize) { store.route = store.route == .drafts ? .composer : .drafts }
                    if store.route == .drafts { store.loadPosts() }
                }
                IconButton(symbol: "square.and.pencil", help: "New post", size: 24) { store.newDraft() }
            }
        }
    }

    @ViewBuilder private var statusLabel: some View {
        let text: String? = switch store.draft.sync {
        case .local: store.draft.isEmpty ? nil : "Saved on this Mac"
        case .synced: "Up to date"
        case .modified: "Edited"
        case .queued: "Waiting to send"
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
