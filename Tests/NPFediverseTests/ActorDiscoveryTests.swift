import Foundation
import Testing
@testable import NPFediverse

/// WebFinger addresses as the stub sees them (percent-encoding ignored).
private func finger(_ host: String, _ resource: String) -> String {
    "https://\(host)/.well-known/webfinger?resource=\(resource)"
}

private func hasNoRepeats(_ seen: [StubTransport.Seen]) -> Bool {
    Set(seen.map { "\($0.accept)|\($0.url)" }).count == seen.count
}

@Suite struct ActorDiscoveryTests {
    func crixuStub() -> StubTransport {
        let stub = StubTransport()
        stub.on("https://crixu.blog/", .html(Fixtures.crixuHome))
        stub.on(finger("crixu.blog", "acct:crixu.blog@crixu.blog"), .json(Fixtures.crixuWebFinger404, status: 404, type: "application/problem+json"))
        stub.on(finger("crixu.blog", "https://crixu.blog/"), .json(Fixtures.crixuWebFinger404, status: 404, type: "application/problem+json"))
        stub.on(finger("crixu.blog", "acct:crixu4491@crixu.blog"), .json(Fixtures.crixuAuthorWebFinger, type: "application/jrd+json"))
        stub.on("https://crixu.blog/feed/", .xml(Fixtures.crixuFeed))
        stub.on(Fixtures.crixuPost1URL, accept: "activity+json", .json(Fixtures.crixuPost1))
        stub.on(Fixtures.crixuPost2URL, accept: "activity+json", .json(Fixtures.crixuPost2))
        stub.on(Fixtures.crixuPost3URL, accept: "activity+json", .json(Fixtures.crixuPost3))
        stub.on("https://crixu.blog/?author=118291525", accept: "activity+json", .json(Fixtures.crixuActor))
        return stub
    }

    func derekStub() -> StubTransport {
        let stub = StubTransport()
        stub.on("https://derekhanson.blog/", .html(Fixtures.derekHome))
        for resource in ["https://derekhanson.blog/", "acct:derek@derekhanson.blog", "acct:derekhanson.blog@derekhanson.blog"] {
            stub.on(finger("derekhanson.blog", resource), .json(Fixtures.derekWebFinger, type: "application/jrd+json; charset=UTF-8"))
        }
        stub.on("https://derekhanson.blog/?author=0", accept: "activity+json", .json(Fixtures.derekActor))
        return stub
    }

    let crixuAuthor = FediverseActor(
        url: URL(string: "https://crixu.blog/?author=118291525")!, handle: "crixu4491@crixu.blog", displayName: "Lucas Radke",
        iconURL: URL(string: "https://secure.gravatar.com/avatar/9ec9b20b4afbb5da5163c8bb1bc7500ca7fe6196722d26b026a387a2c9262e26?s=120&d=identicon&r=g"),
        kind: .author)

    let derekBlog = FediverseActor(
        url: URL(string: "https://derekhanson.blog/?author=0")!, handle: "derek@derekhanson.blog", displayName: "Derek Hanson",
        iconURL: URL(string: "https://i0.wp.com/derekhanson.blog/wp-content/uploads/2026/09/cropped-derek-sepia-profile-image.png?fit=512%2C512&ssl=1"),
        kind: .blog)

    @Test func crixuHomePageFindsTheAuthorThroughTheFeed() async throws {
        let stub = crixuStub()
        let result = try await ActorDiscovery(transport: stub).discover("crixu.blog")
        #expect(result.siteURL.absoluteString == "https://crixu.blog/")
        #expect(result.siteName == "Crixus Blog")
        #expect(result.siteIconURL?.absoluteString == "https://s0.wp.com/i/webclip.png")
        #expect(result.feedURL?.absoluteString == "https://crixu.blog/feed/")
        #expect(result.actors == [crixuAuthor])
        #expect(result.actors.first?.mention == "@crixu4491@crixu.blog")
        #expect(stub.requests.count <= ActorDiscovery.maxRequests)
        #expect(hasNoRepeats(stub.requests))
        // The home page answered HTML to the ActivityPub request, so it isn't fetched again as HTML.
        #expect(stub.requests.filter { $0.url == "https://crixu.blog/" }.count == 1)
    }

    @Test func derekHomePageFindsTheBlogActorThroughSiteWebFinger() async throws {
        let stub = derekStub()
        let result = try await ActorDiscovery(transport: stub).discover("https://derekhanson.blog")
        #expect(result.siteName == "Derek Hanson")
        #expect(result.siteIconURL?.absoluteString == "https://i0.wp.com/derekhanson.blog/wp-content/uploads/2026/09/cropped-derek-sepia-profile-image.png?fit=180%2C180&ssl=1")
        #expect(result.feedURL?.absoluteString == "https://derekhanson.blog/feed/")
        #expect(result.actors == [derekBlog])
        #expect(stub.requests.map(\.url) == [
            "https://derekhanson.blog/",
            finger("derekhanson.blog", "https://derekhanson.blog/"),
            "https://derekhanson.blog/?author=0",
        ])
    }

    @Test func handleInput() async throws {
        let stub = derekStub()
        let result = try await ActorDiscovery(transport: stub).discover("@derek@derekhanson.blog")
        #expect(result.siteURL.absoluteString == "https://derekhanson.blog/")
        #expect(result.actors == [derekBlog])
        #expect(result.siteName == "Derek Hanson")
        #expect(stub.requests.first?.url == finger("derekhanson.blog", "acct:derek@derekhanson.blog"))
        #expect(stub.requests.count == 3)
    }

    @Test func authorHandleWithoutAt() async throws {
        let result = try await ActorDiscovery(transport: crixuStub()).discover("crixu4491@crixu.blog")
        #expect(result.actors == [crixuAuthor])
        #expect(result.feedURL?.absoluteString == "https://crixu.blog/feed/")
    }

    @Test func postURLFollowsAttributedTo() async throws {
        let stub = crixuStub()
        let result = try await ActorDiscovery(transport: stub).discover(Fixtures.crixuPost1URL)
        #expect(result.actors == [crixuAuthor])
        #expect(result.siteName == "Crixus Blog")
        #expect(stub.requests.count == 3)
    }

    @Test func pageLinkToActivityPub() async throws {
        let stub = crixuStub()
        let page = "https://crixu.blog/some/page/"
        stub.on(page, .html(#"<html><head><link rel="alternate" type="application/activity+json" href="https://crixu.blog/?p=777"></head></html>"#))
        stub.on("https://crixu.blog/?p=777", accept: "activity+json", .json(Fixtures.crixuPost1))
        let result = try await ActorDiscovery(transport: stub).discover("crixu.blog/some/page/")
        #expect(result.actors == [crixuAuthor])
        #expect(hasNoRepeats(stub.requests))
    }

    @Test func fediverseCreatorIsAHint() async throws {
        // The site WebFinger fails here, so the home page's fediverse:creator handle is used.
        let stub = derekStub()
        stub.on(finger("derekhanson.blog", "https://derekhanson.blog/"), .notFound)
        stub.on(finger("derekhanson.blog", "acct:derekhanson.blog@derekhanson.blog"), .notFound)
        let result = try await ActorDiscovery(transport: stub).discover("derekhanson.blog")
        #expect(result.actors == [derekBlog])
        #expect(stub.requests.contains { $0.url == finger("derekhanson.blog", "acct:derek@derekhanson.blog") })
    }

    @Test func attributedToArrayGivesEveryAuthor() async throws {
        // Synthetic fixture: two authors, one as a string and one as an object.
        let stub = StubTransport()
        stub.on("https://duo.example/2026/a-post/", accept: "activity+json", .json(Fixtures.twoAuthorPost))
        stub.on("https://duo.example/@ana", accept: "activity+json", .json(Fixtures.anaActor))
        stub.on("https://duo.example/@ben", accept: "activity+json", .json(Fixtures.benActor))
        let result = try await ActorDiscovery(transport: stub).discover("https://duo.example/2026/a-post/")
        #expect(result.actors.map(\.handle) == ["ana@duo.example", "ben@duo.example"])
        #expect(result.actors.allSatisfy { $0.kind == .author })
        #expect(result.actors.first?.iconURL?.absoluteString == "https://duo.example/ana.png")
        #expect(result.actors.last?.displayName == "Ben")
    }

    // MARK: An account whose own address doesn't answer

    /// Made up, after a live site: WebFinger names the blog account at `/@site`, but that address
    /// serves the home page to ActivityPub requests. One of its authors answers properly.
    private func brokenBlogStub() -> StubTransport {
        let home = #"<html><head><title>Broken Blog</title><link rel="alternate" type="application/rss+xml" href="https://broken.example/feed/"></head></html>"#
        let stub = StubTransport()
        stub.on("https://broken.example/", .html(home))
        stub.on(finger("broken.example", "https://broken.example/"), .json(#"{"subject":"acct:broken.example@broken.example","links":[{"rel":"self","type":"application/activity+json","href":"https://broken.example/@broken.example"}]}"#, type: "application/jrd+json"))
        stub.on("https://broken.example/@broken.example", .html(home))
        stub.on("https://broken.example/feed/", .xml(#"<rss><channel><item><link>https://broken.example/a-post/</link></item></channel></rss>"#))
        stub.on("https://broken.example/a-post/", accept: "activity+json", .json(#"{"type":"Note","id":"https://broken.example/?p=1","attributedTo":"https://broken.example/author/sam/"}"#))
        stub.on("https://broken.example/author/sam/", accept: "activity+json", .json(#"{"type":"Person","id":"https://broken.example/author/sam/","preferredUsername":"sam","webfinger":"sam@broken.example","name":"Sam"}"#))
        return stub
    }

    @Test func accountThatDoesNotAnswerIsKeptButNeverTheDefault() async throws {
        let stub = brokenBlogStub()
        let result = try await ActorDiscovery(transport: stub).discover("https://broken.example/")
        // The search went on to the feed and found an author who can really be followed.
        #expect(result.actors.map(\.handle) == ["sam@broken.example", "broken.example@broken.example"])
        #expect(result.actors.map(\.resolves) == [true, false])
        #expect(result.actors.map(\.kind) == [.author, .blog])
        #expect(result.actors.last?.url.absoluteString == "https://broken.example/@broken.example")
        #expect(result.feedURL?.absoluteString == "https://broken.example/feed/")
        #expect(stub.requests.count <= ActorDiscovery.maxRequests)
        #expect(hasNoRepeats(stub.requests))
        // The second site WebFinger would only name the same account, so it isn't asked.
        #expect(!stub.requests.contains { $0.url.contains("acct:broken.example@broken.example") })
    }

    @Test func handleWhoseAddressDoesNotAnswerIsMarked() async throws {
        let stub = brokenBlogStub()
        stub.on(finger("broken.example", "acct:broken.example@broken.example"), .json(#"{"subject":"acct:broken.example@broken.example","links":[{"rel":"self","type":"application/activity+json","href":"https://broken.example/@broken.example"}]}"#, type: "application/jrd+json"))
        let result = try await ActorDiscovery(transport: stub).discover("@broken.example@broken.example")
        #expect(result.actors.map(\.resolves) == [false])
        #expect(result.actors.first?.handle == "broken.example@broken.example")
    }

    @Test func accountsThatAnswerAreMarkedResolving() async throws {
        let result = try await ActorDiscovery(transport: crixuStub()).discover("crixu.blog")
        #expect(result.actors.map(\.resolves) == [true])
    }

    @Test func feedWithoutActorKeepsTheFeed() async throws {
        let stub = StubTransport()
        stub.on("https://quiet.example/", .html(Fixtures.feedOnlyHome))
        stub.on("https://quiet.example/feed.atom", .xml(Fixtures.feedOnlyAtom, type: "application/atom+xml"))
        let result = try await ActorDiscovery(transport: stub).discover("quiet.example")
        #expect(result.feedURL?.absoluteString == "https://quiet.example/feed.atom")
        #expect(result.actors.isEmpty)
        #expect(result.siteName == "Quiet & Calm")
        #expect(result.siteIconURL?.absoluteString == "https://quiet.example/favicon.ico")
        #expect(stub.requests.contains { $0.url == "https://quiet.example/one" })
        #expect(stub.requests.count <= ActorDiscovery.maxRequests)
    }

    @Test func siteWithNeither() async throws {
        let stub = StubTransport()
        stub.on("https://plain.example/", .html(Fixtures.plainHome))
        let result = try await ActorDiscovery(transport: stub).discover("https://plain.example/")
        #expect(result.feedURL == nil)
        #expect(result.actors.isEmpty)
        #expect(result.siteName == "Just a page")
        // It tried /feed/ before giving up.
        #expect(stub.requests.last?.url == "https://plain.example/feed/")
    }

    @Test func requestCapStopsEndlessChains() async throws {
        // Every page links to a new ActivityPub object, and every object names two new ones.
        let stub = StubTransport { url, accept in
            if accept.contains("activity+json") {
                let a = "https://chain.example/\(UUID().uuidString)", b = "https://chain.example/\(UUID().uuidString)"
                return .json(#"{"type":"Note","id":"\#(url.absoluteString)","attributedTo":["\#(a)","\#(b)"]}"#)
            }
            return .html(#"<html><head><link rel="alternate" type="application/activity+json" href="/\#(UUID().uuidString)"><link rel="alternate" type="application/rss+xml" href="/feed/"></head></html>"#)
        }
        let result = try await ActorDiscovery(transport: stub).discover("https://chain.example/")
        #expect(stub.requests.count == ActorDiscovery.maxRequests)
        #expect(result.actors.isEmpty)
    }

    @Test func requestCapWithManyAuthors() async throws {
        let stub = StubTransport { url, _ in
            .json(#"{"type":"Person","id":"\#(url.absoluteString)","preferredUsername":"\#(url.lastPathComponent)"}"#)
        }
        let many = (1...20).map { #""https://many.example/u\#($0)""# }.joined(separator: ",")
        stub.on("https://many.example/post", accept: "activity+json", .json(#"{"type":"Note","attributedTo":[\#(many)]}"#))
        let result = try await ActorDiscovery(transport: stub).discover("https://many.example/post")
        #expect(stub.requests.count == ActorDiscovery.maxRequests)
        #expect(result.actors.count == ActorDiscovery.maxRequests - 1)
    }

    @Test func unreachableWhenTheFirstFetchFails() async {
        let stub = StubTransport { _, _ in .fail() }
        await #expect(throws: DiscoveryError.unreachable(host: "gone.example")) {
            try await ActorDiscovery(transport: stub).discover("https://gone.example/")
        }
        await #expect(throws: DiscoveryError.unreachable(host: "gone.example")) {
            try await ActorDiscovery(transport: stub).discover("@me@gone.example")
        }
    }

    @Test func httpErrorIsNotUnreachable() async throws {
        let stub = StubTransport()
        let result = try await ActorDiscovery(transport: stub).discover("https://missing.example/post")
        #expect(result.actors.isEmpty)
        #expect(result.siteURL.absoluteString == "https://missing.example/")
    }

    @Test func invalidInputThrows() async {
        await #expect(throws: DiscoveryError.invalidInput) {
            try await ActorDiscovery(transport: StubTransport()).discover("not a url")
        }
    }
}

@Suite struct ParseInputTests {
    @Test(arguments: [
        ("@derek@derekhanson.blog", DiscoveryInput.handle(user: "derek", host: "derekhanson.blog")),
        ("crixu4491@Crixu.Blog", .handle(user: "crixu4491", host: "crixu.blog")),
        ("  @a.b_c@example.social\n", .handle(user: "a.b_c", host: "example.social")),
        ("https://crixu.blog/2026/12/07/rebuild-to-learn/", .url(URL(string: "https://crixu.blog/2026/12/07/rebuild-to-learn/")!)),
        ("http://localhost:8881/", .url(URL(string: "http://localhost:8881/")!)),
        ("crixu.blog", .url(URL(string: "https://crixu.blog")!)),
        ("crixu.blog/some/path", .url(URL(string: "https://crixu.blog/some/path")!)),
        ("example.com:8443/x", .url(URL(string: "https://example.com:8443/x")!)),
    ])
    func accepts(_ raw: String, _ expected: DiscoveryInput) {
        #expect(ActorDiscovery.parseInput(raw) == expected)
    }

    @Test(arguments: [
        "", "   ", "hello world", "https://crixu.blog/a b", "mailto:derek@derekhanson.blog", "ftp://crixu.blog/",
        "javascript:alert(1)", "file:///etc/hosts", "@derek", "@@derekhanson.blog", "a@b@c.com", "derek@", "@crixu.blog",
        "just-a-word", "user@host/path", "data:text/html,hi",
    ])
    func rejects(_ raw: String) {
        #expect(ActorDiscovery.parseInput(raw) == nil)
    }
}

@Suite struct ActorKindTests {
    func doc(_ id: String, _ types: [String], webfinger: String? = nil) -> ActorDocument {
        ActorDocument(id: URL(string: id)!, types: types, name: nil, preferredUsername: "x", webfinger: webfinger, iconURL: nil)
    }

    @Test func kinds() {
        #expect(DiscoveryRun.makeActor(doc("https://a.example/@x", ["Person"]), siteActor: false, subject: nil)?.kind == .author)
        #expect(DiscoveryRun.makeActor(doc("https://a.example/@x", ["Application"]), siteActor: false, subject: nil)?.kind == .blog)
        #expect(DiscoveryRun.makeActor(doc("https://a.example/@x", ["Group"]), siteActor: false, subject: nil)?.kind == .blog)
        #expect(DiscoveryRun.makeActor(doc("https://a.example/?author=0", ["Person"]), siteActor: false, subject: nil)?.kind == .blog)
        #expect(DiscoveryRun.makeActor(doc("https://a.example/wp-json/activitypub/1.0/actors/0", ["Person"]), siteActor: false, subject: nil)?.kind == .blog)
        #expect(DiscoveryRun.makeActor(doc("https://a.example/?author=10", ["Person"]), siteActor: true, subject: nil)?.kind == .blog)
    }

    @Test func handles() {
        #expect(DiscoveryRun.makeActor(doc("https://A.example/@x", ["Person"]), siteActor: false, subject: nil)?.handle == "x@a.example")
        #expect(DiscoveryRun.makeActor(doc("https://a.example/@x", ["Person"], webfinger: "@real@b.example"), siteActor: false, subject: nil)?.handle == "real@b.example")
        #expect(DiscoveryRun.makeActor(doc("https://a.example/@x", ["Person"]), siteActor: false, subject: "acct:sub@c.example")?.handle == "sub@c.example")
    }

    @Test func feedLinks() {
        let links = Parsing.feedItemLinks(Fixtures.crixuFeed, base: URL(string: "https://crixu.blog/feed/")!, limit: 2)
        #expect(links.map(\.absoluteString) == [Fixtures.crixuPost1URL, Fixtures.crixuPost2URL])
    }
}
