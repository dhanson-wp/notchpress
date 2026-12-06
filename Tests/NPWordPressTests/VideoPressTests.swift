import Foundation
import NPCore
import Testing
@testable import NPWordPress

@Suite struct VideoPressTests {
    private func makeFile(_ bytes: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("np-vp-\(UUID().uuidString).mp4")
        try Data((0..<bytes).map { UInt8($0 % 251) }).write(to: url)
        return url
    }

    @Test func uploadsInPiecesAndReadsTheGUID() async throws {
        let file = try makeFile(25)
        defer { try? FileManager.default.removeItem(at: file) }
        let stub = Stub { req in
            if req.url.path.hasSuffix("/videopress/upload-jwt") {
                return .json(#"{"upload_token":"JWT","upload_url":"https://public-api.wordpress.com/rest/v1.1/video-uploads/77/","upload_blog_id":"77"}"#)
            }
            if req.url.absoluteString.hasSuffix("/video-uploads/77/") {
                return StubResponse(status: 201, headers: ["Location": "https://public-api.wordpress.com/rest/v1.1/video-uploads/77/key123",
                                                           "x-videopress-upload-key-token": "PIECE", "x-videopress-upload-key": "key123"])
            }
            if req.url.path.hasSuffix("/key123") {
                let offset = Int(req.headers["Upload-Offset"] ?? "") ?? -1
                let next = offset + (req.body?.count ?? 0)
                var headers = ["Upload-Offset": String(next)]
                if next == 25 {
                    headers["x-videopress-upload-guid"] = "AbCd1234"
                    headers["x-videopress-upload-media-id"] = "910"
                    headers["x-videopress-upload-src-url"] = "https://videos.files.wordpress.com/AbCd1234/clip.mp4"
                }
                return StubResponse(status: 204, headers: headers)
            }
            if req.url.path.hasSuffix("/media/910") { return .json(#"{"id":910}"#) }
            return .json("{}", status: 404)
        }
        let progress = ProgressBox()
        let media = try await Fixtures.client(Fixtures.selfHosted, stub).uploadVideoToVideoPress(
            fileURL: file, filename: "clip.mp4", mimeType: "video/mp4", caption: "A caption", chunkSize: 10, progress: { progress.add($0) })

        #expect(media.id == 910)
        #expect(media.videoPressGUID == "AbCd1234")
        #expect(media.sourceURL.absoluteString == "https://videos.files.wordpress.com/AbCd1234/clip.mp4")
        #expect(progress.values.last == 1)

        let requests = stub.requests
        let create = try #require(requests.first { $0.url.absoluteString.hasSuffix("/video-uploads/77/") })
        #expect(create.method == "POST")
        #expect(create.headers["Tus-Resumable"] == "1.0.0")
        #expect(create.headers["Upload-Length"] == "25")
        #expect(create.headers["x-videopress-upload-token"] == "JWT")
        #expect(create.headers["Upload-Metadata"] == "filename Y2xpcC5tcDQ=,filetype dmlkZW8vbXA0")
        // The site's own password never goes to the upload service.
        #expect(create.headers["Authorization"] == nil)

        let pieces = requests.filter { $0.url.path.hasSuffix("/key123") }
        #expect(pieces.map { $0.headers["Upload-Offset"] } == ["0", "10", "20"])
        #expect(pieces.map { $0.body?.count } == [10, 10, 5])
        #expect(pieces.allSatisfy { $0.method == "POST" && $0.headers["X-HTTP-Method-Override"] == "PATCH" })
        #expect(pieces.allSatisfy { $0.headers["x-videopress-upload-token"] == "PIECE" && $0.headers["Authorization"] == nil })
        #expect(pieces.allSatisfy { $0.headers["Content-Type"] == "application/offset+octet-stream" })

        let caption = try #require(requests.last)
        #expect(caption.bodyJSON?["caption"]?.stringValue == "A caption")
    }

    @Test func wpcomSitesAskForTheTokenOnTheirOwnRoute() async throws {
        let stub = Stub { req in
            #expect(req.url.absoluteString == "https://public-api.wordpress.com/wpcom/v2/sites/12345/media/videopress-upload-jwt")
            return .json(#"{"upload_token":"T","upload_blog_id":12345}"#)
        }
        let ticket = try await Fixtures.client(Fixtures.wpcom, stub).videoPressTicket()
        #expect(ticket.token == "T")
        #expect(ticket.endpoint.absoluteString == "https://public-api.wordpress.com/rest/v1.1/video-uploads/12345/")
    }

    @Test func aSiteWithoutVideoPressSaysSo() async throws {
        let file = try makeFile(5)
        defer { try? FileManager.default.removeItem(at: file) }
        let stub = Stub { _ in .json(#"{"code":"rest_no_route","message":"No route was found","data":{"status":404}}"#, status: 404) }
        await #expect(throws: WordPressError.self) {
            try await Fixtures.client(Fixtures.selfHosted, stub).uploadVideoToVideoPress(
                fileURL: file, filename: "v.mp4", mimeType: "video/mp4", caption: "", progress: { _ in })
        }
        #expect(stub.requests.count == 1)
    }

    @Test func aFailedPieceIsResumedFromWhereTheServerGotTo() async throws {
        let file = try makeFile(20)
        defer { try? FileManager.default.removeItem(at: file) }
        let counter = ProgressBox()
        let stub = Stub { req in
            if req.url.path.hasSuffix("/videopress/upload-jwt") { return .json(#"{"upload_token":"JWT","upload_blog_id":77}"#) }
            if req.url.absoluteString.hasSuffix("/video-uploads/77/") { return StubResponse(status: 201, headers: ["Location": "key9"]) }
            if req.headers["X-HTTP-Method-Override"] == "HEAD" { return StubResponse(status: 200, headers: ["Upload-Offset": "10"]) }
            counter.add(1)
            // The second piece fails once.
            if counter.values.count == 2 { return .json("{}", status: 503) }
            let next = (Int(req.headers["Upload-Offset"] ?? "") ?? 0) + (req.body?.count ?? 0)
            var headers = ["Upload-Offset": String(next)]
            if next == 20 { headers.merge(["x-videopress-upload-guid": "G", "x-videopress-upload-media-id": "5", "x-videopress-upload-src-url": "https://videos.files.wordpress.com/G/v.mp4"]) { $1 } }
            return StubResponse(status: 204, headers: headers)
        }
        let media = try await Fixtures.client(Fixtures.selfHosted, stub).uploadVideoToVideoPress(
            fileURL: file, filename: "v.mp4", mimeType: "video/mp4", caption: "", chunkSize: 10, progress: { _ in })
        #expect(media.videoPressGUID == "G")
        let offsets = stub.requests.filter { $0.headers["X-HTTP-Method-Override"] == "PATCH" }.map { $0.headers["Upload-Offset"] }
        #expect(offsets == ["0", "10", "10"])
    }
}
