import AppKit
import ScriptingBridge

/// Reads the front tab's address and title from the browser the person was just using.
/// macOS asks for permission once per browser (Automation).
enum BrowserTab {
    struct Tab { var url: URL; var title: String }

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

    static func startTracking() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let app, let id = app.bundleIdentifier else { return }
                if browsers.contains(where: { $0.bundleID == id }) || unsupported.contains(id) { lastBrowser = app }
            }
        }
        if let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier, browsers.contains(where: { $0.bundleID == id }) { lastBrowser = front }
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

    private enum ReadResult { case tab(Tab), denied, none }

    /// Asks one running browser, by process, for the tab showing in its windows, front window first.
    private static func read(_ app: NSRunningApplication, dialect: Dialect) -> ReadResult {
        guard let browser = SBApplication(processIdentifier: app.processIdentifier) else { return .none }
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
            return .tab(Tab(url: url, title: string(tab, dialect == .safari ? "name" : "title") ?? ""))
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
