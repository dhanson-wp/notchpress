import Foundation
import NPCore

/// Finds the fediverse accounts behind a blog address or a handle, plus the blog's name, icon, and feed.
///
/// It tries, stopping at the first step that finds an account:
/// 1. A handle goes straight to WebFinger.
/// 2. The address itself, asked for as ActivityPub. An actor is the answer; any other object
///    points at its authors through `attributedTo`.
/// 3. The page's `<link rel="alternate" type="application/activity+json">`, then step 2 on it.
/// 4. On a home page only: WebFinger for the site itself, the page's `fediverse:creator` handle,
///    and then the authors of the newest few posts in the feed.
///
/// Each discovery sends at most `maxRequests` requests. When they run out it returns what it has.
public struct ActorDiscovery: Sendable {
    public static let maxRequests = 8
    public static let maxBytes = 512 * 1024
    public static let timeout: TimeInterval = 10
    /// How many feed items to read for authors.
    static let feedItems = 3

    private let transport: any FediverseTransport

    public init(transport: any FediverseTransport = URLSessionTransport()) {
        self.transport = transport
    }

    /// Reads `@user@host`, `user@host`, an http or https address, or a bare host such as
    /// `crixu.blog` or `crixu.blog/some/path` (which becomes https). Anything else is nil.
    public static func parseInput(_ raw: String) -> DiscoveryInput? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.contains(where: \.isWhitespace) else { return nil }

        if s.contains("://") {
            guard let url = URL(string: s), Parsing.isWeb(url), let host = url.host(), isHost(host) else { return nil }
            return .url(url)
        }

        let body = s.hasPrefix("@") ? s.dropFirst() : Substring(s)
        if s.hasPrefix("@") || body.contains("@") {
            let parts = body.split(separator: "@", omittingEmptySubsequences: false)
            guard parts.count == 2, isUser(parts[0]), isHost(parts[1]) else { return nil }
            return .handle(user: String(parts[0]), host: parts[1].lowercased())
        }

        // A bare host, maybe with a port and a path. A colon is only allowed before a port number,
        // which keeps out `mailto:`, `javascript:`, and the like.
        let hostPart = s.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        if let colon = hostPart.firstIndex(of: ":") {
            let port = hostPart[hostPart.index(after: colon)...]
            guard !port.isEmpty, port.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        }
        guard let url = URL(string: "https://" + s), let host = url.host(), isHost(host) else { return nil }
        return .url(url)
    }

    private static func isUser(_ s: Substring) -> Bool {
        !s.isEmpty && s.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "._-~+".unicodeScalars.contains($0) }
    }

    private static func isHost<S: StringProtocol>(_ s: S) -> Bool {
        let host = s.lowercased()
        guard !host.isEmpty, !host.hasPrefix("."), !host.hasSuffix("."), !host.hasPrefix("-"),
              host.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "-" })
        else { return false }
        return host.contains(".") || host == "localhost"
    }

    public func discover(_ raw: String) async throws -> BlogDiscovery {
        guard let input = Self.parseInput(raw) else { throw DiscoveryError.invalidInput }
        return try await discover(input)
    }

    public func discover(_ input: DiscoveryInput) async throws -> BlogDiscovery {
        let run = DiscoveryRun(fetcher: Fetcher(transport: transport))
        switch input {
        case .handle(let user, let host):
            guard Self.isHost(host), let origin = URL(string: "https://\(host)/"),
                  let finger = Parsing.webfingerURL(origin: origin, resource: "acct:\(user)@\(host)") else {
                throw DiscoveryError.invalidInput
            }
            let first = await run.fetcher.fetch(finger, .webfinger)
            if case .failed = first { throw DiscoveryError.unreachable(host: host) }
            if case .reply(let reply) = first { await run.actor(fromWebFinger: reply, siteActor: false) }
            return await run.finish(siteURL: origin, homePage: nil, readFeed: false)

        case .url(var url):
            // `https://host` and `https://host/` are the same page; ask for it one way.
            if url.path().isEmpty, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                parts.path = "/"
                url = parts.url ?? url
            }
            guard let host = url.host()?.lowercased(), var origin = Parsing.origin(of: url) else {
                throw DiscoveryError.invalidInput
            }
            let first = await run.fetcher.fetch(url, .activity)
            if case .failed = first { throw DiscoveryError.unreachable(host: host) }
            if case .reply(let reply) = first, let landed = Parsing.origin(of: reply.url) { origin = landed }
            let isHome = Parsing.isHomePage(url)

            // (b) The address as ActivityPub.
            var found = await run.resolve(url)
            // (c) The page's ActivityPub link.
            var page: PageInfo?
            if !found { page = await run.page(url) }
            if !found, let link = page?.activityURL {
                found = await run.resolve(link)
            }
            // (d) The site's own WebFinger names its blog actor.
            if !found && isHome {
                found = await run.siteWebFinger(origin)
            }
            // A `fediverse:creator` handle, when nothing better turned up.
            if !found, let creator = Parsing.bareHandle(page?.creator) {
                found = await run.handle(creator)
            }
            return await run.finish(siteURL: origin, homePage: isHome ? page : nil, readFeed: isHome && !found)
        }
    }
}

/// The state of one discovery: the request budget and the actors found so far.
/// Used from one task at a time.
final class DiscoveryRun {
    let fetcher: Fetcher
    private(set) var actors: [FediverseActor] = []

    init(fetcher: Fetcher) {
        self.fetcher = fetcher
    }

    private func add(_ actor: FediverseActor) {
        guard !actors.contains(where: { $0.url == actor.url }) else { return }
        actors.append(actor)
    }

    /// Accounts that can really be followed first: the blog actor, then authors, each in the order
    /// found. Accounts whose own address didn't answer come last, so they're never the default.
    var sorted: [FediverseActor] {
        let good = actors.filter(\.resolves), bad = actors.filter { !$0.resolves }
        return good.filter { $0.kind == .blog } + good.filter { $0.kind == .author }
            + bad.filter { $0.kind == .blog } + bad.filter { $0.kind == .author }
    }

    /// Builds an actor from its document.
    ///
    /// Kind: the blog when the type is Application, Service, Group, or Organization (what blogs and
    /// other shared accounts use), when the id is the WordPress ActivityPub plugin's blog actor
    /// (`?author=0` or `/actors/0`, which the plugin types as Person), or when the site's own
    /// WebFinger named it. Anything else is an author.
    ///
    /// Handle: the actor's `webfinger` field, then the WebFinger subject that led here, then
    /// `preferredUsername@host`. An actor with none of these is skipped, since it can't be shown.
    static func makeActor(_ doc: ActorDocument, siteActor: Bool, subject: String?) -> FediverseActor? {
        let fallback = doc.preferredUsername.flatMap { user in doc.id.host().map { "\(user)@\($0.lowercased())" } }
        guard let handle = Parsing.bareHandle(doc.webfinger) ?? Parsing.bareHandle(subject) ?? Parsing.bareHandle(fallback) else {
            return nil
        }
        let isBlog = siteActor || doc.types.contains(where: Parsing.blogTypes.contains) || Parsing.isWordPressBlogActor(doc.id)
        return FediverseActor(url: doc.id, handle: handle, displayName: doc.name, iconURL: doc.iconURL,
                              kind: isBlog ? .blog : .author)
    }

    /// Step (b): fetches an address as ActivityPub. An actor is added; another object's
    /// `attributedTo` actors are fetched and added. True when any actor came of it.
    @discardableResult
    func resolve(_ url: URL, depth: Int = 0) async -> Bool {
        if actors.contains(where: { $0.url == url }) { return true }
        guard depth <= 2, let reply = await fetcher.get(url, .activity), let obj = reply.object() else { return false }
        if let doc = Parsing.actor(obj, fallbackID: reply.url) {
            guard let actor = Self.makeActor(doc, siteActor: false, subject: nil) else { return false }
            add(actor)
            return true
        }
        var any = false
        for author in Parsing.attributedTo(obj) {
            if await resolve(author, depth: depth + 1) { any = true }
            if fetcher.exhausted { break }
        }
        return any
    }

    /// Fetches the actor a WebFinger reply points at. True when the actor's own address answered.
    ///
    /// If it didn't, the WebFinger reply alone still names the account and its handle, so it is kept
    /// but marked as not resolving, and the answer is false: the search goes on for an account
    /// that can really be followed. (Seen on a live site: WebFinger pointed at an address that
    /// served the home page to every ActivityPub request.)
    @discardableResult
    func actor(fromWebFinger reply: Reply, siteActor: Bool) async -> Bool {
        guard reply.ok, let link = Parsing.selfLink(inWebFinger: reply.data) else { return false }
        if let actorReply = await fetcher.get(link.actor, .activity), let obj = actorReply.object(),
           let doc = Parsing.actor(obj, fallbackID: link.actor),
           let actor = Self.makeActor(doc, siteActor: siteActor, subject: link.subject) {
            add(actor)
            return true
        }
        guard let handle = Parsing.bareHandle(link.subject) else { return false }
        let isBlog = siteActor || Parsing.isWordPressBlogActor(link.actor)
        add(FediverseActor(url: link.actor, handle: handle, kind: isBlog ? .blog : .author, resolves: false))
        return false
    }

    /// WebFinger for `user@host`.
    func handle(_ handle: String) async -> Bool {
        let parts = handle.split(separator: "@")
        guard parts.count == 2, let origin = URL(string: "https://\(parts[1].lowercased())/"),
              let url = Parsing.webfingerURL(origin: origin, resource: "acct:\(handle)"),
              let reply = await fetcher.get(url, .webfinger) else { return false }
        return await actor(fromWebFinger: reply, siteActor: false)
    }

    /// WebFinger for the site itself: `resource=https://HOST/`, then `acct:HOST@HOST`. The
    /// ActivityPub plugin answers both with the blog actor when it has one.
    func siteWebFinger(_ origin: URL) async -> Bool {
        guard let host = origin.host() else { return false }
        for resource in [origin.absoluteString, "acct:\(host)@\(host)"] {
            guard let url = Parsing.webfingerURL(origin: origin, resource: resource),
                  let reply = await fetcher.get(url, .webfinger) else { continue }
            let before = actors.count
            if await actor(fromWebFinger: reply, siteActor: true) { return true }
            // Named but not answering: the other resource would only name the same account.
            if actors.count > before { return false }
        }
        return false
    }

    /// The page's head, reusing an ActivityPub request that came back as HTML.
    func page(_ url: URL) async -> PageInfo? {
        if let r = fetcher.cached(url, .activity), r.ok, r.isHTML {
            return Parsing.pageInfo(html: r.text, base: r.url)
        }
        guard let r = await fetcher.get(url, .html), r.ok, r.isHTML || !r.isJSON else { return nil }
        return Parsing.pageInfo(html: r.text, base: r.url)
    }

    /// Fills in the site's name, icon, and feed, and when asked, looks for authors in the feed.
    func finish(siteURL: URL, homePage: PageInfo?, readFeed: Bool) async -> BlogDiscovery {
        var info = homePage
        if info == nil { info = await page(siteURL) }
        var feedURL = info?.feedURL

        if readFeed {
            var feed: Reply?
            if let known = feedURL {
                feed = await fetcher.get(known, .feed)
            } else if let guess = URL(string: "feed/", relativeTo: siteURL)?.absoluteURL,
                      let r = await fetcher.get(guess, .feed), r.ok, Parsing.looksLikeFeed(r.text) {
                feedURL = guess
                feed = r
            }
            if let feed, feed.ok {
                for item in Parsing.feedItemLinks(feed.text, base: feed.url, limit: ActorDiscovery.feedItems) {
                    if fetcher.exhausted { break }
                    if await resolve(item) { continue }
                    if let link = await page(item)?.activityURL { await resolve(link) }
                }
            }
        }

        return BlogDiscovery(siteURL: siteURL, siteName: info?.siteName, siteIconURL: info?.iconURL,
                             feedURL: feedURL, actors: sorted)
    }
}
