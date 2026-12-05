import Foundation
import NPCore
import Testing
@testable import NPContent

@Suite struct CaptureTests {
    static let link = CapturedItem.url(URL(string: "https://example.com/post")!, title: "A post")
    static let png = CapturedItem.file(URL(fileURLWithPath: "/tmp/a.png"))
    static let heic = CapturedItem.file(URL(fileURLWithPath: "/tmp/b.HEIC"))
    static let data = CapturedItem.imageData(Data([1, 2, 3]), suggestedName: "Screenshot.png")
    static let mov = CapturedItem.file(URL(fileURLWithPath: "/tmp/c.mov"))
    static let mp3 = CapturedItem.file(URL(fileURLWithPath: "/tmp/d.mp3"))
    static let pdf = CapturedItem.file(URL(fileURLWithPath: "/tmp/e.pdf"))
    static let text = CapturedItem.text("Just some thoughts")

    static let formatCases: [([CapturedItem], PostFormat)] = [
        ([link], .link),
        ([.text("  https://example.com/x  ")], .link),
        ([png], .image),
        ([data], .image),
        ([png, heic], .gallery),
        ([png, data, text], .gallery),
        ([png, text], .image),
        ([mov], .video),
        ([mp3], .audio),
        ([mov, mov], .standard),
        ([mov, png], .standard),
        ([text], .status),
        ([.text("> To be or not to be")], .status),
        ([.text("Read https://example.com today")], .status),
        ([link, link], .status),
        ([link, text], .link),
        ([pdf], .standard),
        ([], .status),
    ]

    @Test(arguments: formatCases)
    func suggestedFormat(_ items: [CapturedItem], _ expected: PostFormat) {
        #expect(CaptureClassifier.suggestedFormat(for: items, site: nil) == expected)
    }

    @Test func fallsBackToSupportedFormats() {
        let standardOnly = Fixtures.site(formats: [.standard])
        #expect(CaptureClassifier.suggestedFormat(for: [Self.png, Self.heic], site: standardOnly) == .standard)
        #expect(CaptureClassifier.suggestedFormat(for: [Self.png, Self.heic], site: Fixtures.site(formats: [.standard, .image])) == .image)
        #expect(CaptureClassifier.suggestedFormat(for: [Self.text], site: Fixtures.site(formats: [.standard, .aside])) == .aside)
        #expect(CaptureClassifier.suggestedFormat(for: [Self.link], site: standardOnly) == .standard)
        #expect(CaptureClassifier.suggestedFormat(for: [Self.link], site: Fixtures.site()) == .link)
    }

    static let kindCases: [(String, MediaKind?, String)] = [
        ("photo.jpg", .image, "image/jpeg"),
        ("photo.JPEG", .image, "image/jpeg"),
        ("shot.png", .image, "image/png"),
        ("anim.gif", .image, "image/gif"),
        ("pic.heic", .image, "image/heic"),
        ("pic.webp", .image, "image/webp"),
        ("clip.mov", .video, "video/quicktime"),
        ("clip.mp4", .video, "video/mp4"),
        ("song.mp3", .audio, "audio/mpeg"),
        ("song.m4a", .audio, "audio/x-m4a"),
        ("doc.pdf", .file, "application/pdf"),
        ("noext", nil, "application/octet-stream"),
        ("weird.zzzzqq", nil, "application/octet-stream"),
    ]

    @Test(arguments: kindCases)
    func mediaKindAndMIME(_ name: String, _ kind: MediaKind?, _ mime: String) {
        let url = URL(fileURLWithPath: "/tmp/\(name)")
        #expect(CaptureClassifier.mediaKind(forFile: url) == kind)
        #expect(CaptureClassifier.mimeType(forFile: url) == mime)
    }

    @Test func folderIsNotMedia() {
        #expect(CaptureClassifier.mediaKind(forFile: URL(fileURLWithPath: "/tmp/Photos.png/", isDirectory: true)) == nil)
    }

    @Test func urlsInText() {
        let urls = CaptureClassifier.urls(in: "See https://a.com/x and http://b.org, also mailto:c@d.com and example.net.")
        #expect(urls.map(\.absoluteString).prefix(2) == ["https://a.com/x", "http://b.org"])
        #expect(!urls.contains { $0.scheme == "mailto" })
        #expect(CaptureClassifier.urls(in: "nothing here").isEmpty)
    }

    // MARK: Draft.apply

    @Test func emptyLinkPostTakesURL() {
        var d = Draft(format: .link)
        let rest = d.apply([Self.link, Self.text], site: nil, replacingFormat: false)
        #expect(rest.isEmpty)
        #expect(d.linkURL?.absoluteString == "https://example.com/post")
        #expect(d.linkPreview?.title == "A post")
        #expect(d.body == "Just some thoughts")
    }

    @Test func textURLFillsEmptyLinkPost() {
        var d = Draft(format: .link)
        d.apply([.text(" https://example.com/t ")], site: nil, replacingFormat: false)
        #expect(d.linkURL?.absoluteString == "https://example.com/t")
        #expect(d.body.isEmpty)
    }

    @Test func linkPostWithURLAppendsToBody() {
        var d = Draft(format: .link)
        d.linkURL = URL(string: "https://first.example")
        d.body = "Existing"
        d.apply([Self.link, .url(URL(string: "https://bare.example/")!, title: nil)], site: nil, replacingFormat: false)
        #expect(d.linkURL?.absoluteString == "https://first.example")
        #expect(d.body == "Existing\n\n[A post](https://example.com/post)\n\nhttps://bare.example/")
    }

    @Test func returnsMediaAndReplacesFormat() {
        var d = Draft(format: .status)
        let rest = d.apply([Self.text, Self.png, Self.data], site: Fixtures.site(), replacingFormat: true)
        #expect(d.format == .gallery)
        #expect(d.body == "Just some thoughts")
        #expect(rest == [Self.png, Self.data])
    }

    @Test func titleBracketsAreEscaped() {
        var d = Draft(format: .status)
        d.apply([.url(URL(string: "https://e.com")!, title: "[Draft] post")], site: nil, replacingFormat: false)
        #expect(d.body == "[\\[Draft\\] post](https://e.com)")
        let html = BlockSerializer.content(for: d, site: Fixtures.site())
        #expect(html.contains("<a href=\"https://e.com\">[Draft] post</a>"))
    }
}
