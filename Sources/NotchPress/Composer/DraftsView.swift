import NPCore
import SwiftUI

/// Drafts on this Mac, what's scheduled, and recent posts on the site. Click any to reopen it.
struct DraftsView: View {
    @Bindable var store: AppStore

    private var local: [Draft] { store.drafts.filter { $0.remoteID == nil || $0.sync != .synced } }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if let confirmation = store.trashConfirmation {
                    TrashConfirmationCard(store: store, confirmation: confirmation)
                        .transition(.opacity)
                        .id(confirmation.id)
                } else if store.trashChecking != nil {
                    TrashCheckingRow(host: store.site?.host ?? "the site")
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .transition(.opacity)
                } else if let pending = store.pendingTrash {
                    TrashUndoBar(store: store, pending: pending)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .transition(.opacity)
                        .id(pending.id)
                }
                section("On this Mac", empty: "Nothing in progress.", isEmpty: local.isEmpty) {
                    ForEach(Array(local.enumerated()), id: \.element.id) { index, draft in
                        let trashTitle = store.trashTitle(for: draft)
                        let link = draft.isLiveOnSite && draft.remoteStatus != "future" ? draft.remoteLink : nil
                        TrashableRow(trashHelp: trashTitle, viewLink: link, viewHelp: "View on \(store.site(id: draft.siteID)?.host ?? "the site")",
                                     forceHover: store.snapshotHoverID == draft.id, onOpen: { store.open(draft) }, onTrash: { store.trash(draft) }) { hovering in
                            row(symbol: draft.format.symbol, title: draft.displayTitle, detail: detail(for: draft),
                                trailing: hovering ? nil : store.site(id: draft.siteID)?.host, live: draft.isLiveOnSite)
                        }
                        .contextMenu {
                            if let link { Button("Open on the site") { NSWorkspace.shared.open(link) } }
                            if let trashTitle { Button(trashTitle, role: .destructive) { store.trash(draft) } }
                        }
                        .transition(.opacity.animation(Motion.stagger(index)))
                    }
                }

                if !store.scheduledPosts.isEmpty {
                    section("Scheduled", empty: "", isEmpty: false) {
                        ForEach(store.scheduledPosts) { post in
                            HoverRow(action: { store.openRemote(post) }) {
                                row(symbol: "clock", title: post.listTitle,
                                    detail: post.date.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "", trailing: nil)
                            }
                            .contextMenu { Button("Publish now") { store.publishNow(post) } }
                        }
                    }
                }

                section("Recent on \(store.site?.host ?? "the site")", empty: store.postsLoading ? "Loading…" : "No posts yet.", isEmpty: store.recentPosts.isEmpty) {
                    ForEach(store.recentPosts) { post in
                        let trashTitle = store.trashTitle(for: post)
                        let link = post.isLive ? post.link : nil
                        TrashableRow(trashHelp: trashTitle, viewLink: link, viewHelp: "View on \(store.site?.host ?? "the site")",
                                     forceHover: store.snapshotHoverRemoteID == post.id, onOpen: { store.openRemote(post) }, onTrash: { store.trash(post) }) { _ in
                            row(symbol: post.format.symbol, title: post.listTitle,
                                detail: [RemotePost.statusLabel(post.status), post.date.map { $0.formatted(.relative(presentation: .named)) }].compactMap { $0 }.joined(separator: " · "),
                                trailing: nil, live: post.isLive)
                        }
                        .contextMenu {
                            if let link = post.link { Button("Open on the site") { NSWorkspace.shared.open(link) } }
                            if let trashTitle { Button(trashTitle, role: .destructive) { store.trash(post) } }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 14)
            .animation(Motion.resize, value: store.pendingTrash)
            .animation(Motion.resize, value: store.trashConfirmation)
        }
        .frame(maxHeight: 380)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func section<Content: View>(_ title: String, empty: String, isEmpty: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.font(11, .semibold)).foregroundStyle(Theme.textTertiary).padding(.horizontal, 10).padding(.bottom, 4)
            if isEmpty {
                Text(empty).font(Theme.font(13)).foregroundStyle(Theme.textTertiary).padding(.horizontal, 10).padding(.vertical, 6)
            } else {
                content()
            }
        }
    }

    private func row(symbol: String, title: String, detail: String, trailing: String?, live: Bool = false) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textSecondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title.trimmingCharacters(in: .whitespacesAndNewlines)).font(Theme.font(13, .medium)).foregroundStyle(Theme.text).lineLimit(1)
                if !detail.isEmpty {
                    HStack(spacing: 5) {
                        // A green dot marks what readers can see, so live posts stand apart from drafts at a glance.
                        if live { Circle().fill(Theme.success).frame(width: 6, height: 6).accessibilityHidden(true) }
                        Text(detail).font(Theme.font(11)).foregroundStyle(Theme.textTertiary).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 8)
            if let trailing { Text(trailing).font(Theme.font(11)).foregroundStyle(Theme.textTertiary).lineLimit(1) }
        }
    }

    private func detail(for draft: Draft) -> String {
        var parts: [String] = []
        if case .queued(let message) = draft.sync { parts.append("Waiting to send: \(message)") } else {
            parts.append(draft.siteStatusLabel + (draft.remoteID != nil && draft.sync == .modified ? ", edited here" : ""))
        }
        parts.append(draft.updatedAt.formatted(.relative(presentation: .named)))
        return parts.joined(separator: " · ")
    }
}
