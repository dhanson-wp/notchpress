import NPCore
import os
import SwiftUI
import UniformTypeIdentifiers

/// Drag and drop is hard to watch from outside, so its steps go to the system log:
/// `log stream --predicate 'subsystem == "com.derekhanson.notchpress" AND category == "drop"'`
enum DropLog {
    static let log = Logger(subsystem: "com.derekhanson.notchpress", category: "drop")
}

/// The notch itself: a black shape that rests on the hardware notch and grows to hold content.
struct NotchRootView<Content: View, Header: View>: View {
    @Bindable var model: NotchModel
    var expandedWidth: CGFloat
    var onDismiss: () -> Void
    /// What the drop zone offers while something is dragged toward the notch.
    var dropChoices: () -> DropChoices = { .none }
    /// Receives whatever was dropped, and which part of the drop zone it was let go on (nil when it
    /// landed on the open composer). Return true when it was taken.
    var onDrop: ([NSItemProvider], NotchModel.DropTarget?) -> Bool = { _, _ in false }
    @ViewBuilder var header: () -> Header
    @ViewBuilder var content: () -> Content

    private var notch: CGSize { model.geometry.notchSize }
    private var expanded: Bool { model.phase == .expanded }

    private var hoverPeek: Bool { model.phase == .peek && model.peekMessage == nil && !model.dragInFlight }
    /// While something is dragged toward the notch, the drop zone shows in place of everything else,
    /// even over an open composer, so the drop can't fall into the text field by accident.
    private var dropZone: Bool { model.phase != .collapsed && model.peekMessage == nil && model.dragInFlight }
    private var wingMessage: PeekMessage? { model.phase == .peek ? model.peekMessage.flatMap { $0.detail != nil ? $0 : nil } : nil }

    private var topRadius: CGFloat { model.phase == .collapsed ? 6 : 8 }
    private var bottomRadius: CGFloat {
        switch model.phase {
        case .collapsed: 10
        case .peek: dropZone ? 26 : (model.peekMessage != nil && wingMessage == nil ? 22 : 12)
        case .expanded: 26
        }
    }

    private var bodyWidth: CGFloat {
        switch model.phase {
        case .collapsed: notch.width
        case .peek:
            if wingMessage != nil { max(notch.width + 210, 400) }
            else if model.peekMessage != nil { 440 }
            else if model.dragInFlight { 600 }
            else { max(notch.width + 194, 384) }
        case .expanded: expandedWidth
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            if expanded {
                // The rest of the canvas: a click here dismisses, like clicking outside a menu.
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onDismiss)
            }
            shell
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .coordinateSpace(name: "canvas")
    }

    private var shell: some View {
        VStack(spacing: 0) {
            // The strip level with the menu bar: the "wings" either side of the camera housing.
            ZStack {
                if expanded || hoverPeek {
                    header()
                        .frame(width: bodyWidth, height: notch.height)
                        .transition(.opacity.animation(.easeOut(duration: 0.25).delay(0.08)))
                } else if let message = wingMessage {
                    WingMessage(message: message, gap: notch.width)
                        .frame(width: bodyWidth, height: notch.height)
                        .transition(.opacity.animation(.easeOut(duration: 0.2)))
                        .id(message.id)
                }
            }
            .frame(height: notch.height)

            if model.phase == .peek, wingMessage == nil, let message = model.peekMessage {
                PeekLabel(message: message)
                    .transition(.notchSwap)
            } else if dropZone {
                DropZone(model: model, choices: dropChoices())
                    .transition(.notchSwap)
            }

            if expanded, !dropZone {
                content()
                    .frame(width: expandedWidth)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.asymmetric(
                        insertion: .modifier(active: NotchContentTransition(visible: false), identity: NotchContentTransition(visible: true)).animation(Motion.contentIn),
                        removal: .opacity.animation(Motion.contentOut)
                    ))
            }
        }
        .frame(width: bodyWidth, alignment: .top)
        .clipped()
        .padding(.horizontal, topRadius)
        .background(.black)
        .clipShape(NotchShape(topRadius: topRadius, bottomRadius: bottomRadius))
        .overlay {
            if model.isDropTargeted {
                NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
                    .stroke(Theme.accentBright.opacity(0.9), lineWidth: 2)
                    .transition(.opacity.animation(.easeOut(duration: 0.2)))
            }
        }
        .shadow(color: .black.opacity(model.phase == .collapsed ? 0 : 0.35), radius: model.phase == .collapsed ? 0 : 15, y: model.phase == .collapsed ? 0 : 18)
        // No swelling while the drop zone is up: its targets are found by where the pointer is,
        // and that has to match what is drawn.
        .scaleEffect(model.isDropTargeted && !dropZone && !Motion.reduce ? 1.03 : 1, anchor: .top)
        .animation(Motion.open, value: model.isDropTargeted)
        .animation(Motion.resize, value: model.peekMessage)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("canvas")) } action: { model.shapeFrame = $0 }
        .coordinateSpace(name: NotchDropDelegate.space)
        .onDrop(of: NotchDropDelegate.types, delegate: NotchDropDelegate(model: model, onDrop: onDrop))
    }
}

/// A message that fits in the strip beside the camera housing: what happened on the left, where on the right.
private struct WingMessage: View {
    let message: PeekMessage
    let gap: CGFloat
    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                if message.tone == .success { CheckBadge() }
                else { Image(systemName: message.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(message.tone == .failure ? Theme.danger : Theme.textSecondary) }
                Text(message.text).font(Theme.font(12, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: gap)
            Text(message.detail ?? "").font(Theme.font(12)).foregroundStyle(Theme.textSecondary).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
    }
}

/// The success mark: the badge turns in out of a blur, then the tick draws itself.
struct CheckBadge: View {
    var size: CGFloat = 15
    @State private var arrived = false
    @State private var drawn = false

    var body: some View {
        ZStack {
            Circle().fill(Theme.success)
            CheckShape()
                .trim(from: 0, to: drawn ? 1 : 0)
                .stroke(.black.opacity(0.85), style: StrokeStyle(lineWidth: size * 0.13, lineCap: .round, lineJoin: .round))
                .padding(size * 0.27)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(arrived || Motion.reduce ? 0 : 80))
        .blur(radius: arrived || Motion.reduce ? 0 : 8)
        .opacity(arrived ? 1 : 0)
        .onAppear {
            withAnimation(Motion.ease(0.5)) { arrived = true }
            withAnimation(Motion.ease(0.3).delay(0.08)) { drawn = true }
        }
        .accessibilityHidden(true)
    }
}

private nonisolated struct CheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.05))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY - rect.height * 0.08))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.1))
        return p
    }
}

/// Shown while something is being dragged toward the notch: one target per format, so where you let
/// go decides what kind of post it becomes, plus the draft in progress when there is one.
private struct DropZone: View {
    let model: NotchModel
    let choices: DropChoices

    /// What "Post about this" starts: a link post where the site has them.
    private var linkFormat: PostFormat { choices.formats.contains(.link) ? .link : (choices.formats.first ?? .standard) }

    private var caption: String {
        if let host = choices.followHost { return "Post about this link, or follow \(host)" }
        if choices.library { return "Drop on Library to upload, or on a format to start a post" }
        if choices.current != nil { return "Add to this post, or drop on a format to start a new one" }
        return "Drop on a format to start a post"
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(caption).font(Theme.font(12)).foregroundStyle(Theme.textSecondary).lineLimit(1)
            HStack(spacing: 6) {
                if let current = choices.current {
                    tile(.current, symbol: current.symbol, title: "This post", detail: current.label, prominent: true)
                }
                if choices.followHost != nil {
                    // A web link: write about it, or follow the blog it came from.
                    tile(.format(linkFormat), symbol: linkFormat.symbol, title: "Post about this")
                    tile(.follow, symbol: "person.crop.circle.badge.plus", title: "Follow this blog")
                } else {
                    ForEach(choices.formats) { format in
                        tile(.format(format), symbol: format.symbol, title: format.label)
                    }
                }
                if choices.library, choices.followHost == nil {
                    tile(.library, symbol: "photo.on.rectangle.angled", title: "Library", prominent: true)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 14)
        .animation(.easeOut(duration: 0.15), value: model.dropTarget)
    }

    private func tile(_ target: NotchModel.DropTarget, symbol: String, title: String, detail: String? = nil, prominent: Bool = false) -> some View {
        let on = model.dropTarget == target
        return VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                .foregroundStyle(on ? Theme.accentBright : (prominent ? Theme.text : Theme.textSecondary))
            Text(title).font(Theme.font(11.5, .semibold)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.8)
            if let detail {
                Text(detail).font(Theme.font(10.5)).foregroundStyle(Theme.textSecondary).lineLimit(1)
            }
        }
        .frame(width: prominent ? 96 : nil, height: 76)
        .frame(maxWidth: prominent ? nil : .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? Theme.accent.opacity(0.22) : Theme.fill.opacity(prominent ? 0.9 : 0.6)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(on ? Theme.accentBright : Theme.hairline.opacity(1.8), style: StrokeStyle(lineWidth: on ? 1.5 : 1, dash: on ? [] : [4, 3])))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(NotchDropDelegate.space)) } action: { model.dropTargetFrames[target] = $0 }
        .onDisappear { model.dropTargetFrames[target] = nil }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
    }
}

private struct PeekLabel: View {
    let message: PeekMessage
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: message.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
            Text(message.text)
                .font(Theme.font(13, .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }
    private var tint: Color {
        switch message.tone {
        case .neutral: Theme.textSecondary
        case .success: Theme.success
        case .failure: Theme.danger
        }
    }
}

private struct NotchDropDelegate: DropDelegate {
    static let space = "notchShell"
    static let types: [UTType] = [.fileURL, .url, .image, .movie, .audio, .plainText, .utf8PlainText]
    let model: NotchModel
    let onDrop: ([NSItemProvider], NotchModel.DropTarget?) -> Bool

    /// The drop zone's target under the pointer. Gaps between targets count as the nearest one.
    private func target(at point: CGPoint) -> NotchModel.DropTarget? {
        guard model.dragInFlight, !model.dropTargetFrames.isEmpty else { return nil }
        let frames = model.dropTargetFrames
        if let hit = frames.first(where: { $0.value.insetBy(dx: -4, dy: -6).contains(point) }) { return hit.key }
        // Below or beside the row, take the closest target horizontally.
        return frames.min { abs($0.value.midX - point.x) < abs($1.value.midX - point.x) }?.key
    }

    func dropEntered(info: DropInfo) {
        DropLog.log.notice("dropEntered phase=\(String(describing: model.phase), privacy: .public)")
        model.isDropTargeted = true
        model.dropTarget = target(at: info.location)
    }
    func dropExited(info: DropInfo) {
        model.isDropTargeted = false
        model.dropTarget = nil
    }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        let t = target(at: info.location)
        if t != model.dropTarget { model.dropTarget = t }
        return DropProposal(operation: .copy)
    }
    func performDrop(info: DropInfo) -> Bool {
        let t = target(at: info.location) ?? model.dropTarget
        let providers = info.itemProviders(for: Self.types)
        DropLog.log.notice("performDrop target=\(String(describing: t), privacy: .public) providers=\(providers.count) types=\(providers.flatMap(\.registeredTypeIdentifiers).joined(separator: ","), privacy: .public)")
        model.isDropTargeted = false
        model.dropTarget = nil
        let taken = onDrop(providers, t)
        DropLog.log.notice("performDrop taken=\(taken)")
        return taken
    }
}
