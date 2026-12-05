import Foundation

/// How NotchPress signs in to a site.
public enum SiteKind: String, Codable, Sendable {
    /// WordPress.com and Jetpack-connected sites, reached through public-api.wordpress.com with an OAuth token.
    case wpcom
    /// Any WordPress 5.6+ site, reached at its own REST root with an Application Password.
    case selfHosted
}

public enum PostFormat: String, Codable, CaseIterable, Sendable, Identifiable {
    case standard, status, link, gallery, image, video, quote, aside, audio, chat
    public var id: String { rawValue }
}

public struct TaxonomyInfo: Codable, Hashable, Sendable, Identifiable {
    /// The taxonomy slug, such as `category`, `post_tag`, or `place`.
    public var slug: String
    public var name: String
    /// The REST route segment, such as `categories` or `tags`.
    public var restBase: String
    public var hierarchical: Bool
    public var id: String { slug }
    public init(slug: String, name: String, restBase: String, hierarchical: Bool) {
        self.slug = slug; self.name = name; self.restBase = restBase; self.hierarchical = hierarchical
    }
}

public struct MetaField: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case string, boolean, integer, number, array, object }
    public var key: String
    public var kind: Kind
    public var title: String?
    public var id: String { key }
    public init(key: String, kind: Kind, title: String? = nil) { self.key = key; self.kind = kind; self.title = title }
}

public struct SocialConnection: Codable, Hashable, Sendable, Identifiable {
    /// The connection id Jetpack Social uses when choosing where to share.
    public var id: String
    /// The service slug, such as `mastodon`, `bluesky`, `linkedin`, or `threads`.
    public var service: String
    public var displayName: String
    public var profilePictureURL: URL?
    /// Whether Jetpack shares to this connection unless told otherwise.
    public var enabledByDefault: Bool
    public init(id: String, service: String, displayName: String, profilePictureURL: URL? = nil, enabledByDefault: Bool = true) {
        self.id = id; self.service = service; self.displayName = displayName
        self.profilePictureURL = profilePictureURL; self.enabledByDefault = enabledByDefault
    }
}

/// What a site supports. Read once when a site is added, and refreshed on demand.
/// The composer only shows controls for things listed here.
public struct SiteCapabilities: Codable, Hashable, Sendable {
    public var postFormats: [PostFormat] = [.standard]
    public var taxonomies: [TaxonomyInfo] = []
    /// Custom fields registered with `show_in_rest` for posts, minus the ones NotchPress handles itself.
    public var metaFields: [MetaField] = []
    public var hasJetpack = false
    public var hasJetpackSocial = false
    public var hasNewsletter = false
    public var hasVideoPress = false
    public var hasJetpackSEO = false
    public var hasActivityPub = false
    public var socialConnections: [SocialConnection] = []
    public var canPublish = true
    public var canUploadFiles = true
    /// The site's IANA timezone name when it has one, such as `America/Chicago`.
    public var timezoneIdentifier: String?
    /// Offset from GMT in hours, used when the site has no named timezone.
    public var gmtOffsetHours: Double = 0
    public init() {}

    public var timeZone: TimeZone {
        if let id = timezoneIdentifier, let tz = TimeZone(identifier: id) { return tz }
        return TimeZone(secondsFromGMT: Int(gmtOffsetHours * 3600)) ?? .gmt
    }
}

public struct Site: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// The site's public home URL.
    public var url: URL
    public var kind: SiteKind
    /// WordPress.com blog id. Set for `.wpcom` sites.
    public var wpcomSiteID: Int?
    /// REST root with a trailing slash, such as `https://example.com/wp-json/`. Set for `.selfHosted` sites.
    public var apiRoot: URL?
    /// The WordPress username. Set for `.selfHosted` sites.
    public var username: String?
    /// The WordPress.com account this site was added from. Set for `.wpcom` sites.
    public var accountID: String?
    public var iconURL: URL?
    public var capabilities: SiteCapabilities
    public var capabilitiesUpdatedAt: Date?

    public init(id: UUID = UUID(), name: String, url: URL, kind: SiteKind, wpcomSiteID: Int? = nil,
                apiRoot: URL? = nil, username: String? = nil, accountID: String? = nil, iconURL: URL? = nil,
                capabilities: SiteCapabilities = .init(), capabilitiesUpdatedAt: Date? = nil) {
        self.id = id; self.name = name; self.url = url; self.kind = kind; self.wpcomSiteID = wpcomSiteID
        self.apiRoot = apiRoot; self.username = username; self.accountID = accountID; self.iconURL = iconURL
        self.capabilities = capabilities; self.capabilitiesUpdatedAt = capabilitiesUpdatedAt
    }

    public var host: String { url.host() ?? url.absoluteString }
    /// The Keychain account name for this site's secret.
    public var credentialKey: String {
        switch kind {
        case .wpcom: "wpcom:\(accountID ?? "default")"
        case .selfHosted: "site:\(id.uuidString)"
        }
    }
}

/// The secret used to call a site's API. Never written to disk outside the Keychain.
public enum SiteCredential: Sendable, Hashable {
    case bearer(token: String)
    case applicationPassword(username: String, password: String)
}

// Keep secrets out of logs, the debugger, and string interpolation.
extension SiteCredential: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        switch self {
        case .bearer: "SiteCredential.bearer(<redacted>)"
        case .applicationPassword(let username, _): "SiteCredential.applicationPassword(\(username), <redacted>)"
        }
    }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
