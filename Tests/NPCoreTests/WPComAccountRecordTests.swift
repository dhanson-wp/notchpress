import Foundation
import Testing
@testable import NPCore

@Suite struct WPComAccountRecordTests {
    @Test func keyMatchesTheOneSitesUse() {
        let account = WPComAccountRecord(id: "42", displayName: "Derek")
        let site = Site(name: "Blog", url: URL(string: "https://example.blog")!, kind: .wpcom, wpcomSiteID: 7, accountID: "42")
        #expect(account.credentialKey == "wpcom:42")
        #expect(account.credentialKey == site.credentialKey)
    }

    @Test func upsertAddsThenRefreshesWithoutDuplicates() {
        var list = WPComAccountRecord.upserting(.init(id: "1", displayName: "One"), into: [])
        list = WPComAccountRecord.upserting(.init(id: "2", displayName: "Two"), into: list)
        list = WPComAccountRecord.upserting(.init(id: "1", displayName: "Renamed"), into: list)
        #expect(list == [.init(id: "1", displayName: "Renamed"), .init(id: "2", displayName: "Two")])
    }

    @Test func roundTripsAndHoldsNoSecret() throws {
        let data = try JSONEncoder().encode([WPComAccountRecord(id: "42", displayName: "Derek")])
        let keys = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]]).first?.keys.sorted()
        #expect(keys == ["displayName", "id"])
        #expect(try JSONDecoder().decode([WPComAccountRecord].self, from: data) == [.init(id: "42", displayName: "Derek")])
    }

    @Test func readsRecordsSavedBeforeAvatars() throws {
        let old = Data(#"[{"id":"42","displayName":"Derek"}]"#.utf8)
        #expect(try JSONDecoder().decode([WPComAccountRecord].self, from: old) == [.init(id: "42", displayName: "Derek")])
        let withAvatar = WPComAccountRecord(id: "42", displayName: "Derek", avatarURL: URL(string: "https://gravatar.com/avatar/x"))
        let data = try JSONEncoder().encode(withAvatar)
        #expect(try JSONDecoder().decode(WPComAccountRecord.self, from: data) == withAvatar)
    }
}
