import Foundation
import NPCore

/// Post meta keys and fields NotchPress sets itself. Sources are in `docs/wordpress-api-notes.md`.
public enum WPKeys {
    // Jetpack Social (publicize package).
    public static let publicizeEnabled = "jetpack_publicize_feature_enabled"
    public static let publicizeMessage = "jetpack_publicize_message"
    /// A post field, not meta: `[{ "connection_id": "123", "enabled": false }]`.
    public static let publicizeConnections = "jetpack_publicize_connections"
    // Newsletter (subscriptions block).
    public static let newsletterAccess = "_jetpack_newsletter_access"
    public static let dontEmailSubscribers = "_jetpack_dont_email_post_to_subs"
    // Jetpack SEO tools.
    public static let seoTitle = "jetpack_seo_html_title"
    public static let seoDescription = "advanced_seo_description"
    // ActivityPub plugin.
    public static let activityPubContentWarning = "activitypub_content_warning"
    public static let activityPubVisibility = "activitypub_content_visibility"

    /// Meta keys that never show up as generic custom fields: the ones above plus
    /// bookkeeping keys the plugins manage on their own.
    public static let handledMetaKeys: Set<String> = [
        publicizeEnabled, publicizeMessage, newsletterAccess, dontEmailSubscribers,
        seoTitle, seoDescription, activityPubContentWarning, activityPubVisibility,
        "jetpack_social_options", "jetpack_social_post_already_shared", "jetpack_post_was_ever_published",
        "_jetpack_newsletter_tier_id", "_jetpack_memberships_contains_paywalled_content",
        "_jetpack_memberships_contains_paid_content", "footnotes",
    ]
}

/// One Jetpack Social connection choice for a post.
public struct PublicizeConnectionChoice: Encodable, Sendable, Hashable {
    public var connectionID: String
    public var enabled: Bool
    public init(connectionID: String, enabled: Bool) { self.connectionID = connectionID; self.enabled = enabled }
    enum CodingKeys: String, CodingKey { case connectionID = "connection_id", enabled }
}

/// The JSON body for creating or updating a post through `wp/v2/posts`.
/// Nil fields are left out, so an update only touches what's set.
public struct PostPayload: Encodable, Sendable, Hashable {
    public var title: String?
    public var content: String?
    public var excerpt: String?
    public var status: String?
    public var format: String?
    public var sticky: Bool?
    /// 0 removes the featured image.
    public var featuredMedia: Int?
    /// GMT, `yyyy-MM-ddTHH:mm:ss` with no zone suffix.
    public var dateGMT: String?
    /// Term ids keyed by the taxonomy's REST field name, such as `categories` or `tags`.
    public var terms: [String: [Int]]
    public var meta: [String: JSONValue]
    public var publicizeConnections: [PublicizeConnectionChoice]?

    public init(title: String? = nil, content: String? = nil, excerpt: String? = nil, status: String? = nil,
                format: String? = nil, sticky: Bool? = nil, featuredMedia: Int? = nil, dateGMT: String? = nil,
                terms: [String: [Int]] = [:], meta: [String: JSONValue] = [:],
                publicizeConnections: [PublicizeConnectionChoice]? = nil) {
        self.title = title; self.content = content; self.excerpt = excerpt; self.status = status
        self.format = format; self.sticky = sticky; self.featuredMedia = featuredMedia; self.dateGMT = dateGMT
        self.terms = terms; self.meta = meta; self.publicizeConnections = publicizeConnections
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encodeIfPresent(title, forKey: Key("title"))
        try c.encodeIfPresent(content, forKey: Key("content"))
        try c.encodeIfPresent(excerpt, forKey: Key("excerpt"))
        try c.encodeIfPresent(status, forKey: Key("status"))
        try c.encodeIfPresent(format, forKey: Key("format"))
        try c.encodeIfPresent(sticky, forKey: Key("sticky"))
        try c.encodeIfPresent(featuredMedia, forKey: Key("featured_media"))
        try c.encodeIfPresent(dateGMT, forKey: Key("date_gmt"))
        for (field, ids) in terms.sorted(by: { $0.key < $1.key }) {
            try c.encode(ids, forKey: Key(field))
        }
        if !meta.isEmpty { try c.encode(meta, forKey: Key("meta")) }
        try c.encodeIfPresent(publicizeConnections, forKey: Key(WPKeys.publicizeConnections))
    }

    /// The payload as JSON bytes.
    public func jsonData() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try e.encode(self)
    }
}

/// Builds a `PostPayload` from a draft, sending only what the site supports.
public enum PostPayloadBuilder {
    public static func payload(for draft: Draft, site: Site, content: String, termIDs: [String: [Int]],
                               featuredMediaID: Int?) -> PostPayload {
        let caps = site.capabilities
        var p = PostPayload()
        p.title = draft.title
        p.content = content
        p.excerpt = draft.excerpt
        p.status = draft.intent.wpStatus
        if case .schedule(let date) = draft.intent { p.dateGMT = WPDate.gmtString(date) }
        p.format = caps.postFormats.contains(draft.format) ? draft.format.rawValue : PostFormat.standard.rawValue
        p.sticky = draft.sticky
        p.featuredMedia = featuredMediaID ?? 0

        let taxonomies = caps.taxonomies + TaxonomyDefaults.core.filter { core in !caps.taxonomies.contains { $0.slug == core.slug } }
        for (slug, ids) in termIDs {
            guard let tax = taxonomies.first(where: { $0.slug == slug }) else { continue }
            p.terms[tax.restBase] = ids
        }

        // Custom fields first, so the ones NotchPress manages always win.
        let allowed = Set(caps.metaFields.map(\.key))
        for (key, value) in draft.meta where allowed.contains(key) && !WPKeys.handledMetaKeys.contains(key) {
            p.meta[key] = value
        }

        if caps.hasJetpackSocial {
            p.meta[WPKeys.publicizeEnabled] = .bool(draft.social.enabled)
            p.meta[WPKeys.publicizeMessage] = .string(draft.social.message)
            p.publicizeConnections = connectionChoices(draft.social, known: caps.socialConnections)
        }
        if caps.hasNewsletter {
            p.meta[WPKeys.newsletterAccess] = .string(draft.newsletter.access.rawValue)
            p.meta[WPKeys.dontEmailSubscribers] = .bool(!draft.newsletter.sendEmail)
        }
        if caps.hasJetpackSEO {
            p.meta[WPKeys.seoTitle] = .string(draft.seoTitle)
            p.meta[WPKeys.seoDescription] = .string(draft.seoDescription)
        }
        if caps.hasActivityPub {
            p.meta[WPKeys.activityPubContentWarning] = .string(draft.activityPub.contentWarning)
            p.meta[WPKeys.activityPubVisibility] = .string(activityPubVisibility(draft.activityPub.visibility))
        }
        return p
    }

    /// The ActivityPub plugin stores "public" as an empty string.
    static func activityPubVisibility(_ v: ActivityPubOptions.Visibility) -> String {
        switch v {
        case .public: ""
        case .quietPublic: "quiet_public"
        case .local: "local"
        }
    }

    /// Skipped connections are sent as off. Connections that are on by default are sent as on,
    /// so un-skipping one on a later update takes effect. Unknown defaults are left to the site.
    static func connectionChoices(_ social: SocialOptions, known: [SocialConnection]) -> [PublicizeConnectionChoice] {
        var out: [PublicizeConnectionChoice] = []
        var seen = Set<String>()
        for c in known {
            seen.insert(c.id)
            if social.skippedConnectionIDs.contains(c.id) {
                out.append(.init(connectionID: c.id, enabled: false))
            } else if c.enabledByDefault {
                out.append(.init(connectionID: c.id, enabled: true))
            }
        }
        for id in social.skippedConnectionIDs.sorted() where !seen.contains(id) {
            out.append(.init(connectionID: id, enabled: false))
        }
        return out
    }
}
