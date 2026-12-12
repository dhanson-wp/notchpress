import SwiftUI

/// A round icon button used along the bottom of the composer.
struct IconButton: View {
    var symbol: String
    var help: String
    var active = false
    var size: CGFloat = 30
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(active ? Theme.accentBright : (hovering ? Theme.text : Theme.textSecondary))
                .frame(width: size, height: size)
                .background(active ? Theme.accent.opacity(0.22) : (hovering ? Theme.fillHover : .clear), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.92))
        .onHover { hovering = $0 }
        .animation(Motion.micro, value: hovering)
        .animation(Motion.micro, value: active)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// A small rounded label, optionally removable, for tags and terms.
struct Chip: View {
    var text: String
    var symbol: String?
    var tint: Color = Theme.textSecondary
    var onRemove: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)) }
            Text(text).font(Theme.font(12, .medium)).lineLimit(1)
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle(scale: 0.85))
                .opacity(hovering ? 1 : 0.55)
                .accessibilityLabel("Remove \(text)")
            }
        }
        .foregroundStyle(tint)
        .padding(.leading, 9)
        .padding(.trailing, onRemove == nil ? 9 : 4)
        .frame(height: 24)
        .background(Theme.fill, in: Capsule())
        .onHover { hovering = $0 }
    }
}

/// A row that highlights on hover, for lists inside the notch.
struct HoverRow<Content: View>: View {
    var action: () -> Void
    /// Draws the row as hovered, for snapshots.
    var forceHover = false
    @ViewBuilder var content: () -> Content
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            content()
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(hovering || forceHover ? Theme.fillHover : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(PressableStyle(scale: 0.985))
        .onHover { hovering = $0 }
        .animation(Motion.micro, value: hovering)
    }
}

/// A capsule button with a filled or quiet look.
struct PillButton: View {
    enum Kind { case primary, quiet, danger }
    var title: String
    var symbol: String?
    var kind: Kind = .quiet
    var busy = false
    var action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if busy {
                    ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 12, height: 12)
                } else if let symbol {
                    Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                }
                Text(title).font(Theme.font(13, .semibold))
            }
            .foregroundStyle(kind == .quiet ? Theme.text : .white)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(background, in: Capsule())
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .animation(Motion.micro, value: hovering)
    }

    private var background: Color {
        switch kind {
        case .primary: hovering && enabled ? Theme.accentBright.opacity(0.9) : Theme.accent
        case .quiet: hovering && enabled ? Theme.fillStrong : Theme.fill
        case .danger: Color(red: 0.86, green: 0.22, blue: 0.20).opacity(hovering && enabled ? 1 : 0.88)
        }
    }
}

/// A plain single-line field styled for the notch.
struct NotchField: View {
    var placeholder: String
    @Binding var text: String
    var font: Font = Theme.body
    var onSubmit: () -> Void = {}
    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Theme.textTertiary))
            .textFieldStyle(.plain)
            .font(font)
            .foregroundStyle(Theme.text)
            .onSubmit(onSubmit)
    }
}

/// A switch row with a title and optional detail line.
struct ToggleRow: View {
    var title: String
    var detail: String?
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.font(13)).foregroundStyle(Theme.text)
                if let detail { Text(detail).font(Theme.caption).foregroundStyle(Theme.textTertiary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .tint(Theme.accent)
    }
}

/// A scrolling area that is exactly as tall as its content until it reaches a limit, then scrolls.
/// This is what keeps a long post from pushing the rest of the composer off screen.
struct FittingScroll<Content: View>: View {
    var maxHeight: CGFloat
    @ViewBuilder var content: () -> Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView(.vertical, showsIndicators: contentHeight > maxHeight) {
            content()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if contentHeight == 0 { contentHeight = height } else { withAnimation(Motion.resize) { contentHeight = height } }
                }
        }
        .frame(height: min(max(contentHeight, 1), max(maxHeight, 120)))
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// Lays chips out in rows that wrap.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        // Only as wide as the chips need, so two of these can sit side by side.
        return CGSize(width: rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for (index, origin) in rows.origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (origins: [CGPoint], width: CGFloat, height: CGFloat) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (origins, maxX, y + rowHeight)
    }
}

/// A placeholder block that glints while something loads. It holds still with Reduce Motion on.
struct Shimmer: View {
    var radius: CGFloat = 5
    @State private var sweep: CGFloat = -1

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Theme.fill)
            .overlay {
                GeometryReader { geo in
                    LinearGradient(colors: [.clear, Theme.fillHover, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width * 0.6)
                        .offset(x: sweep * geo.size.width)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onAppear {
                guard !Motion.reduce else { return }
                withAnimation(Motion.shimmer) { sweep = 1 }
            }
            .accessibilityHidden(true)
    }
}

/// Says a draft just went to the trash, with Undo while it can still come back.
struct TrashUndoBar: View {
    @Bindable var store: AppStore
    var pending: PendingTrash

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "trash").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.textSecondary)
            Text(pending.label).font(Theme.font(12, .medium)).foregroundStyle(Theme.textSecondary).lineLimit(1)
            Button("Undo") { store.undoTrash() }
                .buttonStyle(.plain)
                .font(Theme.font(12, .semibold))
                .foregroundStyle(Theme.accentBright)
                .help("Put it back")
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Undo") { store.undoTrash() }
    }
}

/// A list row with a trash button that shows on hover, so deleting doesn't depend on finding the context menu.
/// A post readers can see also gets a button that opens it on the site.
struct TrashableRow<Content: View>: View {
    var trashHelp: String?
    /// Where the post can be seen on the site, for live posts.
    var viewLink: URL? = nil
    var viewHelp = "View on the site"
    /// Draws the row as hovered, for snapshots.
    var forceHover = false
    var onOpen: () -> Void
    var onTrash: () -> Void
    /// Gets whether the trash button is showing, so the row can clear room for it.
    @ViewBuilder var content: (Bool) -> Content
    @State private var hovering = false

    var body: some View {
        let showTrash = (hovering || forceHover) && trashHelp != nil
        HoverRow(action: onOpen, forceHover: forceHover) {
            content(showTrash)
                .padding(.trailing, (viewLink == nil ? 0 : 22) + (showTrash ? 22 : 0))
        }
        .overlay(alignment: .trailing) {
            // Trash comes in to the left of View, so View stays in the same column on every row.
            HStack(spacing: 0) {
                if let trashHelp, showTrash {
                    IconButton(symbol: "trash", help: trashHelp, size: 24, action: onTrash)
                        .transition(.opacity)
                }
                if let viewLink {
                    IconButton(symbol: "arrow.up.right.square", help: viewHelp, size: 24) { NSWorkspace.shared.open(viewLink) }
                }
            }
            .padding(.trailing, 6)
        }
        .onHover { hovering = $0 }
        .animation(Motion.micro, value: hovering)
    }
}

/// Asks before a post readers can see is deleted. Shown when the site says the post is live,
/// whatever NotchPress thought before. Nothing happens on the site until a button is picked.
struct TrashConfirmationCard: View {
    @Bindable var store: AppStore
    var confirmation: TrashConfirmation

    private var title: String {
        let t = confirmation.post.listTitle
        return t.count > 60 ? String(t.prefix(60)) + "…" : t
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.warning)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(confirmation.headline).font(Theme.font(13, .semibold)).foregroundStyle(Theme.text)
                    Text(confirmation.post.status == "future"
                         ? "“\(title)” is scheduled. Moving it to the trash means it won't go out."
                         : "“\(title)” is on your site. Moving it to the trash takes it down.")
                        .font(Theme.font(11)).foregroundStyle(Theme.textSecondary).lineLimit(2)
                }
                Spacer(minLength: 8)
                if let link = confirmation.post.link, confirmation.post.status != "future" {
                    IconButton(symbol: "arrow.up.right.square", help: "View on \(confirmation.host)", size: 24) { NSWorkspace.shared.open(link) }
                }
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                PillButton(title: "Cancel") { store.cancelTrashConfirmation() }
                if confirmation.hasLocalCopy {
                    PillButton(title: "Remove from NotchPress", kind: .primary) { store.confirmTrashKeepingPost() }
                        .help("Keep the post on \(confirmation.host) and clear the copy here")
                }
                PillButton(title: "Move post to Trash", symbol: "trash", kind: .danger) { store.confirmTrashLivePost() }
                    .help("Take it off \(confirmation.host). It can be restored from the site's trash for 30 days.")
            }
        }
        .padding(12)
        .background(Theme.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.warning.opacity(0.25)))
        .accessibilityElement(children: .contain)
    }
}

/// Shown for the moment the site is asked whether a post is live, before anything is deleted.
struct TrashCheckingRow: View {
    var host: String
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 12, height: 12)
            Text("Checking \(host)…").font(Theme.font(12, .medium)).foregroundStyle(Theme.textSecondary)
        }
    }
}
