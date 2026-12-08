import AppKit
import NPCore
import NPFediverse
import NPWordPress
import SwiftUI

extension AppStore {
    // MARK: Opening and closing

    /// Opens the Follow card. With an address it starts looking right away. Without one it shows the
    /// empty card, filled in from `prefill`, the clipboard, or the front browser tab when one holds a link.
    func openFollow(_ address: String? = nil, prefill: URL? = nil) {
        if sites.isEmpty {
            notch?.open(.command)
            say("Connect a site first.", isError: true)
            return
        }
        flushSave()
        follow.reset()
        withAnimation(Motion.resize) { route = .follow }
        notch?.open(.command)
        if let address {
            findBlog(address)
        } else {
            follow.clipboardURL = FollowModel.webURL(on: .general)
            if let url = prefill ?? follow.clipboardURL { follow.input = url.absoluteString }
            focusToken += 1
            // Ask the browser in front for its tab now, the way Grab tab does, so macOS shows its
            // permission prompt the first time instead of nothing happening.
            readFrontTabForFollow(fillingInput: prefill == nil)
        }
    }

    /// Puts the card away and goes back to the post.
    func closeFollow(closingNotch: Bool = false) {
        follow.reset()
        withAnimation(Motion.resize) { route = .composer }
        if closingNotch { notch?.close() } else { focusToken += 1 }
    }

    /// Notes a link worth following, from the clipboard tray or the browser tab in front, so the
    /// Follow button can offer it. Called when the notch's top strip appears; nothing polls for this.
    func refreshFollowHint() {
        guard !Snapshot.isActive else { return }
        // The page being looked at comes before something copied a while ago.
        var url = BrowserTab.frontTabIfAllowed()?.url
        if url == nil, case .url(let copied)? = clipboard.first?.content { url = copied }
        follow.hintURL = url
    }

    /// Reads the tab of the browser in front when the card opens. A page there goes in the field
    /// (ahead of the clipboard) and gets its own chip. Having no browser in front isn't an error here;
    /// being refused is, because the person needs to know why nothing was filled in.
    private func readFrontTabForFollow(fillingInput: Bool) {
        guard !Snapshot.isActive, BrowserTab.browserInFront() != nil else { return }
        Task {
            do {
                let tab = try await BrowserTab.inFront()
                guard route == .follow, follow.stage == .empty else { return }
                let untouched = follow.input.isEmpty || follow.input == follow.clipboardURL?.absoluteString
                withAnimation(Motion.resize) {
                    follow.tabURL = tab.url
                    follow.tabBrowser = tab.browser
                    if fillingInput, untouched { follow.input = tab.url.absoluteString }
                }
                follow.hintURL = tab.url
            } catch BrowserTab.TabError.denied(let name) {
                guard route == .follow, follow.stage == .empty else { return }
                withAnimation(Motion.resize) { follow.findError = BrowserTab.TabError.denied(name).errorDescription }
            } catch {}
        }
    }

    func grabTabForFollow() {
        Task {
            do {
                let tab = try await BrowserTab.current()
                follow.input = tab.url.absoluteString
                withAnimation(Motion.resize) { follow.findError = nil; follow.tabURL = tab.url; follow.tabBrowser = tab.browser }
            } catch {
                withAnimation(Motion.resize) { follow.findError = Self.followMessage(error) }
            }
        }
    }

    // MARK: Finding the blog

    func findBlog(_ address: String) {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let input = ActorDiscovery.parseInput(trimmed) else {
            withAnimation(Motion.resize) {
                follow.stage = .empty
                follow.input = trimmed
                follow.findError = "That doesn't look like a web address or a handle. Try example.com or @name@example.com."
            }
            return
        }
        follow.task?.cancel()
        switch input {
        case .url(let url): follow.sourceURL = url; follow.findingHost = FollowModel.host(url)
        case .handle(_, let host): follow.sourceURL = nil; follow.findingHost = host
        }
        withAnimation(Motion.resize) {
            follow.input = trimmed
            follow.findError = nil
            follow.stage = .finding
        }
        let site = site
        let discovery = services.discovery, follower = services.follower
        let readerAvailable = services.reader(preferring: site, among: sites, accounts: wpcomAccounts) != nil
        follow.canConnect = services.wpcomAvailable
        follow.task = Task {
            // Ask the person's own site whether it can follow while the blog is being looked up.
            let availability = Task { () -> FollowAvailability in
                guard let site else { return .unavailable }
                return await follower.availability(for: site)
            }
            let found: Result<BlogDiscovery, Error>
            do { found = .success(try await discovery.discover(trimmed)) } catch { found = .failure(error) }
            let fediverse = await availability.value
            guard !Task.isCancelled else { return }
            withAnimation(Motion.resize) {
                switch found {
                case .success(let blog):
                    follow.show(blog, fediverse: fediverse, readerAvailable: readerAvailable)
                    if follow.sourceURL == nil { follow.sourceURL = blog.siteURL }
                case .failure(let error):
                    follow.stage = .empty
                    follow.findError = Self.followMessage(error)
                }
            }
        }
    }

    func cancelFindBlog() {
        follow.task?.cancel()
        withAnimation(Motion.resize) { follow.stage = .empty }
        focusToken += 1
    }

    // MARK: Following

    func followBlog() {
        guard follow.stage == .ready else { return }
        let reader = follow.willFollowReader, fediverse = follow.willFollowFediverse
        guard reader || fediverse else { return }
        withAnimation(Motion.resize) {
            follow.stage = .sent
            if reader { follow.readerResult = .working }
            if fediverse { follow.fediverseResult = .working }
        }
        follow.task = Task {
            // The Reader first: the hand-off brings the browser forward, and the notch steps back.
            if reader { await followInReader() }
            if fediverse { await followOnFediverse() }
        }
    }

    func retryReaderFollow() {
        withAnimation(Motion.resize) { follow.readerResult = .working }
        Task { await followInReader() }
    }

    func retryFediverseFollow() {
        withAnimation(Motion.resize) { follow.fediverseResult = .working }
        Task { await followOnFediverse() }
    }

    private func followInReader() async {
        let result: FollowModel.RowResult
        if let url = follow.readerURL, let reader = services.reader(preferring: site, among: sites, accounts: wpcomAccounts) {
            do {
                let outcome = try await reader.follow(url: url, emails: follow.emails)
                switch outcome.emails {
                case .off: result = .done("Following, no emails")
                case .unchanged: result = .done("Following, emails unchanged")
                case .accountDefault: result = .done("Following, emails at your account setting")
                }
            } catch {
                result = .failed(Self.followMessage(error))
            }
        } else {
            result = .failed("Connect a WordPress.com account in Settings to follow in the Reader.")
        }
        withAnimation(Motion.resize) { follow.readerResult = result }
    }

    private func followOnFediverse() async {
        let result: FollowModel.RowResult
        var opened = false
        if let actor = follow.actor, let site {
            do {
                switch try await services.follower.follow(actor, from: site) {
                case .following: result = .done("Following")
                case .requested: result = .done("Requested")
                case .handedOff(let url):
                    // The person finishes on their own site, signed in there already.
                    NSWorkspace.shared.open(url)
                    opened = true
                    result = .done("Opened your site's Following screen")
                }
            } catch {
                result = .failed(Self.followMessage(error))
            }
        } else {
            result = .failed("There's no fediverse account to follow.")
        }
        withAnimation(Motion.resize) {
            follow.fediverseResult = result
            if opened { follow.handedOff = true }
        }
    }

    // MARK: WordPress.com account for the Reader

    /// Signs in to WordPress.com from the Follow card. Nothing about the connected sites changes:
    /// the account is only used for the Reader unless its sites are added later in Settings.
    func connectWPComForReader() {
        guard services.wpcomAvailable else { follow.canConnect = false; return }
        withAnimation(Motion.resize) { follow.connecting = true }
        connectWPCom()
    }

    func cancelReaderSignIn() {
        services.pendingOAuth = nil
        withAnimation(Motion.resize) { follow.connecting = false; addSiteState = .idle }
    }

    /// Called when a sign-in started from the Follow card completes.
    func finishReaderSignIn(name: String) {
        withAnimation(Motion.resize) {
            follow.connecting = false
            addSiteState = .idle
            wpcomCandidates = []
            follow.readerAvailable = true
            follow.readerOn = true
            if route != .follow { route = .follow }
        }
        NSApp.activate(ignoringOtherApps: true)
        notch?.open(.command)
    }

    /// Accounts signed in to only for the Reader: none of their sites are connected.
    var readerOnlyAccounts: [WPComAccountRecord] {
        wpcomAccounts.filter { account in !sites.contains { $0.credentialKey == account.credentialKey } }
    }

    /// Forgets a WordPress.com account. Its token goes too, unless a connected site still uses it.
    func forgetWPComAccount(_ account: WPComAccountRecord) {
        wpcomAccounts.removeAll { $0.id == account.id }
        persistence.saveWPComAccounts(wpcomAccounts)
        if !sites.contains(where: { $0.credentialKey == account.credentialKey }) { try? services.credentials.delete(for: account.credentialKey) }
        withAnimation(Motion.resize) {
            follow.readerAvailable = services.reader(preferring: site, among: sites, accounts: wpcomAccounts) != nil
        }
    }

    /// Starts a link post about the blog instead, as dropping a link has always done.
    func postAboutFollow() {
        guard let url = follow.sourceURL ?? follow.discovery?.siteURL else { closeFollow(); return }
        let title = follow.discovery?.siteName
        follow.reset()
        ingest([.url(url, title: title)])
        focusToken += 1
    }

    private static func followMessage(_ error: Error) -> String {
        switch error {
        case DiscoveryError.invalidInput:
            "That doesn't look like a web address or a handle. Try example.com or @name@example.com."
        case DiscoveryError.unreachable(let host):
            "Couldn't reach \(host). Check the address and your connection, then try again."
        case WordPressError.site(code: "follow_failed", message: let message, status: _):
            // Already a whole sentence, so it's shown without "The site said".
            message
        default:
            (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
