import AppKit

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
            case .noBrowser: "No browser is open."
            case .unsupported(let name): "\(name) doesn't let other apps read its tabs. Drag the link onto the notch instead."
            case .denied(let name): "Allow NotchPress to control \(name) in System Settings, Privacy & Security, Automation."
            case .noTab(let name): "\(name) has no open tab."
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
        let running = NSWorkspace.shared.runningApplications
        let candidate = [NSWorkspace.shared.frontmostApplication, lastBrowser].compactMap { $0 }.first { app in
            guard let id = app.bundleIdentifier, !app.isTerminated else { return false }
            return browsers.contains { $0.bundleID == id } || unsupported.contains(id)
        } ?? running.first { app in browsers.contains { $0.bundleID == app.bundleIdentifier } }
        guard let app = candidate, let id = app.bundleIdentifier else { throw TabError.noBrowser }
        let name = app.localizedName ?? "The browser"
        guard let dialect = browsers.first(where: { $0.bundleID == id })?.dialect else { throw TabError.unsupported(name) }

        let source = switch dialect {
        case .safari: "tell application id \"\(id)\"\nif (count of windows) is 0 then return \"\"\nset t to current tab of front window\nreturn (URL of t) & \"\\n\" & (name of t)\nend tell"
        case .chromium: "tell application id \"\(id)\"\nif (count of windows) is 0 then return \"\"\nset t to active tab of front window\nreturn (URL of t) & \"\\n\" & (title of t)\nend tell"
        }
        let (output, errorNumber) = await Task.detached(priority: .userInitiated) { () -> (String?, Int?) in
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            return (result?.stringValue, error?[NSAppleScript.errorNumber] as? Int)
        }.value
        if let errorNumber {
            if errorNumber == -1743 { throw TabError.denied(name) }
            throw TabError.noTab(name)
        }
        let parts = (output ?? "").split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard let first = parts.first, let url = URL(string: first), ["http", "https"].contains(url.scheme ?? "") else { throw TabError.noTab(name) }
        return Tab(url: url, title: parts.count > 1 ? parts[1] : "")
    }
}
