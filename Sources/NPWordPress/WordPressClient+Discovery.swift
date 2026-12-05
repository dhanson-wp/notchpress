import Foundation
import NPCore

extension WordPressClient {
    /// Reads what the site supports. Only a failed sign-in (or no connection at all) on the
    /// first request fails discovery; anything else that fails reads as "not available".
    public func discoverCapabilities() async throws -> SiteCapabilities {
        // First request doubles as the sign-in check.
        let me: JSONValue?
        do {
            me = try await send("GET", "wp/v2", "users/me", query: [URLQueryItem(name: "context", value: "edit")])
        } catch let error as WordPressError {
            switch error {
            case .signedOut, .unreachable, .misconfiguredSite: throw error
            default: me = nil
            }
        }

        async let schemaJSON = optional { try await postsSchema() }
        async let taxonomiesJSON = optional {
            try await send("GET", "wp/v2", "taxonomies", query: [URLQueryItem(name: "type", value: "post")])
        }
        async let siteInfoJSON = optional {
            switch site.kind {
            case .wpcom: try await send("GET", "rest/v1.1", "")
            case .selfHosted: try await send("GET", "", "")
            }
        }
        let schema = await schemaJSON
        let taxonomies = await taxonomiesJSON
        let siteInfo = await siteInfoJSON

        var caps = SiteCapabilities()
        let signals = FeatureSignals(kind: site.kind, schema: schema, siteInfo: siteInfo)

        caps.postFormats = Self.postFormats(from: schema)
        caps.taxonomies = taxonomies.map(Self.taxonomies(from:)) ?? TaxonomyDefaults.core
        caps.metaFields = Self.metaFields(from: schema)
        caps.hasJetpack = signals.hasJetpack
        caps.hasJetpackSocial = signals.hasSocial
        caps.hasNewsletter = signals.hasNewsletter
        caps.hasVideoPress = signals.hasVideoPress
        caps.hasJetpackSEO = signals.hasSEO
        caps.hasActivityPub = signals.hasActivityPub

        let userCaps = me?["capabilities"]?.objectValue ?? siteInfo?["capabilities"]?.objectValue ?? [:]
        if let v = userCaps["publish_posts"]?.flexBool { caps.canPublish = v }
        if let v = userCaps["upload_files"]?.flexBool { caps.canUploadFiles = v }

        // Timezone: the REST index (self-hosted) or v1.1 options (WordPress.com), then settings.
        let tzSource = site.kind == .wpcom ? siteInfo?["options"] : siteInfo
        var tzName = (tzSource?["timezone_string"] ?? tzSource?["timezone"])?.flexString
        var offset = tzSource?["gmt_offset"]?.flexDouble
        if Self.validTimeZone(tzName) == nil, offset == nil,
           let settings = await optional({ try await send("GET", "wp/v2", "settings") }) {
            tzName = settings["timezone"]?.flexString ?? settings["timezone_string"]?.flexString
            offset = settings["gmt_offset"]?.flexDouble
        }
        if let name = Self.validTimeZone(tzName) {
            caps.timezoneIdentifier = name
        } else if let hours = tzName.flatMap(Self.utcOffsetHours) {
            caps.gmtOffsetHours = hours
        }
        if let offset { caps.gmtOffsetHours = offset }
        if let name = caps.timezoneIdentifier, let tz = TimeZone(identifier: name) {
            caps.gmtOffsetHours = Double(tz.secondsFromGMT()) / 3600
        }

        if caps.hasJetpackSocial {
            caps.socialConnections = await optional { try await socialConnections() } ?? []
        }
        return caps
    }

    /// Runs a request whose failure just means "not available".
    func optional<T: Sendable>(_ body: @Sendable () async throws -> T) async -> T? {
        try? await body()
    }

    /// `OPTIONS wp/v2/posts`, falling back to `GET ?_method=OPTIONS` for hosts that block OPTIONS.
    func postsSchema() async throws -> JSONValue {
        do {
            return try await send("OPTIONS", "wp/v2", "posts")
        } catch WordPressError.signedOut(let m) {
            throw WordPressError.signedOut(message: m)
        } catch {
            return try await send("GET", "wp/v2", "posts", query: [URLQueryItem(name: "_method", value: "OPTIONS")])
        }
    }

    static func postFormats(from schema: JSONValue?) -> [PostFormat] {
        let values = schema?["schema"]?["properties"]?["format"]?["enum"]?.arrayValue?.compactMap(\.stringValue) ?? []
        var formats = values.compactMap(PostFormat.init(rawValue:))
        if !formats.contains(.standard) { formats.insert(.standard, at: 0) }
        return formats
    }

    static func taxonomies(from json: JSONValue) -> [TaxonomyInfo] {
        let entries: [(String, JSONValue)]
        if let obj = json.objectValue {
            entries = obj.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        } else {
            entries = (json.arrayValue ?? []).map { ($0["slug"]?.flexString ?? "", $0) }
        }
        var out: [TaxonomyInfo] = []
        for (key, value) in entries {
            let slug = value["slug"]?.flexString ?? key
            guard !slug.isEmpty, slug != "post_format",
                  value["show_in_rest"]?.flexBool ?? true,
                  let restBase = value["rest_base"]?.flexString, !restBase.isEmpty else { continue }
            if let types = value["types"]?.arrayValue?.compactMap(\.stringValue), !types.isEmpty, !types.contains("post") { continue }
            out.append(TaxonomyInfo(slug: slug, name: HTMLText.plain(value["name"]?.flexString ?? slug), restBase: restBase,
                                    hierarchical: value["hierarchical"]?.flexBool ?? false))
        }
        // Categories, then tags, then the rest by name.
        let order = ["category": 0, "post_tag": 1]
        return out.sorted { (order[$0.slug] ?? 2, $0.name) < (order[$1.slug] ?? 2, $1.name) }
    }

    static func metaFields(from schema: JSONValue?) -> [MetaField] {
        guard let props = schema?["schema"]?["properties"]?["meta"]?["properties"]?.objectValue else { return [] }
        return props.keys.sorted().compactMap { key in
            guard !WPKeys.handledMetaKeys.contains(key), !key.hasPrefix("_wpas_") else { return nil }
            let def = props[key]
            let typeNames: [String] = def?["type"]?.arrayValue?.compactMap(\.stringValue) ?? [def?["type"]?.stringValue].compactMap { $0 }
            let kind = typeNames.compactMap { MetaField.Kind(rawValue: $0) }.first ?? .string
            let title = (def?["title"] ?? def?["description"])?.stringValue?.nilIfEmpty
            return MetaField(key: key, kind: kind, title: title)
        }
    }

    static func validTimeZone(_ name: String?) -> String? {
        guard let name, !name.isEmpty, !name.uppercased().hasPrefix("UTC"), TimeZone(identifier: name) != nil else { return nil }
        return name
    }

    /// "UTC+5.5" or "UTC-3" (WordPress's manual offsets) to hours.
    static func utcOffsetHours(_ name: String) -> Double? {
        guard name.uppercased().hasPrefix("UTC") else { return nil }
        let rest = name.dropFirst(3)
        return rest.isEmpty ? 0 : Double(rest)
    }
}

/// Reads feature flags from the posts schema and the site's own description.
///
/// Registered meta keys in the posts schema are the most direct sign a feature is usable, and they
/// look the same on both site kinds. The REST index (self-hosted) and v1.1 site record (WordPress.com)
/// fill in when the schema isn't available.
struct FeatureSignals {
    let hasJetpack: Bool
    let hasSocial: Bool
    let hasNewsletter: Bool
    let hasVideoPress: Bool
    let hasSEO: Bool
    let hasActivityPub: Bool

    init(kind: SiteKind, schema: JSONValue?, siteInfo: JSONValue?) {
        let props = schema?["schema"]?["properties"]?.objectValue
        let meta = props?["meta"]?["properties"]?.objectValue ?? [:]
        let haveSchema = props != nil

        switch kind {
        case .selfHosted:
            let namespaces = Set(siteInfo?["namespaces"]?.arrayValue?.compactMap(\.stringValue) ?? [])
            let routes = Set(siteInfo?["routes"]?.objectValue?.keys.map { $0 } ?? [])
            hasJetpack = namespaces.contains("jetpack/v4")
            hasVideoPress = namespaces.contains("videopress/v1") || routes.contains("/wpcom/v2/videopress/meta")
            let socialRoute = routes.contains("/wpcom/v2/publicize/connections")
            hasSocial = (props?[WPKeys.publicizeConnections] != nil || meta[WPKeys.publicizeMessage] != nil)
                || (!haveSchema && socialRoute)
            hasNewsletter = meta[WPKeys.newsletterAccess] != nil
            hasSEO = meta[WPKeys.seoTitle] != nil
            hasActivityPub = meta[WPKeys.activityPubContentWarning] != nil
                || (!haveSchema && namespaces.contains("activitypub/1.0"))

        case .wpcom:
            // Every site reached through public-api.wordpress.com has Jetpack features.
            hasJetpack = true
            let modules = Set(siteInfo?["jetpack_modules"]?.arrayValue?.compactMap(\.stringValue) ?? [])
            let options = siteInfo?["options"]
            hasVideoPress = options?["videopress_enabled"]?.flexBool ?? false || modules.contains("videopress")
            let socialOff = options?["publicize_permanently_disabled"]?.flexBool ?? false
            hasSocial = !socialOff && ((props?[WPKeys.publicizeConnections] != nil || meta[WPKeys.publicizeMessage] != nil)
                || (!haveSchema && (modules.contains("publicize") || siteInfo?["jetpack"]?.flexBool == false)))
            hasNewsletter = meta[WPKeys.newsletterAccess] != nil || (!haveSchema && modules.contains("subscriptions"))
            hasSEO = meta[WPKeys.seoTitle] != nil || (!haveSchema && modules.contains("seo-tools"))
            hasActivityPub = meta[WPKeys.activityPubContentWarning] != nil
        }
    }
}
