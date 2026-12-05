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

    private var topRadius: CGFloat { expanded ? 12 : (model.phase == .peek ? 8 : 6) }
    private var bottomRadius: CGFloat { expanded ? 30 : (model.phase == .peek ? 16 : 10) }

    private var bodyWidth: CGFloat {
        switch model.phase {
        case .collapsed: notch.width
        case .peek:
            if model.peekMessage != nil { max(notch.width + 40, 300) }
            else if model.dragInFlight { max(notch.width + 60, 280) }
            else { notch.width + 14 }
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
            // The strip level with the menu bar. The hardware notch hides its middle.
            ZStack {
                if expanded {
                    header()
                        .frame(width: expandedWidth, height: notch.height)
                        .modifier(NotchContentTransition(visible: true))
                        .transition(.opacity.animation(expanded ? Motion.contentIn : Motion.contentOut))
                }
            }
            .frame(height: notch.height + (model.phase == .peek && model.peekMessage == nil && !model.dragInFlight ? 5 : 0))

            if model.phase == .peek, let message = model.peekMessage {
                PeekLabel(message: message)
                    .transition(.notchSwap)
            } else if model.phase == .peek, model.dragInFlight {
                PeekLabel(message: PeekMessage(symbol: "arrow.down.to.line", text: "Drop to post"))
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
            // A hairline that only shows once the notch leaves the bezel, so it reads as an object.
            NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
                .stroke(.white.opacity(expanded ? 0.07 : 0), lineWidth: 1)
        }
        .overlay {
            if model.isDropTargeted {
                NotchShape(topRadius: topRadius, bottomRadius: bottomRadius)
                    .stroke(Theme.accent.opacity(0.9), lineWidth: 2)
                    .transition(.opacity.animation(Motion.micro))
            }
        }
        .shadow(color: .black.opacity(expanded ? 0.45 : 0), radius: expanded ? 28 : 0, y: expanded ? 14 : 0)
        .scaleEffect(model.isDropTargeted && !Motion.reduce ? 1.015 : 1, anchor: .top)
        .animation(Motion.snap, value: model.isDropTargeted)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("canvas")) } action: { model.shapeFrame = $0 }
        .onDrop(of: [.fileURL, .url, .image, .movie, .audio, .plainText, .utf8PlainText], delegate: NotchDropDelegate(model: model, onEnter: onDragEnter, onDrop: onDrop))
    }
}

private struct PeekLabel: View {
    let message: PeekMessage
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: message.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
            Text(message.text)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 11)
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
