import AppKit
import NPContent
import SwiftUI

/// A plain text editor that grows with its content, for writing in the notch.
/// Built on NSTextView for a real placeholder, paste interception, and Command-Return.
///
/// Text can be turned into a link: select it and press Command-K, click the Link button that
/// appears, use the right-click menu, or paste a URL over it. Links are written as Markdown
/// (`[text](url)`), shown in the accent color, and published as `<a href>` anchors.
struct GrowingTextView: View {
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

    @State private var links = LinkEditing()
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NotchTextEditor(text: $text, placeholder: placeholder, font: font, textColor: textColor,
                            minHeight: minHeight, maxHeight: maxHeight, focusToken: focusToken,
                            onFocus: onFocus, onCommandReturn: onCommandReturn, onPaste: onPaste, links: links)
                .overlay(alignment: .topLeading) {
                    if enabled, links.session == nil, let origin = links.buttonOrigin {
                        LinkButton { links.begin() }
                            .offset(x: origin.x, y: origin.y)
                            .transition(.opacity.combined(with: .scale(scale: 0.92)).animation(Motion.micro))
                    }
                }
            if links.session != nil {
                LinkBar(links: links)
                    .transition(.notchSwap)
            }
        }
    }
}

private struct NotchTextEditor: NSViewRepresentable {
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
    var links: LinkEditing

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
        tv.styleLinks()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let tv = scroll.documentView as? NotchTextView else { return }
        context.coordinator.parent = self
        if tv.string != text {
            let selection = tv.selectedRange()
            tv.string = text
            tv.setSelectedRange(NSRange(location: min(selection.location, (text as NSString).length), length: 0))
            tv.styleLinks()
            let links = links
            DispatchQueue.main.async { links.close() }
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
        tv.links = links
        links.textView = tv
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
        var parent: NotchTextEditor
        var lastFocusToken: Int
        init(_ parent: NotchTextEditor) { self.parent = parent; lastFocusToken = parent.focusToken }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            // Height follows the text: animate so the notch grows smoothly rather than jumping a line.
            withAnimation(Motion.resize) { parent.text = tv.string }
            (tv as? NotchTextView)?.keepCaretVisibleSoon()
            // Typing in the post while the link bar is open drops the link being made: its range is stale.
            if !parent.links.isApplying { parent.links.close() }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? NotchTextView else { return }
            tv.keepCaretVisibleSoon()
            // Selection also changes while SwiftUI updates the view, so don't touch state in the middle of that.
            DispatchQueue.main.async { tv.updateLinkButton() }
        }
    }
}

final class NotchTextView: NSTextView {
    var placeholder = ""
    var placeholderAttributes: [NSAttributedString.Key: Any] = [:]
    var onPaste: (NSPasteboard) -> Bool = { _ in false }
    var onCommandReturn: () -> Void = {}
    var onFocus: () -> Void = {}
    weak var links: LinkEditing?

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
        styleLinks()
        needsDisplay = true
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocus(); needsDisplay = true }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        // Clicking the Link button doesn't take focus, but moving to another field does: hide it then.
        if ok {
            DispatchQueue.main.async { [weak self] in
                guard let self, window?.firstResponder !== self, window?.firstResponder is NSText || window?.isKeyWindow != true else { return }
                links?.buttonOrigin = nil
            }
        }
        return ok
    }

    override func paste(_ sender: Any?) {
        if pasteLinkOverSelection(NSPasteboard.general) { return }
        if onPaste(.general) { return }
        pasteAsPlainText(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, isEditable,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "k" {
            links?.begin()
            return true
        }
        return super.performKeyEquivalent(with: event)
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
        // NSTextView tracks the drag inside mouseDown, so the selection is final here.
        updateLinkButton()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        guard isEditable, links != nil else { return menu }
        let existing = MarkdownLink.link(containing: selectedRange(), in: string)
        let add = NSMenuItem(title: existing == nil ? "Add Link…" : "Edit Link…", action: #selector(addLinkFromMenu(_:)), keyEquivalent: "k")
        add.keyEquivalentModifierMask = .command
        add.target = self
        var items = [add]
        if existing != nil {
            let remove = NSMenuItem(title: "Remove Link", action: #selector(removeLinkFromMenu(_:)), keyEquivalent: "")
            remove.target = self
            items.append(remove)
        }
        items.append(.separator())
        for (i, item) in items.enumerated() { menu.insertItem(item, at: i) }
        return menu
    }

    @objc private func addLinkFromMenu(_ sender: Any?) { links?.begin() }
    @objc private func removeLinkFromMenu(_ sender: Any?) {
        guard let link = MarkdownLink.link(containing: selectedRange(), in: string) else { return }
        links?.unlink(link)
    }

    // MARK: Links

    /// Pasting a web or email link over selected text links the text instead of replacing it.
    /// Pasting over text inside a link changes where that link goes.
    func pasteLinkOverSelection(_ pasteboard: NSPasteboard) -> Bool {
        let selection = selectedRange()
        guard selection.length > 0, let pasted = pasteboard.string(forType: .string),
              let href = MarkdownLink.pastedHref(pasted) else { return false }
        let ns = string as NSString
        let selected = ns.substring(with: selection)
        // A URL pasted over a URL, or over whole paragraphs, is an ordinary replace.
        guard MarkdownLink.pastedHref(selected) == nil, !selected.contains("\n\n") else { return false }
        if let link = MarkdownLink.link(containing: selection, in: string) {
            let markdown = "[" + ns.substring(with: link.textRange) + "](" + href + ")"
            replace(link.range, with: markdown, selecting: NSRange(location: link.range.location + (markdown as NSString).length, length: 0))
        } else {
            let markdown = MarkdownLink.make(text: selected, href: href)
            replace(selection, with: markdown, selecting: NSRange(location: selection.location + (markdown as NSString).length, length: 0))
        }
        return true
    }

    /// Replaces text the way typing does, so it can be undone and the draft sees the change.
    func replace(_ range: NSRange, with replacement: String, selecting selection: NSRange) {
        guard let textStorage, NSMaxRange(range) <= textStorage.length,
              shouldChangeText(in: range, replacementString: replacement) else { return }
        textStorage.replaceCharacters(in: range, with: NSAttributedString(string: replacement, attributes: typingAttributes))
        didChangeText()
        setSelectedRange(selection)
        scrollRangeToVisible(selection)
    }

    /// Shows links in the accent color, with their Markdown around them dimmed. Display only: the
    /// text itself stays plain Markdown.
    func styleLinks() {
        guard let layoutManager else { return }
        let full = NSRange(location: 0, length: (string as NSString).length)
        layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
        layoutManager.removeTemporaryAttribute(.underlineStyle, forCharacterRange: full)
        for link in MarkdownLink.links(in: string) {
            layoutManager.addTemporaryAttributes([.foregroundColor: NSColor.white.withAlphaComponent(0.34)], forCharacterRange: link.range)
            layoutManager.addTemporaryAttributes([
                .foregroundColor: NSColor(red: 0.56, green: 0.64, blue: 1.0, alpha: 1),
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ], forCharacterRange: link.textRange)
        }
    }

    /// Puts the floating Link button by the selection, or hides it when nothing is selected.
    func updateLinkButton() {
        guard let links else { return }
        let selection = selectedRange()
        guard links.session == nil, isEditable, selection.length > 0, window?.firstResponder === self,
              NSEvent.pressedMouseButtons & 1 == 0,
              let layoutManager, let textContainer, let scroll = enclosingScrollView else {
            if links.buttonOrigin != nil { links.buttonOrigin = nil }
            return
        }
        let glyphs = layoutManager.glyphRange(forCharacterRange: selection, actualCharacterRange: nil)
        guard glyphs.length > 0 else { links.buttonOrigin = nil; return }
        func editorRect(ofGlyph index: Int) -> NSRect {
            let r = scroll.convert(layoutManager.boundingRect(forGlyphRange: NSRange(location: index, length: 1), in: textContainer), from: self)
            return NSRect(x: r.minX, y: scroll.isFlipped ? r.minY : scroll.bounds.height - r.maxY, width: r.width, height: r.height)
        }
        let first = editorRect(ofGlyph: glyphs.location)
        let last = editorRect(ofGlyph: NSMaxRange(glyphs) - 1)
        let size = LinkButton.size
        let x = min(max(0, last.maxX - size.width / 2), max(0, scroll.bounds.width - size.width))
        // Below the selection when there's room in the editor, otherwise above it.
        var origin = CGPoint(x: x, y: last.maxY + 6)
        if origin.y + size.height > scroll.bounds.height, first.minY >= size.height + 6 {
            origin = CGPoint(x: min(max(0, first.minX), max(0, scroll.bounds.width - size.width)), y: first.minY - size.height - 6)
        }
        if links.buttonOrigin != origin { links.buttonOrigin = origin }
    }
}

/// Making and editing links in one editor. Shared by the text view and the SwiftUI around it.
@Observable
final class LinkEditing {
    struct Session: Equatable {
        /// The text being linked: the selection, or the whole link when editing one.
        var range: NSRange
        var existing: MarkdownLink.Match?
    }

    var session: Session?
    var url = ""
    var invalid = false
    /// Where the floating Link button sits, from the editor's top left. Nil hides it.
    var buttonOrigin: CGPoint?
    @ObservationIgnored weak var textView: NotchTextView?
    @ObservationIgnored private(set) var isApplying = false

    /// Opens the link bar for the selection, the link the caret is in, or the word under the caret.
    func begin() {
        guard let tv = textView, tv.isEditable else { return }
        let text = tv.string
        var selection = tv.selectedRange()
        let existing = MarkdownLink.link(containing: selection, in: text)
        if existing == nil, selection.length == 0 {
            let word = tv.selectionRange(forProposedRange: selection, granularity: .selectByWord)
            let chosen = (text as NSString).substring(with: word)
            if !chosen.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                selection = word
                tv.setSelectedRange(word)
            }
        }
        if let existing {
            url = existing.href
            tv.setSelectedRange(existing.textRange)
        } else {
            // Most links come from the clipboard, so offer what's there.
            url = NSPasteboard.general.string(forType: .string).flatMap(MarkdownLink.pastedHref) ?? ""
        }
        invalid = false
        buttonOrigin = nil
        withAnimation(Motion.resize) { session = Session(range: existing?.range ?? selection, existing: existing) }
    }

    func apply() {
        guard let tv = textView, let session else { return }
        guard let href = MarkdownLink.href(from: url) else {
            if url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, session.existing != nil {
                unlink(session.existing!)
            } else if url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                finish()
            } else {
                withAnimation(Motion.micro) { invalid = true }
            }
            return
        }
        let ns = tv.string as NSString
        guard NSMaxRange(session.range) <= ns.length else { finish(); return }
        let markdown: String
        if let existing = session.existing {
            markdown = "[" + ns.substring(with: existing.textRange) + "](" + href + ")"
        } else if session.range.length == 0 {
            // Nothing to link: put the link itself in. A bare web address is linked when published.
            markdown = href.hasPrefix("http") ? href : MarkdownLink.make(text: "", href: href)
        } else {
            markdown = MarkdownLink.make(text: ns.substring(with: session.range), href: href)
        }
        isApplying = true
        tv.replace(session.range, with: markdown, selecting: NSRange(location: session.range.location + (markdown as NSString).length, length: 0))
        isApplying = false
        finish()
    }

    /// Turns a link back into plain text, keeping its words.
    func unlink(_ link: MarkdownLink.Match) {
        guard let tv = textView else { return }
        let text = (tv.string as NSString).substring(with: link.textRange)
        isApplying = true
        tv.replace(link.range, with: text, selecting: NSRange(location: link.range.location, length: (text as NSString).length))
        isApplying = false
        finish()
    }

    func cancel() { finish() }

    /// Closes the link bar without touching focus.
    func close() {
        guard session != nil else { return }
        withAnimation(Motion.resize) { session = nil }
    }

    private func finish() {
        close()
        guard let tv = textView else { return }
        DispatchQueue.main.async { tv.window?.makeFirstResponder(tv) }
    }
}

/// The small button that floats by selected text.
private struct LinkButton: View {
    static let size = CGSize(width: 84, height: 24)
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "link").font(.system(size: 10, weight: .semibold))
                Text("Link").font(Theme.font(12, .semibold))
                Text("\u{2318}K").font(Theme.font(11, .medium)).foregroundStyle(Theme.textTertiary)
            }
            .foregroundStyle(Theme.text)
            .frame(width: Self.size.width, height: Self.size.height)
            .background(Color(white: hovering ? 0.22 : 0.16), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.hairline))
            .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
            .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.94))
        .onHover { hovering = $0 }
        .animation(Motion.micro, value: hovering)
        .help("Link the selected text (Command-K)")
        .accessibilityLabel("Add link")
    }
}

/// The field for a link's address, under the editor while a link is being made or changed.
private struct LinkBar: View {
    @Bindable var links: LinkEditing
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "link").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(links.invalid ? Theme.danger : Theme.accentBright)
            TextField("", text: $links.url, prompt: Text("Paste or type a link").foregroundStyle(Theme.textTertiary))
                .textFieldStyle(.plain)
                .font(Theme.font(14))
                .foregroundStyle(Theme.text)
                .focused($focused)
                .onSubmit { links.apply() }
                .onExitCommand { links.cancel() }
                .onChange(of: links.url) { _, _ in if links.invalid { links.invalid = false } }
            if links.session?.existing != nil {
                PillButton(title: "Remove") { if let link = links.session?.existing { links.unlink(link) } }
                    .help("Keep the words, drop the link")
            }
            PillButton(title: links.session?.existing == nil ? "Add" : "Update", kind: .primary) { links.apply() }
        }
        .padding(.leading, 12)
        .padding(.trailing, 3)
        .frame(height: 36)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(links.invalid ? Theme.danger.opacity(0.6) : .clear))
        .onAppear { DispatchQueue.main.async { focused = true } }
    }
}
