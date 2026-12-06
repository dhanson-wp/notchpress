import Foundation
import NPCore
import Testing
@testable import NPWordPress

@Suite struct LibraryTests {
    @Test func listsAndMapsMedia() async throws {
        let stub = Stub { _ in .json(#"""
        [{"id":7,"source_url":"https://example.com/a.jpg","mime_type":"image/jpeg","media_type":"image","alt_text":"A cat",
          "title":{"rendered":"Cat &amp; mouse"},"caption":{"rendered":"<p>Nap time</p>\n"},
          "media_details":{"width":1200,"height":800,"sizes":{"medium":{"source_url":"https://example.com/a-300x200.jpg"}}}},
         {"id":8,"source_url":"https://videos.files.wordpress.com/GuId/v.mp4","mime_type":"video/videopress","media_type":"file",
          "title":{"rendered":"Clip"},"jetpack_videopress_guid":"GuId","jetpack_videopress":{"guid":"GuId","poster":"https://videos.files.wordpress.com/GuId/poster.jpg"}}]
        """#) }
        let items = try await Fixtures.client(Fixtures.selfHosted, stub).mediaLibrary(kind: .image, search: " cat ", page: 2)
        #expect(items.count == 2)
        #expect(items[0].kind == .image && items[0].title == "Cat & mouse" && items[0].caption == "Nap time")
        #expect(items[0].thumbnailURL?.absoluteString == "https://example.com/a-300x200.jpg")
        #expect(items[1].kind == .video && items[1].videoPressGUID == "GuId")
        #expect(items[1].thumbnailURL?.absoluteString.hasSuffix("poster.jpg") == true)

        let query = URLComponents(url: try #require(stub.requests.first).url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.contains(URLQueryItem(name: "media_type", value: "image")))
        #expect(query.contains(URLQueryItem(name: "search", value: "cat")))
        #expect(query.contains(URLQueryItem(name: "page", value: "2")))

        let attachment = items[1].attachment(siteID: Fixtures.selfHosted.id)
        #expect(attachment.isUploaded && attachment.videoPressGUID == "GuId" && attachment.state == .uploaded)
    }

    @Test func aPagePastTheEndIsEmpty() async throws {
        let stub = Stub { _ in .json(#"{"code":"rest_post_invalid_page_number","message":"Too far","data":{"status":400}}"#, status: 400) }
        let items = try await Fixtures.client(Fixtures.selfHosted, stub).mediaLibrary(kind: nil, search: nil, page: 99)
        #expect(items.isEmpty)
    }
}
