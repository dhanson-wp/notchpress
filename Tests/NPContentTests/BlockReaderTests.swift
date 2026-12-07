import Foundation
import NPCore
import Testing
@testable import NPContent

@Suite struct BlockReaderTests {
    typealias F = Fixtures

    /// Serialize, read, apply to a fresh draft, serialize again.
    func roundTrip(_ d: Draft, site: Site = Fixtures.site()) -> (first: String, second: String, read: BlockReader.ReadResult) {
        let first = BlockSerializer.content(for: d, site: site)
        let read = BlockReader.read(first, format: d.format)
        var again = Draft(format: d.format)
        read.apply(to: &again)
        return (first, BlockSerializer.content(for: again, site: site), read)
    }

    static let bodies: [String] = [
        "Hello world",
        "Line one\nLine two\n\nSecond paragraph",
        "# Title\n\n## Sub _it_\n\n### Small",
        "- a\n- **b**\n- [c](https://example.com/c)",
        "1. one\n2. two\n3. three",
        "> quoted\n> more\n>\n> second",
        "```\nlet x = a < b && [c]\n\n  indented\n```",
        "Before\n\n---\n\nAfter",
        "**bold** and _it_ and *it2* and `x<y` & more",
        "See https://example.com/page?a=1&b=2. Then [docs](https://example.com/docs).",
        "snake_case_name, 2*3*4, file_name_here.txt",
        "\\*literal stars\\* and \\_underscores\\_",
        "Text with a backslash \\ and C:\\Users\\me",
        "\\# not a heading\n\\- not a list\n1\\. not ordered\n\\> not a quote",
        "Emoji 🎉 café ünïcödé — and “quotes”",
        "https://youtu.be/abc123",
        "Intro\n\nhttps://open.spotify.com/track/xyz\n\nOutro",
        "<b>not html</b> &amp; entities &lt;",
        "A [link with **bold**](https://example.com/x_(y)) here",
        "Plain https://example.org/ link",
        "![A cat](https://cats.example/cat.png)",
    ]

    @Test(arguments: bodies)
    func standardRoundTrip(_ body: String) {
        let r = roundTrip(F.draft(.standard, body: body))
        #expect(r.first == r.second)
        #expect(r.read.isLossless)
    }

    @Test(arguments: [PostFormat.status, .aside, .chat])
    func textFormatsRoundTrip(_ format: PostFormat) {
        let r = roundTrip(F.draft(format, body: "One\n\nTwo **three**"))
        #expect(r.first == r.second)
        #expect(r.read.isLossless)
    }

    @Test func linkRoundTrip() {
        for embed in [false, true] {
            var d = F.draft(.link, body: "Great _read_.")
            d.linkURL = URL(string: "https://www.youtube.com/watch?v=abc&t=10")!
            d.linkAsEmbed = embed
            let r = roundTrip(d)
            #expect(r.first == r.second)
            #expect(r.read.isLossless)
            #expect(r.read.linkURL == d.linkURL)
            #expect(r.read.linkAsEmbed == embed)
            #expect(r.read.body == "Great _read_.")
        }
    }

    @Test func quoteRoundTrip() {
        var d = F.draft(.quote, body: "To be.\n\nOr _not_ to be & so on.")
        d.quoteCitation = "Shakespeare, [Hamlet](https://example.com/hamlet)"
        let r = roundTrip(d)
        #expect(r.first == r.second)
        #expect(r.read.isLossless)
        #expect(r.read.body == d.body)
        #expect(r.read.quoteCitation == d.quoteCitation)
    }

    @Test func quoteWithContentAfterRoundTrip() {
        var d = F.draft(.quote, body: "To be.")
        d.quoteCitation = "Shakespeare"
        d.afterQuote = "My take on it, with a [link](https://example.com).\n\n## A heading\n\n- one\n- two\n\n> Another quote inside"
        let r = roundTrip(d)
        #expect(r.first == r.second)
        #expect(r.read.isLossless)
        #expect(r.read.body == "To be.")
        #expect(r.read.quoteCitation == "Shakespeare")
        #expect(r.read.afterQuote == d.afterQuote)
    }

    @Test func quoteWithImageAfterRoundTrip() {
        var d = F.draft(.quote, body: "To be.", media: [F.image(42, alt: "Stage")])
        d.afterQuote = "Seen at the theatre."
        let r = roundTrip(d)
        #expect(r.first == r.second)
        #expect(r.read.isLossless)
        #expect(r.read.afterQuote == "Seen at the theatre.")
        #expect(r.read.media.count == 1)
    }

    @Test func imageRoundTrip() {
        let d = F.draft(.image, body: "Nice.", media: [F.image(42, alt: "A \"quoted\" alt & [brackets]", caption: "Sunset -- at the lake & 🌅\nsecond line")])
        let r = roundTrip(d)
        #expect(r.first == r.second)
        #expect(r.read.isLossless)
        #expect(r.read.media == [BlockReader.ReadMedia(remoteID: 42, url: URL(string: "https://example.com/wp-content/uploads/photo.jpg"),
                                                       alt: "A \"quoted\" alt & [brackets]", caption: "Sunset -- at the lake & 🌅\nsecond line", kind: .image)])
        #expect(r.read.body == "Nice.")
    }

    @Test func galleryRoundTrip() {
        let r = roundTrip(F.draft(.gallery, body: "Trip.", media: [F.image(1, "a.jpg", alt: "A"), F.image(2, "b.jpg", caption: "B")]))
        #expect(r.first == r.second)
        #expect(r.read.isLossless)
        #expect(r.read.media.map(\.remoteID) == [1, 2])
    }

    @Test func videoAudioRoundTrip() {
        let vp = Fixtures.site(videoPress: true)
        for d in [F.draft(.video, body: "Clip", media: [F.video(7, caption: "c")]),
                  F.draft(.video, media: [F.video(7, guid: "AbCd1234")]),
                  F.draft(.audio, body: "Song", media: [F.audio(9, caption: "Live")])] {
            let r = roundTrip(d, site: vp)
            #expect(r.first == r.second)
            #expect(r.read.isLossless)
        }
    }

    @Test func standardWithMediaRoundTrip() {
        let d = F.draft(.standard, body: "Before\n\n![B](https://example.com/wp-content/uploads/b.jpg)\n\nAfter",
                        media: [F.image(1, "a.jpg"), F.image(2, "b.jpg", alt: "B"), F.image(3, "c.jpg"), F.video(7), F.audio(9)])
        let r = roundTrip(d)
        #expect(r.first == r.second)
        #expect(r.read.isLossless)
        #expect(r.read.body == "Before\n\n![B](https://example.com/wp-content/uploads/b.jpg)\n\nAfter")
        #expect(Set(r.read.media.compactMap(\.remoteID)) == [1, 2, 3, 7, 9])
    }

    @Test func emptyContent() {
        let r = BlockReader.read("  \n")
        #expect(r == BlockReader.ReadResult())
        #expect(r.isLossless)
    }

    // MARK: Lossy content

    static let lossy: [String] = [
        // Attributes this reader doesn't keep.
        "<!-- wp:paragraph {\"align\":\"center\"} -->\n<p class=\"has-text-align-center\">Hi</p>\n<!-- /wp:paragraph -->",
        "<!-- wp:image {\"id\":42,\"width\":\"300px\",\"sizeSlug\":\"large\",\"linkDestination\":\"none\"} -->\n<figure class=\"wp-block-image size-large is-resized\"><img src=\"https://example.com/a.jpg\" alt=\"\" class=\"wp-image-42\" style=\"width:300px\"/></figure>\n<!-- /wp:image -->",
        // Blocks this reader doesn't know.
        "<!-- wp:columns -->\n<div class=\"wp-block-columns\"><!-- wp:column -->\n<div class=\"wp-block-column\"><!-- wp:paragraph -->\n<p>Left</p>\n<!-- /wp:paragraph --></div>\n<!-- /wp:column --></div>\n<!-- /wp:columns -->",
        "<!-- wp:latest-posts /-->",
        // Inline formatting it can't write as Markdown.
        "<!-- wp:paragraph -->\n<p>Some <mark class=\"has-inline-color\">highlight</mark></p>\n<!-- /wp:paragraph -->",
        // Classic (freeform) content.
        "<p>Classic editor post</p>",
        // Unbalanced delimiters.
        "<!-- wp:paragraph -->\n<p>Never closed</p>",
        // Nested list.
        "<!-- wp:list -->\n<ul class=\"wp-block-list\"><!-- wp:list-item -->\n<li>a<!-- wp:list -->\n<ul class=\"wp-block-list\"><!-- wp:list-item -->\n<li>b</li>\n<!-- /wp:list-item --></ul>\n<!-- /wp:list --></li>\n<!-- /wp:list-item --></ul>\n<!-- /wp:list -->",
        // Quote with a citation in a standard post.
        "<!-- wp:quote -->\n<blockquote class=\"wp-block-quote\"><!-- wp:paragraph -->\n<p>Q</p>\n<!-- /wp:paragraph --><cite>Someone</cite></blockquote>\n<!-- /wp:quote -->",
    ]

    @Test(arguments: lossy)
    func lossyContentIsFlagged(_ raw: String) {
        let r = BlockReader.read(raw)
        #expect(!r.isLossless)
    }

    @Test func lossyContentKeepsText() {
        let r = BlockReader.read(Self.lossy[2])
        #expect(r.body.contains("Left"))
        let classic = BlockReader.read("<p>Classic editor post</p>")
        #expect(classic.body == "Classic editor post")
    }

    @Test func readsEditorWrittenImageAttributes() {
        let raw = Fixtures.img(42, alt: "Dog &amp; cat", caption: "A <em>good</em> boy")
        let r = BlockReader.read(raw, format: .image)
        #expect(r.media.first?.remoteID == 42)
        #expect(r.media.first?.alt == "Dog & cat")
        #expect(r.media.first?.caption == "A good boy")
        // Formatting in the caption is dropped, so this isn't lossless.
        #expect(!r.isLossless)
    }

    @Test func linkPostReadAsStandardKeepsURLInBody() {
        var d = F.draft(.link, body: "Note")
        d.linkURL = URL(string: "https://example.org/a")
        let raw = BlockSerializer.content(for: d, site: Fixtures.site())
        let r = BlockReader.read(raw, format: .standard)
        #expect(r.linkURL == nil)
        #expect(r.body == "https://example.org/a\n\nNote")
        #expect(r.isLossless)
    }

    @Test func parserHandlesNestedJSONAndVoidBlocks() {
        let raw = "<!-- wp:group {\"style\":{\"color\":{\"text\":\"#000\"}}} -->\n<div class=\"wp-block-group\"><!-- wp:spacer {\"height\":\"10px\"} /--></div>\n<!-- /wp:group -->\n\n<!-- wp:latest-posts /-->"
        let (blocks, ok) = BlockParser.parse(raw)
        #expect(ok)
        #expect(blocks.map(\.name) == ["core/group", "core/latest-posts"])
        #expect(blocks[0].attrs["style"]?["color"]?["text"]?.stringValue == "#000")
        #expect(blocks[0].children.first?.name == "core/spacer")
    }

    @Test func parserDecodesEscapedJSON() {
        let raw = "<!-- wp:embed {\"url\":\"https://e.com/?a=1\\u0026b=\\u003c\\u002d\\u002d\\u0022\"} -->\n<figure class=\"wp-block-embed\"><div class=\"wp-block-embed__wrapper\">\nx\n</div></figure>\n<!-- /wp:embed -->"
        let (blocks, ok) = BlockParser.parse(raw)
        #expect(ok)
        #expect(blocks.first?.attrs["url"]?.stringValue == "https://e.com/?a=1&b=<--\"")
    }

    @Test func inlineMarkdownRoundTripTable() {
        let cases = [
            "plain", "**b** _i_ `c`", "a_b_c", "x * y * z", "100% & <tags>", "[t](https://e.com/?q=a&r=b)",
            "https://e.com/x_y_z", "trailing backslash \\", "**unclosed", "_unclosed", "`unclosed",
        ]
        for md in cases {
            let html = Markdown.inlineHTML(md)
            let back = Markdown.markdown(fromInlineHTML: html, lineStarts: true)
            #expect(Markdown.inlineHTML(back) == html, "\(md)")
        }
    }
}
