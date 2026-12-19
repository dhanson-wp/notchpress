import AppKit
import NPCore
import SwiftUI

/// `--snapshot <folder>` draws the notch in a few states to PNG files, without showing anything
/// on screen. Used for the README images, so they never include a real desktop.
enum Snapshot {
    static var folder: URL? {
        guard let i = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > i + 1 else { return nil }
        return URL(fileURLWithPath: CommandLine.arguments[i + 1], isDirectory: true)
    }
    static var isActive: Bool { folder != nil }

    private struct Scene {
        var name: String
        var format: PostFormat
        var options = false
        var height: CGFloat
        var message: PeekMessage?
        /// Fills the post with many paragraphs, to check that a long post still fits.
        var long = false
        /// Shows the drop zone, as while a drag is near the notch, with this target under the pointer.
        var dropTarget: NotchModel.DropTarget?
        /// Shows the Follow card in this made-up state.
        var follow: FollowModel.Demo?
        /// Shows the drop zone as it looks while a web link from this host is dragged.
        var linkHost: String?
        /// Marks a link as waiting on the clipboard, which tints the Follow button.
        var followHint = false
        /// Shows the notch as it swells when the pointer arrives, before it opens.
        var hoverPeek = false
        /// Anything else the scene needs, run after the demo store is made.
        var configure: ((AppStore) -> Void)?
        /// Puts a post that's already published in the composer, as when it's opened from the recent posts list.
        var livePost = false
        /// Text for the post.
        var body: String?
        /// Selects this text in the post, to show the Link button.
        var select: String?
        /// Opens the link field for the selection with this address typed in.
        var linkURL: String?
    }

    /// The Drafts list with a couple of drafts on this Mac and a few posts on the site.
    private static func fillDrafts(_ store: AppStore, hoverFirst: Bool = false, trashed: Bool = false) {
        let siteID = store.sites.first?.id
        var first = Draft(siteID: siteID, format: .status)
        first.body = "Sometimes you want to delete a post. This is one of them."
        first.updatedAt = Date().addingTimeInterval(-20)
        var second = Draft(siteID: siteID, format: .link)
        second.linkURL = URL(string: "https://wordpress.org/news/")
        second.body = "Worth reading if you build block themes."
        second.updatedAt = Date().addingTimeInterval(-660)
        store.drafts = trashed ? [second] : [first, second]
        store.recentPosts = demoRecentPosts()
        if hoverFirst { store.snapshotHoverID = first.id }
        if trashed { store.pendingTrash = PendingTrash(item: .draft(first)) }
        store.route = .drafts
    }

    /// Posts on the demo site. None has a title, like most status and image posts, so the list shows how each starts.
    static func demoRecentPosts() -> [RemotePost] {
        [
            RemotePost(id: 41, link: URL(string: "https://fieldnotes.blog/?p=41"), status: "draft", format: .status,
                       snippet: "Trying out the new notch app for quick posts. So far so good.", date: Date().addingTimeInterval(-25)),
            RemotePost(id: 40, link: URL(string: "https://fieldnotes.blog/40-2/"), status: "publish", format: .status,
                       snippet: "Using the WordPress contributor toolkit for the first time. It's amazing!", date: Date().addingTimeInterval(-600)),
            RemotePost(id: 39, link: URL(string: "https://fieldnotes.blog/39-2/"), status: "publish", format: .video,
                       snippet: "jesse.blog What a great redesign! If you don't follow Jesse, you should.", date: Date().addingTimeInterval(-16 * 3600)),
            RemotePost(id: 38, link: URL(string: "https://fieldnotes.blog/38-2/"), status: "publish", format: .image,
                       snippet: "NotchPress landing page. Two things converging on this one.", date: Date().addingTimeInterval(-19 * 3600)),
        ]
    }

    /// The Drafts list with one draft of each kind: only on this Mac, a draft on the site, and a
    /// copy of a post that's live, so the status line and the View button show side by side.
    private static func fillStatuses(_ store: AppStore, hoverRecent: Bool = false) {
        let siteID = store.sites.first?.id
        var local = Draft(siteID: siteID, format: .status)
        local.body = "Half a thought about block themes, not ready yet."
        local.updatedAt = Date().addingTimeInterval(-120)
        var onSite = Draft(siteID: siteID, format: .standard)
        onSite.title = "Backlinks in WordPress Core"
        onSite.remoteID = 7606
        onSite.remoteStatus = "draft"
        onSite.sync = .modified
        onSite.updatedAt = Date().addingTimeInterval(-3600)
        var live = Draft(siteID: siteID, format: .link)
        live.linkURL = URL(string: "https://shaunandrews.com/2026/12/let-the-icon-do-the-work/")
        live.body = "Oh, I love this! Icons are one of the best modes of communication."
        live.remoteID = 7598
        live.remoteStatus = "publish"
        live.remoteLink = URL(string: "https://fieldnotes.blog/7598-2/")
        live.sync = .modified
        live.updatedAt = Date().addingTimeInterval(-300)
        store.drafts = [local, live, onSite]
        store.recentPosts = demoRecentPosts()
        if hoverRecent { store.snapshotHoverRemoteID = 40 }
        store.route = .drafts
    }

    /// A draft saved to the site from here, then published in the block editor, about to be deleted.
    private static func confirmLive(_ store: AppStore) {
        store.draft.title = ""
        store.draft.body = "Last week I wrote about three updates I made to my blog, and one of them was backlinks."
        store.draft.remoteID = 7606
        store.draft.remoteStatus = "publish"
        store.draft.remoteLink = URL(string: "https://fieldnotes.blog/backlinks-in-wordpress-core/")
        store.draft.sync = .modified
        let post = RemotePost(id: 7606, link: store.draft.remoteLink, status: "publish", format: .standard, title: "Backlinks in WordPress Core")
        store.trashConfirmation = TrashConfirmation(target: .draft(store.draft), post: post, host: "fieldnotes.blog")
    }

    private static var windows: [NSWindow] = []

    static func run() {
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let scenes = [
            Scene(name: "status", format: .status, height: 300),
            Scene(name: "editing-published", format: .status, height: 360, livePost: true),
            Scene(name: "cancel-published-undo", format: .status, height: 300, configure: { store in
                var gone = Draft(siteID: store.draft.siteID, format: .status)
                gone.body = "Edits to a published post"
                gone.remoteID = 7558
                gone.remoteStatus = "publish"
                gone.sync = .modified
                store.draft = Draft(siteID: gone.siteID, format: .status)
                store.pendingTrash = PendingTrash(item: .draft(gone), siteAction: .leaveOnSite, wasInComposer: true, discardedEdits: true)
            }),
            Scene(name: "link", format: .link, height: 400),
            Scene(name: "quote", format: .quote, height: 330),
            Scene(name: "publish-options", format: .status, options: true, height: 600),
            Scene(name: "long-post", format: .standard, options: true, height: 720, long: true),
            Scene(name: "drop-zone", format: .video, height: 190, dropTarget: .format(.quote)),
            Scene(name: "published", format: .status, height: 96,
                  message: PeekMessage(symbol: "checkmark.circle.fill", text: "Published", tone: .success, detail: "fieldnotes.blog")),
            Scene(name: "follow-ready", format: .status, height: 300, follow: .ready),
            Scene(name: "follow-menu", format: .status, height: 400, follow: .menu),
            Scene(name: "follow-done", format: .status, height: 300, follow: .done),
            Scene(name: "follow-one-row-failed", format: .status, height: 300, follow: .failed),
            Scene(name: "follow-no-actor", format: .status, height: 300, follow: .noActor),
            Scene(name: "follow-no-reader", format: .status, height: 300, follow: .noReader),
            Scene(name: "follow-no-keys", format: .status, height: 300, follow: .noKeys),
            Scene(name: "follow-not-answering", format: .status, height: 400, follow: .notAnswering),
            Scene(name: "follow-empty", format: .status, height: 240, follow: .empty),
            Scene(name: "follow-finding", format: .status, height: 300, follow: .finding),
            Scene(name: "follow-drop-zone", format: .status, height: 190, dropTarget: .follow, linkHost: "crixu.blog"),
            Scene(name: "follow-button", format: .status, height: 300, followHint: true),
            Scene(name: "follow-hover-peek", format: .status, height: 96, followHint: true, hoverPeek: true),
            Scene(name: "composer-trash", format: .status, height: 300),
            Scene(name: "composer-trash-undo", format: .status, height: 300, configure: { store in
                let gone = store.draft
                store.draft = Draft(siteID: gone.siteID, format: .status)
                store.pendingTrash = PendingTrash(item: .draft(gone), wasInComposer: true)
            }),
            Scene(name: "drafts-trash-hover", format: .status, height: 420, configure: { fillDrafts($0, hoverFirst: true) }),
            Scene(name: "drafts-trash-undo", format: .status, height: 420, configure: { fillDrafts($0, trashed: true) }),
            Scene(name: "drafts-status", format: .status, height: 520, configure: { fillStatuses($0) }),
            Scene(name: "drafts-status-hover", format: .status, height: 520, configure: { fillStatuses($0, hoverRecent: true) }),
            Scene(name: "composer-confirm-live", format: .status, height: 400, configure: { confirmLive($0) }),
            Scene(name: "drafts-confirm-live", format: .status, height: 560, configure: { store in
                fillStatuses(store)
                let post = demoRecentPosts()[1]
                store.trashConfirmation = TrashConfirmation(target: .remote(post, siteID: store.sites[0].id), post: post, host: "fieldnotes.blog")
            }),
            Scene(name: "links-in-post", format: .status, height: 300,
                  body: "Spent the morning with [the new notch app](https://notchpress.space.fast) and wrote up [my first impressions](https://derekhanson.blog/notes)."),
            Scene(name: "link-button", format: .status, height: 300,
                  body: "Spent the morning with the new notch app and wrote up my first impressions.", select: "the new notch app"),
            Scene(name: "link-field", format: .status, height: 340,
                  body: "Spent the morning with the new notch app and wrote up my first impressions.", select: "the new notch app", linkURL: "https://notchpress.space.fast"),
        ]
        var remaining = scenes.count
        for scene in scenes {
            let store = AppDelegate.demoStore(format: scene.format, options: scene.options)
            store.services = Services(settings: store.settings, credentials: DebugHarness.memoryStore())
            let controller = NotchController()
            store.notch = controller
            let model = controller.model
            model.geometry.notchSize = CGSize(width: 190, height: 34)
            model.maxContentHeight = scene.height - 34 - 48
            if scene.long {
                store.draft.body = (1...14).map { "Paragraph \($0). A long post keeps going, and the notch has to keep its bottom row in reach while the writing scrolls." }.joined(separator: "\n\n")
                if var site = store.sites.first {
                    site.capabilities.metaFields = [MetaField(key: "_jetpack_hide_featured_image", kind: .boolean), MetaField(key: "activitypub_status", kind: .string),
                                                    MetaField(key: "webmentions_disabled", kind: .boolean), MetaField(key: "subtitle", kind: .string), MetaField(key: "reading_time", kind: .integer)]
                    store.sites = [site]
                }
            }
            scene.configure?(store)
            if scene.livePost {
                store.draft.remoteID = 7558
                store.draft.remoteLink = URL(string: "https://fieldnotes.blog/7558-2/")
                store.draft.remoteStatus = "publish"
                store.draft.sync = .synced
                store.draft.origin = "site"
            }
            if let body = scene.body { store.draft.body = body }
            if let demo = scene.follow { store.follow.load(demo); store.route = .follow }
            if scene.followHint { store.follow.hintURL = URL(string: "https://crixu.blog/") }
            let linkHost = scene.linkHost
            if let target = scene.dropTarget {
                model.dragInFlight = true; model.isDropTargeted = true; model.dropTarget = target; model.phase = .peek
            } else if scene.hoverPeek { model.phase = .peek } else if let message = scene.message { model.peekMessage = message; model.phase = .peek } else { model.phase = .expanded }
            let size = CGSize(width: 900, height: scene.height)
            let view = ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.24, green: 0.30, blue: 0.52), Color(red: 0.55, green: 0.42, blue: 0.62), Color(red: 0.93, green: 0.66, blue: 0.52)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Rectangle().fill(.black.opacity(0.28)).frame(height: 34)
                NotchRootView(model: model, expandedWidth: 640, onDismiss: {}, dropChoices: {
                    var choices = store.dropChoices
                    if let linkHost { choices.followHost = linkHost }
                    return choices
                }, header: { NotchHeader(store: store) }, content: { NotchContent(store: store) })
            }
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .dark)

            let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            let host = NSHostingView(rootView: view)
            host.frame = CGRect(origin: .zero, size: size)
            window.contentView = host
            window.orderBack(nil)
            windows.append(window)
            if let select = scene.select {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    guard let tv = textView(in: host) else { return }
                    window.makeFirstResponder(tv)
                    tv.setSelectedRange((tv.string as NSString).range(of: select))
                    tv.updateLinkButton()
                    if let url = scene.linkURL { tv.links?.begin(); tv.links?.url = url }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + (scene.select == nil ? 1.2 : 1.6)) {
                host.layoutSubtreeIfNeeded()
                if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                    host.cacheDisplay(in: host.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(scene.name).png"))
                }
                remaining -= 1
                if remaining == 0 { exit(0) }
            }
        }
    }

    private static func textView(in view: NSView) -> NotchTextView? {
        if let tv = view as? NotchTextView { return tv }
        for sub in view.subviews { if let tv = textView(in: sub) { return tv } }
        return nil
    }
}
