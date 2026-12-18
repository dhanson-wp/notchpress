import Foundation
import NPCore
import Testing
@testable import NotchPress

/// The composer must never quietly keep a post that already went out, or the next thing typed updates it.
@MainActor
@Suite struct ComposerResetTests {
    private func makeStore() -> (AppStore, Site) {
        let suite = "NotchPressTests.reset.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NotchPressTests-\(UUID().uuidString)")
        let store = AppStore(settings: AppSettings(defaults: defaults), persistence: Persistence(root: root))
        var caps = SiteCapabilities()
        caps.postFormats = [.standard, .status, .link, .video]
        let site = Site(name: "Test", url: URL(string: "https://example.blog")!, kind: .selfHosted,
                        apiRoot: URL(string: "https://example.blog/wp-json/"), username: "me", capabilities: caps, capabilitiesUpdatedAt: Date())
        store.sites = [site]
        store.route = .composer
        store.settings.selectedSiteID = site.id
        store.settings.defaultFormat = .status
        return (store, site)
    }

    /// A published post as it sits in the composer after being opened from the site's post list.
    private func publishedPost(site: Site, opened: Date) -> Draft {
        var d = Draft(siteID: site.id, format: .video)
        d.body = "jesse.blog What a great redesign!"
        d.remoteID = 7558
        d.remoteLink = URL(string: "https://example.blog/7558-2/")
        d.remoteStatus = "publish"
        d.seoTitle = "A great redesign"
        d.seoDescription = "Go follow Jesse."
        d.sync = .synced
        d.origin = "site"
        d.createdAt = opened
        d.updatedAt = opened
        return d
    }

    @Test func publishedPostLeftOvernightOpensAsANewPost() {
        let (store, site) = makeStore()
        store.draft = publishedPost(site: site, opened: Date().addingTimeInterval(-12 * 3600))
        store.prepareComposerForOpen()
        #expect(store.draft.remoteID == nil)
        #expect(store.draft.isEmpty)
        #expect(store.draft.seoTitle.isEmpty && store.draft.seoDescription.isEmpty)
        #expect(store.draft.format == .status)
        #expect(store.draft.sync == .local)
    }

    @Test func postJustOpenedFromTheSiteStays() {
        let (store, site) = makeStore()
        let post = publishedPost(site: site, opened: Date().addingTimeInterval(-12 * 3600))
        store.open(post)
        store.prepareComposerForOpen()
        #expect(store.draft.id == post.id)
    }

    @Test func unsentEditsToAPublishedPostAreKept() {
        let (store, site) = makeStore()
        var post = publishedPost(site: site, opened: Date().addingTimeInterval(-12 * 3600))
        post.sync = .modified
        store.draft = post
        store.prepareComposerForOpen()
        #expect(store.draft.id == post.id)
    }

    @Test func siteDraftsAreKept() {
        let (store, site) = makeStore()
        var post = publishedPost(site: site, opened: Date().addingTimeInterval(-12 * 3600))
        post.remoteStatus = "draft"
        store.draft = post
        store.prepareComposerForOpen()
        #expect(store.draft.id == post.id)
    }

    @Test func postThatWentOutIsNeverReopened() {
        let (store, site) = makeStore()
        let post = publishedPost(site: site, opened: Date())
        store.draft = post
        store.finished.insert(post.id)
        store.prepareComposerForOpen()
        #expect(store.draft.id != post.id)
        #expect(store.draft.remoteID == nil)
    }

    @Test func publishingOnTheSiteIsNoticed() {
        let (store, site) = makeStore()
        var post = publishedPost(site: site, opened: Date())
        post.remoteStatus = "draft"
        store.drafts = [post]
        store.draft = post
        #expect(!store.draft.isLiveOnSite)
        store.noteSiteState([RemotePost(id: 7558, status: "publish")], gone: [], site: site, letGo: true)
        #expect(store.draft.isLiveOnSite)
        #expect(store.drafts[0].remoteStatus == "publish")
    }

    /// A draft started here, then finished and published in the block editor: the copy here is
    /// marked while it's in the composer, and the next open starts fresh and drops it.
    @Test func publishedElsewhereClearsOnNextOpen() {
        let (store, site) = makeStore()
        var post = publishedPost(site: site, opened: Date().addingTimeInterval(-3600))
        post.remoteStatus = "draft"
        post.sync = .modified
        store.drafts = [post]
        store.draft = post
        let published = RemotePost(id: 7558, status: "publish", modified: Date().addingTimeInterval(-60))
        store.noteSiteState([published], gone: [], site: site, letGo: true)
        #expect(store.draft.id == post.id)
        #expect(store.superseded[post.id] != nil)
        store.prepareComposerForOpen()
        #expect(store.draft.id != post.id)
        #expect(store.drafts.isEmpty)
    }

    /// Learning from the site that the post went live isn't an edit. If it were, the copy here would
    /// look newer than the site's and stay in the notch for good.
    @Test func siteStatusIsNotAnEdit() {
        let (_, site) = makeStore()
        var post = publishedPost(site: site, opened: Date())
        post.remoteStatus = "draft"
        let before = post.editSignature
        post.remoteStatus = "publish"
        post.remoteLink = URL(string: "https://example.blog/a-new-slug/")
        #expect(post.editSignature == before)
        post.body += " One more thing."
        #expect(post.editSignature != before)
    }

    /// Published in the block editor while the post sat in the composer: closing the notch clears it.
    @Test func publishedElsewhereClearsOnClose() {
        let (store, site) = makeStore()
        var post = publishedPost(site: site, opened: Date().addingTimeInterval(-3600))
        post.remoteStatus = "draft"
        store.drafts = [post]
        store.draft = post
        store.noteSiteState([RemotePost(id: 7558, status: "publish", modified: Date().addingTimeInterval(-60))], gone: [], site: site, letGo: true)
        #expect(store.draft.id == post.id)
        #expect(store.dropSupersededComposerPost())
        #expect(store.draft.id != post.id)
        #expect(store.draft.isEmpty)
        #expect(store.drafts.isEmpty)
    }

    /// Typing after the site's answer keeps the post, open or closed.
    @Test func editsAfterPublishingElsewhereAreKeptOnClose() {
        let (store, site) = makeStore()
        var post = publishedPost(site: site, opened: Date().addingTimeInterval(-3600))
        post.remoteStatus = "draft"
        store.drafts = [post]
        store.draft = post
        store.noteSiteState([RemotePost(id: 7558, status: "publish", modified: Date().addingTimeInterval(-60))], gone: [], site: site, letGo: true)
        store.draft.body += " More."
        store.touch()
        #expect(!store.dropSupersededComposerPost())
        #expect(store.draft.id == post.id)
    }

    /// The same, for a copy that isn't in the composer: it goes at once.
    @Test func publishedElsewhereLeavesTheList() {
        let (store, site) = makeStore()
        var post = publishedPost(site: site, opened: Date().addingTimeInterval(-3600))
        post.remoteStatus = "draft"
        post.sync = .modified
        store.drafts = [post]
        let published = RemotePost(id: 7558, status: "publish", modified: Date().addingTimeInterval(-60))
        store.noteSiteState([published], gone: [], site: site, letGo: true)
        #expect(store.drafts.isEmpty)
    }

    /// Edits typed here after the site's last change are kept, and the post is shown as published.
    @Test func newerEditsHereAreKept() {
        let (store, site) = makeStore()
        var post = publishedPost(site: site, opened: Date())
        post.remoteStatus = "draft"
        post.sync = .modified
        store.drafts = [post]
        let published = RemotePost(id: 7558, status: "publish", modified: Date().addingTimeInterval(-3600))
        store.noteSiteState([published], gone: [], site: site, letGo: true)
        #expect(store.drafts.count == 1)
        #expect(store.drafts[0].remoteStatus == "publish")
        #expect(store.drafts[0].siteStatusLabel == "Published")
    }

    /// A copy of a post the site no longer has goes, unless it holds edits.
    @Test func goneFromTheSite() {
        let (store, site) = makeStore()
        var untouched = publishedPost(site: site, opened: Date())
        untouched.remoteStatus = "draft"
        var edited = untouched
        edited.id = UUID()
        edited.remoteID = 9000
        edited.sync = .modified
        store.drafts = [untouched, edited]
        store.noteSiteState([], gone: [7558, 9000], site: site, letGo: true)
        #expect(store.drafts.map(\.id) == [edited.id])
    }
}
