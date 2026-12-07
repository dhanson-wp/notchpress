import Foundation
import NPCore

/// A fediverse account a blog publishes from: the blog itself, or one of its authors.
public struct FediverseActor: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable, Hashable {
        /// The whole blog, as one account.
        case blog
        /// One person who writes there.
        case author
    }

    /// The actor's id, which is also the address to follow.
    public var url: URL
    /// `user@host`, with no leading `@`.
    public var handle: String
    public var displayName: String?
    public var iconURL: URL?
    public var kind: Kind

    public var id: URL { url }
    /// The handle as people write it: `@user@host`.
    public var mention: String { "@" + handle }

    public init(url: URL, handle: String, displayName: String? = nil, iconURL: URL? = nil, kind: Kind) {
        self.url = url; self.handle = handle; self.displayName = displayName; self.iconURL = iconURL; self.kind = kind
    }
}

/// What discovery learned about a blog: how to show it, where its feed is, and who to follow.
public struct BlogDiscovery: Sendable, Hashable {
    /// The blog's home page. For a handle, the home page of the handle's host.
    public var siteURL: URL
    public var siteName: String?
    public var siteIconURL: URL?
    /// Kept even when no actor turns up, because the Reader follows feeds.
    public var feedURL: URL?
    /// The blog actor first, then authors.
    public var actors: [FediverseActor]

    public init(siteURL: URL, siteName: String? = nil, siteIconURL: URL? = nil, feedURL: URL? = nil, actors: [FediverseActor] = []) {
        self.siteURL = siteURL; self.siteName = siteName; self.siteIconURL = siteIconURL; self.feedURL = feedURL; self.actors = actors
    }

    /// The host without `www.`, for display.
    public var host: String {
        let h = siteURL.host()?.lowercased() ?? siteURL.absoluteString
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }
}

/// What someone typed, pasted, or dropped.
public enum DiscoveryInput: Sendable, Hashable {
    case handle(user: String, host: String)
    case url(URL)
}

public enum DiscoveryError: Error, Equatable, Sendable {
    /// Not a web address and not a handle.
    case invalidInput
    /// Nothing answered at that address.
    case unreachable(host: String)
}

/// Sends one request. Tests swap in canned replies.
public protocol FediverseTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Whether a site can follow fediverse accounts, and anything the person should know first.
public enum FollowAvailability: Sendable, Equatable {
    /// `hint` is a line to show beside the control, such as a setting that has to be on.
    case available(hint: String?)
    case unavailable
}

public enum FollowOutcome: Sendable, Equatable {
    /// The follow was accepted.
    case following
    /// The follow was sent and is waiting for the other account to approve it.
    case requested
    /// The person finishes the follow on their own site, at this address.
    case handedOff(URL)
}

/// Follows a fediverse account from one of the person's sites. Today that is a hand-off to the
/// site's own Follow screen; a Client-to-Server follow can take its place behind this protocol.
public protocol FediverseFollower: Sendable {
    func availability(for site: Site) async -> FollowAvailability
    func follow(_ actor: FediverseActor, from site: Site) async throws -> FollowOutcome
}
