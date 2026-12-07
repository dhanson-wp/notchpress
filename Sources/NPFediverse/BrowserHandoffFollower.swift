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
        guard let template = await template(for: site.url), let url = Self.fill(template: template, actor: actor.url) else {
            throw FollowError.notAvailable
        }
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
        guard let origin = Parsing.origin(of: siteURL), let host = origin.host() else { return nil }
        let fetcher = Fetcher(transport: transport, limit: 2)
        for resource in [origin.absoluteString, "acct:\(host)@\(host)"] {
            guard let url = Parsing.webfingerURL(origin: origin, resource: resource),
                  let reply = await fetcher.get(url, .webfinger), reply.ok,
                  let template = Self.followTemplate(inWebFinger: reply.data) else { continue }
            return template
        }
        return nil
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
