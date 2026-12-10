import Foundation
import NPCore
import Testing
@testable import NotchPress

/// Moving drafts to the trash, for drafts that only live on this Mac. Nothing here talks to a site.
@MainActor
@Suite struct TrashTests {
    private func makeStore() -> (AppStore, Persistence) {
        let suite = "NotchPressTests.trash.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("np-trash-\(UUID().uuidString)", isDirectory: true)
        let persistence = Persistence(root: root)
        return (AppStore(settings: AppSettings(defaults: defaults), persistence: persistence), persistence)
    }

    private func localDraft(_ text: String) -> Draft {
        var d = Draft(format: .status)
        d.body = text
        return d
    }

    @Test func titleFollowsWhereTheDraftLives() {
        let (store, _) = makeStore()
        #expect(store.trashTitle(for: Draft(format: .status)) == nil)
        #expect(store.trashTitle(for: localDraft("hi")) == "Delete draft")

        var onSite = localDraft("hi")
        onSite.remoteID = 12
        onSite.remoteStatus = "draft"
        onSite.sync = .synced
        #expect(store.trashTitle(for: onSite) == "Move to Trash")

        var live = onSite
        live.remoteStatus = "publish"
        #expect(store.trashTitle(for: live) == nil)
        live.sync = .modified
        #expect(store.trashTitle(for: live) == "Discard changes")
    }

    @Test func trashThenUndoPutsTheDraftBack() {
        let (store, persistence) = makeStore()
        let d = localDraft("keep me")
        store.store(d)
        store.trash(d)
        #expect(store.drafts.isEmpty)
        #expect(store.pendingTrash != nil)
        // Still on disk while Undo is offered.
        #expect(persistence.loadDrafts().contains { $0.id == d.id })

        store.undoTrash()
        #expect(store.pendingTrash == nil)
        #expect(store.drafts.map(\.id) == [d.id])
    }

    @Test func commitDeletesFromDisk() {
        let (store, persistence) = makeStore()
        let d = localDraft("bye")
        store.store(d)
        store.trash(d)
        store.commitPendingTrash()
        #expect(store.pendingTrash == nil)
        #expect(!persistence.loadDrafts().contains { $0.id == d.id })
        // A late autosave can't bring it back.
        store.store(d)
        #expect(store.drafts.isEmpty)
    }

    @Test func trashingTheComposerDraftClearsTheComposer() {
        let (store, _) = makeStore()
        store.draft.body = "in progress"
        let id = store.draft.id
        store.flushSave()
        store.trash(store.draft)
        #expect(store.draft.id != id)
        #expect(store.draft.isEmpty)

        store.undoTrash()
        #expect(store.draft.id == id)
        #expect(store.draft.body == "in progress")
    }
}
