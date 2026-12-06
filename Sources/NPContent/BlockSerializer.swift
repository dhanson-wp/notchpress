import Foundation
import NPCore

/// Turns a draft into block editor markup for `post_content`.
///
/// Only uploaded media (a `remoteURL`, or a `videoPressGUID` on a VideoPress site) is written;
/// upload before serializing. The body is light Markdown, see `Draft.body`.
public enum BlockSerializer {
    public static func content(for draft: Draft, site: Site) -> String {
        var ctx = Context(draft: draft, site: site)
        var out: [String] = []

        // Body blocks are worked out first so media the body points at isn't used by the format's lead block.
        // A gallery post is the exception: its first gallery always leads, and `[gallery]` lines place the rest.
        let leadGallery = draft.format == .gallery ? ctx.imageGroup(ctx.takeNextGallery()) : nil
        let bodyBlocks: [String]
        switch draft.format {
        case .quote:
            // The quote itself comes from `body`; free content after it comes from `afterQuote`.
            bodyBlocks = ctx.bodyBlocks(draft.afterQuote)
        default:
            bodyBlocks = ctx.bodyBlocks(draft.body)
        }

        switch draft.format {
        case .link:
            if let url = draft.linkURL {
                let s = HTMLText.escapeText(url.absoluteString)
                out.append(BlockMarkup.paragraph("<a href=\"\(HTMLText.escapeAttribute(url.absoluteString))\">\(s)</a>"))
                if draft.linkAsEmbed { out.append(BlockMarkup.embed(url: url)) }
            }
        case .quote:
            let paragraphs = Markdown.paragraphs(from: draft.body).map(Markdown.inlineHTML)
            let citation = draft.quoteCitation.trimmingCharacters(in: .whitespacesAndNewlines)
            if !paragraphs.isEmpty || !citation.isEmpty {
                out.append(BlockMarkup.quote(paragraphs: paragraphs, citation: citation.isEmpty ? nil : Markdown.inlineHTML(citation)))
            }
        case .image:
            if let m = ctx.take(.image) { out.append(ctx.block(for: m)) }
        case .gallery:
            if let leadGallery { out.append(leadGallery) }
        case .video:
            if let m = ctx.take(.video) { out.append(ctx.block(for: m)) }
        case .audio:
            if let m = ctx.take(.audio) { out.append(ctx.block(for: m)) }
        case .standard, .status, .aside, .chat:
            break
        }

        out += bodyBlocks
        out += ctx.leftoverBlocks()
        return BlockMarkup.join(out)
    }

    struct Context {
        let site: Site
        /// Uploaded attachments not yet placed, in draft order.
        var available: [MediaAttachment]

        init(draft: Draft, site: Site) {
            self.site = site
            self.available = draft.media.filter { m in
                switch m.kind {
                case .image, .audio: m.remoteURL != nil
                case .video: m.remoteURL != nil || (m.videoPressGUID != nil && site.capabilities.hasVideoPress)
                case .file: false
                }
            }
        }

        mutating func take(_ kind: MediaKind) -> MediaAttachment? {
            guard let i = available.firstIndex(where: { $0.kind == kind }) else { return nil }
            return available.remove(at: i)
        }

        mutating func takeAll(_ kind: MediaKind) -> [MediaAttachment] {
            let all = available.filter { $0.kind == kind }
            available.removeAll { $0.kind == kind }
            return all
        }

        /// The images of the lowest-numbered gallery not placed yet, in draft order.
        mutating func takeNextGallery() -> [MediaAttachment] {
            guard let group = available.filter({ $0.kind == .image }).map({ $0.gallery ?? 0 }).min() else { return [] }
            let images = available.filter { $0.kind == .image && ($0.gallery ?? 0) == group }
            available.removeAll { $0.kind == .image && ($0.gallery ?? 0) == group }
            return images
        }

        mutating func take(matching url: String) -> MediaAttachment? {
            guard let i = available.firstIndex(where: { m in
                m.remoteURL?.absoluteString == url
                    || (m.videoPressGUID.map { BlockMarkup.videoPressPlayerURL(guid: $0) == url || "https://videopress.com/v/\($0)" == url } ?? false)
            }) else { return nil }
            return available.remove(at: i)
        }

        func useVideoPress(_ m: MediaAttachment) -> Bool {
            m.kind == .video && m.videoPressGUID != nil && site.capabilities.hasVideoPress
        }

        func block(for m: MediaAttachment) -> String {
            let cap = captionHTML(m.caption)
            switch m.kind {
            case .image:
                return BlockMarkup.image(id: m.remoteID, src: m.remoteURL?.absoluteString ?? "", alt: m.alt, captionHTML: cap)
            case .video:
                if useVideoPress(m), let guid = m.videoPressGUID {
                    return BlockMarkup.videoPress(guid: guid, id: m.remoteID, captionHTML: cap)
                }
                return BlockMarkup.video(id: m.remoteID, src: m.remoteURL?.absoluteString ?? "", captionHTML: cap)
            case .audio:
                return BlockMarkup.audio(id: m.remoteID, src: m.remoteURL?.absoluteString ?? "", captionHTML: cap)
            case .file:
                return ""
            }
        }

        /// One image block for a single image, a gallery for several.
        func imageGroup(_ images: [MediaAttachment]) -> String? {
            switch images.count {
            case 0: return nil
            case 1: return block(for: images[0])
            default: return BlockMarkup.gallery(images: images.map(block(for:)))
            }
        }

        mutating func bodyBlocks(_ body: String) -> [String] {
            Markdown.blocks(from: body).compactMap { b -> String? in
                switch b {
                case .paragraph(let text):
                    if text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == BlockSerializer.galleryMarker {
                        // Nothing left to place: the marker just disappears.
                        return imageGroup(takeNextGallery())
                    }
                    if let ref = Markdown.mediaReference(text) {
                        if let m = take(matching: ref.url) { return block(for: m) }
                        return BlockMarkup.image(id: nil, src: ref.url, alt: ref.alt, captionHTML: "")
                    }
                    if let url = Markdown.loneURL(text) {
                        if let m = take(matching: url.absoluteString) { return block(for: m) }
                        if EmbedProvider.match(url) != nil { return BlockMarkup.embed(url: url) }
                    }
                    return BlockMarkup.paragraph(Markdown.inlineHTML(text))
                case .heading(let level, let text):
                    return BlockMarkup.heading(level: level, Markdown.inlineHTML(text))
                case .list(let ordered, let items):
                    return BlockMarkup.list(ordered: ordered, items: items.map(Markdown.inlineHTML))
                case .quote(let paragraphs):
                    return BlockMarkup.quote(paragraphs: paragraphs.map(Markdown.inlineHTML), citation: nil)
                case .code(let text):
                    return BlockMarkup.code(text)
                case .separator:
                    return BlockMarkup.separator()
                }
            }
        }

        /// Media not placed yet: images (one image or a gallery), then each video, then each audio file.
        mutating func leftoverBlocks() -> [String] {
            var out: [String] = []
            while let g = imageGroup(takeNextGallery()) { out.append(g) }
            out += takeAll(.video).map(block(for:))
            out += takeAll(.audio).map(block(for:))
            return out
        }
    }

    /// A line of body text that is only this places the next gallery there.
    public static let galleryMarker = "[gallery]"

    /// Captions are plain text: escaped, with line breaks kept.
    static func captionHTML(_ caption: String) -> String {
        HTMLText.escapeText(caption.trimmingCharacters(in: .whitespacesAndNewlines))
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "<br>")
    }
}
