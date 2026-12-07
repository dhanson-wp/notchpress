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

@Test func pickedFormatClosesAnEmptyDraftToCapture() throws {
    var d = Draft(format: .quote)
    #expect(d.formatIsOpen)
    d.formatPicked = true
    #expect(d.isEmpty)
    #expect(!d.formatIsOpen)
    // Drafts saved before the flag existed still load, with the format open.
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Draft())) as! [String: Any]
    json.removeValue(forKey: "formatPicked")
    let old = try JSONDecoder().decode(Draft.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(old.formatPicked == nil && old.formatIsOpen)
}

@Test func saveAsDraftIsOfferedOnlyBeforeThePostIsLive() {
    var d = Draft()
    #expect(!d.canSaveAsSiteDraft, "nothing to save yet")
    d.body = "hello"
    #expect(d.canSaveAsSiteDraft)

    d.intent = .draft
    #expect(!d.canSaveAsSiteDraft, "the send button already saves a draft")
    d.intent = .schedule(Date().addingTimeInterval(3600))
    #expect(d.canSaveAsSiteDraft)

    // Saved to the site as a draft: still offered, so the person can keep saving before publishing.
    d.remoteID = 42; d.remoteStatus = "draft"; d.sync = .synced
    #expect(!d.isLiveOnSite)
    #expect(d.canSaveAsSiteDraft)

    for status in ["publish", "future", "private"] {
        d.remoteStatus = status
        #expect(d.isLiveOnSite)
        #expect(!d.canSaveAsSiteDraft, "saving \(status) as a draft would take it down")
    }
}

@Test func olderDraftsWithoutAStatusAreTreatedAsLiveOnceSent() throws {
    var d = Draft(); d.body = "hi"; d.remoteID = 7; d.sync = .synced
    #expect(d.isLiveOnSite)
    d.intent = .draft
    #expect(!d.isLiveOnSite)

    // Drafts saved before remoteStatus existed still load.
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Draft())) as! [String: Any]
    json.removeValue(forKey: "remoteStatus")
    let old = try JSONDecoder().decode(Draft.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(old.remoteStatus == nil)
}
