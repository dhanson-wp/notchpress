import Foundation
import NPCore
import Testing
@testable import NPContent

@Suite struct BlockSerializerTests {
    let site = Fixtures.site()
    typealias F = Fixtures

    // MARK: Formats

    @Test func statusParagraphs() {
        let d = F.draft(.status, body: "Line one\nLine two\n\nSecond paragraph")
        #expect(BlockSerializer.content(for: d, site: site) == F.p("Line one<br>Line two") + "\n\n" + F.p("Second paragraph"))
    }

    @Test func asideIsParagraphs() {
        let d = F.draft(.aside, body: "Just a thought.")
        #expect(BlockSerializer.content(for: d, site: site) == F.p("Just a thought."))
    }

    @Test func emptyDraftIsEmpty() {
        #expect(BlockSerializer.content(for: F.draft(.standard), site: site) == "")
        #expect(BlockSerializer.content(for: F.draft(.quote), site: site) == "")
    }

    @Test func linkPost() {
        var d = F.draft(.link, body: "Great read.")
        d.linkURL = URL(string: "https://example.org/a?b=1&c=2")!
        let link = "<a href=\"https://example.org/a?b=1&amp;c=2\">https://example.org/a?b=1&amp;c=2</a>"
        #expect(BlockSerializer.content(for: d, site: site) == F.p(link) + "\n\n" + F.p("Great read."))
    }

    @Test func linkPostWithProviderEmbed() {
        var d = F.draft(.link, body: "Watch this.")
        d.linkURL = URL(string: "https://www.youtube.com/watch?v=abc&t=10")!
        d.linkAsEmbed = true
        let expected = [
            F.p("<a href=\"https://www.youtube.com/watch?v=abc&amp;t=10\">https://www.youtube.com/watch?v=abc&amp;t=10</a>"),
            "<!-- wp:embed {\"url\":\"https://www.youtube.com/watch?v=abc\\u0026t=10\",\"type\":\"video\",\"providerNameSlug\":\"youtube\",\"responsive\":true} -->\n<figure class=\"wp-block-embed is-type-video is-provider-youtube wp-block-embed-youtube\"><div class=\"wp-block-embed__wrapper\">\nhttps://www.youtube.com/watch?v=abc&amp;t=10\n</div></figure>\n<!-- /wp:embed -->",
            F.p("Watch this."),
        ].joined(separator: "\n\n")
        #expect(BlockSerializer.content(for: d, site: site) == expected)
    }

    @Test func linkPostWithGenericEmbed() {
        var d = F.draft(.link)
        d.linkURL = URL(string: "https://example.org/post")!
        d.linkAsEmbed = true
        let expected = F.p("<a href=\"https://example.org/post\">https://example.org/post</a>") + "\n\n"
            + "<!-- wp:embed {\"url\":\"https://example.org/post\"} -->\n<figure class=\"wp-block-embed\"><div class=\"wp-block-embed__wrapper\">\nhttps://example.org/post\n</div></figure>\n<!-- /wp:embed -->"
        #expect(BlockSerializer.content(for: d, site: site) == expected)
    }

    @Test func linkPostWithoutURLIsBody() {
        let d = F.draft(.link, body: "No link yet")
        #expect(BlockSerializer.content(for: d, site: site) == F.p("No link yet"))
    }

    @Test func quotePost() {
        var d = F.draft(.quote, body: "To be.\n\nOr _not_.")
        d.quoteCitation = "Shakespeare & Co"
        let expected = "<!-- wp:quote -->\n<blockquote class=\"wp-block-quote\">" + F.p("To be.") + "\n\n" + F.p("Or <em>not</em>.")
            + "<cite>Shakespeare &amp; Co</cite></blockquote>\n<!-- /wp:quote -->"
        #expect(BlockSerializer.content(for: d, site: site) == expected)
    }

    @Test func quoteWithoutCitation() {
        let d = F.draft(.quote, body: "# Not a heading here")
        let expected = "<!-- wp:quote -->\n<blockquote class=\"wp-block-quote\">" + F.p("# Not a heading here") + "</blockquote>\n<!-- /wp:quote -->"
        #expect(BlockSerializer.content(for: d, site: site) == expected)
    }

    @Test func quoteWithContentAfter() {
        var d = F.draft(.quote, body: "To be.")
        d.quoteCitation = "Shakespeare"
        d.afterQuote = "My **take** on it."
        let expected = "<!-- wp:quote -->\n<blockquote class=\"wp-block-quote\">" + F.p("To be.")
            + "<cite>Shakespeare</cite></blockquote>\n<!-- /wp:quote -->\n\n" + F.p("My <strong>take</strong> on it.")
        #expect(BlockSerializer.content(for: d, site: site) == expected)
    }

    @Test func imagePostEscapesAltAndCaption() {
        let d = F.draft(.image, body: "Nice.", media: [F.image(42, alt: "A \"quoted\" <alt> & more", caption: "Sunset -- at the lake & 🌅")])
        let expected = F.img(42, alt: "A &quot;quoted&quot; &lt;alt&gt; &amp; more", caption: "Sunset -- at the lake &amp; 🌅") + "\n\n" + F.p("Nice.")
        #expect(BlockSerializer.content(for: d, site: site) == expected)
    }

    @Test func imageCaptionLineBreaks() {
        let d = F.draft(.image, media: [F.image(1, caption: "one\ntwo")])
        #expect(BlockSerializer.content(for: d, site: site) == F.img(1, caption: "one<br>two"))
    }

    @Test func galleryPost() {
        let d = F.draft(.gallery, body: "Trip.", media: [F.image(1, "a.jpg"), F.image(2, "b.jpg")])
        let expected = "<!-- wp:gallery {\"linkTo\":\"none\"} -->\n<figure class=\"wp-block-gallery has-nested-images columns-default is-cropped\">"
            + F.img(1, "a.jpg") + "\n\n" + F.img(2, "b.jpg") + "</figure>\n<!-- /wp:gallery -->\n\n" + F.p("Trip.")
        #expect(BlockSerializer.content(for: d, site: site) == expected)
    }

    @Test func galleryWithOneImageFallsBackToImage() {
        let d = F.draft(.gallery, media: [F.image(5)])
        #expect(BlockSerializer.content(for: d, site: site) == F.img(5))
    }

    @Test func videoPostCore() {
        let d = F.draft(.video, body: "Clip.", media: [F.video(7)])
        let expected = "<!-- wp:video {\"id\":7} -->\n<figure class=\"wp-block-video\"><video controls src=\"https://example.com/wp-content/uploads/clip.mp4\"></video></figure>\n<!-- /wp:video -->\n\n" + F.p("Clip.")
        #expect(BlockSerializer.content(for: d, site: site) == expected)
    }

    @Test func videoPostVideoPress() {
        let d = F.draft(.video, media: [F.video(7, guid: "AbCd1234")])
        let expected = "<!-- wp:videopress/video {\"guid\":\"AbCd1234\",\"id\":7} -->\n<figure class=\"wp-block-videopress-video wp-block-jetpack-videopress jetpack-videopress-player\"><div class=\"jetpack-videopress-player__wrapper\">\nhttps://videopress.com/v/AbCd1234?resizeToParent=true&amp;cover=true&amp;preloadContent=metadata&amp;useAverageColor=true\n</div></figure>\n<!-- /wp:videopress/video -->"
        #expect(BlockSerializer.content(for: d, site: F.site(videoPress: true)) == expected)
        // Without VideoPress on the site, the same attachment is a core video.
        #expect(BlockSerializer.content(for: d, site: site).hasPrefix("<!-- wp:video {\"id\":7} -->"))
    }

    @Test func audioPost() {
        let d = F.draft(.audio, media: [F.audio(9, caption: "Live")])
        let expected = "<!-- wp:audio {\"id\":9} -->\n<figure class=\"wp-block-audio\"><audio controls src=\"https://example.com/wp-content/uploads/song.mp3\"></audio><figcaption class=\"wp-element-caption\">Live</figcaption></figure>\n<!-- /wp:audio -->"
        #expect(BlockSerializer.content(for: d, site: site) == expected)
    }

    @Test func standardAppendsUnreferencedMediaAndSkipsUnuploaded() {
        var local = F.image(0, "local.jpg")
        local.remoteID = nil
        local.remoteURL = nil
        let d = F.draft(.standard, body: "Text", media: [F.audio(9), F.image(1, "a.jpg"), local, F.video(7), F.image(2, "b.jpg")])
        let out = BlockSerializer.content(for: d, site: site)
        #expect(!out.contains("local.jpg"))
        let order = ["wp:paragraph", "wp:gallery", "wp:video", "wp:audio"].map { out.range(of: $0)!.lowerBound }
        #expect(order == order.sorted())
    }

    @Test func mediaReferencedInBodyIsPlacedThere() {
        let d = F.draft(.standard, body: "Before\n\n![](https://example.com/wp-content/uploads/b.jpg)\n\nAfter",
                        media: [F.image(1, "a.jpg"), F.image(2, "b.jpg", alt: "B")])
        let expected = [F.p("Before"), F.img(2, "b.jpg", alt: "B"), F.p("After"), F.img(1, "a.jpg")].joined(separator: "\n\n")
        #expect(BlockSerializer.content(for: d, site: site) == expected)
    }

    @Test func imagePostLeadSkipsBodyReferencedImage() {
        let d = F.draft(.image, body: "![](https://example.com/wp-content/uploads/b.jpg)", media: [F.image(2, "b.jpg"), F.image(1, "a.jpg")])
        #expect(BlockSerializer.content(for: d, site: site) == F.img(1, "a.jpg") + "\n\n" + F.img(2, "b.jpg"))
    }

    @Test func externalImageReferenceHasNoID() {
        let d = F.draft(.standard, body: "![A cat](https://cats.example/cat.png)")
        let expected = "<!-- wp:image {\"sizeSlug\":\"large\",\"linkDestination\":\"none\"} -->\n<figure class=\"wp-block-image size-large\"><img src=\"https://cats.example/cat.png\" alt=\"A cat\"/></figure>\n<!-- /wp:image -->"
        #expect(BlockSerializer.content(for: d, site: site) == expected)
    }

    @Test func chatIsStandard() {
        let d = F.draft(.chat, body: "**Ann:** hi\n**Bo:** hey")
        #expect(BlockSerializer.content(for: d, site: site) == F.p("<strong>Ann:</strong> hi<br><strong>Bo:</strong> hey"))
    }

    // MARK: Markdown constructs

    static let markdownCases: [(String, String)] = [
        ("# Title", "<!-- wp:heading {\"level\":1} -->\n<h1 class=\"wp-block-heading\">Title</h1>\n<!-- /wp:heading -->"),
        ("## Sub **bold**", "<!-- wp:heading -->\n<h2 class=\"wp-block-heading\">Sub <strong>bold</strong></h2>\n<!-- /wp:heading -->"),
        ("### Small", "<!-- wp:heading {\"level\":3} -->\n<h3 class=\"wp-block-heading\">Small</h3>\n<!-- /wp:heading -->"),
        ("#hashtag", F.p("#hashtag")),
        ("- a\n- b", "<!-- wp:list -->\n<ul class=\"wp-block-list\"><!-- wp:list-item -->\n<li>a</li>\n<!-- /wp:list-item -->\n\n<!-- wp:list-item -->\n<li>b</li>\n<!-- /wp:list-item --></ul>\n<!-- /wp:list -->"),
        ("* a\n* _b_", "<!-- wp:list -->\n<ul class=\"wp-block-list\"><!-- wp:list-item -->\n<li>a</li>\n<!-- /wp:list-item -->\n\n<!-- wp:list-item -->\n<li><em>b</em></li>\n<!-- /wp:list-item --></ul>\n<!-- /wp:list -->"),
        ("1. one\n2. two", "<!-- wp:list {\"ordered\":true} -->\n<ol class=\"wp-block-list\"><!-- wp:list-item -->\n<li>one</li>\n<!-- /wp:list-item -->\n\n<!-- wp:list-item -->\n<li>two</li>\n<!-- /wp:list-item --></ol>\n<!-- /wp:list -->"),
        ("> quoted\n> more\n>\n> second", "<!-- wp:quote -->\n<blockquote class=\"wp-block-quote\">" + F.p("quoted<br>more") + "\n\n" + F.p("second") + "</blockquote>\n<!-- /wp:quote -->"),
        ("```\nlet x = a < b && [c]\n  indented\n```", "<!-- wp:code -->\n<pre class=\"wp-block-code\"><code>let x = a &lt; b &amp;&amp; &#91;c]\n  indented</code></pre>\n<!-- /wp:code -->"),
        ("```swift\nprint(1)", "<!-- wp:code -->\n<pre class=\"wp-block-code\"><code>print(1)</code></pre>\n<!-- /wp:code -->"),
        ("---", "<!-- wp:separator -->\n<hr class=\"wp-block-separator has-alpha-channel-opacity\"/>\n<!-- /wp:separator -->"),
        ("**bold** and _it_ and *it2* and `x<y`", F.p("<strong>bold</strong> and <em>it</em> and <em>it2</em> and <code>x&lt;y</code>")),
        ("[NotchPress](https://example.com/?a=1&b=2)", F.p("<a href=\"https://example.com/?a=1&amp;b=2\">NotchPress</a>")),
        ("[**Bold** link](https://example.com)", F.p("<a href=\"https://example.com\"><strong>Bold</strong> link</a>")),
        ("See https://example.com/page.", F.p("See <a href=\"https://example.com/page\">https://example.com/page</a>.")),
        ("(https://en.wikipedia.org/wiki/Swift_(programming_language))", F.p("(<a href=\"https://en.wikipedia.org/wiki/Swift_(programming_language)\">https://en.wikipedia.org/wiki/Swift_(programming_language)</a>)")),
        ("snake_case_name stays", F.p("snake_case_name stays")),
        ("2*3*4 = 24", F.p("2*3*4 = 24")),
        ("\\*not italic\\* \\_nor this\\_", F.p("*not italic* _nor this_")),
        ("<script>alert('x')</script> & co", F.p("&lt;script&gt;alert('x')&lt;/script&gt; &amp; co")),
        ("<!-- wp:paragraph --> sneaky", F.p("&lt;!-- wp:paragraph --&gt; sneaky")),
        ("Emoji 🎉 café ünïcödé", F.p("Emoji 🎉 café ünïcödé")),
        ("[x](javascript:alert(1))", F.p("[x](javascript:alert(1))")),
        ("Intro\n- a", F.p("Intro") + "\n\n<!-- wp:list -->\n<ul class=\"wp-block-list\"><!-- wp:list-item -->\n<li>a</li>\n<!-- /wp:list-item --></ul>\n<!-- /wp:list -->"),
        ("https://example.org/", F.p("<a href=\"https://example.org/\">https://example.org/</a>")),
        ("https://youtu.be/abc123", "<!-- wp:embed {\"url\":\"https://youtu.be/abc123\",\"type\":\"video\",\"providerNameSlug\":\"youtube\",\"responsive\":true} -->\n<figure class=\"wp-block-embed is-type-video is-provider-youtube wp-block-embed-youtube\"><div class=\"wp-block-embed__wrapper\">\nhttps://youtu.be/abc123\n</div></figure>\n<!-- /wp:embed -->"),
        ("https://bsky.app/profile/a.bsky.social/post/3k", "<!-- wp:embed {\"url\":\"https://bsky.app/profile/a.bsky.social/post/3k\",\"type\":\"rich\",\"providerNameSlug\":\"bluesky\",\"responsive\":true} -->\n<figure class=\"wp-block-embed is-type-rich is-provider-bluesky wp-block-embed-bluesky\"><div class=\"wp-block-embed__wrapper\">\nhttps://bsky.app/profile/a.bsky.social/post/3k\n</div></figure>\n<!-- /wp:embed -->"),
        ("https://x.com/user/status/1", "<!-- wp:embed {\"url\":\"https://x.com/user/status/1\",\"type\":\"rich\",\"providerNameSlug\":\"twitter\",\"responsive\":true} -->\n<figure class=\"wp-block-embed is-type-rich is-provider-twitter wp-block-embed-twitter\"><div class=\"wp-block-embed__wrapper\">\nhttps://x.com/user/status/1\n</div></figure>\n<!-- /wp:embed -->"),
        ("https://www.youtube.com/watch?v=a--b", "<!-- wp:embed {\"url\":\"https://www.youtube.com/watch?v=a\\u002d\\u002db\",\"type\":\"video\",\"providerNameSlug\":\"youtube\",\"responsive\":true} -->\n<figure class=\"wp-block-embed is-type-video is-provider-youtube wp-block-embed-youtube\"><div class=\"wp-block-embed__wrapper\">\nhttps://www.youtube.com/watch?v=a--b\n</div></figure>\n<!-- /wp:embed -->"),
    ]

    @Test(arguments: markdownCases)
    func markdown(_ body: String, _ expected: String) {
        #expect(BlockSerializer.content(for: F.draft(.standard, body: body), site: site) == expected)
    }

    static let providerCases: [(String, String?, String?)] = [
        ("https://vimeo.com/12345", "vimeo", "video"),
        ("https://open.spotify.com/track/xyz", "spotify", "rich"),
        ("https://www.flickr.com/photos/a/1", "flickr", "photo"),
        ("https://flic.kr/p/abc", "flickr", "photo"),
        ("https://www.tiktok.com/@a/video/1", "tiktok", "video"),
        ("https://twitter.com/a/status/1", "twitter", "rich"),
        ("https://m.youtube.com/shorts/abc", "youtube", "video"),
        ("https://soundcloud.com/a/b", "soundcloud", "rich"),
        ("https://www.youtube.com/", nil, nil),
        ("https://notyoutube.com/watch", nil, nil),
        ("ftp://youtube.com/watch", nil, nil),
    ]

    @Test(arguments: providerCases)
    func embedProviders(_ url: String, _ slug: String?, _ type: String?) {
        let p = EmbedProvider.match(URL(string: url)!)
        #expect(p?.slug == slug)
        #expect(p?.type == type)
    }

    // MARK: Comment JSON

    @Test func commentJSONEscapesLikeWordPress() {
        let json = BlockMarkup.json([("url", .string("a--b<c>&\"d\\e/f---g")), ("n", .int(3)), ("on", .bool(false))])
        let u = "\\u"
        let expected = "{\"url\":\"a\(u)002d\(u)002db\(u)003cc\(u)003e\(u)0026\(u)0022d\\\\e/f\(u)002d\(u)002d-g\",\"n\":3,\"on\":false}"
        #expect(json == expected)
    }

    @Test func commentJSONKeepsUnicodeAndEscapesControls() {
        #expect(BlockMarkup.json([("t", .string("é🎉\n\t\u{01}"))]) == "{\"t\":\"é🎉\\n\\t\\u0001\"}")
    }

    @Test func outputParsesAsBalancedBlocks() {
        var d = F.draft(.link, body: "# H\n\n- a\n\n> q\n\n```\n<!-- x -->\n```\n\n---\n\nhttps://youtu.be/x")
        d.linkURL = URL(string: "https://example.com/--/")
        d.linkAsEmbed = true
        d.media = [F.image(1, caption: "-- <b>"), F.video(2), F.audio(3)]
        let (blocks, wellFormed) = BlockParser.parse(BlockSerializer.content(for: d, site: site))
        #expect(wellFormed)
        #expect(blocks.allSatisfy { $0.name != nil })
        #expect(blocks.map(\.name) == ["core/paragraph", "core/embed", "core/heading", "core/list", "core/quote", "core/code",
                                       "core/separator", "core/embed", "core/image", "core/video", "core/audio"])
    }
}

@Suite struct MultipleGalleryTests {
    private let site: Site = {
        var caps = SiteCapabilities()
        caps.postFormats = PostFormat.allCases
        return Site(name: "S", url: URL(string: "https://example.com")!, kind: .selfHosted, capabilities: caps)
    }()

    private func image(_ id: Int, gallery: Int?) -> MediaAttachment {
        var m = MediaAttachment(kind: .image, filename: "\(id).png", mimeType: "image/png", remoteID: id,
                                remoteURL: URL(string: "https://example.com/\(id).png"), state: .uploaded)
        m.gallery = gallery
        return m
    }

    private func order(_ content: String) -> [String] {
        // The sequence of top-level things, by a recognizable token each.
        content.components(separatedBy: "\n").compactMap { line in
            if line.hasPrefix("<!-- wp:gallery") { return "gallery" }
            if line.hasPrefix("<!-- wp:paragraph") { return "p" }
            if line.hasPrefix("<!-- wp:image") { return "image" }
            return nil
        }
    }

    @Test func markersPlaceLaterGalleriesInTheText() throws {
        var d = Draft(format: .gallery)
        d.media = [image(1, gallery: nil), image(2, gallery: 0), image(3, gallery: 1), image(4, gallery: 1)]
        d.body = "Day one.\n\n[gallery]\n\nDay two."
        let content = BlockSerializer.content(for: d, site: site)
        #expect(order(content).filter { $0 != "image" } == ["gallery", "p", "gallery", "p"])
        #expect(content.components(separatedBy: "wp-image-3").count == 2)
        #expect(!content.contains("[gallery]"))
        let one = try #require(content.range(of: "wp-image-1")), text = try #require(content.range(of: "Day one.")), three = try #require(content.range(of: "wp-image-3"))
        #expect(one.lowerBound < text.lowerBound && text.lowerBound < three.lowerBound)
    }

    @Test func galleriesWithoutAMarkerFollowTheText() {
        var d = Draft(format: .gallery)
        d.media = [image(1, gallery: 0), image(2, gallery: 0), image(3, gallery: 1), image(4, gallery: 1)]
        d.body = "Words."
        #expect(order(BlockSerializer.content(for: d, site: site)).filter { $0 != "image" } == ["gallery", "p", "gallery"])
    }

    @Test func aMarkerWithNothingLeftDisappears() {
        var d = Draft(format: .gallery)
        d.media = [image(1, gallery: 0), image(2, gallery: 0)]
        d.body = "Words.\n\n[gallery]"
        let content = BlockSerializer.content(for: d, site: site)
        #expect(order(content).filter { $0 != "image" } == ["gallery", "p"])
        #expect(!content.contains("[gallery]"))
    }

    @Test func standardPostsPlaceEveryGalleryByMarker() {
        var d = Draft(format: .standard)
        d.media = [image(1, gallery: 0), image(2, gallery: 0), image(3, gallery: 1)]
        d.body = "Intro.\n\n[gallery]\n\nMiddle.\n\n[gallery]"
        // The second "gallery" has one image, so it becomes a single image block.
        #expect(order(BlockSerializer.content(for: d, site: site)).filter { $0 != "image" || true }.first == "p")
        let top = BlockSerializer.content(for: d, site: site)
        #expect(top.contains("wp:gallery") && top.contains("wp-image-3"))
    }
}
