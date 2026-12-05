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
