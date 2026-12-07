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
        #expect(outcome == .handedOff(URL(string: "https://derekhanson.blog/wp-json/activitypub/1.0/interactions?uri=\(encodedCrixu)&intent=follow")!))
        #expect(stub.requests.count == 1)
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
