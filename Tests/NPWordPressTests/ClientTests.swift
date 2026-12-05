import Foundation
import Testing
import NPCore
@testable import NPWordPress

@Suite struct RoutingTests {
    @Test func selfHostedPathRoot() throws {
        let c = WordPressClient(site: Fixtures.selfHosted, credential: Fixtures.appPassword)
        let url = try c.url(namespace: "wp/v2", path: "posts/12", query: [URLQueryItem(name: "context", value: "edit")])
        #expect(url.absoluteString == "https://example.com/wp-json/wp/v2/posts/12?context=edit")
    }

    @Test func selfHostedRootWithoutTrailingSlash() throws {
        var site = Fixtures.selfHosted
        site.apiRoot = URL(string: "https://example.com/blog/wp-json")
        let c = WordPressClient(site: site, credential: Fixtures.appPassword)
        #expect(try c.url(namespace: "wp/v2", path: "tags").absoluteString == "https://example.com/blog/wp-json/wp/v2/tags")
    }

    @Test func selfHostedIndex() throws {
        let c = WordPressClient(site: Fixtures.selfHosted, credential: Fixtures.appPassword)
        #expect(try c.url(namespace: "").absoluteString == "https://example.com/wp-json/")
    }

    @Test func restRouteForm() throws {
        let c = WordPressClient(site: Fixtures.restRoute, credential: Fixtures.appPassword)
        let url = try c.url(namespace: "wp/v2", path: "posts", query: [
            URLQueryItem(name: "status", value: "draft,future"),
            URLQueryItem(name: "search", value: "a+b & c"),
        ])
        #expect(url.absoluteString == "https://plain.example/?rest_route=/wp/v2/posts&status=draft%2Cfuture&search=a%2Bb%20%26%20c")
        #expect(try c.url(namespace: "").absoluteString == "https://plain.example/?rest_route=/")
    }

    @Test func restRouteFormWithIndexPHP() throws {
        var site = Fixtures.restRoute
        site.apiRoot = URL(string: "https://plain.example/index.php?rest_route=%2F")
        let c = WordPressClient(site: site, credential: Fixtures.appPassword)
        #expect(try c.url(namespace: "wpcom/v2", path: "publicize/connections").absoluteString
            == "https://plain.example/index.php?rest_route=/wpcom/v2/publicize/connections")
    }

    @Test func wpcomRoutes() throws {
        let c = WordPressClient(site: Fixtures.wpcom, credential: Fixtures.token)
        #expect(try c.url(namespace: "wp/v2", path: "posts").absoluteString
            == "https://public-api.wordpress.com/wp/v2/sites/12345/posts")
        #expect(try c.url(namespace: "wpcom/v2", path: "publicize/connections").absoluteString
            == "https://public-api.wordpress.com/wpcom/v2/sites/12345/publicize/connections")
        #expect(try c.url(namespace: "rest/v1.1").absoluteString == "https://public-api.wordpress.com/rest/v1.1/sites/12345")
    }

    @Test func missingSiteDetails() {
        var site = Fixtures.wpcom
        site.wpcomSiteID = nil
        let c = WordPressClient(site: site, credential: Fixtures.token)
        #expect(throws: WordPressError.self) { try c.url(namespace: "wp/v2", path: "posts") }
        var hosted = Fixtures.selfHosted
        hosted.apiRoot = nil
        #expect(throws: WordPressError.self) {
            try WordPressClient(site: hosted, credential: Fixtures.appPassword).url(namespace: "wp/v2")
        }
    }

    @Test func descriptionHidesCredential() {
        let c = WordPressClient(site: Fixtures.selfHosted, credential: Fixtures.appPassword)
        var dumped = ""
        dump(c, to: &dumped)
        #expect(!"\(c)".contains("abcd"))
        #expect(!dumped.contains("abcd"))
    }
}

@Suite struct AuthTests {
    @Test func basicAuthForSelfHosted() async throws {
        let stub = Stub(routes: ["GET /wp/v2/posts/5": .json(#"{"id":5,"status":"draft"}"#)])
        _ = try await Fixtures.client(Fixtures.selfHosted, stub).post(id: 5)
        let expected = "Basic " + Data("derek:abcd efgh ijkl".utf8).base64EncodedString()
        #expect(stub.requests.first?.headers["Authorization"] == expected)
        #expect(stub.requests.first?.url.query?.contains("context=edit") == true)
    }

    @Test func bearerForWPCom() async throws {
        let stub = Stub(routes: ["GET /wp/v2/sites/12345/posts/5": .json(#"{"id":5,"status":"draft"}"#)])
        _ = try await Fixtures.client(Fixtures.wpcom, stub).post(id: 5)
        #expect(stub.requests.first?.headers["Authorization"] == "Bearer tok-123")
        #expect(stub.requests.first?.url.host() == "public-api.wordpress.com")
    }
}

@Suite struct PostRequestTests {
    @Test func createPostSendsJSON() async throws {
        let stub = Stub(routes: ["POST /wp/v2/posts": .json(#"{"id":77,"status":"publish","title":{"raw":"Hi","rendered":"Hi"}}"#, status: 201)])
        let post = try await Fixtures.client(Fixtures.selfHosted, stub).createPost(PostPayload(title: "Hi", content: "<!-- wp:paragraph -->", status: "publish"))
        #expect(post.id == 77)
        #expect(post.title == "Hi")
        let req = try #require(stub.requests.first)
        #expect(req.method == "POST")
        #expect(req.headers["Content-Type"]?.hasPrefix("application/json") == true)
        #expect(req.bodyJSON?["title"]?.stringValue == "Hi")
        #expect(req.bodyJSON?["status"]?.stringValue == "publish")
    }

    @Test func updatePostUsesID() async throws {
        let stub = Stub(routes: ["POST /wp/v2/posts/9": .json(#"{"id":9,"status":"draft"}"#)])
        let post = try await Fixtures.client(Fixtures.restRoute, stub).updatePost(id: 9, PostPayload(title: "x"))
        #expect(post.id == 9)
        #expect(stub.requests.first?.url.absoluteString.hasPrefix("https://plain.example/?rest_route=/wp/v2/posts/9") == true)
    }

    @Test func listPosts() async throws {
        let stub = Stub(routes: ["GET /wp/v2/posts": .json(#"[{"id":1,"status":"future"},{"id":2,"status":"draft"},{"nope":true}]"#)])
        let posts = try await Fixtures.client(Fixtures.selfHosted, stub).posts(statuses: ["draft", "future"], perPage: 20, search: "hello world")
        #expect(posts.map(\.id) == [1, 2])
        let query = try #require(stub.requests.first?.url.query)
        #expect(query.contains("status=draft%2Cfuture"))
        #expect(query.contains("per_page=20"))
        #expect(query.contains("context=edit"))
        #expect(query.contains("order=desc"))
        #expect(query.contains("search=hello%20world"))
    }

    @Test func trashUsesDelete() async throws {
        let stub = Stub(routes: ["DELETE /wp/v2/posts/3": .json(#"{"id":3,"status":"trash"}"#)])
        try await Fixtures.client(Fixtures.selfHosted, stub).trashPost(id: 3)
        #expect(stub.requests.first?.method == "DELETE")
        #expect(stub.requests.first?.url.query?.contains("force") != true)
    }
}

@Suite struct TermTests {
    let tags = TaxonomyInfo(slug: "post_tag", name: "Tags", restBase: "tags", hierarchical: false)

    @Test func listTerms() async throws {
        let stub = Stub(routes: ["GET /wp/v2/tags": .json(#"[{"id":4,"name":"Swift &amp; Mac","slug":"swift-mac","count":"3","parent":0}]"#)])
        let terms = try await Fixtures.client(Fixtures.selfHosted, stub).terms(in: tags, search: "sw", perPage: 10)
        #expect(terms == [Term(id: 4, name: "Swift & Mac", slug: "swift-mac", parent: nil, count: 3)])
        #expect(stub.requests.first?.url.query?.contains("search=sw") == true)
    }

    @Test func createTerm() async throws {
        let stub = Stub(routes: ["POST /wp/v2/tags": .json(#"{"id":8,"name":"New","slug":"new"}"#, status: 201)])
        let term = try await Fixtures.client(Fixtures.selfHosted, stub).createTerm(in: tags, name: "New")
        #expect(term.id == 8)
        #expect(stub.requests.first?.bodyJSON?["name"]?.stringValue == "New")
    }

    @Test func termExistsReturnsExisting() async throws {
        let stub = Stub(routes: [
            "POST /wp/v2/tags": .json(#"{"code":"term_exists","message":"A term with the name provided already exists.","data":{"status":400,"term_id":42}}"#, status: 400),
            "GET /wp/v2/tags/42": .json(#"{"id":42,"name":"Old","slug":"old"}"#),
        ])
        let term = try await Fixtures.client(Fixtures.selfHosted, stub).createTerm(in: tags, name: "old")
        #expect(term == Term(id: 42, name: "Old", slug: "old"))
    }

    @Test func termExistsWithoutFetch() async throws {
        let stub = Stub(routes: [
            "POST /wp/v2/tags": .json(#"{"code":"term_exists","message":"exists","data":{"status":400,"term_id":"42"}}"#, status: 400),
        ])
        let term = try await Fixtures.client(Fixtures.selfHosted, stub).createTerm(in: tags, name: "old")
        #expect(term.id == 42)
        #expect(term.name == "old")
    }

    @Test func otherTermErrorsThrow() async throws {
        let stub = Stub(routes: ["POST /wp/v2/tags": .json(#"{"code":"rest_cannot_create","message":"Sorry, you are not allowed to create terms in this taxonomy.","data":{"status":403}}"#, status: 403)])
        await #expect(throws: WordPressError.notAllowed(message: "Sorry, you are not allowed to create terms in this taxonomy.")) {
            try await Fixtures.client(Fixtures.selfHosted, stub).createTerm(in: tags, name: "x")
        }
    }
}

@Suite struct ErrorMappingTests {
    func error(for reply: StubResponse) async -> WordPressError? {
        let stub = Stub { _ in reply }
        do {
            _ = try await Fixtures.client(Fixtures.selfHosted, stub).post(id: 1)
            return nil
        } catch let e as WordPressError {
            return e
        } catch {
            return nil
        }
    }

    @Test func signedOut() async {
        let e = await error(for: .json(#"{"code":"incorrect_password","message":"The provided password is an invalid application password.","data":{"status":401}}"#, status: 401))
        #expect(e == .signedOut(message: "The provided password is an invalid application password."))
        #expect(e?.errorDescription?.contains("Sign in again") == true)
    }

    @Test func wpcomInvalidToken() async {
        let e = await error(for: .json(#"{"error":"invalid_token","message":"The OAuth2 token is invalid."}"#, status: 400))
        #expect(e == .signedOut(message: "The OAuth2 token is invalid."))
    }

    @Test func forbidden() async {
        let e = await error(for: .json(#"{"code":"rest_forbidden","message":"Sorry, you are not allowed to do that.","data":{"status":403}}"#, status: 403))
        #expect(e == .notAllowed(message: "Sorry, you are not allowed to do that."))
    }

    @Test func notFound() async {
        let e = await error(for: .json(#"{"code":"rest_post_invalid_id","message":"Invalid post ID.","data":{"status":404}}"#, status: 404))
        #expect(e == .notFound(message: "Invalid post ID."))
    }

    @Test func siteError() async {
        let e = await error(for: .json(#"{"code":"rest_invalid_param","message":"Invalid parameter(s): <b>status</b>","data":{"status":400}}"#, status: 400))
        #expect(e == .site(code: "rest_invalid_param", message: "Invalid parameter(s): status", status: 400))
        #expect(e?.code == "rest_invalid_param")
        #expect(e?.errorDescription?.contains("Invalid parameter(s): status") == true)
    }

    @Test func htmlErrorPage() async {
        let e = await error(for: .init(status: 502, body: Data("<html>Bad gateway</html>".utf8)))
        guard case .site(_, _, 502)? = e else { Issue.record("got \(String(describing: e))"); return }
    }

    @Test func unreachable() async {
        let e = await error(for: .fail(.cannotFindHost))
        guard case .unreachable? = e else { Issue.record("got \(String(describing: e))"); return }
        #expect(e?.errorDescription?.contains("couldn't reach") == true)
    }

    @Test func notJSON() async {
        let e = await error(for: .init(status: 200, body: Data("<html>login</html>".utf8)))
        guard case .unexpectedResponse? = e else { Issue.record("got \(String(describing: e))"); return }
    }

    @Test func noticesBeforeJSONAreSkipped() async {
        let e = await error(for: .init(status: 200, body: Data("<b>Notice</b>: something\n{\"id\":1,\"status\":\"draft\"}".utf8)))
        #expect(e == nil)
    }
}

@Suite struct SocialTests {
    @Test func connectionsBothKinds() async throws {
        let body = #"[{"connection_id":"111","service_name":"mastodon","display_name":"@derek@mastodon.social","profile_picture":"https://x.test/a.png","status":"ok"},{"id":222,"service_name":"bluesky","username":"derek.bsky.social","status":"broken"}]"#
        let hosted = Stub(routes: ["GET /wpcom/v2/publicize/connections": .json(body)])
        let list = try await Fixtures.client(Fixtures.selfHosted, hosted).socialConnections()
        #expect(list.map(\.id) == ["111", "222"])
        #expect(list[0].displayName == "@derek@mastodon.social")
        #expect(list[0].profilePictureURL?.absoluteString == "https://x.test/a.png")
        #expect(list[0].enabledByDefault)
        #expect(list[1].displayName == "derek.bsky.social")
        #expect(!list[1].enabledByDefault)

        let dotcom = Stub(routes: ["GET /wpcom/v2/sites/12345/publicize/connections": .json(body)])
        #expect(try await Fixtures.client(Fixtures.wpcom, dotcom).socialConnections().count == 2)
    }
}

@Suite struct MediaTests {
    @Test func uploadStreamsAndSetsAlt() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("np-\(UUID().uuidString).jpg")
        try Data(repeating: 7, count: 2048).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let stub = Stub(routes: [
            "POST /wp/v2/media": .json(#"{"id":31,"source_url":"https://example.com/a.jpg","mime_type":"image/jpeg","media_details":{"width":"800","height":600}}"#, status: 201),
            "POST /wp/v2/media/31": .json(#"{"id":31,"source_url":"https://example.com/a.jpg","mime_type":"image/jpeg","alt_text":"A cat","media_details":{"width":800,"height":600}}"#),
        ])
        let progress = ProgressBox()
        let media = try await Fixtures.client(Fixtures.selfHosted, stub).uploadMedia(
            fileURL: file, filename: "café \"cat\".jpg", mimeType: "image/jpeg", alt: "A cat", caption: "", progress: { progress.add($0) })
        #expect(media.id == 31)
        #expect(media.width == 800 && media.height == 600)
        #expect(progress.values.last == 1)

        let upload = try #require(stub.requests.first)
        #expect(upload.headers["Content-Type"] == "image/jpeg")
        let disposition = try #require(upload.headers["Content-Disposition"])
        #expect(disposition.hasPrefix("attachment; filename=\"caf_ _cat_.jpg\""))
        #expect(disposition.contains("filename*=UTF-8''caf%C3%A9%20%22cat%22.jpg"))
        let meta = try #require(stub.requests.last)
        #expect(meta.url.path.hasSuffix("/media/31"))
        #expect(meta.bodyJSON?["alt_text"]?.stringValue == "A cat")
        #expect(meta.bodyJSON?["caption"] == nil)
    }

    @Test func videoPressGUID() throws {
        let a = try Mapping.media(.object(["id": 1, "source_url": "https://x.test/v.mp4", "jetpack_videopress_guid": "AbC123"]))
        #expect(a.videoPressGUID == "AbC123")
        let b = try Mapping.media(.object(["id": 1, "source_url": "https://x.test/v.mp4", "jetpack_videopress": .object(["guid": "Zz9"])]))
        #expect(b.videoPressGUID == "Zz9")
        let c = try Mapping.media(.object(["id": 1, "source_url": "https://x.test/i.png"]))
        #expect(c.videoPressGUID == nil)
    }

    @Test func missingFile() async {
        let stub = Stub { _ in .json("{}") }
        await #expect(throws: WordPressError.self) {
            try await Fixtures.client(Fixtures.selfHosted, stub).uploadMedia(
                fileURL: URL(fileURLWithPath: "/nonexistent/x.mov"), filename: "x.mov", mimeType: "video/quicktime",
                alt: "", caption: "", progress: { _ in })
        }
        #expect(stub.requests.isEmpty)
    }
}

final class ProgressBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _values: [Double] = []
    func add(_ v: Double) { lock.withLock { _values.append(v) } }
    var values: [Double] { lock.withLock { _values } }
}
