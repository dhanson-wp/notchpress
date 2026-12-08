import Foundation
import Testing
@testable import NotchPress

@MainActor
@Suite struct FollowModelEmailsTests {
    /// A fresh, empty defaults domain for each test.
    private func freshDefaults() -> UserDefaults {
        let suite = "NotchPressTests.follow.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func emailsStartOn() {
        #expect(FollowModel(defaults: freshDefaults()).emails)
    }

    @Test func choiceIsRemembered() {
        let defaults = freshDefaults()
        FollowModel(defaults: defaults).emails = false
        #expect(FollowModel(defaults: defaults).emails == false)
        FollowModel(defaults: defaults).emails = true
        #expect(FollowModel(defaults: defaults).emails)
    }

    @Test func resetKeepsChoice() {
        let model = FollowModel(defaults: freshDefaults())
        model.emails = false
        model.reset()
        #expect(model.emails == false)
    }
}
