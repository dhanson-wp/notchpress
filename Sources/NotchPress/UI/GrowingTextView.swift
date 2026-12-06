import AppKit
import SwiftUI

/// A plain text editor that grows with its content, for writing in the notch.
/// Built on NSTextView for a real placeholder, paste interception, and Command-Return.
struct GrowingTextView: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var font: NSFont = .systemFont(ofSize: 15)
    var textColor: NSColor = NSColor.white.withAlphaComponent(0.94)
    var minHeight: CGFloat = 22
    var maxHeight: CGFloat = 220
    /// Change this value to pull keyboard focus into the editor.
    var focusToken: Int = 0
    var onFocus: () -> Void = {}
    var onCommandReturn: () -> Void = {}
    /// Return true to take over a paste (for images, files, and lone URLs).
    var onPaste: (NSPasteboard) -> Bool = { _ in false }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let tv = NotchTextView()
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.isAutomaticQuoteSubstitutionEnabled = true
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = true
        tv.insertionPointColor = NSColor(red: 0.45, green: 0.58, blue: 1, alpha: 1)
        tv.selectedTextAttributes = [.backgroundColor: NSColor(red: 0.22, green: 0.35, blue: 0.91, alpha: 0.55)]
        tv.string = text
        scroll.documentView = tv
        apply(to: tv, context: context)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? NotchTextView else { return }
        context.coordinator.parent = self
        if tv.string != text {
            let selection = tv.selectedRange()
            tv.string = text
            tv.setSelectedRange(NSRange(location: min(selection.location, (text as NSString).length), length: 0))
        }
        apply(to: tv, context: context)
        tv.isEditable = context.environment.isEnabled
        if context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            DispatchQueue.main.async { tv.window?.makeFirstResponder(tv) }
        }
    }

    private func apply(to tv: NotchTextView, context: Context) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        tv.font = font
        tv.textColor = textColor
        tv.defaultParagraphStyle = paragraph
        tv.typingAttributes = [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraph]
        tv.placeholder = placeholder
        tv.placeholderAttributes = [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.34), .paragraphStyle: paragraph]
        tv.onPaste = onPaste
        tv.onCommandReturn = onCommandReturn
        tv.onFocus = onFocus
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView scroll: NSScrollView, context: Context) -> CGSize? {
        guard let tv = scroll.documentView as? NSTextView, let container = tv.textContainer, let layout = tv.layoutManager else { return nil }
        let width = proposal.width ?? 400
        container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container).height
        let line = layout.defaultLineHeight(for: font) + 3
        let height = min(max(max(used, line), minHeight), maxHeight)
        return CGSize(width: width, height: ceil(height))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: GrowingTextView
        var lastFocusToken: Int
        init(_ parent: GrowingTextView) { self.parent = parent; lastFocusToken = parent.focusToken }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            // Height follows the text: animate so the notch grows smoothly rather than jumping a line.
            withAnimation(Motion.resize) { parent.text = tv.string }
            (tv as? NotchTextView)?.keepCaretVisibleSoon()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            (notification.object as? NotchTextView)?.keepCaretVisibleSoon()
        }
    }
}

final class NotchTextView: NSTextView {
    var placeholder = ""
    var placeholderAttributes: [NSAttributedString.Key: Any] = [:]
    var onPaste: (NSPasteboard) -> Bool = { _ in false }
    var onCommandReturn: () -> Void = {}
    var onFocus: () -> Void = {}

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty, !placeholder.isEmpty {
            (placeholder as NSString).draw(at: NSPoint(x: 0, y: 0), withAttributes: placeholderAttributes)
        }
    }

    /// The editor grows with its text and the composer scrolls around it, so the composer's own
    /// scroll view has to be told to follow the cursor.
    func keepCaretVisibleSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.keepCaretVisible() }
    }

    private func keepCaretVisible() {
        guard window?.firstResponder === self, let layoutManager, let textContainer,
              let outer = enclosingScrollView?.enclosingScrollView, let document = outer.documentView else { return }
        let glyphs = layoutManager.glyphRange(forCharacterRange: selectedRange(), actualCharacterRange: nil)
        var caret = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
        if glyphs.location >= layoutManager.numberOfGlyphs, layoutManager.numberOfGlyphs > 0 {
            caret = layoutManager.extraLineFragmentRect.isEmpty ? layoutManager.usedRect(for: textContainer) : layoutManager.extraLineFragmentRect
            caret.origin.y = caret.maxY - 20; caret.size.height = 20
        }
        caret.size.width = max(caret.width, 2)
        let target = document.convert(caret, from: self).insetBy(dx: 0, dy: -14)
        document.scrollToVisible(target)
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocus(); needsDisplay = true }
        return ok
    }

    override func paste(_ sender: Any?) {
        if onPaste(.general) { return }
        pasteAsPlainText(sender)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36, event.modifierFlags.contains(.command) {
            onCommandReturn()
            return
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        onFocus()
        super.mouseDown(with: event)
    }
}
