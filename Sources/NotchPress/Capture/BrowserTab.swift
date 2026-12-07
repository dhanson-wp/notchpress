import AppKit
import ScriptingBridge

/// Reads the front tab's address and title from the browser the person was just using.
/// macOS asks for permission once per browser (Automation).
enum BrowserTab {
    struct Tab { var url: URL; var title: String; /** The browser's name, such as Chrome. */ var browser = "" }

    enum TabError: LocalizedError {
        case noBrowser
        case unsupported(String)
        case denied(String)
        case noTab(String)
        var errorDescription: String? {
            switch self {
            case .noBrowser: "No browser is open. This button grabs the link from your browser's current tab."
            case .unsupported(let name): "\(name) doesn't let other apps read its tabs. Drag the link onto the notch instead."
            case .denied(let name): "Allow NotchPress to control \(name) in System Settings, Privacy & Security, Automation."
            case .noTab(let name): "\(name) isn't showing a web page right now. Open the page you want, then try again."
            }
        }
    }

    private enum Dialect { case safari, chromium }

    private static let browsers: [(bundleID: String, dialect: Dialect)] = [
        ("com.apple.Safari", .safari), ("com.apple.SafariTechnologyPreview", .safari), ("com.kagi.kagimac", .safari),
        ("com.google.Chrome", .chromium), ("company.thebrowser.Browser", .chromium), ("com.brave.Browser", .chromium),
        ("com.microsoft.edgemac", .chromium), ("com.vivaldi.Vivaldi", .chromium), ("com.operasoftware.Opera", .chromium),
        ("company.thebrowser.dia", .chromium), ("com.google.Chrome.canary", .chromium), ("org.chromium.Chromium", .chromium),
    ]
    private static let unsupported = ["org.mozilla.firefox", "app.zen-browser.zen"]

    /// The most recently used browser, tracked as apps come to the front.
    private static var lastBrowser: NSRunningApplication?
    /// The app that came to the front most recently, other than NotchPress itself. Opening the notch
    /// can put NotchPress in front, and this is still the app the person was looking at.
    private static var lastActive: NSRunningApplication?

    static func startTracking() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let app, let id = app.bundleIdentifier else { return }
                if app.processIdentifier != ProcessInfo.processInfo.processIdentifier { lastActive = app }
                if browsers.contains(where: { $0.bundleID == id }) || unsupported.contains(id) { lastBrowser = app }
            }
        }
        if let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier, browsers.contains(where: { $0.bundleID == id }) { lastBrowser = front }
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ProcessInfo.processInfo.processIdentifier { lastActive = front }
    }

    /// The browser the person is looking at: the app in front, or the one that was in front until
    /// NotchPress took over. Nil when that app isn't a browser.
    static func browserInFront() -> NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        let mine = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        guard let app = (mine ? lastActive : front) ?? lastActive, !app.isTerminated, app.activationPolicy == .regular,
              let id = app.bundleIdentifier, browsers.contains(where: { $0.bundleID == id }) || unsupported.contains(id) else { return nil }
        return app
    }

    /// Reads the tab from the browser in front only. The first time, macOS asks whether NotchPress
    /// may control that browser, the same as Grab tab.
    static func inFront() async throws -> Tab {
        guard let app = browserInFront() else { throw TabError.noBrowser }
        let name = app.localizedName ?? "The browser"
        guard let dialect = browsers.first(where: { $0.bundleID == app.bundleIdentifier })?.dialect else { throw TabError.unsupported(name) }
        switch read(app, dialect: dialect) {
        case .tab(let tab): return tab
        case .denied: throw TabError.denied(name)
        case .none: throw TabError.noTab(name)
        }
    }

    static func current() async throws -> Tab {
        let isBrowser: (NSRunningApplication) -> Bool = { app in
            guard let id = app.bundleIdentifier, !app.isTerminated else { return false }
            return browsers.contains { $0.bundleID == id } || unsupported.contains(id)
        }
        // The browser in front, then the one used last, then any other that's open. Only real, visible
        // apps count: testing tools run extra copies of Chrome with no windows under the same name.
        var candidates = [NSWorkspace.shared.frontmostApplication, lastBrowser].compactMap { $0 }.filter(isBrowser)
        candidates += NSWorkspace.shared.runningApplications.filter { isBrowser($0) && $0.activationPolicy == .regular }
        var seen: Set<pid_t> = []
        candidates = candidates.filter { $0.activationPolicy == .regular && seen.insert($0.processIdentifier).inserted }
        guard let first = candidates.first else { throw TabError.noBrowser }

        var failure: TabError?
        for app in candidates {
            let name = app.localizedName ?? "The browser"
            guard let dialect = browsers.first(where: { $0.bundleID == app.bundleIdentifier })?.dialect else {
                failure = failure ?? .unsupported(name)
                continue
            }
            switch read(app, dialect: dialect) {
            case .tab(let tab): return tab
            case .denied: failure = failure ?? .denied(name)
            case .none: failure = failure ?? .noTab(name)
            }
        }
        throw failure ?? TabError.noTab(first.localizedName ?? "The browser")
    }

    /// The tab showing in the browser in front, but only when that can be read without asking for
    /// anything: the app in front is a browser NotchPress is already allowed to control. Used for
    /// hints, where a permission prompt or a wait would be out of place.
    static func frontTabIfAllowed() -> Tab? {
        guard let app = browserInFront(),
              let dialect = browsers.first(where: { $0.bundleID == app.bundleIdentifier })?.dialect else { return nil }
        var pid = app.processIdentifier
        var target = AEAddressDesc()
        guard AECreateDesc(typeKernelProcessID, &pid, MemoryLayout<pid_t>.size, &target) == noErr else { return nil }
        defer { AEDisposeDesc(&target) }
        // Reports what the person already decided, without showing the Automation prompt.
        guard AEDeterminePermissionToAutomateTarget(&target, typeWildCard, typeWildCard, false) == noErr else { return nil }
        if case .tab(let tab) = read(app, dialect: dialect, timeoutTicks: 60) { return tab }
        return nil
    }

    private enum ReadResult { case tab(Tab), denied, none }

    /// Asks one running browser, by process, for the tab showing in its windows, front window first.
    private static func read(_ app: NSRunningApplication, dialect: Dialect, timeoutTicks: Int? = nil) -> ReadResult {
        guard let browser = SBApplication(processIdentifier: app.processIdentifier) else { return .none }
        // A hint mustn't hang on a busy browser. Ticks are sixtieths of a second.
        if let timeoutTicks { browser.timeout = timeoutTicks }
        let watcher = FailureWatcher()
        browser.delegate = watcher
        guard let windows = browser.value(forKey: "windows") as? SBElementArray else { return watcher.denied ? .denied : .none }
        func string(_ object: SBObject, _ key: String) -> String? {
            let raw = object.value(forKey: key)
            return (raw as? String) ?? ((raw as? SBObject)?.get() as? String)
        }
        for case let window as SBObject in windows {
            guard let tab = window.value(forKey: dialect == .safari ? "currentTab" : "activeTab") as? SBObject,
                  let address = string(tab, "URL"), let url = URL(string: address), ["http", "https"].contains(url.scheme ?? "") else {
                if watcher.denied { return .denied }
                continue
            }
            return .tab(Tab(url: url, title: string(tab, dialect == .safari ? "name" : "title") ?? "", browser: app.localizedName ?? ""))
        }
        return watcher.denied ? .denied : .none
    }

    /// Notices when macOS refuses the request because the person hasn't allowed it.
    private final class FailureWatcher: NSObject, SBApplicationDelegate {
        var denied = false
        func eventDidFail(_ event: UnsafePointer<AppleEvent>, withError error: any Error) -> Any? {
            let ns = error as NSError
            if ns.code == -1743 || (ns.userInfo["ErrorNumber"] as? Int) == -1743 { denied = true }
            return nil
        }
    }
}
