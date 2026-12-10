import Foundation
import Testing
import NPCore
@testable import NPWordPress

enum DiscoveryJSON {
    static let me = #"{"id":1,"name":"Derek","capabilities":{"publish_posts":true,"upload_files":false}}"#
    static let schema = #"""
    {"schema":{"properties":{
      "format":{"type":"string","enum":["standard","aside","status","link","made-up"]},
      "jetpack_publicize_connections":{"type":"array"},
      "meta":{"type":"object","properties":{
        "jetpack_publicize_message":{"type":"string"},
        "jetpack_publicize_feature_enabled":{"type":"boolean"},
        "jetpack_social_options":{"type":"object"},
        "_jetpack_newsletter_access":{"type":"string"},
        "_jetpack_dont_email_post_to_subs":{"type":"boolean"},
        "jetpack_seo_html_title":{"type":"string"},
        "advanced_seo_description":{"type":"string"},
        "activitypub_content_warning":{"type":"string"},
        "activitypub_content_visibility":{"type":"string"},
        "footnotes":{"type":"string"},
        "mood":{"type":["string","null"],"description":"How it felt"},
        "rating":{"type":"integer"}
      }}
    }}}
    """#
    static let taxonomies = #"""
    {"post_tag":{"name":"Tags","slug":"post_tag","rest_base":"tags","hierarchical":false,"types":["post"]},
     "category":{"name":"Categories","slug":"category","rest_base":"categories","hierarchical":true,"types":["post"]},
     "place":{"name":"Places","slug":"place","rest_base":"places","hierarchical":false,"types":["post"]},
     "nav":{"name":"Hidden","slug":"nav","rest_base":"","types":["post"]}}
    """#
    static let index = #"""
    {"name":"Example","gmt_offset":"-6","timezone_string":"America/Chicago",
     "namespaces":["wp/v2","jetpack/v4","wpcom/v2","videopress/v1","activitypub/1.0"],
     "routes":{"/wpcom/v2/publicize/connections":{}}}
    """#
    static let connections = #"[{"connection_id":"7","service_name":"mastodon","display_name":"@d@m.s"}]"#
}

@Suite struct DiscoveryTests {
    @Test func selfHostedFull() async throws {
        let stub = Stub(routes: [
            "GET /wp/v2/users/me": .json(DiscoveryJSON.me),
            "OPTIONS /wp/v2/posts": .json(DiscoveryJSON.schema),
            "GET /wp/v2/taxonomies": .json(DiscoveryJSON.taxonomies),
            "GET /wp-json": .json(DiscoveryJSON.index),
            "GET /wpcom/v2/publicize/connections": .json(DiscoveryJSON.connections),
        ])
        let caps = try await Fixtures.client(Fixtures.selfHosted, stub).discoverCapabilities()
        #expect(caps.postFormats == [.standard, .aside, .status, .link])
        #expect(caps.taxonomies.map(\.slug) == ["category", "post_tag", "place"])
        #expect(caps.taxonomies.last?.restBase == "places")
        #expect(caps.metaFields == [MetaField(key: "mood", kind: .string, title: "How it felt"), MetaField(key: "rating", kind: .integer)])
        #expect(caps.hasJetpack)
        #expect(caps.hasJetpackSocial)
        #expect(caps.hasNewsletter)
        #expect(caps.hasJetpackSEO)
        #expect(caps.hasActivityPub)
        #expect(caps.hasVideoPress)
        #expect(caps.socialConnections.map(\.id) == ["7"])
        #expect(caps.canPublish)
        #expect(!caps.canUploadFiles)
        #expect(caps.timezoneIdentifier == "America/Chicago")
        #expect(stub.requests.first?.url.path.hasSuffix("/users/me") == true)
    }

    @Test func plainSiteWithEverythingElseFailing() async throws {
        let stub = Stub(routes: [
            "GET /wp/v2/users/me": .json(DiscoveryJSON.me),
            "OPTIONS /wp/v2/posts": .json(#"{"code":"x","message":"boom","data":{"status":500}}"#, status: 500),
            "GET /wp/v2/posts": .fail(.timedOut),
            "GET /wp/v2/taxonomies": .json("<html>nope</html>"),
            "GET /wp/v2/settings": .json(#"{"code":"rest_forbidden","message":"no","data":{"status":403}}"#, status: 403),
        ])
        let caps = try await Fixtures.client(Fixtures.selfHosted, stub).discoverCapabilities()
        #expect(caps.postFormats == [.standard])
        #expect(caps.taxonomies.map(\.slug) == ["category", "post_tag"])
        #expect(caps.metaFields.isEmpty)
        #expect(!caps.hasJetpack && !caps.hasJetpackSocial && !caps.hasNewsletter)
        #expect(!caps.hasJetpackSEO && !caps.hasActivityPub && !caps.hasVideoPress)
        #expect(caps.socialConnections.isEmpty)
        #expect(caps.timezoneIdentifier == nil)
    }

    @Test func schemaFallsBackToMethodOverride() async throws {
        let stub = Stub { req in
            if req.method == "OPTIONS" { return .json(#"{"code":"blocked","message":"x","data":{"status":405}}"#, status: 405) }
            if req.url.path.hasSuffix("/users/me") { return .json(DiscoveryJSON.me) }
            if req.url.path.hasSuffix("/wp/v2/posts"), req.url.query?.contains("_method=OPTIONS") == true {
                return .json(DiscoveryJSON.schema)
            }
            return .json(#"{"code":"rest_no_route","message":"x","data":{"status":404}}"#, status: 404)
        }
        let caps = try await Fixtures.client(Fixtures.selfHosted, stub).discoverCapabilities()
        #expect(caps.hasNewsletter)
        #expect(caps.postFormats.contains(.link))
    }

    @Test func socialConnectionsFailureIsNotFatal() async throws {
        let stub = Stub(routes: [
            "GET /wp/v2/users/me": .json(DiscoveryJSON.me),
            "OPTIONS /wp/v2/posts": .json(DiscoveryJSON.schema),
            "GET /wpcom/v2/publicize/connections": .json(#"{"code":"x","message":"y","data":{"status":500}}"#, status: 500),
        ])
        let caps = try await Fixtures.client(Fixtures.selfHosted, stub).discoverCapabilities()
        #expect(caps.hasJetpackSocial)
        #expect(caps.socialConnections.isEmpty)
    }

    @Test func authFailureOnFirstRequestThrows() async {
        let stub = Stub(routes: [
            "GET /wp/v2/users/me": .json(#"{"code":"incorrect_password","message":"Bad","data":{"status":401}}"#, status: 401),
        ])
        await #expect(throws: WordPressError.signedOut(message: "Bad")) {
            try await Fixtures.client(Fixtures.selfHosted, stub).discoverCapabilities()
        }
        #expect(stub.requests.count == 1)
    }

    @Test func firstRequestNonAuthFailureDegrades() async throws {
        let stub = Stub(routes: [
            "GET /wp/v2/users/me": .json(#"{"code":"rest_forbidden","message":"no","data":{"status":403}}"#, status: 403),
        ])
        let caps = try await Fixtures.client(Fixtures.selfHosted, stub).discoverCapabilities()
        #expect(caps.postFormats == [.standard])
    }

    @Test func wpcomSite() async throws {
        let site = #"""
        {"ID":12345,"jetpack":false,"jetpack_modules":[],
         "capabilities":{"publish_posts":false,"upload_files":true},
         "options":{"timezone":"","gmt_offset":5.5,"videopress_enabled":true}}
        """#
        let stub = Stub(routes: [
            "GET /wp/v2/sites/12345/users/me": .json(#"{"id":1}"#),
            "OPTIONS /wp/v2/sites/12345/posts": .json(DiscoveryJSON.schema),
            "GET /wp/v2/sites/12345/taxonomies": .json(DiscoveryJSON.taxonomies),
            "GET /rest/v1.1/sites/12345": .json(site),
            "GET /wpcom/v2/sites/12345/publicize/connections": .json(DiscoveryJSON.connections),
        ])
        let caps = try await Fixtures.client(Fixtures.wpcom, stub).discoverCapabilities()
        #expect(caps.hasJetpack)
        #expect(caps.hasVideoPress)
        #expect(caps.hasJetpackSocial && caps.hasNewsletter && caps.hasJetpackSEO && caps.hasActivityPub)
        #expect(caps.socialConnections.count == 1)
        #expect(!caps.canPublish)
        #expect(caps.canUploadFiles)
        #expect(caps.timezoneIdentifier == nil)
        #expect(caps.gmtOffsetHours == 5.5)
        #expect(stub.requests.allSatisfy { $0.headers["Authorization"] == "Bearer tok-123" })
    }

    @Test func wpcomModulesFallbackWhenSchemaMissing() async throws {
        let site = #"{"jetpack":true,"jetpack_modules":["publicize","subscriptions","seo-tools"],"options":{"timezone":"Europe/Berlin"}}"#
        let stub = Stub(routes: [
            "GET /wp/v2/sites/12345/users/me": .json(#"{"id":1}"#),
            "GET /rest/v1.1/sites/12345": .json(site),
        ])
        let caps = try await Fixtures.client(Fixtures.wpcom, stub).discoverCapabilities()
        #expect(caps.hasJetpackSocial && caps.hasNewsletter && caps.hasJetpackSEO)
        #expect(!caps.hasVideoPress && !caps.hasActivityPub)
        #expect(caps.timezoneIdentifier == "Europe/Berlin")
    }

    @Test func restRouteSiteIndex() async throws {
        let stub = Stub(routes: [
            "GET /wp/v2/users/me": .json(DiscoveryJSON.me),
            "GET /": .json(#"{"namespaces":["wp/v2","jetpack/v4"],"timezone_string":"","gmt_offset":-3}"#),
        ])
        let caps = try await Fixtures.client(Fixtures.restRoute, stub).discoverCapabilities()
        #expect(caps.hasJetpack)
        #expect(caps.gmtOffsetHours == -3)
    }
}

@Suite struct DecodingTests {
    let site: Site = {
        var s = Fixtures.selfHosted
        s.capabilities.timezoneIdentifier = "America/Chicago"
        s.capabilities.taxonomies = [
            TaxonomyInfo(slug: "category", name: "Categories", restBase: "categories", hierarchical: true),
            TaxonomyInfo(slug: "place", name: "Places", restBase: "places", hierarchical: false),
        ]
        return s
    }()

    func post(_ json: String) throws -> RemotePost {
        try Mapping.post(JSONDecoder().decode(JSONValue.self, from: Data(json.utf8)), site: site)
    }

    @Test func editContext() throws {
        let p = try post(#"""
        {"id":"12","status":"future","format":"link","link":"https://example.com/?p=12",
         "title":{"raw":"Raw & title","rendered":"Raw &amp; title"},
         "content":{"raw":"<!-- wp:paragraph -->","rendered":"<p></p>"},
         "excerpt":{"raw":"","rendered":"<p>Auto</p>"},
         "date":"2026-12-24T09:30:00","date_gmt":"2026-12-24T15:30:00",
         "modified_gmt":"2026-12-20T10:00:00","sticky":"1","featured_media":"0",
         "categories":[3,"4"],"places":[9],"meta":{"mood":"ok"}}
        """#)
        #expect(p.id == 12)
        #expect(p.format == .link)
        #expect(p.title == "Raw & title")
        #expect(p.rawContent == "<!-- wp:paragraph -->")
        #expect(p.excerpt == "")
        // Nothing in the content, so the list falls back to the rendered excerpt.
        #expect(p.snippet == "Auto")
        #expect(p.listTitle == "Raw & title")
        #expect(p.date == Date(timeIntervalSince1970: 1_798_126_200))
        #expect(p.sticky)
        #expect(p.featuredMediaID == nil)
        #expect(p.termIDs == ["category": [3, 4], "place": [9]])
        #expect(p.meta["mood"]?.stringValue == "ok")
    }

    @Test func untitledPostsShowTheirText() throws {
        let p = try post(#"""
        {"id":7,"status":"draft","format":"status","title":{"raw":"","rendered":""},
         "content":{"raw":"<!-- wp:paragraph -->\n<p>Sometimes you want to delete a post.</p>\n<!-- /wp:paragraph -->",
                    "rendered":"\n<p>Sometimes you want to delete a post.</p>\n<p>This is one &amp; done.</p><style>.x{}</style>"},
         "excerpt":{"raw":"","rendered":""}}
        """#)
        #expect(p.title == "")
        #expect(p.snippet == "Sometimes you want to delete a post. This is one & done.")
        #expect(p.listTitle == p.snippet)

        let long = try post(#"{"id":8,"status":"publish","content":{"rendered":"<p>\#(String(repeating: "word ", count: 60))</p>"}}"#)
        #expect(long.snippet.hasSuffix("…"))
        #expect(long.snippet.count <= 141)

        let empty = try post(#"{"id":9,"status":"publish","content":{"rendered":"<figure><img src=\"x.jpg\"></figure>"}}"#)
        #expect(empty.listTitle == "Untitled")
    }

    @Test func viewContextAndPlainStrings() throws {
        let p = try post(#"{"id":5,"status":"publish","title":{"rendered":"Tom &#8217;s &amp; more"},"content":{"rendered":"<p>x</p>"},"excerpt":"Plain","date":"2026-12-24T09:30:00","featured_media":7}"#)
        #expect(p.title == "Tom ’s & more")
        #expect(p.rawContent == "")
        #expect(p.excerpt == "Plain")
        // No date_gmt: read `date` in the site's zone (Chicago, UTC-6 in December).
        #expect(p.date == Date(timeIntervalSince1970: 1_798_126_200))
        #expect(p.featuredMediaID == 7)
        #expect(p.format == .standard)
    }

    @Test func missingFieldsAndStringTitle() throws {
        let p = try post(#"{"id":1,"title":"Just a string","format":"weird","date_gmt":null}"#)
        #expect(p.title == "Just a string")
        #expect(p.status == "publish")
        #expect(p.format == .standard)
        #expect(p.date == nil)
        #expect(p.termIDs.isEmpty)
    }

    @Test func noID() {
        #expect(throws: WordPressError.self) { try post(#"{"title":"x"}"#) }
    }

    @Test func dates() {
        let gmt = TimeZone(identifier: "UTC")!
        let expected = Date(timeIntervalSince1970: 1_798_126_200)
        #expect(WPDate.parse("2026-12-24T15:30:00", timeZone: gmt) == expected)
        #expect(WPDate.parse("2026-12-24 15:30:00", timeZone: gmt) == expected)
        #expect(WPDate.parse("2026-12-24T16:30:00+01:00", timeZone: gmt) == expected)
        #expect(WPDate.parse("2026-12-24T15:30:00.000Z", timeZone: gmt) == expected)
        #expect(WPDate.parse("0000-00-00 00:00:00", timeZone: gmt) == nil)
        #expect(WPDate.parse("", timeZone: gmt) == nil)
        #expect(WPDate.gmtString(expected) == "2026-12-24T15:30:00")
    }

    @Test func flexibleScalars() {
        #expect(JSONValue.string("42").flexInt == 42)
        #expect(JSONValue.string("4.0").flexInt == 4)
        #expect(JSONValue.number(3).flexString == "3")
        #expect(JSONValue.string("0").flexBool == false)
        #expect(JSONValue.number(1).flexBool == true)
        #expect(JSONValue.string("1,2, 3").flexIntArray == [1, 2, 3])
    }

    @Test func timezoneHelpers() {
        #expect(WordPressClient.utcOffsetHours("UTC+5.5") == 5.5)
        #expect(WordPressClient.utcOffsetHours("UTC-3") == -3)
        #expect(WordPressClient.validTimeZone("UTC+2") == nil)
        #expect(WordPressClient.validTimeZone("Europe/Paris") == "Europe/Paris")
    }
}
