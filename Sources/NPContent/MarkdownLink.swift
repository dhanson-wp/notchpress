import Foundation

/// Reads and writes `[text](url)` links in the composer's Markdown.
///
/// Ranges are UTF-16 `NSRange`s so they line up with the text view the composer edits in.
/// Publishing already turns these links into `<a href>` anchors (see `Markdown.inlineHTML`).
public enum MarkdownLink {
    public struct Match: Equatable, Sendable {
        /// The whole `[text](url)`.
        public var range: NSRange
        /// The text between the brackets, as written (escapes and formatting included).
        public var textRange: NSRange
        public var href: String
    }

    // `[text](href)`, not an image (`![`) and not escaped (`\[`). The text may hold escapes and one
    // level of brackets; the href may hold one level of parentheses, as Wikipedia links do.
    nonisolated(unsafe) private static let pattern = try! NSRegularExpression(
        pattern: #"(?<![!\\])\[((?:\\.|[^\[\]\\\n]|\[(?:\\.|[^\[\]\\\n])*\])*)\]\(((?:[^\s()\\]|\\.|\([^\s()]*\))+)\)"#
    )

    /// Every link in `text`, in order.
    public static func links(in text: String) -> [Match] {
        let ns = text as NSString
        return pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let href = ns.substring(with: m.range(at: 2))
            guard isAllowed(href) else { return nil }
            return Match(range: m.range, textRange: m.range(at: 1), href: href)
        }
    }

    /// The link a selection sits inside. A bare caret counts when it's anywhere before the closing `)`.
    public static func link(containing selection: NSRange, in text: String) -> Match? {
        links(in: text).first { link in
            let start = link.range.location, end = NSMaxRange(link.range)
            guard selection.location >= start, NSMaxRange(selection) <= end else { return false }
            return selection.length > 0 || selection.location < end
        }
    }

    /// Markdown for a link. Brackets in the text are escaped so they can't end the link early.
    public static func make(text: String, href: String) -> String {
        var label = ""
        for ch in text {
            if ch == "[" || ch == "]" { label.append("\\") }
            label.append(ch)
        }
        return "[\(label.isEmpty ? href : label)](\(href))"
    }

    /// Turns what someone typed or pasted into an href, or nil when it can't be a link.
    ///
    /// `example.com/page` gets `https://`, `name@example.com` gets `mailto:`, and paths (`/about`,
    /// `#notes`) stay relative to the site. Spaces and parentheses are percent-encoded so the
    /// Markdown stays one piece.
    public static func href(from input: String) -> String? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.contains("\n") else { return nil }
        var href: String
        if s.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*://"#, options: .regularExpression) != nil
            || s.range(of: #"^(?i)(mailto|tel|sms):"#, options: .regularExpression) != nil {
            href = s
        } else if s.hasPrefix("/") || s.hasPrefix("#") || s.hasPrefix("?") {
            href = s
        } else if s.contains("@"), !s.contains("/"), !s.contains(" ") {
            href = "mailto:" + s
        } else if s.contains("."), !s.contains(" ") {
            href = "https://" + s
        } else {
            return nil
        }
        guard isAllowed(href) else { return nil }
        let encoded: [Character: String] = [" ": "%20", "(": "%28", ")": "%29", "<": "%3C", ">": "%3E", "\"": "%22", "\t": "%09"]
        href = href.map { encoded[$0] ?? String($0) }.joined()
        return href
    }

    /// The URL to wrap selected text in when a paste is a lone web or email link.
    public static func pastedHref(_ pasted: String) -> String? {
        let t = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        if Markdown.loneURL(t) != nil { return href(from: t) }
        if t.lowercased().hasPrefix("mailto:"), !t.contains(where: \.isWhitespace) { return t }
        return nil
    }

    private static func isAllowed(_ href: String) -> Bool {
        let lower = href.lowercased()
        return !["javascript:", "data:", "vbscript:", "file:"].contains { lower.hasPrefix($0) }
    }
}
