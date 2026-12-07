import Foundation
import NPCore
import Testing
@testable import NPContent

@Suite struct FormatSettleTests {
    static let all: [PostFormat] = [.status, .link, .image, .gallery, .video, .quote, .standard, .aside, .audio]

    static func draft(_ format: PostFormat, picked: Bool = false, _ kinds: MediaKind...) -> Draft {
        var d = Draft(format: format)
        d.formatPicked = picked ? true : nil
        d.media = kinds.map { MediaAttachment(kind: $0, filename: "f", mimeType: "x/y") }
        return d
    }

    @Test func unpickedFormatFollowsTheMedia() {
        #expect(Self.draft(.status, .video).formatSettledForMedia(available: Self.all) == .video)
        #expect(Self.draft(.status, .image).formatSettledForMedia(available: Self.all) == .image)
        #expect(Self.draft(.image, .image, .image).formatSettledForMedia(available: Self.all) == .gallery)
    }

    @Test func pickedFormatIsKept() {
        #expect(Self.draft(.status, picked: true, .video).formatSettledForMedia(available: Self.all) == .status)
        #expect(Self.draft(.status, picked: true, .image).formatSettledForMedia(available: Self.all) == .status)
        #expect(Self.draft(.link, picked: true, .image).formatSettledForMedia(available: Self.all) == .link)
        #expect(Self.draft(.video, picked: true, .image).formatSettledForMedia(available: Self.all) == .video)
    }

    @Test func pickedImagePostBecomesAGalleryWithASecondImage() {
        #expect(Self.draft(.image, picked: true, .image, .image).formatSettledForMedia(available: Self.all) == .gallery)
        #expect(Self.draft(.image, picked: true, .image, .image).formatSettledForMedia(available: [.image, .status]) == .image)
    }

    @Test func standardAndQuoteNeverChange() {
        #expect(Self.draft(.standard, .video).formatSettledForMedia(available: Self.all) == .standard)
        #expect(Self.draft(.quote, .video, .image).formatSettledForMedia(available: Self.all) == .quote)
    }

    @Test func textDroppedOnAPickedQuoteStaysAQuote() {
        var d = Draft(format: .quote)
        d.formatPicked = true
        d.apply([.text("A highlighted passage.")], site: nil, replacingFormat: d.formatIsOpen)
        #expect(d.format == .quote)
        #expect(d.body == "A highlighted passage.")
    }

    @Test func dropOnAnUnpickedEmptyDraftStillChoosesTheFormat() {
        var d = Draft(format: .video)
        d.apply([.url(URL(string: "https://example.com/a")!, title: nil)], site: nil, replacingFormat: d.formatIsOpen)
        #expect(d.format == .link)
    }
}
