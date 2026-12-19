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
        #expect(store.trashTitle(for: live) == "Delete…")
        live.sync = .modified
        #expect(store.trashTitle(for: live) == "Delete…")

        #expect(store.trashTitle(for: RemotePost(id: 1, status: "publish")) == "Delete…")
        #expect(store.trashTitle(for: RemotePost(id: 1, status: "future")) == "Delete…")
        #expect(store.trashTitle(for: RemotePost(id: 1, status: "draft")) == "Move to Trash")
        #expect(store.trashTitle(for: RemotePost(id: 1, status: "trash")) == nil)
    }

    // MARK: Posts on a site

    private func storeWithSite(answer: @escaping ([Int]) throws -> [RemotePost]) -> (AppStore, Site) {
        let (store, _) = makeStore()
        let site = Site(name: "Test", url: URL(string: "https://example.blog")!, kind: .selfHosted,
                        apiRoot: URL(string: "https://example.blog/wp-json/"), username: "me",
                        capabilities: SiteCapabilities(), capabilitiesUpdatedAt: Date())
        store.sites = [site]
        store.settings.selectedSiteID = site.id
        store.lookUpPosts = { _, ids in try answer(ids) }
        return (store, site)
    }

    private func settle(_ store: AppStore) async {
        for _ in 0..<100 where store.trashChecking != nil { try? await Task.sleep(for: .milliseconds(10)) }
        try? await Task.sleep(for: .milliseconds(10))
    }

    /// The case that lost a live post: a draft saved here, then published from the block editor.
    /// NotchPress still thinks it's a draft, but the site is asked, and nothing is deleted without a yes.
    @Test func publishedElsewhereAsksFirst() async {
        let (store, site) = storeWithSite { _ in [RemotePost(id: 7606, link: URL(string: "https://example.blog/backlinks/"), status: "publish", title: "Backlinks")] }
        var d = localDraft("Backlinks in WordPress Core")
        d.siteID = site.id
        d.remoteID = 7606
        d.remoteStatus = "draft"
        d.sync = .modified
        store.store(d)
        store.open(d)

        store.trash(store.draft)
        await settle(store)
        #expect(store.trashConfirmation != nil)
        #expect(store.pendingTrash == nil)
        #expect(store.draft.id == d.id)
        // What the site said is remembered.
        #expect(store.draft.remoteStatus == "publish")

        store.confirmTrashKeepingPost()
        #expect(store.trashConfirmation == nil)
        #expect(store.pendingTrash?.siteAction == .leaveOnSite)
        #expect(store.pendingTrash?.label == "Removed from NotchPress")
        #expect(store.draft.id != d.id)
    }

    @Test func confirmingTrashesTheLivePost() async {
        let (store, site) = storeWithSite { _ in [RemotePost(id: 50, status: "publish")] }
        var d = localDraft("live")
        d.siteID = site.id
        d.remoteID = 50
        d.remoteStatus = "publish"
        d.sync = .synced
        store.store(d)
        store.trash(d)
        await settle(store)
        store.confirmTrashLivePost()
        #expect(store.pendingTrash?.siteAction == .trashLive)
        #expect(store.pendingTrash?.label == "Post moved to the trash")
    }

    @Test func cancelKeepsEverything() async {
        let (store, site) = storeWithSite { _ in [RemotePost(id: 50, status: "future")] }
        var d = localDraft("scheduled")
        d.siteID = site.id
        d.remoteID = 50
        store.store(d)
        store.trash(d)
        await settle(store)
        #expect(store.trashConfirmation?.headline == "Scheduled on example.blog")
        store.cancelTrashConfirmation()
        #expect(store.trashConfirmation == nil)
        #expect(store.drafts.map(\.id) == [d.id])
    }

    @Test func aDraftOnTheSiteGoesWithUndo() async {
        let (store, site) = storeWithSite { _ in [RemotePost(id: 60, status: "draft")] }
        var d = localDraft("still a draft")
        d.siteID = site.id
        d.remoteID = 60
        d.remoteStatus = "draft"
        store.store(d)
        store.trash(d)
        await settle(store)
        #expect(store.trashConfirmation == nil)
        #expect(store.pendingTrash?.siteAction == .trashIfStillDraft)
        #expect(store.drafts.isEmpty)
    }

    @Test func whenTheSiteCantBeReachedNothingIsDeleted() async {
        struct Offline: Error {}
        let (store, site) = storeWithSite { _ in throw Offline() }
        var d = localDraft("keep")
        d.siteID = site.id
        d.remoteID = 70
        d.remoteStatus = "draft"
        store.store(d)
        store.trash(d)
        await settle(store)
        #expect(store.pendingTrash == nil)
        #expect(store.trashConfirmation == nil)
        #expect(store.drafts.map(\.id) == [d.id])
        #expect(store.notice?.isError == true)
    }

    @Test func aRecentPostThatsLiveAsksFirst() async {
        let (store, _) = storeWithSite { _ in [RemotePost(id: 80, status: "publish")] }
        let post = RemotePost(id: 80, status: "publish")
        store.recentPosts = [post]
        store.trash(post)
        await settle(store)
        #expect(store.trashConfirmation?.hasLocalCopy == false)
        #expect(store.recentPosts.count == 1)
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

    // MARK: Cancel on a published post

    private func openedLivePost(_ store: AppStore) -> Draft {
        var d = localDraft("Already out in the world")
        d.remoteID = 7558
        d.remoteStatus = "publish"
        d.sync = .synced
        d.origin = "site"
        store.open(d)
        return d
    }

    /// Opening a published post from the list and cancelling leaves nothing behind: the composer is fresh,
    /// no copy is kept, and nothing is offered to undo because nothing was typed.
    @Test func cancelUntouchedLivePostClearsIt() {
        let (store, persistence) = makeStore()
        let d = openedLivePost(store)
        store.cancelLivePostEdit()
        #expect(store.draft.id != d.id)
        #expect(store.draft.isEmpty)
        #expect(store.draft.remoteID == nil)
        #expect(store.pendingTrash == nil)
        #expect(!store.drafts.contains { $0.id == d.id })
        #expect(!persistence.loadDrafts().contains { $0.id == d.id })
    }

    /// Edits typed into a published post are discarded with Undo, and the post on the site is left alone.
    @Test func cancelEditedLivePostOffersUndo() {
        let (store, persistence) = makeStore()
        let d = openedLivePost(store)
        store.draft.body = "Already out in the world, with a typo fixed"
        store.touch()
        store.cancelLivePostEdit()
        #expect(store.draft.id != d.id)
        #expect(store.draft.isEmpty)
        #expect(store.pendingTrash?.siteAction == .leaveOnSite)
        #expect(store.pendingTrash?.label == "Changes discarded")

        store.undoTrash()
        #expect(store.draft.id == d.id)
        #expect(store.draft.body == "Already out in the world, with a typo fixed")

        store.cancelLivePostEdit()
        store.commitPendingTrash()
        #expect(!persistence.loadDrafts().contains { $0.id == d.id })
        store.store(d)
        #expect(!store.drafts.contains { $0.id == d.id })
    }

    /// A post that only exists here has nothing to cancel back to.
    @Test func cancelDoesNothingForAPostThatIsNotLive() {
        let (store, _) = makeStore()
        store.draft.body = "just mine"
        let id = store.draft.id
        store.cancelLivePostEdit()
        #expect(store.draft.id == id)
        #expect(store.pendingTrash == nil)
    }
}
