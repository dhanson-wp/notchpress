import Foundation

/// A block comment attribute value. Kept in insertion order so output matches what the editor writes.
enum BlockAttr: Equatable {
    case string(String)
    case int(Int)
    case bool(Bool)
}

/// Builders for serialized core block markup, written the way the block editor's `serialize()` writes it.
enum BlockMarkup {
    typealias Attrs = [(String, BlockAttr)]

    // MARK: Comment JSON

    /// JSON for a block comment, escaped exactly like `serializeAttributes()` in `@wordpress/blocks`:
    /// `JSON.stringify`, then `--` → `--`, `<` → `<`, `>` → `>`, `&` → `&`, `\"` → `"`.
    static func json(_ attrs: Attrs) -> String {
        var s = "{"
        for (n, (key, value)) in attrs.enumerated() {
            if n > 0 { s += "," }
            s += jsonString(key) + ":"
            switch value {
            case .string(let v): s += jsonString(v)
            case .int(let v): s += String(v)
            case .bool(let v): s += v ? "true" : "false"
            }
        }
        s += "}"
        return s
            .replacingOccurrences(of: "--", with: "\\u002d\\u002d")
            .replacingOccurrences(of: "<", with: "\\u003c")
            .replacingOccurrences(of: ">", with: "\\u003e")
            .replacingOccurrences(of: "&", with: "\\u0026")
            .replacingOccurrences(of: "\\\"", with: "\\u0022")
    }

    /// A JSON string literal as `JSON.stringify` writes it (non-ASCII left as is, `/` not escaped).
    static func jsonString(_ v: String) -> String {
        var s = "\""
        for u in v.unicodeScalars {
            switch u {
            case "\"": s += "\\\""
            case "\\": s += "\\\\"
            case "\n": s += "\\n"
            case "\r": s += "\\r"
            case "\t": s += "\\t"
            case "\u{08}": s += "\\b"
            case "\u{0C}": s += "\\f"
            default:
                if u.value < 0x20 {
                    s += String(format: "\\u%04x", u.value)
                } else {
                    s.unicodeScalars.append(u)
                }
            }
        }
        return s + "\""
    }

    // MARK: Delimiters

    static func block(_ name: String, _ attrs: Attrs = [], html: String) -> String {
        "<!-- wp:\(name)\(attrs.isEmpty ? "" : " " + json(attrs)) -->\n\(html)\n<!-- /wp:\(name) -->"
    }

    /// Joins sibling blocks the way the serializer does.
    static func join(_ blocks: [String]) -> String { blocks.joined(separator: "\n\n") }

    // MARK: Text blocks

    static func paragraph(_ innerHTML: String) -> String {
        block("paragraph", html: "<p>\(innerHTML)</p>")
    }

    static func heading(level: Int, _ innerHTML: String) -> String {
        block("heading", level == 2 ? [] : [("level", .int(level))],
              html: "<h\(level) class=\"wp-block-heading\">\(innerHTML)</h\(level)>")
    }

    static func list(ordered: Bool, items: [String]) -> String {
        let tag = ordered ? "ol" : "ul"
        let children = join(items.map { block("list-item", html: "<li>\($0)</li>") })
        return block("list", ordered ? [("ordered", .bool(true))] : [],
                     html: "<\(tag) class=\"wp-block-list\">\(children)</\(tag)>")
    }

    static func quote(paragraphs: [String], citation: String?) -> String {
        let children = join(paragraphs.map(paragraph))
        let cite = citation.map { "<cite>\($0)</cite>" } ?? ""
        return block("quote", html: "<blockquote class=\"wp-block-quote\">\(children)\(cite)</blockquote>")
    }

    /// `content` is raw text. `[` is escaped so shortcodes in code samples don't run.
    static func code(_ content: String) -> String {
        let escaped = HTMLText.escapeText(content).replacingOccurrences(of: "[", with: "&#91;")
        return block("code", html: "<pre class=\"wp-block-code\"><code>\(escaped)</code></pre>")
    }

    static func separator() -> String {
        block("separator", html: "<hr class=\"wp-block-separator has-alpha-channel-opacity\"/>")
    }

    // MARK: Media blocks

    static func caption(_ innerHTML: String, elementClass: Bool = true) -> String {
        innerHTML.isEmpty ? "" : (elementClass ? "<figcaption class=\"wp-element-caption\">\(innerHTML)</figcaption>" : "<figcaption>\(innerHTML)</figcaption>")
    }

    static func image(id: Int?, src: String, alt: String, captionHTML: String) -> String {
        var attrs: Attrs = []
        if let id { attrs.append(("id", .int(id))) }
        attrs.append(("sizeSlug", .string("large")))
        attrs.append(("linkDestination", .string("none")))
        let cls = id.map { " class=\"wp-image-\($0)\"" } ?? ""
        let img = "<img src=\"\(HTMLText.escapeAttribute(src))\" alt=\"\(HTMLText.escapeAttribute(alt))\"\(cls)/>"
        return block("image", attrs, html: "<figure class=\"wp-block-image size-large\">\(img)\(caption(captionHTML))</figure>")
    }

    static func gallery(images: [String]) -> String {
        block("gallery", [("linkTo", .string("none"))],
              html: "<figure class=\"wp-block-gallery has-nested-images columns-default is-cropped\">\(join(images))</figure>")
    }

    static func video(id: Int?, src: String, captionHTML: String) -> String {
        block("video", id.map { [("id", .int($0))] } ?? [],
              html: "<figure class=\"wp-block-video\"><video controls src=\"\(HTMLText.escapeAttribute(src))\"></video>\(caption(captionHTML))</figure>")
    }

    static func audio(id: Int?, src: String, captionHTML: String) -> String {
        block("audio", id.map { [("id", .int($0))] } ?? [],
              html: "<figure class=\"wp-block-audio\"><audio controls src=\"\(HTMLText.escapeAttribute(src))\"></audio>\(caption(captionHTML))</figure>")
    }

    /// The player URL Jetpack's `videopress/video` block saves with its default attributes.
    static func videoPressPlayerURL(guid: String) -> String {
        "https://videopress.com/v/\(guid)?resizeToParent=true&cover=true&preloadContent=metadata&useAverageColor=true"
    }

    static func videoPress(guid: String, id: Int?, captionHTML: String) -> String {
        var attrs: Attrs = [("guid", .string(guid))]
        if let id { attrs.append(("id", .int(id))) }
        let url = HTMLText.escapeText(videoPressPlayerURL(guid: guid))
        return block("videopress/video", attrs,
                     html: "<figure class=\"wp-block-videopress-video wp-block-jetpack-videopress jetpack-videopress-player\"><div class=\"jetpack-videopress-player__wrapper\">\n\(url)\n</div>\(caption(captionHTML, elementClass: false))</figure>")
    }

    static func embed(url: URL) -> String {
        let provider = EmbedProvider.match(url)
        var attrs: Attrs = [("url", .string(url.absoluteString))]
        var cls = "wp-block-embed"
        if let provider {
            attrs.append(("type", .string(provider.type)))
            attrs.append(("providerNameSlug", .string(provider.slug)))
            attrs.append(("responsive", .bool(true)))
            cls += " is-type-\(provider.type) is-provider-\(provider.slug) wp-block-embed-\(provider.slug)"
        }
        return block("embed", attrs,
                     html: "<figure class=\"\(cls)\"><div class=\"wp-block-embed__wrapper\">\n\(HTMLText.escapeText(url.absoluteString))\n</div></figure>")
    }
}

/// oEmbed providers the block editor has embed variations for, matched by host.
struct EmbedProvider: Equatable, Sendable {
    let slug: String
    /// The oEmbed `type`: video, rich, or photo.
    let type: String

    private static let table: [(hosts: [String], slug: String, type: String, needsPath: Bool)] = [
        (["youtube.com", "youtu.be", "youtube-nocookie.com"], "youtube", "video", true),
        (["vimeo.com"], "vimeo", "video", true),
        (["twitter.com", "x.com"], "twitter", "rich", true),
        (["bsky.app"], "bluesky", "rich", true),
        (["spotify.com"], "spotify", "rich", true),
        (["flickr.com", "flic.kr"], "flickr", "photo", true),
        (["tiktok.com"], "tiktok", "video", true),
        (["soundcloud.com"], "soundcloud", "rich", true),
        (["reddit.com"], "reddit", "rich", true),
        (["dailymotion.com", "dai.ly"], "dailymotion", "video", true),
        (["ted.com"], "ted", "video", true),
        (["tumblr.com"], "tumblr", "rich", true),
        (["pinterest.com"], "pinterest", "rich", true),
        (["mixcloud.com"], "mixcloud", "rich", true),
        (["pca.st", "pocketcasts.com"], "pocket-casts", "rich", true),
        (["wordpress.tv"], "wordpress-tv", "video", true),
        (["videopress.com", "video.wordpress.com"], "videopress", "video", true),
        (["imgur.com"], "imgur", "rich", true),
        (["speakerdeck.com"], "speaker-deck", "rich", true),
        (["kickstarter.com", "kck.st"], "kickstarter", "rich", true),
        (["smugmug.com"], "smugmug", "photo", true),
        (["crowdsignal.com", "polldaddy.com", "survey.fm", "crowdsignal.net"], "crowdsignal", "rich", true),
        (["scribd.com"], "scribd", "rich", true),
        (["issuu.com"], "issuu", "rich", true),
        (["animoto.com", "video214.com"], "animoto", "video", true),
        (["reverbnation.com"], "reverbnation", "rich", true),
        (["screencast.com"], "screencast", "rich", true),
        (["cloudup.com"], "cloudup", "rich", true),
    ]

    static func match(_ url: URL) -> EmbedProvider? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host()?.lowercased() else { return nil }
        let path = url.path()
        for entry in table where entry.hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
            if entry.needsPath && (path.isEmpty || path == "/") { return nil }
            return EmbedProvider(slug: entry.slug, type: entry.type)
        }
        return nil
    }
}
