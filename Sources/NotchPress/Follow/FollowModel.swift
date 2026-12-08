import AppKit
import NPCore
import NPFediverse
import SwiftUI

/// The Follow card's state: what was asked for, what turned up, what's ticked, and how each follow went.
@Observable
final class FollowModel {
    enum Stage: Equatable {
        /// Waiting for an address.
        case empty
        /// Looking the blog up.
        case finding
        /// Showing what was found, ready to follow.
        case ready
        /// Follow was pressed. Each row shows how its part went.
        case sent
    }

    enum RowResult: Equatable {
        case working
        case done(String)
        case failed(String)
    }

    var stage: Stage = .empty
    /// What's typed in the empty card.
    var input = ""
    var findError: String?
    /// A link on the clipboard when the card opened, offered as a shortcut.
    var clipboardURL: URL?
    /// The page in the front browser tab, offered the same way, and the browser's name.
    var tabURL: URL?
    var tabBrowser: String?
    /// The host being looked up, shown while discovery runs.
    var findingHost: String?
    /// The address the card was opened with, for "Post about this".
    var sourceURL: URL?
    var discovery: BlogDiscovery?
    var actorID: FediverseActor.ID?
    var fediverseOn = true
    var readerOn = true
    /// Whether the Reader should email new posts. On at first, then whatever was picked last,
    /// kept across follows and launches.
    var emails: Bool { didSet { defaults.set(emails, forKey: Self.emailsKey) } }
    /// Whether the active site can follow fediverse accounts.
    var fediverse: FollowAvailability = .unavailable
    /// True when a WordPress.com account is connected.
    var readerAvailable = false
    var fediverseResult: RowResult?
    var readerResult: RowResult?
    /// True while a WordPress.com sign-in started from this card is under way.
    var connecting = false
    /// True when this build can sign in to WordPress.com at all.
    var canConnect = true
    /// True once the browser was opened to finish a fediverse follow.
    var handedOff = false
    /// A link on the clipboard or in the front browser tab, which tints the Follow button.
    var hintURL: URL?
    /// Snapshots only: list the account choices under the row, since a menu can't be drawn offscreen.
    var showsChoices = false
    @ObservationIgnored var task: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    static let emailsKey = "followEmails"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [Self.emailsKey: true])
        emails = defaults.bool(forKey: Self.emailsKey)
    }

    var actors: [FediverseActor] { discovery?.actors ?? [] }
    var actor: FediverseActor? { actors.first { $0.id == actorID } ?? actors.first }

    var fediverseOffered: Bool { fediverse != .unavailable }
    /// A line for an account whose own address doesn't answer, so a failed follow isn't a surprise.
    static let actorNotAnswering = "This account's address isn't answering, so the follow may fail. That's on the blog's side."
    var fediverseHint: String? { if case .available(let hint) = fediverse { hint } else { nil } }
    var willFollowFediverse: Bool { fediverseOffered && fediverseOn && actor != nil }
    var willFollowReader: Bool { readerAvailable && readerOn && readerURL != nil }
    var nothingPossible: Bool { !fediverseOffered && !readerAvailable }
    /// Why the Reader row can't be used, shown in the row itself.
    static let readerNeedsAccount = "Connect a WordPress.com account to follow in Reader"
    static let readerCantSignIn = "This build can't sign in to WordPress.com yet"
    var isWorking: Bool { fediverseResult == .working || readerResult == .working }

    /// What the Reader is asked to follow: the feed when one was found, else the site.
    var readerURL: URL? { discovery?.feedURL ?? discovery?.siteURL }

    /// Clears everything but the Follow button's hint and the remembered emails choice.
    func reset() {
        task?.cancel(); task = nil
        stage = .empty
        input = ""; findError = nil; clipboardURL = nil; tabURL = nil; tabBrowser = nil; findingHost = nil; sourceURL = nil
        discovery = nil; actorID = nil
        fediverseOn = true; readerOn = true
        fediverse = .unavailable; readerAvailable = false
        fediverseResult = nil; readerResult = nil; handedOff = false; connecting = false
    }

    /// Shows what was found and ticks what can be followed.
    func show(_ found: BlogDiscovery, fediverse: FollowAvailability, readerAvailable: Bool) {
        discovery = found
        actorID = found.actors.first?.id
        self.fediverse = fediverse
        self.readerAvailable = readerAvailable
        // Ticked only when there's an account that can really be followed.
        fediverseOn = found.actors.first?.resolves == true
        readerOn = true
        fediverseResult = nil; readerResult = nil; handedOff = false
        stage = .ready
    }

    /// An address without its scheme, for display.
    static func display(_ url: URL) -> String {
        var text = url.absoluteString
        for prefix in ["https://", "http://"] where text.hasPrefix(prefix) { text.removeFirst(prefix.count) }
        if text.hasPrefix("www.") { text.removeFirst(4) }
        return text
    }

    static func host(_ url: URL) -> String {
        let host = url.host()?.lowercased() ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The web address on a pasteboard, if that is all it holds. Anything a password manager marks
    /// as concealed is left alone.
    static func webURL(on pasteboard: NSPasteboard) -> URL? {
        let types = Set(pasteboard.types?.map(\.rawValue) ?? [])
        if !types.isDisjoint(with: ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword"]) { return nil }
        guard let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty, text.count < 2000, !text.contains(where: \.isWhitespace),
              let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil else { return nil }
        return url
    }
}

// MARK: Made-up states for snapshots and design review

extension FollowModel {
    enum Demo: String, CaseIterable {
        case ready, menu, done, failed, noActor = "no-actor", empty, finding, noReader = "no-reader", noKeys = "no-keys", notAnswering = "not-answering"
    }

    func load(_ demo: Demo) {
        reset()
        let blog = FediverseActor(url: URL(string: "https://crixu.blog/?author=0")!, handle: "crixu.blog@crixu.blog", displayName: "Crixus Blog", kind: .blog)
        let author = FediverseActor(url: URL(string: "https://crixu.blog/?author=118291525")!, handle: "crixu4491@crixu.blog", displayName: "Crixu", kind: .author)
        let second = FediverseActor(url: URL(string: "https://crixu.blog/?author=2")!, handle: "mara@crixu.blog", displayName: "Mara", kind: .author)
        let site = URL(string: "https://crixu.blog/")!
        let feed = URL(string: "https://crixu.blog/feed/")
        sourceURL = site
        switch demo {
        case .empty:
            clipboardURL = URL(string: "https://crixu.blog/2026/12/a-post/")
            tabURL = URL(string: "https://derekhanson.blog/"); tabBrowser = "Chrome"
        case .finding:
            findingHost = "crixu.blog"
            stage = .finding
        case .ready:
            show(BlogDiscovery(siteURL: site, siteName: "Crixus Blog", feedURL: feed, actors: [author]), fediverse: .available(hint: nil), readerAvailable: true)
        case .menu:
            show(BlogDiscovery(siteURL: site, siteName: "Crixus Blog", feedURL: feed, actors: [blog, author, second]), fediverse: .available(hint: nil), readerAvailable: true)
            showsChoices = true
        case .done:
            show(BlogDiscovery(siteURL: site, siteName: "Crixus Blog", feedURL: feed, actors: [author]), fediverse: .available(hint: nil), readerAvailable: true)
            stage = .sent
            readerResult = .done("Following, no emails")
            fediverseResult = .done("Opened your site's Following screen")
            handedOff = true
        case .failed:
            show(BlogDiscovery(siteURL: site, siteName: "Crixus Blog", feedURL: feed, actors: [author]), fediverse: .available(hint: nil), readerAvailable: true)
            stage = .sent
            readerResult = .failed("WordPress.com couldn't follow that address. Check that it's a blog or a feed.")
            fediverseResult = .done("Opened your site's Following screen")
            handedOff = true
        case .noKeys:
            show(BlogDiscovery(siteURL: site, siteName: "Crixus Blog", feedURL: feed, actors: [author]), fediverse: .available(hint: nil), readerAvailable: false)
            canConnect = false
        case .notAnswering:
            let broken = FediverseActor(url: URL(string: "https://crixu.blog/@crixu.blog")!, handle: "crixu.blog@crixu.blog", kind: .blog, resolves: false)
            show(BlogDiscovery(siteURL: site, siteName: "Crixus Blog", feedURL: feed, actors: [author, broken]), fediverse: .available(hint: nil), readerAvailable: true)
            showsChoices = true
        case .noReader:
            show(BlogDiscovery(siteURL: site, siteName: "Crixus Blog", feedURL: feed, actors: [author]), fediverse: .available(hint: nil), readerAvailable: false)
        case .noActor:
            show(BlogDiscovery(siteURL: site, siteName: "Crixus Blog", feedURL: feed, actors: []), fediverse: .available(hint: "Needs Following turned on in Settings, ActivityPub, Advanced."), readerAvailable: true)
        }
    }
}
