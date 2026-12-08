import Foundation
import NPCore

public enum FollowError: Error, Equatable, Sendable, LocalizedError {
    /// The site has no Follow screen NotchPress can open.
    case notAvailable

    public var errorDescription: String? {
        switch self {
        case .notAvailable:
            "This site can't follow fediverse accounts yet. Check that the ActivityPub plugin is active, then try again."
        }
    }
}

/// Follows by opening the person's own site at its Follow screen, with the account filled in.
///
/// The address comes from the site's WebFinger: the link with rel `https://w3id.org/fep/3b86/Follow`
/// (FEP-3b86). On the ActivityPub plugin that is `SITE/wp-json/activitypub/1.0/interactions?uri={object}&intent=follow`.
/// This type only builds the address; the app opens it.
///
/// One detour. That plugin route picks between two wp-admin screens by asking who is signed in, but
/// a link opened in the browser reaches it signed out, as user 0, and 0 is also the blog actor's id.
/// So on any site with a blog actor it always picks Users > Following, a screen that doesn't exist
/// when only the blog has an actor ("Sorry, you are not allowed to access this page"). When the
/// site's own actor is the blog, NotchPress opens the blog's Following screen directly instead.
public struct BrowserHandoffFollower: FediverseFollower {
    public static let followRel = "https://w3id.org/fep/3b86/Follow"
    public static let selfHostedHint = "Needs Following turned on in Settings, ActivityPub, Advanced."

    private let transport: any FediverseTransport

    public init(transport: any FediverseTransport = URLSessionTransport()) {
        self.transport = transport
    }

    public func availability(for site: Site) async -> FollowAvailability {
        guard await template(for: site.url) != nil else { return .unavailable }
        return .available(hint: Self.hint(for: site))
    }

    public func follow(_ actor: FediverseActor, from site: Site) async throws -> FollowOutcome {
        guard let found = await handOff(for: site.url) else { throw FollowError.notAvailable }
        if found.isBlogActor, let url = Self.blogFollowingURL(template: found.template, site: site.url, actor: actor.url) {
            return .handedOff(url)
        }
        guard let url = Self.fill(template: found.template, actor: actor.url) else { throw FollowError.notAvailable }
        return .handedOff(url)
    }

    /// The line to show beside the control. WordPress.com and Jetpack sites have the Following
    /// screen on already; a self-hosted site without Jetpack may need it turned on.
    public static func hint(for site: Site) -> String? {
        if site.kind == .wpcom || site.capabilities.hasJetpack { return nil }
        return selfHostedHint
    }

    /// Asks the site's WebFinger for its Follow template: `resource=SITE/` first, then `acct:HOST@HOST`.
    /// Uses the site's own scheme and port, so local http sites work too.
    public func template(for siteURL: URL) async -> String? {
        await handOff(for: siteURL)?.template
    }

    /// The Follow template, and whether the actor that answered for the site is the blog itself.
    func handOff(for siteURL: URL) async -> (template: String, isBlogActor: Bool)? {
        guard let origin = Parsing.origin(of: siteURL), let host = origin.host() else { return nil }
        let fetcher = Fetcher(transport: transport, limit: 2)
        for resource in [origin.absoluteString, "acct:\(host)@\(host)"] {
            guard let url = Parsing.webfingerURL(origin: origin, resource: resource),
                  let reply = await fetcher.get(url, .webfinger), reply.ok,
                  let template = Self.followTemplate(inWebFinger: reply.data) else { continue }
            let actor = Parsing.selfLink(inWebFinger: reply.data)?.actor
            return (template, actor.map(Self.isBlogActor) ?? false)
        }
        return nil
    }

    /// The ActivityPub plugin gives the blog actor the id 0: `?author=0`, or a path ending `/actors/0`.
    static func isBlogActor(_ actor: URL) -> Bool {
        let query = URLComponents(url: actor, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if query.contains(where: { $0.name == "author" && $0.value == "0" }) { return true }
        var path = actor.path()
        while path.hasSuffix("/") { path.removeLast() }
        return path.hasSuffix("/actors/0")
    }

    /// The blog's own Following screen with the account filled in:
    /// `ADMIN/options-general.php?page=activitypub&tab=following&resource=ACTOR`.
    ///
    /// wp-admin is taken to sit beside the REST root the template points at (`…/wp-json/…` or
    /// `…/?rest_route=…`), falling back to `SITE/wp-admin/`. That is right for ordinary installs; a
    /// site whose WordPress files live in a different folder from its home address is a guess.
    public static func blogFollowingURL(template: String, site: URL, actor: URL) -> URL? {
        guard Parsing.isWeb(actor) else { return nil }
        var root: String?
        if let range = template.range(of: "/wp-json/") {
            root = String(template[..<range.lowerBound])
        } else if let range = template.range(of: "?rest_route=") {
            var base = String(template[..<range.lowerBound])
            if base.hasSuffix("/index.php") { base.removeLast("/index.php".count) }
            while base.hasSuffix("/") { base.removeLast() }
            root = base
        }
        if root == nil || !(root!.lowercased().hasPrefix("https://") || root!.lowercased().hasPrefix("http://")) {
            var base = site.absoluteString
            if let cut = base.firstIndex(where: { $0 == "?" || $0 == "#" }) { base = String(base[..<cut]) }
            while base.hasSuffix("/") { base.removeLast() }
            root = base
        }
        guard let root else { return nil }
        let url = URL(string: "\(root)/wp-admin/options-general.php?page=activitypub&tab=following&resource=\(Parsing.percentEncode(actor.absoluteString))")
        return url.flatMap { Parsing.isWeb($0) ? $0 : nil }
    }

    /// The FEP-3b86 Follow template in a WebFinger reply, with any `&amp;` turned back into `&`.
    /// Only http and https templates count.
    public static func followTemplate(inWebFinger data: Data) -> String? {
        guard let wf = Parsing.webfingerLinks(data) else { return nil }
        for link in wf.links where (link["rel"] as? String) == followRel {
            guard let raw = link["template"] as? String else { continue }
            let template = raw.replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = template.lowercased()
            guard lower.hasPrefix("https://") || lower.hasPrefix("http://") else { continue }
            return template
        }
        return nil
    }

    /// Puts the percent-encoded actor address in place of the template's `{…}` variable
    /// (`{object}`, `{uri}`, or any other name). The actor must be an http or https address.
    public static func fill(template: String, actor: URL) -> URL? {
        guard Parsing.isWeb(actor) else { return nil }
        let encoded = Parsing.percentEncode(actor.absoluteString)
        let filled = template.replacing(/\{[^{}]*\}/) { _ in encoded }
        guard filled != template, let url = URL(string: filled), Parsing.isWeb(url) else { return nil }
        return url
    }
}
