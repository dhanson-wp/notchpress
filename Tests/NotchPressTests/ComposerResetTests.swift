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
        store.refreshRemoteStatus(from: [RemotePost(id: 7558, status: "publish")], site: site)
        #expect(store.draft.isLiveOnSite)
        #expect(store.drafts[0].remoteStatus == "publish")
    }
}
