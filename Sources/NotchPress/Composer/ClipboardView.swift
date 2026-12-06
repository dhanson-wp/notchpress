import SwiftUI

/// The last few things copied: links, images, and snippets. Click one to put it in the post.
struct ClipboardView: View {
    @Bindable var store: AppStore

    /// Says what clicking the row will do, so it reads as a button and not a list of history.
    private func actionLabel(for item: ClipboardItem) -> String {
        let empty = store.draft.isEmpty
        switch item.content {
        case .url: return empty ? "Start a link post" : "Add link"
        case .text: return empty ? "Start a post" : "Add text"
        case .image: return empty ? "Start an image post" : "Add image"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button { withAnimation(Motion.resize) { store.route = .composer } } label: {
                    Label("Back", systemImage: "chevron.left").font(Theme.font(12, .medium)).foregroundStyle(Theme.textSecondary)
                        .padding(.vertical, 4).contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                Spacer()
                Text("Copied recently. Click one to use it.").font(Theme.font(11, .semibold)).foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 10)

            if store.clipboard.isEmpty {
                Text("Copy a link, an image, or some text and it shows up here.")
                    .font(Theme.font(13)).foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 10).padding(.vertical, 18)
            } else {
                ForEach(Array(store.clipboard.enumerated()), id: \.element.id) { index, item in
                    HoverRow(action: { store.insertClipboard(item) }) {
                        HStack(spacing: 10) {
                            switch item.content {
                            case .url(let url):
                                Image(systemName: "link").frame(width: 30, height: 30).background(Theme.fill, in: RoundedRectangle(cornerRadius: 7))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(url.host() ?? url.absoluteString).font(Theme.font(13, .medium)).foregroundStyle(Theme.text).lineLimit(1)
                                    Text(url.absoluteString).font(Theme.font(11)).foregroundStyle(Theme.textTertiary).lineLimit(1)
                                }
                            case .text(let text):
                                Image(systemName: "text.alignleft").frame(width: 30, height: 30).background(Theme.fill, in: RoundedRectangle(cornerRadius: 7))
                                Text(text.trimmingCharacters(in: .whitespacesAndNewlines)).font(Theme.font(13)).foregroundStyle(Theme.text).lineLimit(2)
                            case .image(let file, let size):
                                AsyncImage(url: file) { phase in
                                    if let img = phase.image { img.resizable().scaledToFill() } else { Theme.fill }
                                }
                                .frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 7))
                                Text("Image, \(Int(size.width)) × \(Int(size.height))").font(Theme.font(13)).foregroundStyle(Theme.text)
                            }
                            Spacer(minLength: 8)
                            Text(actionLabel(for: item))
                                .font(Theme.font(11, .semibold)).foregroundStyle(Theme.accentBright)
                                .padding(.horizontal, 9).frame(height: 22)
                                .background(Theme.accent.opacity(0.22), in: Capsule())
                                .fixedSize()
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                    }
                    .transition(.opacity.animation(Motion.stagger(index)))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 14)
    }
}
