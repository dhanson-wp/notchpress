import NPCore
import SwiftUI

/// Drafts on this Mac, what's scheduled, and recent posts on the site. Click any to reopen it.
struct DraftsView: View {
    @Bindable var store: AppStore

    private var local: [Draft] { store.drafts.filter { $0.remoteID == nil || $0.sync != .synced } }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if let pending = store.pendingTrash {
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
                        TrashableRow(trashHelp: trashTitle, forceHover: store.snapshotHoverID == draft.id, onOpen: { store.open(draft) }, onTrash: { store.trash(draft) }) { hovering in
                            row(symbol: draft.format.symbol, title: draft.displayTitle, detail: detail(for: draft),
                                trailing: hovering ? nil : store.site(id: draft.siteID)?.host)
                        }
                        .contextMenu {
                            if let trashTitle { Button(trashTitle, role: .destructive) { store.trash(draft) } }
                        }
                        .transition(.opacity.animation(Motion.stagger(index)))
                    }
                }

                if !store.scheduledPosts.isEmpty {
                    section("Scheduled", empty: "", isEmpty: false) {
                        ForEach(store.scheduledPosts) { post in
                            HoverRow(action: { store.openRemote(post) }) {
                                row(symbol: "clock", title: post.title.isEmpty ? post.excerpt : post.title,
                                    detail: post.date.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "", trailing: nil)
                            }
                            .contextMenu { Button("Publish now") { store.publishNow(post) } }
                        }
                    }
                }

                section("Recent on \(store.site?.host ?? "the site")", empty: store.postsLoading ? "Loading…" : "No posts yet.", isEmpty: store.recentPosts.isEmpty) {
                    ForEach(store.recentPosts) { post in
                        let canTrash = ["draft", "pending"].contains(post.status)
                        TrashableRow(trashHelp: canTrash ? "Move to Trash" : nil, onOpen: { store.openRemote(post) }, onTrash: { store.trash(post) }) { _ in
                            row(symbol: post.format.symbol, title: post.title.isEmpty ? (post.excerpt.isEmpty ? "Untitled" : post.excerpt) : post.title,
                                detail: [post.status == "publish" ? nil : post.status.capitalized, post.date.map { $0.formatted(.relative(presentation: .named)) }].compactMap { $0 }.joined(separator: " · "),
                                trailing: nil)
                        }
                        .contextMenu {
                            if let link = post.link { Button("Open on the site") { NSWorkspace.shared.open(link) } }
                            if canTrash { Button("Move to Trash", role: .destructive) { store.trash(post) } }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 14)
            .animation(Motion.resize, value: store.pendingTrash)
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

    private func row(symbol: String, title: String, detail: String, trailing: String?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.textSecondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title.trimmingCharacters(in: .whitespacesAndNewlines)).font(Theme.font(13, .medium)).foregroundStyle(Theme.text).lineLimit(1)
                if !detail.isEmpty { Text(detail).font(Theme.font(11)).foregroundStyle(Theme.textTertiary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            if let trailing { Text(trailing).font(Theme.font(11)).foregroundStyle(Theme.textTertiary).lineLimit(1) }
        }
    }

    private func detail(for draft: Draft) -> String {
        var parts: [String] = []
        if case .queued(let message) = draft.sync { parts.append("Waiting to send: \(message)") }
        parts.append(draft.updatedAt.formatted(.relative(presentation: .named)))
        return parts.joined(separator: " · ")
    }
}
