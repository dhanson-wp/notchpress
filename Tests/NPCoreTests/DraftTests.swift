import Foundation
import Testing
@testable import NPCore

@Test func emptyDraftIsEmpty() {
    #expect(Draft().isEmpty)
    var d = Draft(); d.body = "  hello "
    #expect(!d.isEmpty)
    #expect(d.displayTitle == "hello")
}

@Test func draftRoundTripsThroughJSON() throws {
    var d = Draft(format: .link)
    d.linkURL = URL(string: "https://example.com/a")
    d.intent = .schedule(Date(timeIntervalSince1970: 1_800_000_000))
    d.meta["custom"] = .object(["a": 1, "b": .array(["x", true, nil])])
    let data = try JSONEncoder().encode(d)
    #expect(try JSONDecoder().decode(Draft.self, from: data) == d)
}

@Test func intentMapsToWordPressStatus() {
    #expect(PublishIntent.schedule(.now).wpStatus == "future")
    #expect(PublishIntent.privatePost.wpStatus == "private")
}

@Test func credentialsNeverPrintTheirSecret() {
    let token = SiteCredential.bearer(token: "s3cret-token")
    let password = SiteCredential.applicationPassword(username: "derek", password: "abcd efgh")
    var dumped = ""
    dump(password, to: &dumped)
    for text in ["\(token)", String(reflecting: token), "\(password)", String(reflecting: password), dumped] {
        #expect(!text.contains("s3cret") && !text.contains("abcd"))
    }
}
