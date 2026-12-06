import AppKit
import NPCore
import SwiftUI

/// Thumbnails of what is attached, with upload progress, plus a tile to add more.
struct MediaTray: View {
    @Bindable var store: AppStore
    @State private var editing: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ordered) { item in
                        if galleryCount > 1, item.id == firstOfGallery[item.gallery ?? 0], item.kind == .image {
                            Text("Gallery \((galleries.firstIndex(of: item.gallery ?? 0) ?? 0) + 1)")
                                .font(Theme.font(10, .semibold)).foregroundStyle(Theme.textTertiary)
                                .rotationEffect(.degrees(-90)).fixedSize().frame(width: 14, height: 72)
                        }
                        MediaTile(item: item, selected: editing == item.id) {
                            withAnimation(Motion.resize) { editing = editing == item.id ? nil : item.id }
                        } remove: {
                            if editing == item.id { editing = nil }
                            store.removeMedia(item.id)
                        }
                        .contextMenu {
                            if item.kind == .image, galleryCount > 1 {
                                ForEach(Array(galleries.enumerated()), id: \.element) { index, gallery in
                                    if gallery != (item.gallery ?? 0) { Button("Move to gallery \(index + 1)") { store.moveMedia(item.id, toGallery: gallery) } }
                                }
                            }
                            Button("Remove", role: .destructive) { store.removeMedia(item.id) }
                        }
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                    }
                    Button { store.pickFiles() } label: {
                        VStack(spacing: 5) {
                            Image(systemName: "plus").font(.system(size: 15, weight: .medium))
                            if store.draft.media.isEmpty {
                                Text(emptyHint).font(Theme.font(11)).multilineTextAlignment(.center)
                            }
                        }
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: store.draft.media.isEmpty ? 150 : 72, height: 72)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline.opacity(1.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(PressableStyle())
                    .help("Add images, video, or audio")
                    .accessibilityLabel("Add images, video, or audio")
                    if canAddGallery {
                        Button { store.startNewGallery() } label: {
                            VStack(spacing: 5) {
                                Image(systemName: "rectangle.stack.badge.plus").font(.system(size: 15, weight: .medium))
                                Text("New\ngallery").font(Theme.font(10)).multilineTextAlignment(.center)
                            }
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 72, height: 72)
                            .background(Theme.fill.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(PressableStyle())
                        .help("Start another gallery in this post")
                    }
                }
                .padding(.vertical, 1)
            }

            if let id = editing, let item = store.draft.media.first(where: { $0.id == id }) {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Alt").font(Theme.font(11, .semibold)).foregroundStyle(Theme.textTertiary).frame(width: 52, alignment: .leading)
                        NotchField(placeholder: "Describe it for people who can't see it", text: binding(id, \.alt), font: Theme.font(13))
                        if store.services.aiAvailable, item.kind == .image {
                            IconButton(symbol: "sparkles", help: "Write alt text with AI", size: 22) { store.runAI(.altText(id)) }
                        }
                    }
                    Divider().overlay(Theme.hairline)
                    HStack(spacing: 8) {
                        Text("Caption").font(Theme.font(11, .semibold)).foregroundStyle(Theme.textTertiary).frame(width: 52, alignment: .leading)
                        NotchField(placeholder: "Optional", text: binding(id, \.caption), font: Theme.font(13))
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .transition(.notchSwap)
            }
        }
    }

    /// Gallery numbers in use, lowest first.
    private var galleries: [Int] { Array(Set(store.draft.media.filter { $0.kind == .image }.map { $0.gallery ?? 0 })).sorted() }
    private var galleryCount: Int { galleries.count }
    /// Images grouped by gallery, then everything else, keeping the order things were added in.
    private var ordered: [MediaAttachment] {
        let images = store.draft.media.filter { $0.kind == .image }
        return galleries.flatMap { g in images.filter { ($0.gallery ?? 0) == g } } + store.draft.media.filter { $0.kind != .image }
    }
    private var firstOfGallery: [Int: UUID] {
        var first: [Int: UUID] = [:]
        for item in store.draft.media where item.kind == .image && first[item.gallery ?? 0] == nil { first[item.gallery ?? 0] = item.id }
        return first
    }
    /// Another gallery makes sense once the current one has at least two images.
    private var canAddGallery: Bool {
        [.gallery, .standard].contains(store.draft.format)
            && store.draft.media.filter { $0.kind == .image && ($0.gallery ?? 0) == store.activeGallery }.count >= 2
    }

    /// Looks the attachment up by id each time, so a removed or reordered item can't be written out of range.
    private func binding(_ id: UUID, _ keyPath: WritableKeyPath<MediaAttachment, String>) -> Binding<String> {
        Binding {
            store.draft.media.first { $0.id == id }?[keyPath: keyPath] ?? ""
        } set: { value in
            if let i = store.draft.media.firstIndex(where: { $0.id == id }) { store.draft.media[i][keyPath: keyPath] = value }
        }
    }

    private var emptyHint: String {
        switch store.draft.format {
        case .video: "Drop a video\nor click to choose"
        case .audio: "Drop audio\nor click to choose"
        default: "Drop images\nor click to choose"
        }
    }
}

struct MediaTile: View {
    var item: MediaAttachment
    var selected: Bool
    var tap: () -> Void
    var remove: () -> Void
    @State private var thumbnail: CGImage?
    @State private var hovering = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.fill)
            if let thumbnail {
                Image(decorative: thumbnail, scale: 2).resizable().scaledToFill()
                    .frame(width: 72, height: 72)
                    .transition(.opacity.animation(.easeOut(duration: 0.2)))
            } else if let remote = item.remoteURL, item.kind == .image {
                AsyncImage(url: remote) { phase in
                    if let img = phase.image { img.resizable().scaledToFill() } else { Color.clear }
                }
                .frame(width: 72, height: 72)
            } else {
                Image(systemName: item.kind == .video ? "play.rectangle.fill" : item.kind == .audio ? "waveform" : "photo")
                    .font(.system(size: 20)).foregroundStyle(Theme.textTertiary)
            }
            overlay
        }
        .frame(width: 72, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(selected ? Theme.accentBright : .clear, lineWidth: 2))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 18, height: 18).background(.black.opacity(0.7), in: Circle())
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.85))
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
                .accessibilityLabel("Remove \(item.filename)")
            }
        }
        .onHover { hovering = $0 }
        .animation(Motion.micro, value: hovering)
        .onTapGesture(perform: tap)
        .help(item.alt.isEmpty ? "\(item.filename). Click to add alt text." : item.alt)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.filename), \(item.alt.isEmpty ? "no alt text" : "alt text: \(item.alt)")")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { tap() }
        .accessibilityAction(named: "Remove") { remove() }
        .focusable()
        .onKeyPress(.return) { tap(); return .handled }
        .onKeyPress(.delete) { remove(); return .handled }
        .task(id: item.localURL) {
            guard let url = item.localURL, item.kind == .image else { return }
            let image = await Task.detached(priority: .userInitiated) { Media.thumbnail(for: url) }.value
            thumbnail = image
        }
    }

    @ViewBuilder private var overlay: some View {
        switch item.state {
        case .uploading(let progress):
            ZStack {
                Color.black.opacity(0.45)
                Circle().stroke(.white.opacity(0.25), lineWidth: 3).frame(width: 26, height: 26)
                Circle().trim(from: 0, to: max(0.03, progress)).stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90)).frame(width: 26, height: 26)
                    .animation(.linear(duration: 0.2), value: progress)
            }
        case .failed:
            ZStack { Color.black.opacity(0.5); Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning) }
        case .uploaded:
            VStack { Spacer(); HStack { Spacer(); Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(.white, Theme.success).padding(5) } }
        case .local:
            if item.alt.isEmpty, item.kind == .image {
                VStack { Spacer(); HStack { Text("ALT").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white.opacity(0.85)).padding(.horizontal, 4).padding(.vertical, 2).background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4)).padding(5); Spacer() } }
            }
        }
    }
}
