import SwiftUI
import UniformTypeIdentifiers

/// The notch itself: a black shape that rests on the hardware notch and grows to hold content.
struct NotchRootView<Content: View, Header: View>: View {
    @Bindable var model: NotchModel
    var expandedWidth: CGFloat
    var onDismiss: () -> Void
    /// Called when a drag carrying content moves onto the notch.
    var onDragEnter: () -> Void = {}
    /// Receives whatever was dropped. Return true when it was taken.
    var onDrop: ([NSItemProvider]) -> Bool = { _ in false }
    @ViewBuilder var header: () -> Header
    @ViewBuilder var content: () -> Content

    private var notch: CGSize { model.geometry.notchSize }
    private var expanded: Bool { model.phase == .expanded }

    private var hoverPeek: Bool { model.phase == .peek && model.peekMessage == nil && !model.dragInFlight }
    private var dropZone: Bool { model.phase == .peek && model.peekMessage == nil && model.dragInFlight }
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
            else if model.dragInFlight { 540 }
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
                DropZone(targeted: model.isDropTargeted)
                    .transition(.notchSwap)
            }

            if expanded {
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
        .scaleEffect(model.isDropTargeted && !Motion.reduce ? 1.03 : 1, anchor: .top)
        .animation(Motion.open, value: model.isDropTargeted)
        .animation(Motion.resize, value: model.peekMessage)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("canvas")) } action: { model.shapeFrame = $0 }
        .onDrop(of: [.fileURL, .url, .image, .movie, .audio, .plainText, .utf8PlainText], delegate: NotchDropDelegate(model: model, onEnter: onDragEnter, onDrop: onDrop))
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

/// Shown while something is being dragged: a wide, obvious place to let go.
private struct DropZone: View {
    var targeted: Bool
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "arrow.down.to.line").font(.system(size: 20, weight: .medium))
                .foregroundStyle(targeted ? Theme.accentBright : Theme.textSecondary)
            Text("Drop to post").font(Theme.font(15, .semibold)).foregroundStyle(Theme.text)
            Text("Links, images, video, or text").font(Theme.font(12)).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 126)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(targeted ? Theme.accent.opacity(0.18) : Theme.fill.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(targeted ? Theme.accentBright : Theme.hairline.opacity(1.8), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 14)
        .animation(.easeOut(duration: 0.2), value: targeted)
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
    let model: NotchModel
    let onEnter: () -> Void
    let onDrop: ([NSItemProvider]) -> Bool

    func dropEntered(info: DropInfo) {
        model.isDropTargeted = true
        onEnter()
    }
    func dropExited(info: DropInfo) { model.isDropTargeted = false }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }
    func performDrop(info: DropInfo) -> Bool {
        model.isDropTargeted = false
        return onDrop(info.itemProviders(for: [.fileURL, .url, .image, .movie, .audio, .plainText, .utf8PlainText]))
    }
}
