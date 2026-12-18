import NPCore
import SwiftUI

extension Draft {
    /// The draft with bookkeeping fields flattened, so edits can be told apart from saves.
    var editSignature: Draft {
        var copy = self
        copy.updatedAt = .distantPast
        copy.createdAt = .distantPast
        copy.sync = .local
        // What the site hands back after a send isn't an edit.
        copy.remoteID = nil
        copy.remoteLink = nil
        // Nor is the site's answer about where the post stands: a draft published in the block
        // editor must stay "untouched" here, or the copy looks newer than the site's and never clears.
        copy.remoteStatus = nil
        for i in copy.media.indices {
            copy.media[i].state = .local
            copy.media[i].remoteID = nil
            copy.media[i].remoteURL = nil
            copy.media[i].remoteSiteID = nil
            copy.media[i].videoPressGUID = nil
        }
        return copy
    }
}

/// Everything below the menu bar strip when the notch is open.
struct NotchContent: View {
    @Bindable var store: AppStore

    var body: some View {
        VStack(spacing: 0) {
            if let offer = store.shotOffer {
                ShotOfferBanner(store: store, offer: offer)
                    .transition(.notchSwap)
            }
            Group {
                switch store.route {
                case .composer: ComposerView(store: store)
                case .drafts: DraftsView(store: store)
                case .clipboard: ClipboardView(store: store)
                case .library: LibraryView(store: store)
                case .follow: FollowCardView(store: store)
                case .welcome: WelcomeView(store: store)
                }
            }
            .transition(.notchSwap)
        }
        .padding(.top, 6)
        .simultaneousGesture(TapGesture().onEnded { store.notch?.engage() })
    }
}

struct ComposerView: View {
    @Bindable var store: AppStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FormatRail(formats: store.formats, selection: store.draft.format) { store.setFormat($0) }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            if let confirmation = store.trashConfirmation, confirmation.target.draftID == store.draft.id {
                TrashConfirmationCard(store: store, confirmation: confirmation).padding(.horizontal, 16).padding(.bottom, 10).transition(.notchSwap)
                    .id(confirmation.id)
            } else if store.approvalDraftID == store.draft.id {
                ApprovalBanner(store: store).padding(.horizontal, 16).padding(.bottom, 10).transition(.notchSwap)
            } else if store.draft.isLiveOnSite, store.draft.sync != .local {
                LivePostBanner(store: store).padding(.horizontal, 16).padding(.bottom, 10).transition(.notchSwap)
            }

            // Everything between the format row and the bottom row scrolls as one, so a long post
            // or a tall options list can never push the Publish button off screen.
            ScrollViewReader { proxy in
                FittingScroll(maxHeight: scrollRoom) {
                    VStack(alignment: .leading, spacing: 0) {
                        // While a send is running the post is locked, so nothing typed mid-send can be lost.
                        Group {
                            EditorView(store: store)
                                .padding(.horizontal, 18)

                            TermsBar(store: store)
                                .padding(.horizontal, 18)
                                .padding(.top, 12)
                        }
                        .opacity(store.publish.isWorking ? 0.55 : 1)

                        if store.showOptions {
                            OptionsPanel(store: store)
                                .padding(.horizontal, 18)
                                .padding(.top, 12)
                                .transition(.notchSwap)
                                .id("options")
                        }
                    }
                    .padding(.bottom, 2)
                    .disabled(store.publish.isWorking)
                    .animation(Motion.micro, value: store.publish.isWorking)
                }
                .onChange(of: store.showOptions) { _, open in
                    guard open else { return }
                    // Bring the options into view once they've been laid out.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                        withAnimation(Motion.resize) { proxy.scrollTo("options", anchor: .top) }
                    }
                }
            }

            ComposerFooter(store: store)
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 12)
        }
        .onChange(of: store.draft.editSignature) { _, _ in store.touch() }
    }

    /// What's left for the scrolling area once the fixed rows have taken their share.
    private var scrollRoom: CGFloat {
        let total = store.notch?.model.maxContentHeight ?? 600
        let fixed: CGFloat = 6 + 38 + 54 + (store.shotOffer == nil ? 0 : 76) + (store.approvalDraftID == store.draft.id ? 66 : 0)
        return total - fixed
    }
}

/// The writing area. Its pieces come and go with the format, and the notch resizes around them.
struct EditorView: View {
    @Bindable var store: AppStore
    @State private var linkText = ""

    private var format: PostFormat { store.draft.format }
    private var showsMedia: Bool { [.image, .gallery, .video, .audio].contains(format) || !store.draft.media.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if format == .standard {
                NotchField(placeholder: "Title", text: $store.draft.title, font: Theme.font(19, .semibold))
                    .transition(.notchSwap)
            }

            if format == .link {
                LinkSection(store: store, linkText: $linkText)
                    .transition(.notchSwap)
            }

            if showsMedia {
                MediaTray(store: store)
                    .transition(.notchSwap)
            }

            HStack(alignment: .top, spacing: 10) {
                if format == .quote {
                    RoundedRectangle(cornerRadius: 1.5).fill(Theme.accentBright).frame(width: 3)
                        .transition(.opacity)
                }
                GrowingTextView(
                    text: $store.draft.body,
                    placeholder: placeholder,
                    font: format == .quote ? (NSFont(name: "Georgia-Italic", size: 17) ?? .systemFont(ofSize: 17)) : .systemFont(ofSize: format == .standard ? 15 : 16),
                    minHeight: format == .standard ? 96 : (format == .status || format == .aside ? 66 : 44),
                    maxHeight: 100_000,
                    focusToken: store.focusToken,
                    onFocus: { store.notch?.engage() },
                    onCommandReturn: { store.send() },
                    onPaste: { store.handlePaste($0) }
                )
            }
            .fixedSize(horizontal: false, vertical: true)

            if format == .quote {
                HStack(spacing: 6) {
                    Text("\u{2014}").foregroundStyle(Theme.textTertiary)
                    NotchField(placeholder: "Who said it, or where it's from", text: $store.draft.quoteCitation, font: Theme.font(13))
                }
                .transition(.notchSwap)

                GrowingTextView(
                    text: $store.draft.afterQuote,
                    placeholder: "Add your own words after the quote (optional). Markdown works.",
                    font: .systemFont(ofSize: 15),
                    minHeight: 44,
                    maxHeight: 100_000,
                    focusToken: 0,
                    onFocus: { store.notch?.engage() },
                    onCommandReturn: { store.send() },
                    onPaste: { store.handlePaste($0) }
                )
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .transition(.notchSwap)
            }

            if !store.aiTitleIdeas.isEmpty {
                IdeaStrip(title: "Title ideas", ideas: store.aiTitleIdeas) { idea in
                    store.draft.title = idea
                    if store.draft.format != .standard, store.formats.contains(.standard) { store.setFormat(.standard) }
                    withAnimation(Motion.resize) { store.aiTitleIdeas = [] }
                } dismiss: { withAnimation(Motion.resize) { store.aiTitleIdeas = [] } }
                .transition(.notchSwap)
            }
        }
        .onAppear { linkText = store.draft.linkURL?.absoluteString ?? "" }
        .onChange(of: store.draft.id) { _, _ in linkText = store.draft.linkURL?.absoluteString ?? "" }
        .onChange(of: store.draft.linkURL) { _, new in
            if let new, new.absoluteString != linkText { linkText = new.absoluteString }
            if new == nil, !linkText.isEmpty, URL(string: linkText)?.scheme != nil { linkText = "" }
        }
    }

    private var placeholder: String {
        switch format {
        case .status: "What's happening?"
        case .aside: "A quick aside…"
        case .link: "Why it's worth a click (optional)"
        case .quote: "The quote"
        case .image: "Caption (optional)"
        case .gallery: "Write about these (optional). Markdown works."
        case .video, .audio: "Say something about it (optional)"
        case .standard, .chat: "Write…"
        }
    }
}

struct LinkSection: View {
    @Bindable var store: AppStore
    @Binding var linkText: String
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "link").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                NotchField(placeholder: "Paste or type a link", text: $linkText, font: Theme.font(14)) { commit() }
                    .focused($focused)
                if store.linkPreviewLoading {
                    ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 14, height: 14)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onChange(of: linkText) { _, _ in commit() }

            if let preview = store.draft.linkPreview, preview.title != nil || preview.imageURL != nil {
                LinkPreviewCard(preview: preview)
                    .transition(.notchSwap)
            }
        }
        .onAppear { if store.draft.linkURL == nil, store.draft.body.isEmpty { focused = true } }
    }

    private func commit() {
        let trimmed = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        var candidate = trimmed
        if !candidate.isEmpty, !candidate.contains("://"), candidate.contains("."), !candidate.contains(" ") { candidate = "https://" + candidate }
        let url = URL(string: candidate).flatMap { ($0.scheme == "http" || $0.scheme == "https") && $0.host() != nil ? $0 : nil }
        guard url != store.draft.linkURL else { return }
        store.draft.linkURL = url
        withAnimation(Motion.resize) { store.draft.linkPreview = nil }
        store.fetchLinkPreview()
    }
}

struct LinkPreviewCard: View {
    var preview: LinkPreview
    var body: some View {
        HStack(spacing: 12) {
            if let image = preview.imageURL {
                AsyncImage(url: image) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() } else { Theme.fill }
                }
                .frame(width: 76, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(preview.title ?? preview.url.absoluteString).font(Theme.font(13, .semibold)).foregroundStyle(Theme.text).lineLimit(2)
                if let summary = preview.summary, !summary.isEmpty {
                    Text(summary).font(Theme.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                }
                Text(preview.siteName ?? preview.url.host() ?? "").font(Theme.font(11)).foregroundStyle(Theme.textTertiary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A row of suggestions from an AI action. Click one to use it.
struct IdeaStrip: View {
    var title: String
    var ideas: [String]
    var pick: (String) -> Void
    var dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(title, systemImage: "sparkles").font(Theme.font(11, .semibold)).foregroundStyle(Theme.textTertiary)
                Spacer()
                Button(action: dismiss) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.textTertiary).frame(width: 18, height: 18).contentShape(Rectangle()) }
                    .buttonStyle(PressableStyle(scale: 0.85))
                    .accessibilityLabel("Dismiss \(title.lowercased())")
            }
            ForEach(Array(ideas.enumerated()), id: \.offset) { index, idea in
                HoverRow(action: { pick(idea) }) {
                    Text(idea).font(Theme.font(13)).foregroundStyle(Theme.text).lineLimit(2)
                }
                .transition(.opacity.animation(Motion.stagger(index)))
            }
        }
        .padding(10)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
