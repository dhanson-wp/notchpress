import AppKit
import KeyboardShortcuts
import NPAI
import NPContent
import NPCore
import SwiftUI

@main
enum NotchPressMain {
    static func main() async {
        // Launched by an AI app as a stdio MCP server: bridge to the running app and never show UI.
        if CommandLine.arguments.contains("--mcp") {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
            await MCPStdioBridge.run(version: version)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

extension KeyboardShortcuts.Name {
    static let toggleNotch = Self("toggleNotch", default: .init(.n, modifiers: [.control, .option]))
    static let grabTab = Self("grabTab", default: .init(.l, modifiers: [.control, .option]))
    static let newFromClipboard = Self("newFromClipboard")
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = AppDelegate.makeStore()
    private let notch = NotchController()
    private let clipboard = ClipboardWatcher()
    private let mcp = MCPController()
    private let screenshots = ScreenshotWatcher()
    private var statusItem: NSStatusItem?
    private var settingsWindow: SettingsWindowController?
    private var retryTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Snapshot.isActive { Snapshot.run(); return }
        let store = store, notch = notch
        store.services = DebugHarness.isActive ? DebugHarness.makeServices(settings: store.settings) : Services(settings: store.settings)
        store.services.showSettings = { [weak self] tab in self?.showSettings(tab) }
        store.notch = notch
        notch.hoverOpens = { store.settings.hoverOpens }
        notch.displayPreferences = { store.settings.displays }
        notch.statusItemFrame = { [weak self] in self?.statusItem?.button?.window?.frame }
        notch.onOpened = { _ in store.focusToken += 1 }
        // Each open and close asks the site where NotchPress's posts stand (at most every 30 seconds),
        // so a draft published elsewhere is noticed and clears instead of lingering here.
        notch.onClosed = { store.flushSave(); store.dropSupersededComposerPost(); store.loadPosts(force: false) }
        notch.onWillOpen = { store.prepareComposerForOpen(); store.loadPosts(force: false) }

        notch.install(root: NotchRootView(
            model: notch.model, expandedWidth: 640,
            onDismiss: { notch.close() },
            dropChoices: { store.dropChoices },
            onDrop: { store.handleDrop($0, target: $1) },
            header: { NotchHeader(store: store) },
            content: { NotchContent(store: store) }
        ))

        installStatusItem()
        installMainMenu()
        KeyboardShortcuts.onKeyUp(for: .toggleNotch) { notch.toggle() }
        KeyboardShortcuts.onKeyUp(for: .grabTab) { store.grabTab() }
        KeyboardShortcuts.onKeyUp(for: .newFromClipboard) { [weak self] in self?.newFromClipboard() }

        BrowserTab.startTracking()
        clipboard.onChange = { store.clipboard = $0 }
        if store.settings.clipboardTray { clipboard.start() }
        screenshots.onScreenshot = { file, isRecording in
            store.handle(.shot(ShotHandoff(localFile: file, kind: isRecording ? .recording : .image)))
        }
        if store.settings.watchScreenshots, !DebugHarness.isActive, Self.demoFormat == nil { screenshots.start() }
        if store.settings.mcpEnabled, !DebugHarness.isActive, Self.demoFormat == nil { mcp.start(store: store) }
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()

        store.refreshStaleSites()
        store.retryQueued()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { _ in MainActor.assumeIsolated { store.retryQueued() } }

        if DebugHarness.isActive { DebugHarness.run(store: store, notch: notch) }
        if CommandLine.arguments.contains("--open") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { notch.open(.notice) }
        } else if store.sites.isEmpty, !store.settings.hasSeenWelcome {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { notch.open(.notice) }
        }
    }

    /// `--demo [format]` runs with a made-up site and throwaway storage, for screenshots and design review.
    private static var demoFormat: PostFormat? {
        guard let i = CommandLine.arguments.firstIndex(of: "--demo") else { return nil }
        return CommandLine.arguments.dropFirst(i + 1).first.flatMap(PostFormat.init(rawValue:)) ?? .status
    }

    private static func makeStore() -> AppStore {
        if DebugHarness.isActive { return DebugHarness.makeStore() }
        guard let format = demoFormat else { return AppStore() }
        return demoStore(format: format, options: CommandLine.arguments.contains("--demo-options"))
    }

    /// A store with a made-up site and one sample post, kept apart from real settings and drafts.
    static func demoStore(format: PostFormat, options: Bool) -> AppStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NotchPressDemo-\(UUID().uuidString)")
        let defaults = UserDefaults(suiteName: "com.derekhanson.notchpress.demo")!
        defaults.removePersistentDomain(forName: "com.derekhanson.notchpress.demo")
        let store = AppStore(settings: AppSettings(defaults: defaults), persistence: Persistence(root: root))
        var caps = SiteCapabilities()
        caps.postFormats = [.standard, .status, .link, .gallery, .image, .video, .quote, .aside, .audio]
        caps.taxonomies = [TaxonomyInfo(slug: "category", name: "Categories", restBase: "categories", hierarchical: true),
                           TaxonomyInfo(slug: "post_tag", name: "Tags", restBase: "tags", hierarchical: false),
                           TaxonomyInfo(slug: "place", name: "Places", restBase: "places", hierarchical: false)]
        caps.hasJetpack = true; caps.hasJetpackSocial = true; caps.hasNewsletter = true; caps.hasJetpackSEO = true; caps.hasActivityPub = true
        caps.socialConnections = [SocialConnection(id: "1", service: "mastodon", displayName: "@fieldnotes"), SocialConnection(id: "2", service: "bluesky", displayName: "fieldnotes.blog")]
        let site = Site(name: "Field Notes", url: URL(string: "https://fieldnotes.blog")!, kind: .selfHosted, apiRoot: URL(string: "https://fieldnotes.blog/wp-json/"), username: "demo", capabilities: caps, capabilitiesUpdatedAt: Date())
        store.sites = [site]
        store.settings.selectedSiteID = site.id
        store.knownTerms[site.id] = ["category": [Term(id: 1, name: "Notes", slug: "notes"), Term(id: 2, name: "Links", slug: "links")], "post_tag": [Term(id: 3, name: "wordpress", slug: "wordpress"), Term(id: 4, name: "macos", slug: "macos")]]
        var d = Draft(siteID: site.id, format: format)
        switch format {
        case .link:
            d.linkURL = URL(string: "https://wordpress.org/news/")
            d.linkPreview = LinkPreview(url: d.linkURL!, title: "WordPress News", summary: "The latest from the WordPress project.", siteName: "WordPress.org")
            d.body = "Worth reading if you build block themes."
        case .quote:
            d.body = "The best way to predict the future is to invent it."
            d.quoteCitation = "Alan Kay"
        case .standard:
            d.title = "Notes on building for the notch"
            d.body = "A longer post starts here.\n\nIt can use **bold**, _italic_, and [links](https://example.com)."
        default:
            d.body = "First frost this morning. The whole garden went silver overnight, and the coffee tastes better for it."
        }
        d.termNames["post_tag"] = format == .link ? ["wordpress", "reading"] : ["garden", "mornings"]
        store.draft = d
        store.route = .composer
        store.showOptions = options
        return store
    }

    func applicationWillTerminate(_ notification: Notification) {
        // A local draft in the undo window goes now. One on the site stays until the next trash, since the app can't wait for the site here.
        store.commitPendingTrash()
        store.flushSave()
        mcp.stop(store: store)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.isFileURL { store.ingest([.file(url)]); notch.open(.command); continue }
            if let command = NotchPressURL.parse(url) { store.handle(command) }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        notch.open(.command)
        return false
    }

    /// Applies settings that need more than a stored value.
    func settingsChanged() {
        if store.settings.clipboardTray { clipboard.start() } else { clipboard.stop() }
        if store.settings.watchScreenshots { screenshots.start() } else { screenshots.stop() }
        if store.settings.mcpEnabled { mcp.start(store: store) } else { mcp.stop(store: store) }
        notch.displaysChanged()
    }

    // MARK: Menu bar

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NotchPressMark.image(size: 18)
        let menu = NSMenu()
        menu.addItem(withTitle: "Open NotchPress", action: #selector(openNotch), keyEquivalent: "").target = self
        menu.addItem(withTitle: "New Post", action: #selector(newPost), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Grab Current Browser Tab", action: #selector(grabTab), keyEquivalent: "").target = self
        menu.addItem(withTitle: "New Post from Clipboard", action: #selector(newFromClipboard), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit NotchPress", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    /// A menu-bar app shows no menu bar of its own, but Command-C, V, X, A, and Z are still routed
    /// through the main menu. Without this, none of them work in any text field.
    private func installMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        // Makes Command-comma open Settings while the notch has focus.
        appItem.submenu?.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        appItem.submenu?.addItem(.separator())
        appItem.submenu?.addItem(withTitle: "Quit NotchPress", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    @objc private func openNotch() { notch.open(.menu) }
    @objc private func newPost() { store.newDraft(); notch.open(.menu) }
    @objc private func grabTab() { store.grabTab() }
    @objc private func openSettings() { showSettings(nil) }

    @objc private func newFromClipboard() {
        let pb = NSPasteboard.general
        var items: [CapturedItem] = []
        if let text = pb.string(forType: .string), !text.isEmpty { items.append(.text(text)) }
        else if let png = Media.pngData(from: pb) { items.append(.imageData(png, suggestedName: nil)) }
        guard !items.isEmpty else { notch.open(.menu); return }
        store.ingest(items, startNew: true)
        notch.open(.command)
    }

    func showSettings(_ tab: SettingsTab?) {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(store: store) { [weak self] in self?.settingsChanged() }
        }
        notch.close()
        settingsWindow?.show(tab)
    }

    // MARK: Services menu

    @objc func quoteSelection(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let text = pboard.string(forType: .string), !text.isEmpty else { return }
        store.handle(.quote(QuoteRequest(text: text)))
    }

    @objc func newPostFromSelection(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let files = (pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !files.isEmpty { store.ingest(files.map { .file($0) }, startNew: true); notch.open(.command); return }
        guard let text = pboard.string(forType: .string), !text.isEmpty else { return }
        store.ingest([.text(text)], startNew: true)
        notch.open(.command)
    }
}
