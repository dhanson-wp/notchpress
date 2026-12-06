import NPCore
import NPWordPress
import SwiftUI

/// The site's media library. Click an item to put it in the post. Drop files here, or use Upload,
/// to add them to the library without making a post.
struct LibraryView: View {
    @Bindable var store: AppStore
    private let columns = Array(repeating: GridItem(.fixed(92), spacing: 8), count: 6)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button { withAnimation(Motion.resize) { store.route = .composer } } label: {
                    Label(store.draft.media.isEmpty ? "Back" : "Done", systemImage: "chevron.left").font(Theme.font(12, .medium)).foregroundStyle(Theme.textSecondary)
                        .padding(.vertical, 4).contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.textTertiary)
                    NotchField(placeholder: "Search your media", text: $store.librarySearch, font: Theme.font(13))
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Theme.fill, in: Capsule())

                filter("All", nil)
                filter("Images", .image)
                filter("Video", .video)

                PillButton(title: "Upload", symbol: "arrow.up") { store.pickFilesForLibrary() }
                    .help("Add files to your media library without making a post")
            }

            ForEach(store.libraryUploads) { upload in
                HStack(spacing: 10) {
                    Image(systemName: upload.failure == nil ? "arrow.up.circle" : "exclamationmark.triangle")
                        .foregroundStyle(upload.failure == nil ? Theme.accentBright : Theme.warning)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(upload.failure ?? upload.name).font(Theme.font(12)).foregroundStyle(upload.failure == nil ? Theme.text : Theme.danger).lineLimit(2)
                        if upload.failure == nil {
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Theme.fill)
                                    Capsule().fill(Theme.accentBright).frame(width: max(4, geo.size.width * upload.progress))
                                        .animation(.easeOut(duration: 0.2), value: upload.progress)
                                }
                            }
                            .frame(height: 3)
                        }
                    }
                    if upload.failure != nil {
                        IconButton(symbol: "xmark", help: "Dismiss", size: 22) {
                            withAnimation(Motion.resize) { store.libraryUploads.removeAll { $0.id == upload.id } }
                        }
                    }
                }
                .padding(10)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .transition(.notchSwap)
            }

            if let error = store.libraryError {
                Label(error, systemImage: "exclamationmark.triangle").font(Theme.caption).foregroundStyle(Theme.danger)
            } else if store.library.isEmpty {
                Text(store.libraryLoading ? "Loading your media…" : "Nothing here yet. Drop files on the notch to add them to your library.")
                    .font(Theme.font(13)).foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(store.library) { item in
                            LibraryTile(item: item, chosen: store.isInPost(item)) { store.toggleInPost(item) }
                                .contextMenu {
                                    Button("Copy link") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(item.sourceURL.absoluteString, forType: .string)
                                    }
                                    Button("Open in browser") { NSWorkspace.shared.open(item.sourceURL) }
                                }
                                .onAppear { if item.id == store.library.last?.id { store.loadLibrary(reset: false) } }
                        }
                    }
                    .padding(.vertical, 1)
                }
                .frame(maxHeight: 300)
                .scrollBounceBehavior(.basedOnSize)
            }

            Text("Click to add to your post. Drop files here to upload them without making a post.")
                .font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 14)
        .onChange(of: store.librarySearch) { _, _ in store.loadLibrary(reset: true) }
        .onChange(of: store.site?.id) { _, _ in store.library = []; store.loadLibrary(reset: true) }
    }

    private func filter(_ title: String, _ kind: MediaKind?) -> some View {
        let active = store.libraryFilter == kind
        return Button {
            store.libraryFilter = kind
            store.loadLibrary(reset: true)
        } label: {
            Text(title).font(Theme.font(12, .medium))
                .foregroundStyle(active ? .white : Theme.textSecondary)
                .padding(.horizontal, 10).frame(height: 26)
                .background(active ? Theme.accent : Theme.fill, in: Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct LibraryTile: View {
    var item: LibraryMedia
    var chosen: Bool
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Theme.fill
                if let thumbnail = item.thumbnailURL {
                    AsyncImage(url: thumbnail) { phase in
                        if let image = phase.image { image.resizable().scaledToFill().transition(.opacity.animation(.easeOut(duration: 0.2))) } else { Color.clear }
                    }
                    .frame(width: 92, height: 92)
                } else {
                    Image(systemName: item.kind == .video ? "play.rectangle.fill" : item.kind == .audio ? "waveform" : "doc")
                        .font(.system(size: 22)).foregroundStyle(Theme.textTertiary)
                }
                if item.kind == .video {
                    VStack { Spacer(); HStack { Image(systemName: "play.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        .padding(5).background(.black.opacity(0.6), in: Circle()).padding(5); Spacer() } }
                }
                if chosen {
                    Color.black.opacity(0.35)
                    CheckBadge(size: 24)
                }
            }
            .frame(width: 92, height: 92)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(chosen ? Theme.accentBright : (hovering ? Theme.hairline.opacity(2.5) : .clear), lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .animation(Motion.micro, value: hovering)
        .animation(Motion.snap, value: chosen)
        .help(item.title.isEmpty ? item.sourceURL.lastPathComponent : item.title)
        .accessibilityLabel("\(item.title.isEmpty ? item.sourceURL.lastPathComponent : item.title), \(item.kind.rawValue)\(chosen ? ", in this post" : "")")
    }
}
