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
