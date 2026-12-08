import Foundation
import NPCore
import Testing
@testable import NPFediverse

@Suite struct BrowserHandoffFollowerTests {
    let derekFollow = "https://derekhanson.blog/wp-json/activitypub/1.0/interactions?uri={object}&intent=follow"
    let crixuActorURL = URL(string: "https://crixu.blog/?author=118291525")!
    let encodedCrixu = "https%3A%2F%2Fcrixu.blog%2F%3Fauthor%3D118291525"

    func site(_ kind: SiteKind, jetpack: Bool = false) -> Site {
        var caps = SiteCapabilities()
        caps.hasJetpack = jetpack
        caps.hasActivityPub = true
        return Site(name: "Derek Hanson", url: URL(string: "https://derekhanson.blog")!, kind: kind, capabilities: caps)
    }

    func derekStub() -> StubTransport {
        let stub = StubTransport()
        stub.on("https://derekhanson.blog/.well-known/webfinger?resource=https://derekhanson.blog/",
                .json(Fixtures.derekWebFinger, type: "application/jrd+json; charset=UTF-8"))
        return stub
    }

    // MARK: Template parsing

    @Test func templateFromRecordedWebFinger() {
        #expect(BrowserHandoffFollower.followTemplate(inWebFinger: Data(Fixtures.derekWebFinger.utf8)) == derekFollow)
    }

    @Test func templateWithEscapedAmpersand() {
        let json = #"{"links":[{"rel":"https://w3id.org/fep/3b86/Follow","template":"https://a.example/i?uri={object}&amp;intent=follow"}]}"#
        #expect(BrowserHandoffFollower.followTemplate(inWebFinger: Data(json.utf8)) == "https://a.example/i?uri={object}&intent=follow")
    }

    @Test func templateMissingOrUnsafe() {
        let none = #"{"links":[{"rel":"self","type":"application/activity+json","href":"https://a.example/@a"}]}"#
        let js = #"{"links":[{"rel":"https://w3id.org/fep/3b86/Follow","template":"javascript:follow({object})"}]}"#
        #expect(BrowserHandoffFollower.followTemplate(inWebFinger: Data(none.utf8)) == nil)
        #expect(BrowserHandoffFollower.followTemplate(inWebFinger: Data(js.utf8)) == nil)
        #expect(BrowserHandoffFollower.followTemplate(inWebFinger: Data("not json".utf8)) == nil)
    }

    // MARK: Filling

    @Test func fillObject() {
        let url = BrowserHandoffFollower.fill(template: derekFollow, actor: crixuActorURL)
        #expect(url?.absoluteString == "https://derekhanson.blog/wp-json/activitypub/1.0/interactions?uri=\(encodedCrixu)&intent=follow")
    }

    @Test func fillURI() {
        let url = BrowserHandoffFollower.fill(template: "https://social.example/authorize_interaction?uri={uri}", actor: crixuActorURL)
        #expect(url?.absoluteString == "https://social.example/authorize_interaction?uri=\(encodedCrixu)")
    }

    @Test func fillEncodesReservedCharacters() {
        let actor = URL(string: "https://a.example/u?x=1&y=2#frag")!
        let url = BrowserHandoffFollower.fill(template: "https://b.example/f?uri={object}", actor: actor)
        #expect(url?.absoluteString == "https://b.example/f?uri=https%3A%2F%2Fa.example%2Fu%3Fx%3D1%26y%3D2%23frag")
    }

    @Test func fillRefusesBadInput() {
        #expect(BrowserHandoffFollower.fill(template: "https://b.example/f", actor: crixuActorURL) == nil)
        #expect(BrowserHandoffFollower.fill(template: "https://b.example/f?uri={object}", actor: URL(string: "mailto:a@b.example")!) == nil)
    }

    // MARK: Availability and follow

    @Test func hints() async {
        let follower = BrowserHandoffFollower(transport: derekStub())
        #expect(await follower.availability(for: site(.wpcom)) == .available(hint: nil))
        #expect(await follower.availability(for: site(.selfHosted, jetpack: true)) == .available(hint: nil))
        #expect(await follower.availability(for: site(.selfHosted)) == .available(hint: "Needs Following turned on in Settings, ActivityPub, Advanced."))
    }

    @Test func unavailableWithoutTemplate() async {
        let follower = BrowserHandoffFollower(transport: StubTransport())
        #expect(await follower.availability(for: site(.wpcom)) == .unavailable)
        let failing = BrowserHandoffFollower(transport: StubTransport { _, _ in .fail() })
        #expect(await failing.availability(for: site(.selfHosted)) == .unavailable)
    }

    @Test func followHandsOff() async throws {
        let stub = derekStub()
        let actor = FediverseActor(url: crixuActorURL, handle: "crixu4491@crixu.blog", kind: .author)
        let outcome = try await BrowserHandoffFollower(transport: stub).follow(actor, from: site(.wpcom))
        // derekhanson.blog's own actor is the blog (?author=0), so the blog's Following screen opens
        // directly. The plugin's interactions route would pick a Users screen that isn't there.
        #expect(outcome == .handedOff(URL(string: "https://derekhanson.blog/wp-admin/options-general.php?page=activitypub&tab=following&resource=\(encodedCrixu)")!))
        #expect(stub.requests.count == 1)
    }

    /// Made up: a site where a person, not the blog, answers for the home address.
    static let userOnlyWebFinger = """
    {"subject":"acct:sam@example.org","links":[
      {"rel":"self","type":"application/activity+json","href":"https://example.org/?author=5"},
      {"rel":"https://w3id.org/fep/3b86/Follow","template":"https://example.org/wp-json/activitypub/1.0/interactions?uri={object}&intent=follow"}]}
    """

    @Test func userOnlySiteStillUsesTheTemplate() async throws {
        let stub = StubTransport()
        stub.on("https://example.org/.well-known/webfinger?resource=https://example.org/", .json(Self.userOnlyWebFinger, type: "application/jrd+json"))
        let home = Site(name: "Sam", url: URL(string: "https://example.org")!, kind: .selfHosted)
        let actor = FediverseActor(url: crixuActorURL, handle: "crixu4491@crixu.blog", kind: .author)
        let outcome = try await BrowserHandoffFollower(transport: stub).follow(actor, from: home)
        #expect(outcome == .handedOff(URL(string: "https://example.org/wp-json/activitypub/1.0/interactions?uri=\(encodedCrixu)&intent=follow")!))
    }

    @Test func blogActorIds() {
        #expect(BrowserHandoffFollower.isBlogActor(URL(string: "https://derekhanson.blog/?author=0")!))
        #expect(BrowserHandoffFollower.isBlogActor(URL(string: "https://example.org/wp-json/activitypub/1.0/actors/0")!))
        #expect(!BrowserHandoffFollower.isBlogActor(URL(string: "https://crixu.blog/?author=118291525")!))
        #expect(!BrowserHandoffFollower.isBlogActor(URL(string: "https://example.org/author/sam/")!))
        #expect(!BrowserHandoffFollower.isBlogActor(URL(string: "https://example.org/wp-json/activitypub/1.0/actors/10")!))
    }

    @Test func blogFollowingURLCarriesTheActorEncoded() {
        let site = URL(string: "https://derekhanson.blog")!
        let actor = URL(string: "https://openchannels.fm/author/dothewoo/")!
        let url = BrowserHandoffFollower.blogFollowingURL(template: derekFollow, site: site, actor: actor)
        #expect(url?.absoluteString == "https://derekhanson.blog/wp-admin/options-general.php?page=activitypub&tab=following&resource=https%3A%2F%2Fopenchannels.fm%2Fauthor%2Fdothewoo%2F")
        // The resource is exactly the actor handed in, decoded back.
        let resource = URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "resource" }?.value
        #expect(resource == actor.absoluteString)
    }

    @Test func blogFollowingURLFindsWpAdminBesideTheRestRoot() {
        let actor = crixuActorURL
        let sub = BrowserHandoffFollower.blogFollowingURL(template: "https://example.org/blog/wp-json/activitypub/1.0/interactions?uri={object}&intent=follow",
                                                          site: URL(string: "https://example.org/blog/")!, actor: actor)
        #expect(sub?.absoluteString.hasPrefix("https://example.org/blog/wp-admin/options-general.php?page=activitypub&tab=following&resource=") == true)
        let plain = BrowserHandoffFollower.blogFollowingURL(template: "https://plain.example/index.php?rest_route=/activitypub/1.0/interactions&uri={object}&intent=follow",
                                                            site: URL(string: "https://plain.example")!, actor: actor)
        #expect(plain?.absoluteString.hasPrefix("https://plain.example/wp-admin/options-general.php?") == true)
        let odd = BrowserHandoffFollower.blogFollowingURL(template: "https://other.example/follow?acct={object}", site: URL(string: "https://home.example/")!, actor: actor)
        #expect(odd?.absoluteString.hasPrefix("https://home.example/wp-admin/options-general.php?") == true)
        #expect(BrowserHandoffFollower.blogFollowingURL(template: derekFollow, site: URL(string: "https://derekhanson.blog")!, actor: URL(string: "javascript:alert(1)")!) == nil)
    }

    @Test func fallsBackToAcctWebFinger() async throws {
        let stub = StubTransport()
        stub.on("https://derekhanson.blog/.well-known/webfinger?resource=acct:derekhanson.blog@derekhanson.blog",
                .json(Fixtures.derekWebFinger, type: "application/jrd+json"))
        let template = await BrowserHandoffFollower(transport: stub).template(for: URL(string: "https://derekhanson.blog/some/page")!)
        #expect(template == derekFollow)
        #expect(stub.requests.map(\.url) == [
            "https://derekhanson.blog/.well-known/webfinger?resource=https://derekhanson.blog/",
            "https://derekhanson.blog/.well-known/webfinger?resource=acct:derekhanson.blog@derekhanson.blog",
        ])
    }

    @Test func followThrowsWithoutTemplate() async {
        let actor = FediverseActor(url: crixuActorURL, handle: "crixu4491@crixu.blog", kind: .author)
        await #expect(throws: FollowError.notAvailable) {
            try await BrowserHandoffFollower(transport: StubTransport()).follow(actor, from: site(.selfHosted))
        }
        #expect(FollowError.notAvailable.errorDescription?.isEmpty == false)
    }
}
