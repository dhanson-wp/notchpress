import Foundation
import Testing
import NPCore
@testable import NPWordPress

@Suite struct PayloadTests {
    func site(_ edit: (inout SiteCapabilities) -> Void = { _ in }) -> Site {
        var caps = SiteCapabilities()
        caps.postFormats = [.standard, .status, .link]
        caps.taxonomies = [
            TaxonomyInfo(slug: "category", name: "Categories", restBase: "categories", hierarchical: true),
            TaxonomyInfo(slug: "post_tag", name: "Tags", restBase: "tags", hierarchical: false),
            TaxonomyInfo(slug: "place", name: "Places", restBase: "places", hierarchical: false),
        ]
        edit(&caps)
        var s = Fixtures.selfHosted
        s.capabilities = caps
        return s
    }

    func encoded(_ p: PostPayload) throws -> [String: JSONValue] {
        try #require(JSONDecoder().decode(JSONValue.self, from: p.jsonData()).objectValue)
    }

    func draft(_ edit: (inout Draft) -> Void = { _ in }) -> Draft {
        var d = Draft(format: .status)
        d.title = "Hello"
        d.excerpt = "Short"
        edit(&d)
        return d
    }

    @Test func basics() throws {
        let p = PostPayloadBuilder.payload(for: draft(), site: site(), content: "<!-- wp:paragraph --><p>x</p><!-- /wp:paragraph -->",
                                           termIDs: ["category": [3], "post_tag": [5, 6], "place": [9], "unknown": [1]],
                                           featuredMediaID: 44)
        let j = try encoded(p)
        #expect(j["title"]?.stringValue == "Hello")
        #expect(j["excerpt"]?.stringValue == "Short")
        #expect(j["content"]?.stringValue?.hasPrefix("<!-- wp:paragraph -->") == true)
        #expect(j["status"]?.stringValue == "publish")
        #expect(j["format"]?.stringValue == "status")
        #expect(j["sticky"]?.boolValue == false)
        #expect(j["featured_media"]?.intValue == 44)
        #expect(j["categories"]?.arrayValue?.compactMap(\.intValue) == [3])
        #expect(j["tags"]?.arrayValue?.compactMap(\.intValue) == [5, 6])
        #expect(j["places"]?.arrayValue?.compactMap(\.intValue) == [9])
        #expect(j["unknown"] == nil)
        #expect(j["date_gmt"] == nil)
        #expect(j["meta"] == nil)
        #expect(j[WPKeys.publicizeConnections] == nil)
    }

    @Test func noFeaturedImageClearsIt() throws {
        let j = try encoded(PostPayloadBuilder.payload(for: draft(), site: site(), content: "", termIDs: [:], featuredMediaID: nil))
        #expect(j["featured_media"]?.intValue == 0)
    }

    @Test func unsupportedFormatFallsBackToStandard() throws {
        let d = draft { $0.format = .gallery }
        let j = try encoded(PostPayloadBuilder.payload(for: d, site: site(), content: "", termIDs: [:], featuredMediaID: nil))
        #expect(j["format"]?.stringValue == "standard")
    }

    @Test(arguments: [
        (PublishIntent.draft, "draft"),
        (PublishIntent.publish, "publish"),
        (PublishIntent.privatePost, "private"),
    ])
    func intents(intent: PublishIntent, status: String) throws {
        let d = draft { $0.intent = intent }
        let j = try encoded(PostPayloadBuilder.payload(for: d, site: site(), content: "", termIDs: [:], featuredMediaID: nil))
        #expect(j["status"]?.stringValue == status)
        #expect(j["date_gmt"] == nil)
    }

    @Test func scheduleSendsGMTDate() throws {
        // 2026-12-24 15:30:00 UTC
        let date = Date(timeIntervalSince1970: 1_798_126_200)
        let d = draft { $0.intent = .schedule(date) }
        var s = site()
        s.capabilities.timezoneIdentifier = "America/Chicago"
        let j = try encoded(PostPayloadBuilder.payload(for: d, site: s, content: "", termIDs: [:], featuredMediaID: nil))
        #expect(j["status"]?.stringValue == "future")
        #expect(j["date_gmt"]?.stringValue == "2026-12-24T15:30:00")
    }

    @Test func noFeatureMetaWhenCapabilitiesOff() throws {
        let d = draft {
            $0.social.message = "Look"
            $0.seoTitle = "SEO"
            $0.activityPub.contentWarning = "cw"
            $0.newsletter.sendEmail = false
            $0.meta = ["mood": "happy", "jetpack_publicize_message": "sneaky"]
        }
        let j = try encoded(PostPayloadBuilder.payload(for: d, site: site(), content: "", termIDs: [:], featuredMediaID: nil))
        #expect(j["meta"] == nil)
        #expect(j[WPKeys.publicizeConnections] == nil)
    }

    @Test func socialOn() throws {
        let s = site {
            $0.hasJetpackSocial = true
            $0.socialConnections = [
                SocialConnection(id: "1", service: "mastodon", displayName: "M"),
                SocialConnection(id: "2", service: "bluesky", displayName: "B"),
                SocialConnection(id: "3", service: "linkedin", displayName: "L", enabledByDefault: false),
            ]
        }
        let d = draft {
            $0.social.message = "New post"
            $0.social.skippedConnectionIDs = ["2", "99"]
        }
        let j = try encoded(PostPayloadBuilder.payload(for: d, site: s, content: "", termIDs: [:], featuredMediaID: nil))
        #expect(j["meta"]?[WPKeys.publicizeEnabled]?.boolValue == true)
        #expect(j["meta"]?[WPKeys.publicizeMessage]?.stringValue == "New post")
        let conns = try #require(j[WPKeys.publicizeConnections]?.arrayValue)
        let pairs = conns.map { ($0["connection_id"]?.stringValue ?? "", $0["enabled"]?.boolValue ?? true) }
        #expect(pairs.map(\.0) == ["1", "2", "99"])
        #expect(pairs.map(\.1) == [true, false, false])
        #expect(j["meta"]?[WPKeys.newsletterAccess] == nil)
    }

    @Test func socialDisabledForPost() throws {
        let s = site { $0.hasJetpackSocial = true }
        let d = draft { $0.social.enabled = false }
        let j = try encoded(PostPayloadBuilder.payload(for: d, site: s, content: "", termIDs: [:], featuredMediaID: nil))
        #expect(j["meta"]?[WPKeys.publicizeEnabled]?.boolValue == false)
    }

    @Test(arguments: [(true, NewsletterAccess.everybody), (false, NewsletterAccess.paidSubscribers), (true, NewsletterAccess.subscribers)])
    func newsletterOn(send: Bool, access: NewsletterAccess) throws {
        let s = site { $0.hasNewsletter = true }
        let d = draft { $0.newsletter.sendEmail = send; $0.newsletter.access = access }
        let j = try encoded(PostPayloadBuilder.payload(for: d, site: s, content: "", termIDs: [:], featuredMediaID: nil))
        #expect(j["meta"]?[WPKeys.newsletterAccess]?.stringValue == access.rawValue)
        #expect(j["meta"]?[WPKeys.dontEmailSubscribers]?.boolValue == !send)
    }

    @Test func seoOn() throws {
        let s = site { $0.hasJetpackSEO = true }
        let d = draft { $0.seoTitle = "Better title"; $0.seoDescription = "About this" }
        let j = try encoded(PostPayloadBuilder.payload(for: d, site: s, content: "", termIDs: [:], featuredMediaID: nil))
        #expect(j["meta"]?[WPKeys.seoTitle]?.stringValue == "Better title")
        #expect(j["meta"]?[WPKeys.seoDescription]?.stringValue == "About this")
    }

    @Test(arguments: [(ActivityPubOptions.Visibility.public, ""), (.quietPublic, "quiet_public"), (.local, "local")])
    func activityPubOn(visibility: ActivityPubOptions.Visibility, expected: String) throws {
        let s = site { $0.hasActivityPub = true }
        let d = draft { $0.activityPub.contentWarning = "Spoilers"; $0.activityPub.visibility = visibility }
        let j = try encoded(PostPayloadBuilder.payload(for: d, site: s, content: "", termIDs: [:], featuredMediaID: nil))
        #expect(j["meta"]?[WPKeys.activityPubContentWarning]?.stringValue == "Spoilers")
        #expect(j["meta"]?[WPKeys.activityPubVisibility]?.stringValue == expected)
    }

    @Test func customMetaPassthroughOnlyForRegisteredKeys() throws {
        let s = site {
            $0.metaFields = [MetaField(key: "mood", kind: .string), MetaField(key: "rating", kind: .integer)]
            $0.hasJetpackSEO = true
        }
        let d = draft {
            $0.meta = ["mood": "happy", "rating": 4, "unregistered": "x", WPKeys.seoTitle: "from meta"]
            $0.seoTitle = "from field"
        }
        let j = try encoded(PostPayloadBuilder.payload(for: d, site: s, content: "", termIDs: [:], featuredMediaID: nil))
        let meta = try #require(j["meta"]?.objectValue)
        #expect(meta["mood"]?.stringValue == "happy")
        #expect(meta["rating"]?.intValue == 4)
        #expect(meta["unregistered"] == nil)
        #expect(meta[WPKeys.seoTitle]?.stringValue == "from field")
    }

    @Test func updatePayloadOmitsUnsetFields() throws {
        let j = try encoded(PostPayload(status: "draft"))
        #expect(j.keys.sorted() == ["status"])
    }
}
