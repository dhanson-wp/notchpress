import Foundation
import NPCore
import Testing
@testable import NPAuth

private let customRedirect = URL(string: "notchpress://oauth/callback")!

@Suite struct WPComOAuthConfigTests {
    @Test func loadsFromInfo() throws {
        let config = try #require(WPComOAuthConfig.load(fromInfo: [
            "NPWPComClientID": "12345",
            "NPWPComClientSecret": "shh",
            "NPWPComRedirectURI": "notchpress://oauth/callback",
            "NPWPComBrokerURL": "",
        ]))
        #expect(config.clientID == "12345")
        #expect(config.clientSecret == "shh")
        #expect(config.redirectURI == customRedirect)
        #expect(config.brokerURL == nil)
        #expect(config.isUsable)
        #expect(!config.usesLoopbackRedirect)
    }

    @Test(arguments: ["", "  ", "$(NP_WPCOM_CLIENT_ID)", "${NP_WPCOM_CLIENT_ID}", "__WPCOM_CLIENT_ID__"])
    func placeholdersCountAsMissing(_ value: String) {
        #expect(WPComOAuthConfig.load(fromInfo: [
            "NPWPComClientID": value, "NPWPComRedirectURI": "notchpress://oauth/callback",
        ]) == nil)
        let config = WPComOAuthConfig.load(fromInfo: [
            "NPWPComClientID": "1", "NPWPComRedirectURI": "notchpress://oauth/callback",
            "NPWPComClientSecret": value, "NPWPComBrokerURL": value,
        ])
        #expect(config?.clientSecret == nil)
        #expect(config?.brokerURL == nil)
        #expect(config?.isUsable == false)
    }

    @Test func brokerOnlyIsUsable() throws {
        let config = try #require(WPComOAuthConfig.load(fromInfo: [
            "NPWPComClientID": "1", "NPWPComRedirectURI": "http://127.0.0.1:8765/callback",
            "NPWPComClientSecret": "$(NP_WPCOM_CLIENT_SECRET)", "NPWPComBrokerURL": "https://broker.example.com",
        ]))
        #expect(config.isUsable)
        #expect(config.usesLoopbackRedirect)
        let server = try #require(WPComOAuth(config: config).makeLoopbackServer())
        #expect(server.path == "/callback")
    }

    @Test func missingBundleKeys() {
        #expect(WPComOAuthConfig.load(fromInfo: [:]) == nil)
        // The test bundle has no NotchPress keys.
        #expect(WPComOAuthConfig.load(from: Bundle(for: StubURLProtocol.self)) == nil)
    }
}

@Suite struct WPComOAuthTests {
    let config = WPComOAuthConfig(clientID: "12345", clientSecret: "s3cret", redirectURI: customRedirect)

    @Test func authorizationURL() throws {
        let oauth = WPComOAuth(config: config)
        let url = oauth.authorizationURL(state: "abc.def")
        #expect(url.absoluteString ==
            "https://public-api.wordpress.com/oauth2/authorize?client_id=12345&redirect_uri=notchpress%3A%2F%2Foauth%2Fcallback&response_type=code&scope=global&state=abc.def")
    }

    @Test func stateCarriesChallenge() {
        let oauth = WPComOAuth(config: config, pkce: PKCEPair(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"))
        // RFC 7636 appendix B test vector.
        #expect(oauth.pkce.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        let state = oauth.makeState()
        #expect(state.hasSuffix(".E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"))
        #expect(oauth.makeState() != state)
    }

    @Test func parseCallbackSuccess() throws {
        let oauth = WPComOAuth(config: config)
        let code = try oauth.parseCallback(URL(string: "notchpress://oauth/callback?code=XYZ&state=s1")!, expectedState: "s1")
        #expect(code == "XYZ")
        let loopback = try oauth.parseCallback(URL(string: "http://127.0.0.1:8765/callback?state=s1&code=Q")!, expectedState: "s1")
        #expect(loopback == "Q")
    }

    @Test func parseCallbackDenied() {
        let oauth = WPComOAuth(config: config)
        #expect(throws: AuthError.cancelled) {
            try oauth.parseCallback(URL(string: "notchpress://oauth/callback?error=access_denied&state=s1")!, expectedState: "s1")
        }
        #expect(throws: AuthError.oauthError(code: "invalid_scope")) {
            try oauth.parseCallback(URL(string: "notchpress://oauth/callback?error=invalid_scope&state=s1")!, expectedState: "s1")
        }
        #expect(AuthError.cancelled.errorDescription?.contains("cancelled") == true)
    }

    @Test func parseCallbackStateMismatch() {
        let oauth = WPComOAuth(config: config)
        #expect(throws: AuthError.stateMismatch) {
            try oauth.parseCallback(URL(string: "notchpress://oauth/callback?code=X&state=other")!, expectedState: "s1")
        }
        #expect(throws: AuthError.stateMismatch) {
            try oauth.parseCallback(URL(string: "notchpress://oauth/callback?code=X")!, expectedState: "s1")
        }
        #expect(throws: AuthError.invalidCallback) {
            try oauth.parseCallback(URL(string: "notchpress://oauth/callback?state=s1")!, expectedState: "s1")
        }
    }

    @Test func exchangeDirect() async throws {
        let stub = StubbedSession { _ in
            .json(["access_token": "TOKEN", "token_type": "bearer", "blog_id": "0", "blog_url": "", "scope": "global"])
        }
        let token = try await WPComOAuth(config: config, session: stub.session).exchange(code: "the code")
        #expect(token == "TOKEN")
        let req = try #require(stub.requests.first)
        #expect(req.url == WPComOAuth.tokenEndpoint)
        #expect(req.method == "POST")
        #expect(req.headers["Content-Type"] == "application/x-www-form-urlencoded")
        #expect(req.formFields == [
            "client_id": "12345", "client_secret": "s3cret", "redirect_uri": "notchpress://oauth/callback",
            "code": "the code", "grant_type": "authorization_code",
        ])
    }

    @Test func exchangeDirectFailure() async {
        let stub = StubbedSession { _ in .json(["error": "invalid_grant", "error_description": "bad code"], status: 400) }
        await #expect(throws: AuthError.tokenExchangeFailed(code: "invalid_grant")) {
            try await WPComOAuth(config: config, session: stub.session).exchange(code: "x")
        }
    }

    @Test func exchangeViaBroker() async throws {
        let broker = WPComOAuthConfig(clientID: "12345", redirectURI: customRedirect,
                                      brokerURL: URL(string: "https://broker.example.com/wpcom")!)
        let stub = StubbedSession { _ in .json(["access_token": "BROKERED", "blog_id": 7, "scope": "global"]) }
        let oauth = WPComOAuth(config: broker, session: stub.session)
        let state = oauth.makeState()
        let token = try await oauth.exchange(code: "c0de", state: state)
        #expect(token == "BROKERED")

        let req = try #require(stub.requests.first)
        #expect(req.url.absoluteString == "https://broker.example.com/wpcom/exchange")
        #expect(req.headers["Content-Type"] == "application/json")
        let body = try #require(try JSONSerialization.jsonObject(with: req.body) as? [String: String])
        #expect(body["code"] == "c0de")
        #expect(body["redirect_uri"] == "notchpress://oauth/callback")
        #expect(body["verifier"] == oauth.pkce.verifier)
        #expect(body["state"] == state)
        #expect(body["client_secret"] == nil)
        // A broker can check the verifier against the challenge in state.
        #expect(state.split(separator: ".").last.map(String.init) == PKCEPair.challenge(for: body["verifier"]!))
    }

    @Test func exchangeWithoutSecretOrBroker() async {
        let bare = WPComOAuthConfig(clientID: "1", redirectURI: customRedirect)
        #expect(!bare.isUsable)
        await #expect(throws: AuthError.wpcomNotConfigured) {
            try await WPComOAuth(config: bare).exchange(code: "x")
        }
    }
}

@Suite struct WPComAccountTests {
    @Test func me() async throws {
        let stub = StubbedSession { req in
            #expect(req.url.absoluteString == "https://public-api.wordpress.com/rest/v1.1/me")
            #expect(req.headers["Authorization"] == "Bearer TKN")
            return .json(["ID": 42, "username": "derek", "display_name": "Derek Hanson",
                          "avatar_URL": "https://gravatar.com/avatar/x"])
        }
        let user = try await WPComAccount(token: "TKN", session: stub.session).me()
        #expect(user == WPComUser(id: 42, username: "derek", displayName: "Derek Hanson",
                                  avatarURL: URL(string: "https://gravatar.com/avatar/x")))
    }

    @Test func sitesMapping() async throws {
        let stub = StubbedSession { req in
            #expect(req.url.path() == "/rest/v1.2/me/sites")
            let q = URLComponents(url: req.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            #expect(q.first { $0.name == "fields" }?.value?.contains("capabilities") == true)
            return .json(["sites": [
                ["ID": 1, "name": "Tom &amp; Jerry&#8217;s", "URL": "https://tj.wordpress.com",
                 "icon": ["img": "https://tj.files/icon.png"], "capabilities": ["edit_posts": true, "publish_posts": true],
                 "jetpack": false],
                ["ID": 2, "name": "Jetpack Site", "URL": "https://self.example.com",
                 "capabilities": ["edit_posts": true], "jetpack": true],
                ["ID": 3, "name": "Read only", "URL": "https://reader.example.com", "capabilities": ["edit_posts": false]],
                ["ID": 4, "name": "Gone", "URL": "https://gone.example.com", "is_deleted": true, "capabilities": ["edit_posts": true]],
                ["ID": 5, "name": "Lapsed", "URL": "https://lapsed.example.com", "is_expired": true, "capabilities": ["edit_posts": true]],
                ["ID": 6, "name": "", "URL": "https://domainonly.example.com", "options": ["is_domain_only": true],
                 "capabilities": ["edit_posts": true]],
                ["ID": 7, "name": "", "URL": "https://noname.example.com", "capabilities": ["edit_posts": true]],
            ]])
        }
        let sites = try await WPComAccount(token: "T", session: stub.session).sites(accountID: "42")
        #expect(sites.map(\.wpcomSiteID) == [1, 2, 7])
        #expect(sites.allSatisfy { $0.kind == .wpcom && $0.accountID == "42" && $0.credentialKey == "wpcom:42" })
        #expect(sites[0].name == "Tom & Jerry\u{2019}s")
        #expect(sites[0].iconURL == URL(string: "https://tj.files/icon.png"))
        #expect(sites[1].url == URL(string: "https://self.example.com"))
        #expect(sites[2].name == "noname.example.com")
        #expect(sites[0].capabilities == SiteCapabilities())
    }

    @Test func sitesFetchesAccountWhenNotGiven() async throws {
        let stub = StubbedSession { req in
            if req.url.path().hasSuffix("/me") { return .json(["ID": 9, "username": "u"]) }
            return .json(["sites": [["ID": 1, "name": "A", "URL": "https://a.blog", "capabilities": ["edit_posts": true]]]])
        }
        let sites = try await WPComAccount(token: "T", session: stub.session).sites()
        #expect(sites.first?.accountID == "9")
    }

    @Test func expiredToken() async {
        let stub = StubbedSession { _ in .json(["error": "authorization_required"], status: 403) }
        await #expect(throws: AuthError.invalidCredentials) {
            try await WPComAccount(token: "T", session: stub.session).me()
        }
    }
}
