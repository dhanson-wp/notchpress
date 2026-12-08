import Foundation
import Testing
import NPCore
@testable import NPWordPress

@Suite struct ReaderTests {
    static let blog = URL(string: "https://example.blog/2026/12/a-post/?ref=x")!
    static let followPath = "/rest/v1.1/read/following/mine/new"
    static func emailPath(_ id: Int) -> String { "/rest/v1.2/read/site/\(id)/post_email_subscriptions/delete" }

    static func reader(_ stub: Stub) -> WPComReader { WPComReader(token: "tok-123", session: stub.session) }

    // MARK: Follow

    @Test func followRequestShape() async throws {
        let stub = Stub(routes: ["POST \(Self.followPath)": .json(#"{"subscribed":true}"#)])
        _ = try await Self.reader(stub).follow(url: Self.blog)
        let req = try #require(stub.requests.first)
        #expect(stub.requests.count == 1)
        #expect(req.method == "POST")
        #expect(req.url.absoluteString == "https://public-api.wordpress.com/rest/v1.1/read/following/mine/new")
        #expect(req.headers["Authorization"] == "Bearer tok-123")
        #expect(req.headers["Content-Type"]?.hasPrefix("application/json") == true)
        #expect(req.bodyJSON?["url"]?.stringValue == Self.blog.absoluteString)
        #expect(req.bodyJSON?["source"]?.stringValue == "notchpress")
    }

    @Test func followSucceeds() async throws {
        let stub = Stub(routes: ["POST \(Self.followPath)": .json(
            #"{"subscribed":true,"subscription":{"ID":"9","blog_ID":"1234","feed_ID":5678,"URL":"https://example.blog"}}"#)])
        let follow = try await Self.reader(stub).follow(url: Self.blog)
        #expect(follow == WPComReader.Follow(subscribed: true, blogID: 1234, feedID: 5678))
    }

    @Test func alreadyFollowedIsSuccess() async throws {
        let stub = Stub(routes: ["POST \(Self.followPath)": .json(
            #"{"subscribed":1,"info":"already_subscribed","subscription":{"blog_ID":42}}"#)])
        let follow = try await Self.reader(stub).follow(url: Self.blog)
        #expect(follow.subscribed)
        #expect(follow.blogID == 42)
    }

    @Test func notSubscribedThrows() async throws {
        let stub = Stub(routes: ["POST \(Self.followPath)": .json(#"{"subscribed":false,"info":"invalid_feed"}"#)])
        do {
            _ = try await Self.reader(stub).follow(url: Self.blog)
            Issue.record("expected an error")
        } catch let error as WordPressError {
            #expect(error.code == "follow_failed")
            let text = error.errorDescription ?? ""
            #expect(text.contains("couldn't follow that address"))
            #expect(text.contains("invalid_feed"))
            #expect(!text.contains("tok-123"))
        }
    }

    @Test func missingSubscribedThrows() async throws {
        let stub = Stub(routes: ["POST \(Self.followPath)": .json(#"{}"#)])
        await #expect(throws: WordPressError.self) { try await Self.reader(stub).follow(url: Self.blog) }
    }

    @Test func unauthorizedIsSignedOut() async throws {
        let stub = Stub(routes: ["POST \(Self.followPath)": .json(
            #"{"error":"authorization_required","message":"An active access token must be used."}"#, status: 401)])
        await #expect(throws: WordPressError.signedOut(message: "An active access token must be used.")) {
            try await Self.reader(stub).follow(url: Self.blog)
        }
    }

    static let idCases: [(String, Int?)] = [
        (#"{"blog_ID":1234}"#, 1234),
        (#"{"blog_ID":"1234"}"#, 1234),
        (#"{"blog_id":77}"#, 77),
        (#"{"blogId":"88"}"#, 88),
        (#"{"blog_ID":0}"#, nil),
        (#"{"blog_ID":"0","blog_id":5}"#, 5),
        (#"{"blog_ID":-3}"#, nil),
        (#"{"blog_ID":"abc"}"#, nil),
        (#"{"feed_ID":9}"#, nil),
        (#"{}"#, nil),
    ]

    @Test(arguments: idCases)
    func blogIDParsing(_ subscription: String, _ expected: Int?) async throws {
        let stub = Stub(routes: ["POST \(Self.followPath)": .json(#"{"subscribed":true,"subscription":\#(subscription)}"#)])
        #expect(try await Self.reader(stub).follow(url: Self.blog).blogID == expected)
    }

    @Test func noSubscriptionObject() async throws {
        let stub = Stub(routes: ["POST \(Self.followPath)": .json(#"{"subscribed":true}"#)])
        let follow = try await Self.reader(stub).follow(url: Self.blog)
        #expect(follow.blogID == nil)
        #expect(follow.feedID == nil)
    }

    // MARK: Emails

    @Test func emailDeleteRequestShape() async throws {
        let stub = Stub(routes: ["POST \(Self.emailPath(1234))": .json(#"{"subscribed":false}"#)])
        try await Self.reader(stub).turnOffPostEmails(blogID: 1234)
        let req = try #require(stub.requests.first)
        #expect(stub.requests.count == 1)
        #expect(req.method == "POST")
        #expect(req.url.absoluteString == "https://public-api.wordpress.com/rest/v1.2/read/site/1234/post_email_subscriptions/delete")
        #expect(req.headers["Authorization"] == "Bearer tok-123")
        #expect((req.body ?? Data()).isEmpty)
    }

    @Test func emailDeleteStillSubscribedThrows() async throws {
        let stub = Stub(routes: ["POST \(Self.emailPath(1234))": .json(#"{"subscribed":true}"#)])
        await #expect(throws: WordPressError.self) { try await Self.reader(stub).turnOffPostEmails(blogID: 1234) }
    }

    @Test func followWithEmailsOff() async throws {
        let stub = Stub(routes: [
            "POST \(Self.followPath)": .json(#"{"subscribed":true,"subscription":{"blog_ID":1234}}"#),
            "POST \(Self.emailPath(1234))": .json(#"{"subscribed":false}"#),
        ])
        let outcome = try await Self.reader(stub).follow(url: Self.blog, emails: false)
        #expect(outcome == WPComReader.Outcome(follow: .init(subscribed: true, blogID: 1234), emails: .off))
        #expect(stub.requests.count == 2)
    }

    @Test func emailsOffWithoutBlogIDIsUnchanged() async throws {
        let stub = Stub(routes: ["POST \(Self.followPath)": .json(#"{"subscribed":true,"subscription":{"feed_ID":5}}"#)])
        let outcome = try await Self.reader(stub).follow(url: Self.blog, emails: false)
        #expect(outcome.emails == .unchanged)
        #expect(outcome.follow.feedID == 5)
        #expect(stub.requests.count == 1)
    }

    static let failedDeletes: [StubResponse] = [
        .json(#"{"error":"unknown","message":"Server error"}"#, status: 500),
        .json(#"{"subscribed":true}"#),
        .fail(.notConnectedToInternet),
    ]

    @Test(arguments: failedDeletes.indices)
    func emailsOffWhenDeleteFailsIsUnchanged(_ index: Int) async throws {
        let stub = Stub(routes: [
            "POST \(Self.followPath)": .json(#"{"subscribed":true,"subscription":{"blog_ID":1234}}"#),
            "POST \(Self.emailPath(1234))": Self.failedDeletes[index],
        ])
        let outcome = try await Self.reader(stub).follow(url: Self.blog, emails: false)
        #expect(outcome.emails == .unchanged)
        #expect(outcome.follow.blogID == 1234)
        #expect(stub.requests.count == 2)
    }

    @Test func emailsOnLeavesAccountDefault() async throws {
        let stub = Stub(routes: ["POST \(Self.followPath)": .json(#"{"subscribed":true,"subscription":{"blog_ID":1234}}"#)])
        let outcome = try await Self.reader(stub).follow(url: Self.blog, emails: true)
        #expect(outcome.emails == .accountDefault)
        #expect(stub.requests.count == 1)
    }

    @Test func failedFollowThrowsEvenWithEmailsOff() async throws {
        let stub = Stub(routes: ["POST \(Self.followPath)": .json(#"{"subscribed":false}"#)])
        await #expect(throws: WordPressError.self) { try await Self.reader(stub).follow(url: Self.blog, emails: false) }
        #expect(stub.requests.count == 1)
    }

    @Test func descriptionHidesToken() {
        let reader = WPComReader(token: "secret-token")
        var dumped = ""
        dump(reader, to: &dumped)
        #expect(!"\(reader)".contains("secret"))
        #expect(!String(reflecting: reader).contains("secret"))
        #expect(!dumped.contains("secret"))
    }

    // MARK: Which account the Reader uses

    private static func wpcom(_ account: String?) -> Site {
        Site(name: "Dot com", url: URL(string: "https://dotcom.blog")!, kind: .wpcom, wpcomSiteID: 1, accountID: account)
    }

    @Test func selfHostedOnlyHasNoReaderAccount() {
        #expect(WPComReader.credentialKeys(active: Fixtures.selfHosted, sites: [Fixtures.selfHosted, Fixtures.restRoute]).isEmpty)
        #expect(WPComReader.credentialKeys(active: nil, sites: []).isEmpty)
    }

    @Test func selfHostedActiveSiteStillFindsAConnectedAccount() {
        let keys = WPComReader.credentialKeys(active: Fixtures.selfHosted, sites: [Fixtures.selfHosted, Fixtures.wpcom])
        #expect(keys == ["wpcom:acct"])
    }

    @Test func activeAccountComesFirstAndKeysAreNotRepeated() {
        let a = Self.wpcom("one"), b = Self.wpcom("two"), c = Self.wpcom("one")
        #expect(WPComReader.credentialKeys(active: b, sites: [a, b, c]) == ["wpcom:two", "wpcom:one"])
        #expect(WPComReader.credentialKeys(active: nil, sites: [a, b, c]) == ["wpcom:one", "wpcom:two"])
    }

    @Test func accountWithNoStoredIdUsesTheDefaultKey() {
        #expect(WPComReader.credentialKeys(active: nil, sites: [Self.wpcom(nil)]) == ["wpcom:default"])
    }

    @Test func signedInAccountIsEnoughWithoutAnySite() {
        let account = WPComAccountRecord(id: "42", displayName: "Derek")
        #expect(WPComReader.credentialKeys(active: Fixtures.selfHosted, sites: [Fixtures.selfHosted], accounts: [account]) == ["wpcom:42"])
        #expect(WPComReader.credentialKeys(active: nil, sites: [], accounts: [account]) == ["wpcom:42"])
    }

    @Test func sitesComeBeforeBareAccountsAndSharedKeysAreNotRepeated() {
        let site = Self.wpcom("42")
        let accounts = [WPComAccountRecord(id: "42", displayName: "Derek"), WPComAccountRecord(id: "7", displayName: "Other")]
        #expect(WPComReader.credentialKeys(active: nil, sites: [site], accounts: accounts) == ["wpcom:42", "wpcom:7"])
    }
}
