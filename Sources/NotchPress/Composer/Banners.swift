import AppKit
import NPCore
import SwiftUI

/// Shown when a screenshot tool hands over a capture: start a post with it, or add it to the one in progress.
struct ShotOfferBanner: View {
    @Bindable var store: AppStore
    var offer: ShotOffer

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let file = offer.localURL, !offer.isRecording {
                    AsyncImage(url: file) { phase in
                        if let img = phase.image { img.resizable().scaledToFill() } else { Theme.fill }
                    }
                } else {
                    ZStack { Theme.fill; Image(systemName: "play.rectangle.fill").foregroundStyle(Theme.textSecondary) }
                }
            }
            .frame(width: 64, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(offer.isRecording ? "Recording ready" : "Screenshot ready").font(Theme.font(13, .semibold)).foregroundStyle(Theme.text)
                Text(detail).font(Theme.font(11)).foregroundStyle(Theme.textTertiary).lineLimit(1).truncationMode(.middle)
                    .help(offer.localURL?.path ?? offer.remoteURL?.absoluteString ?? "")
            }
            Spacer(minLength: 8)
            if !store.draft.isEmpty {
                PillButton(title: "Add to this post") { store.acceptShot(into: .current) }
            }
            PillButton(title: "New post", kind: .primary) { store.acceptShot(into: .new) }
            IconButton(symbol: "xmark", help: "Dismiss", size: 24) { withAnimation(Motion.resize) { store.shotOffer = nil } }
        }
        .padding(10)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    /// Names the file, so it's clear what would be posted.
    private var detail: String {
        if let file = offer.localURL {
            let folder = (file.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
            return "\(file.lastPathComponent) in \(folder)"
        }
        return offer.remoteURL?.host() ?? "From your media library"
    }
}

/// Shown on a draft an AI app asked to publish. Nothing goes out until the person says so.
struct ApprovalBanner: View {
    @Bindable var store: AppStore

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accentBright)
            VStack(alignment: .leading, spacing: 1) {
                Text("Your AI app wants to publish this").font(Theme.font(13, .semibold)).foregroundStyle(Theme.text)
                Text("Read it over, then send it or keep it as a draft.").font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
            }
            Spacer(minLength: 8)
            PillButton(title: "Not now") { withAnimation(Motion.resize) { store.approvalDraftID = nil } }
        }
        .padding(10)
        .background(Theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Shown while the composer holds a post that's already live on the site, so it's clear that sending
/// changes that post, and a fresh post is one click away.
struct LivePostBanner: View {
    @Bindable var store: AppStore

    private var heading: String {
        switch store.draft.remoteStatus {
        case "future": "Editing a scheduled post"
        case "private": "Editing a private post"
        default: "Editing a published post"
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "pencil.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(heading).font(Theme.font(13, .semibold)).foregroundStyle(Theme.text)
                Text(store.superseded[store.draft.id] != nil
                     ? "The site has a newer version. This copy clears next time."
                     : "Sending updates it on \(store.site?.host ?? "your site").").font(Theme.font(11)).foregroundStyle(Theme.textTertiary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if let link = store.draft.remoteLink {
                PillButton(title: "View", symbol: "arrow.up.right.square") { NSWorkspace.shared.open(link) }
                    .help(link.absoluteString)
            }
            PillButton(title: "Cancel") { store.cancelLivePostEdit() }
                .disabled(store.publish.isWorking)
                .help(store.draft.sync == .synced
                      ? "Leave this post as it is on \(store.site?.host ?? "your site") and clear it from the notch"
                      : "Discard the changes made here and leave the post as it is on \(store.site?.host ?? "your site")")
            PillButton(title: "New post", symbol: "square.and.pencil", kind: .primary) { store.newDraft(format: store.settings.defaultFormat) }
                .disabled(store.publish.isWorking)
                .help("Leave this post as it is and start a new one")
        }
        .padding(10)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
