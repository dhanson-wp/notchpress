import Foundation
import NPCore

/// Reads block markup back into composer fields, for reopening a post that's already on the site.
public enum BlockReader {
    public struct ReadMedia: Sendable, Hashable {
        public var remoteID: Int?
        public var url: URL?
        public var alt: String
        public var caption: String
        public var kind: MediaKind
        public var videoPressGUID: String?

        public init(remoteID: Int?, url: URL?, alt: String = "", caption: String = "", kind: MediaKind, videoPressGUID: String? = nil) {
            self.remoteID = remoteID; self.url = url; self.alt = alt; self.caption = caption
            self.kind = kind; self.videoPressGUID = videoPressGUID
        }

        /// An uploaded attachment for the draft, pointing at the existing file on the site.
        public func attachment(siteID: UUID? = nil) -> MediaAttachment {
            let name = url?.lastPathComponent ?? videoPressGUID ?? "media"
            return MediaAttachment(kind: kind, filename: name, mimeType: CaptureClassifier.mimeType(forFile: URL(fileURLWithPath: name)),
                                   remoteID: remoteID, remoteURL: url, remoteSiteID: siteID, videoPressGUID: videoPressGUID,
                                   alt: alt, caption: caption, state: .uploaded)
        }
    }

    public struct ReadResult: Sendable, Hashable {
        public var body: String
        public var linkURL: URL?
        public var linkAsEmbed: Bool
        public var quoteCitation: String
        /// For quote posts: Markdown for the blocks after the quote.
        public var afterQuote: String
        /// In the order the serializer needs to reproduce the post.
        public var media: [ReadMedia]
        /// True when serializing these fields gives back exactly the markup that was read.
        /// When false, offer "Open in the block editor" rather than editing here.
        public var isLossless: Bool

        public init(body: String = "", linkURL: URL? = nil, linkAsEmbed: Bool = false, quoteCitation: String = "",
                    afterQuote: String = "", media: [ReadMedia] = [], isLossless: Bool = true) {
            self.body = body; self.linkURL = linkURL; self.linkAsEmbed = linkAsEmbed
            self.quoteCitation = quoteCitation; self.afterQuote = afterQuote; self.media = media; self.isLossless = isLossless
        }

        /// Copies the fields into a draft, replacing its body, link, citation, and media.
        public func apply(to draft: inout Draft, siteID: UUID? = nil) {
            draft.body = body
            draft.linkURL = linkURL
            draft.linkAsEmbed = linkAsEmbed
            draft.quoteCitation = quoteCitation
            draft.afterQuote = afterQuote
            draft.media = media.map { $0.attachment(siteID: siteID) }
        }
    }

    /// Reads `rawContent` for a post in `format`. The format decides which leading block holds the
    /// link, quote, or lead media; everything else becomes Markdown in `body`.
    public static func read(_ rawContent: String, format: PostFormat = .standard) -> ReadResult {
        let raw = rawContent.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return ReadResult() }
        let (parsed, wellFormed) = BlockParser.parse(raw)
        var blocks = parsed[...]
        var result = ReadResult()
        var lead: [ReadMedia] = []
        var referenced: [ReadMedia] = []
        var trailing: [ReadMedia] = []

        // The format's leading block.
        switch format {
        case .link:
            if let first = blocks.first, let url = linkParagraphURL(first) {
                result.linkURL = url
                blocks.removeFirst()
                if let next = blocks.first, next.name == "core/embed", next.attrs["url"]?.stringValue == url.absoluteString {
                    result.linkAsEmbed = true
                    blocks.removeFirst()
                }
            }
        case .quote:
            if let first = blocks.first, first.name == "core/quote", first.attrs.isEmpty {
                result.body = first.children.map { child in
                    Markdown.markdown(fromInlineHTML: paragraphHTML(child) ?? HTMLText.stripTags(child.innerHTML), lineStarts: false)
                }.joined(separator: "\n\n")
                result.quoteCitation = cite(first).map { Markdown.markdown(fromInlineHTML: $0, lineStarts: false) } ?? ""
                blocks.removeFirst()
            }
        case .image, .video, .audio:
            let want: Set<String> = switch format {
            case .image: ["core/image"]
            case .video: ["core/video", "videopress/video"]
            default: ["core/audio"]
            }
            if let first = blocks.first, let name = first.name, want.contains(name), let m = media(first) {
                lead.append(m)
                blocks.removeFirst()
            }
        case .gallery:
            if let first = blocks.first {
                if first.name == "core/gallery" {
                    let images = first.children.compactMap(media)
                    if images.count >= 2 { lead += images; blocks.removeFirst() }
                } else if first.name == "core/image", let m = media(first) {
                    lead.append(m); blocks.removeFirst()
                }
            }
        case .standard, .status, .aside, .chat:
            break
        }

        // Media blocks at the end go back into `media`; the serializer appends unplaced media there.
        while let last = blocks.last, let items = trailingMedia(last) {
            trailing.insert(contentsOf: items, at: 0)
            blocks.removeLast()
        }

        var paragraphs: [String] = []
        for b in blocks {
            if let m = mediaBlock(b) {
                if let url = m.url {
                    paragraphs.append("![\(escapeAlt(m.alt))](\(url.absoluteString))")
                    if m.remoteID != nil || !m.caption.isEmpty || m.kind != .image { referenced.append(m) }
                }
                continue
            }
            paragraphs.append(markdown(for: b))
        }
        if format == .quote {
            // Everything after the quote block is free content under it.
            result.afterQuote = paragraphs.joined(separator: "\n\n")
        } else {
            result.body = paragraphs.joined(separator: "\n\n")
        }
        result.media = lead + referenced + trailing

        result.isLossless = wellFormed && reserialize(result, format: format) == raw
        return result
    }

    // MARK: - Helpers

    static func reserialize(_ r: ReadResult, format: PostFormat) -> String {
        var draft = Draft(format: format)
        r.apply(to: &draft)
        var caps = SiteCapabilities()
        caps.hasVideoPress = r.media.contains { $0.videoPressGUID != nil }
        let site = Site(name: "", url: URL(string: "https://example.invalid")!, kind: .selfHosted, capabilities: caps)
        return BlockSerializer.content(for: draft, site: site)
    }

    private static func escapeAlt(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
    }

    static func paragraphHTML(_ b: ParsedBlock) -> String? {
        guard b.name == "core/paragraph", b.attrs.isEmpty,
              let m = b.innerHTML.firstMatch(of: /^\s*<p>(.*)<\/p>\s*$/.dotMatchesNewlines()) else { return nil }
        return String(m.1)
    }

    static func linkParagraphURL(_ b: ParsedBlock) -> URL? {
        guard let inner = paragraphHTML(b),
              let m = inner.firstMatch(of: /^<a href="([^"]*)">([^<]*)<\/a>$/) else { return nil }
        let href = HTMLText.decodeEntities(String(m.1))
        guard href == HTMLText.decodeEntities(String(m.2)), let url = URL(string: href),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }

    static func cite(_ b: ParsedBlock) -> String? {
        b.trailingHTML.firstMatch(of: /<cite>(.*)<\/cite>/.dotMatchesNewlines()).map { String($0.1) }
    }

    private static func attr(_ name: String, in html: String) -> String? {
        guard let r = html.range(of: " \(name)=\"") else { return nil }
        let rest = html[r.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return HTMLText.decodeEntities(String(rest[..<end]))
    }

    private static func figcaption(_ html: String) -> String {
        guard let m = html.firstMatch(of: /<figcaption[^>]*>(.*)<\/figcaption>/.dotMatchesNewlines()) else { return "" }
        return HTMLText.decodeEntities(HTMLText.stripTags(String(m.1).replacingOccurrences(of: "<br>", with: "\n")))
    }

    /// Media from a single image, video, VideoPress, or audio block.
    static func media(_ b: ParsedBlock) -> ReadMedia? {
        let html = b.innerHTML
        let id = b.attrs["id"]?.intValue
        switch b.name {
        case "core/image":
            guard let src = attr("src", in: html) else { return nil }
            return ReadMedia(remoteID: id, url: URL(string: src), alt: attr("alt", in: html) ?? "", caption: figcaption(html), kind: .image)
        case "core/video":
            return ReadMedia(remoteID: id, url: attr("src", in: html).flatMap(URL.init(string:)), caption: figcaption(html), kind: .video)
        case "core/audio":
            return ReadMedia(remoteID: id, url: attr("src", in: html).flatMap(URL.init(string:)), caption: figcaption(html), kind: .audio)
        case "videopress/video":
            guard let guid = b.attrs["guid"]?.stringValue else { return nil }
            return ReadMedia(remoteID: id, url: URL(string: BlockMarkup.videoPressPlayerURL(guid: guid)),
                             caption: figcaption(html), kind: .video, videoPressGUID: guid)
        default:
            return nil
        }
    }

    private static func mediaBlock(_ b: ParsedBlock) -> ReadMedia? {
        ["core/image", "core/video", "core/audio", "videopress/video"].contains(b.name ?? "") ? media(b) : nil
    }

    private static func trailingMedia(_ b: ParsedBlock) -> [ReadMedia]? {
        if b.name == "core/gallery" {
            let items = b.children.compactMap(media)
            return items.isEmpty ? nil : items
        }
        // Images without an id came from `![alt](url)` in the body; keep them there.
        if b.name == "core/image", b.attrs["id"] == nil { return nil }
        return mediaBlock(b).map { [$0] }
    }

    /// All text in a block and its inner blocks, one line per inner block.
    static func plainText(_ b: ParsedBlock) -> String {
        let parts = b.pieces.map { piece -> String in
            switch piece {
            case .html(let h): HTMLText.decodeEntities(HTMLText.stripTags(h)).trimmingCharacters(in: .whitespacesAndNewlines)
            case .child(let i): plainText(b.children[i])
            }
        }
        return parts.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Markdown for one non-media block. Unsupported blocks fall back to their text, which the
    /// lossless check then flags.
    static func markdown(for b: ParsedBlock) -> String {
        switch b.name {
        case "core/paragraph":
            if let inner = paragraphHTML(b) { return Markdown.markdown(fromInlineHTML: inner, lineStarts: true) }
        case "core/heading":
            if let m = b.innerHTML.firstMatch(of: /<h([1-6])[^>]*>(.*)<\/h[1-6]>/.dotMatchesNewlines()) {
                let level = Int(m.1) ?? 2
                return String(repeating: "#", count: level) + " " + Markdown.markdown(fromInlineHTML: String(m.2), lineStarts: false)
            }
        case "core/list":
            let ordered = b.attrs["ordered"]?.boolValue ?? false
            let items = b.children.enumerated().map { n, li -> String in
                let inner = li.innerHTML.firstMatch(of: /<li[^>]*>(.*)<\/li>/.dotMatchesNewlines()).map { String($0.1) } ?? HTMLText.stripTags(li.innerHTML)
                return (ordered ? "\(n + 1). " : "- ") + Markdown.markdown(fromInlineHTML: inner, lineStarts: false)
            }
            return items.joined(separator: "\n")
        case "core/quote":
            var lines: [String] = []
            for (n, p) in b.children.enumerated() {
                if n > 0 { lines.append(">") }
                let md = Markdown.markdown(fromInlineHTML: paragraphHTML(p) ?? HTMLText.stripTags(p.innerHTML), lineStarts: false)
                lines += md.components(separatedBy: "\n").map { "> " + $0 }
            }
            if let c = cite(b) { lines.append(">"); lines.append("> " + HTMLText.decodeEntities(HTMLText.stripTags(c))) }
            return lines.joined(separator: "\n")
        case "core/code":
            if let m = b.innerHTML.firstMatch(of: /<code>(.*)<\/code>/.dotMatchesNewlines()) {
                return "```\n" + HTMLText.decodeEntities(String(m.1)) + "\n```"
            }
        case "core/separator":
            return "---"
        case "core/embed":
            if let url = b.attrs["url"]?.stringValue { return url }
        default:
            break
        }
        return plainText(b)
    }
}
