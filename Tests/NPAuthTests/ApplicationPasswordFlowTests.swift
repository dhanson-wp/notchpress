import Foundation
import NPCore
import Testing
@testable import NPAuth

private func index(name: String = "My Blog", home: String = "https://example.com",
                   authorization: String? = "https://example.com/wp-admin/authorize-application.php") -> [String: Any] {
    var auth: Any = [Any]()  // WordPress sends `[]` when nothing is available.
    if let authorization {
        auth = ["application-passwords": ["endpoints": ["authorization": authorization]]]
    }
    return ["name": name, "url": home, "home": home, "namespaces": ["oembed/1.0", "wp/v2"], "authentication": auth]
}

@Suite struct NormalizationTests {
    @Test(arguments: [
        ("example.com", "https://example.com"),
        ("  Example.COM  ", "https://example.com"),
        ("https://example.com/", "https://example.com"),
        ("https://example.com/blog/", "https://example.com/blog"),
        ("example.com/blog", "https://example.com/blog"),
        ("http://example.com", "http://example.com"),
        ("HTTPS://Example.com/Blog/", "https://example.com/Blog"),
        ("https://example.com/wp-admin/", "https://example.com"),
        ("https://example.com/blog/wp-login.php?redirect_to=x", "https://example.com/blog"),
        ("https://example.com/wp-json/wp/v2/posts", "https://example.com"),
        ("https://example.com/#top", "https://example.com"),
        ("https://example.com:443/", "https://example.com"),
        ("localhost:8881", "https://localhost:8881"),
        ("http://mysite.local/", "http://mysite.local"),
        ("https://example.com/index.php", "https://example.com"),
    ])
    func normalizes(_ input: String, _ expected: String) throws {
        #expect(try ApplicationPasswordFlow.normalize(input).absoluteString == expected)
    }

    @Test(arguments: ["", "   ", "not a url", "ftp://example.com", "https://", "justaword", "https://user:pw@example.com"])
    func rejects(_ input: String) {
        #expect(throws: AuthError.invalidAddress) { try ApplicationPasswordFlow.normalize(input) }
    }
}

@Suite struct RESTRouteTests {
    @Test func prettyRoot() {
        let root = URL(string: "https://example.com/blog/wp-json/")!
        #expect(RESTRoute.url(apiRoot: root, route: "wp/v2/users/me", query: [URLQueryItem(name: "context", value: "edit")])
            .absoluteString == "https://example.com/blog/wp-json/wp/v2/users/me?context=edit")
        #expect(RESTRoute.url(apiRoot: root, route: "").absoluteString == "https://example.com/blog/wp-json/")
    }

    @Test func restRouteRoot() {
        let root = URL(string: "https://example.com/?rest_route=/")!
        let url = RESTRoute.url(apiRoot: root, route: "wp/v2/users/me", query: [URLQueryItem(name: "context", value: "edit")])
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(url.path() == "/")
        #expect(items.first { $0.name == "rest_route" }?.value == "/wp/v2/users/me")
        #expect(items.first { $0.name == "context" }?.value == "edit")
        #expect(RESTRoute.url(apiRoot: URL(string: "https://example.com/index.php?rest_route=/")!, route: "wp/v2/posts")
            .absoluteString == "https://example.com/index.php?rest_route=/wp/v2/posts")
    }

    @Test func linkHeaderParsing() {
        let base = URL(string: "https://example.com/")!
        #expect(ApplicationPasswordFlow.restRoot(
            fromLinkHeader: #"<https://example.com/wp-json/>; rel="https://api.w.org/""#, relativeTo: base)
            == URL(string: "https://example.com/wp-json/"))
        #expect(ApplicationPasswordFlow.restRoot(
            fromLinkHeader: #"<https://example.com/wp-json/wp/v2/pages/2>; rel="alternate"; type="application/json", <https://example.com/wp-json>; rel="https://api.w.org/""#,
            relativeTo: base) == URL(string: "https://example.com/wp-json/"))
        #expect(ApplicationPasswordFlow.restRoot(
            fromLinkHeader: #"<https://example.com/?rest_route=/>; rel="https://api.w.org/""#, relativeTo: base)
            == URL(string: "https://example.com/?rest_route=/"))
        #expect(ApplicationPasswordFlow.restRoot(fromLinkHeader: #"<https://example.com/?p=1>; rel=shortlink"#, relativeTo: base) == nil)
    }
}

@Suite struct DiscoveryTests {
    @Test func viaLinkHeader() async throws {
        let stub = StubbedSession { req in
            switch req.url.path() {
            case "/blog":
                return .html("<html></html>", headers: ["Link": #"<https://example.com/blog/wp-json/>; rel="https://api.w.org/""#])
            case "/blog/wp-json/":
                return .json(index(home: "https://example.com/blog"))
            default:
                return .notFound
            }
        }
        let site = try await ApplicationPasswordFlow(session: stub.session).discover("example.com/blog/")
        #expect(site.apiRoot == URL(string: "https://example.com/blog/wp-json/"))
        #expect(site.homeURL == URL(string: "https://example.com/blog"))
        #expect(site.name == "My Blog")
        #expect(site.authorizationEndpoint == URL(string: "https://example.com/wp-admin/authorize-application.php"))
        #expect(stub.requests.count == 2)
        // The index request asks for only the fields it needs.
        #expect(stub.requests[1].url.query()?.contains("_fields=") == true)
    }

    @Test func fallsBackToWPJSON() async throws {
        let stub = StubbedSession { req in
            switch req.url.path() {
            case "", "/": return .html("<html><link href='/wp-content/themes/x.css'></html>")
            case "/wp-json/": return .json(index())
            default: return .notFound
            }
        }
        let site = try await ApplicationPasswordFlow(session: stub.session).discover("https://example.com")
        #expect(site.apiRoot == URL(string: "https://example.com/wp-json/"))
        #expect(site.supportsApplicationPasswords)
    }

    @Test func fallsBackToRestRoute() async throws {
        let stub = StubbedSession { req in
            let q = URLComponents(url: req.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if q.first(where: { $0.name == "rest_route" })?.value == "/" { return .json(index(authorization: nil)) }
            if req.url.path().hasPrefix("/wp-json") { return .notFound }
            return .html("<html>plain</html>")
        }
        let flow = ApplicationPasswordFlow(session: stub.session)
        let site = try await flow.discover("example.com")
        #expect(site.apiRoot.absoluteString == "https://example.com/?rest_route=/")
        #expect(!site.supportsApplicationPasswords)
        #expect(flow.authorizationURL(for: site, state: "s") == nil)
        #expect(throws: AuthError.applicationPasswordsUnavailable(.disabled)) {
            try flow.requireAuthorizationURL(for: site, state: "s")
        }
        // A site at http with no Application Passwords is explained as an HTTPS problem.
        var http = site; http.homeURL = URL(string: "http://example.com")!
        #expect(throws: AuthError.applicationPasswordsUnavailable(.noHTTPS)) {
            try flow.requireAuthorizationURL(for: http, state: "s")
        }
    }

    @Test func followsRedirects() async throws {
        let stub = StubbedSession { req in
            switch (req.url.host(), req.url.path()) {
            case ("example.com", _): return .redirect(to: URL(string: "https://www.example.com/")!)
            case ("www.example.com", "/"):
                return .html("", headers: ["Link": #"<https://www.example.com/wp-json/>; rel="https://api.w.org/""#])
            case ("www.example.com", "/wp-json/"): return .json(index(home: "https://www.example.com"))
            default: return .notFound
            }
        }
        let site = try await ApplicationPasswordFlow(session: stub.session).discover("example.com")
        #expect(site.apiRoot == URL(string: "https://www.example.com/wp-json/"))
    }

    @Test func notWordPress() async {
        let stub = StubbedSession { _ in .html("<html>Hello</html>", status: 200) }
        await #expect(throws: AuthError.notWordPress) {
            try await ApplicationPasswordFlow(session: stub.session).discover("example.com")
        }
    }

    @Test func restAPIBlocked() async {
        let stub = StubbedSession { req in
            if req.url.path() == "/wp-json/" {
                return .json(["code": "rest_cannot_access", "message": "REST API disabled"], status: 401)
            }
            if req.url.query()?.contains("rest_route") == true {
                return .json(["code": "rest_cannot_access"], status: 401)
            }
            return .html("<html><script src='/wp-includes/js/x.js'></script></html>")
        }
        await #expect(throws: AuthError.restAPIUnavailable) {
            try await ApplicationPasswordFlow(session: stub.session).discover("example.com")
        }
    }

    @Test func unreachable() async {
        let stub = StubbedSession { _ in .unreachable }
        await #expect(throws: AuthError.cantReach(host: "nope.example")) {
            try await ApplicationPasswordFlow(session: stub.session).discover("nope.example")
        }
    }
}

@Suite struct ApprovalTests {
    let site = DiscoveredSite(homeURL: URL(string: "https://example.com")!, apiRoot: URL(string: "https://example.com/wp-json/")!,
                              name: "Blog", authorizationEndpoint: URL(string: "https://example.com/wp-admin/authorize-application.php")!)

    @Test func authorizationURL() throws {
        let url = try #require(ApplicationPasswordFlow().authorizationURL(for: site, state: "st8"))
        #expect(url.absoluteString.hasPrefix("https://example.com/wp-admin/authorize-application.php?"))
        let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .map { ($0.name, $0.value ?? "") })
        #expect(items["app_name"] == "NotchPress")
        #expect(items["app_id"] == ApplicationPasswordFlow.appID)
        #expect(UUID(uuidString: ApplicationPasswordFlow.appID) != nil)
        #expect(items["success_url"] == "notchpress://auth/app-password?state=st8")
        #expect(items["reject_url"] == "notchpress://auth/app-password?state=st8&rejected=1")
        // success_url is fully escaped so its own query survives.
        #expect(url.absoluteString.contains("success_url=notchpress%3A%2F%2Fauth%2Fapp-password%3Fstate%3Dst8&"))
    }

    @Test func parseSuccess() throws {
        let url = URL(string: "notchpress://auth/app-password?state=st8&site_url=https%3A%2F%2Fexample.com&user_login=derek&password=abcd%20efgh%20ijkl")!
        let approved = try ApplicationPasswordFlow().parseCallback(url, expectedState: "st8")
        #expect(approved.siteURL == URL(string: "https://example.com"))
        #expect(approved.username == "derek")
        #expect(approved.password == "abcd efgh ijkl")
        #expect(!String(describing: approved).contains("abcd"))
    }

    @Test func parseRejected() {
        let flow = ApplicationPasswordFlow()
        #expect(throws: AuthError.cancelled) {
            try flow.parseCallback(URL(string: "notchpress://auth/app-password?state=st8&rejected=1")!, expectedState: "st8")
        }
        #expect(throws: AuthError.cancelled) {
            try flow.parseCallback(URL(string: "notchpress://auth/app-password?state=st8&success=false")!, expectedState: "st8")
        }
    }

    @Test func parseStateMismatch() {
        #expect(throws: AuthError.stateMismatch) {
            try ApplicationPasswordFlow().parseCallback(
                URL(string: "notchpress://auth/app-password?state=evil&site_url=https://e.com&user_login=a&password=b")!,
                expectedState: "st8")
        }
    }

    @Test func makeSite() {
        let s = ApplicationPasswordFlow().makeSite(from: site, username: "derek")
        #expect(s.kind == .selfHosted)
        #expect(s.apiRoot == site.apiRoot)
        #expect(s.username == "derek")
        #expect(s.url == site.homeURL)
        #expect(s.name == "Blog")
        #expect(s.credentialKey == "site:\(s.id.uuidString)")
    }
}

@Suite struct VerifyTests {
    @Test func verifiesWithBasicAuth() async throws {
        let stub = StubbedSession { req in
            #expect(req.url.absoluteString == "https://example.com/wp-json/wp/v2/users/me?context=edit")
            #expect(req.headers["Authorization"] == "Basic " + Data("derek:abcdefghijkl".utf8).base64EncodedString())
            return .json(["id": 3, "name": "Derek", "capabilities": ["publish_posts": true, "upload_files": false]])
        }
        let user = try await ApplicationPasswordFlow(session: stub.session)
            .verify(apiRoot: URL(string: "https://example.com/wp-json/")!, username: "derek", password: "abcd efgh ijkl")
        #expect(user == VerifiedUser(id: 3, name: "Derek", canPublish: true, canUpload: false))
    }

    @Test func verifiesRestRouteRoot() async throws {
        let stub = StubbedSession { req in
            let q = URLComponents(url: req.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            #expect(q.first { $0.name == "rest_route" }?.value == "/wp/v2/users/me")
            #expect(q.first { $0.name == "context" }?.value == "edit")
            return .json(["id": 1, "name": "", "roles": ["contributor"]])
        }
        let user = try await ApplicationPasswordFlow(session: stub.session)
            .verify(apiRoot: URL(string: "https://example.com/?rest_route=/")!, username: "c", password: "pw")
        #expect(user == VerifiedUser(id: 1, name: "c", canPublish: false, canUpload: false))
    }

    @Test func wrongPassword() async {
        let stub = StubbedSession { _ in .json(["code": "incorrect_password", "message": "x"], status: 401) }
        await #expect(throws: AuthError.invalidCredentials) {
            try await ApplicationPasswordFlow(session: stub.session)
                .verify(apiRoot: URL(string: "https://example.com/wp-json/")!, username: "a", password: "b")
        }
    }

    @Test func headerStripped() async {
        let stub = StubbedSession { _ in .json(["code": "rest_not_logged_in"], status: 401) }
        await #expect(throws: AuthError.authorizationHeaderStripped) {
            try await ApplicationPasswordFlow(session: stub.session)
                .verify(apiRoot: URL(string: "https://example.com/wp-json/")!, username: "a", password: "b")
        }
    }

    @Test func refusesCrossHostRedirectWithCredentials() async {
        let stub = StubbedSession { req in
            if req.url.host() == "example.com" { return .redirect(to: URL(string: "https://evil.example.net/steal")!) }
            return .json(["id": 1, "name": "x"])
        }
        await #expect(throws: AuthError.restAPIUnavailable) {
            try await ApplicationPasswordFlow(session: stub.session)
                .verify(apiRoot: URL(string: "https://example.com/wp-json/")!, username: "a", password: "b")
        }
        #expect(!stub.requests.contains { $0.url.host() == "evil.example.net" })
    }

    @Test(arguments: [
        ("https://example.com/wp-json/", true),
        ("http://example.com/wp-json/", false),
        ("http://192.168.1.5/wp-json/", false),
        ("http://localhost:8881/wp-json/", true),
        ("http://127.0.0.1/wp-json/", true),
        ("http://[::1]:8080/wp-json/", true),
        ("http://mysite.local/wp-json/", true),
        ("http://mysite.test/wp-json/", true),
        ("http://mysite.localhost/wp-json/", true),
        ("http://local.example.com/wp-json/", false),
        ("ftp://example.com/", false),
    ])
    func httpRefusalRule(_ url: String, _ allowed: Bool) {
        #expect(ApplicationPasswordFlow.allowsCredentials(to: URL(string: url)!) == allowed)
    }

    @Test func refusesPlainHTTPBeforeSending() async {
        let stub = StubbedSession { _ in .json(["id": 1]) }
        await #expect(throws: AuthError.insecureConnection(host: "example.com")) {
            try await ApplicationPasswordFlow(session: stub.session)
                .verify(apiRoot: URL(string: "http://example.com/wp-json/")!, username: "a", password: "b")
        }
        #expect(stub.requests.isEmpty)
    }
}
