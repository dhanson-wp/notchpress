import AppKit
import SwiftUI

/// The window the open notch draws in. It floats above the menu bar, never activates the app,
/// and can still take the keyboard so text fields work.
final class NotchPanel: NSPanel {
    var onResignKey: (() -> Void)?
    var onCancel: (() -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: true)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        animationBehavior = .none
        appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }

    /// Escape closes the notch when no control handled it first.
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Lets the first click on the notch act on a control instead of only focusing the window.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    required init(rootView: Content) {
        super.init(rootView: rootView)
        // The window is a fixed canvas; content must never resize it.
        sizingOptions = []
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

/// A small invisible window resting on the notch. It notices the pointer arriving and drags
/// passing over, without needing any system permission.
final class NotchSensorPanel: NSPanel {
    /// The notch this sensor wakes, which may be larger than the sensor itself.
    var notchRect: CGRect = .zero

    init(view: NotchSensorView) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        contentView = view
    }
    override var canBecomeKey: Bool { false }
}

/// The resting notch drawn on a display without one. It only shows; the sensor above it takes the pointer.
final class NotchPillPanel: NSPanel {
    /// Matches the closed shape in `NotchRootView`, so the open notch grows out of it seamlessly.
    private static let topRadius: CGFloat = 6

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        animationBehavior = .none
        contentView = NSHostingView(rootView: NotchShape(topRadius: Self.topRadius, bottomRadius: 10).fill(.black))
    }
    override var canBecomeKey: Bool { false }

    func place(over notch: CGRect) {
        setFrame(notch.insetBy(dx: -Self.topRadius, dy: 0), display: true)
        orderFrontRegardless()
    }
}

final class NotchSensorView: NSView {
    var onEnter: (() -> Void)?
    var onExit: (() -> Void)?
    var onClick: (() -> Void)?
    var onDragEnter: (() -> Void)?
    private var tracking: NSTrackingArea?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL, .URL, .string, .png, .tiff, .html, NSPasteboard.PasteboardType("public.image")])
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { onEnter?() }
    override func mouseExited(with event: NSEvent) { onExit?() }
    override func mouseDown(with event: NSEvent) { onClick?() }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        onDragEnter?()
        return .copy
    }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { .copy }
    // The open notch takes the drop; this view only wakes it.
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { false }
}
