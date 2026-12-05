import CryptoKit
import Foundation
import Security

/// The WordPress.com app this build signs in with.
///
/// NotchPress is open source, so the app secret is injected at build time and never committed.
/// People building from source register their own app at https://developer.wordpress.com/apps/.
/// See `docs/wpcom-oauth.md`.
public struct WPComOAuthConfig: Sendable, Equatable {
    public var clientID: String
    /// Set for direct exchange. Leave nil to use `brokerURL`.
    public var clientSecret: String?
    /// Must exactly match the redirect URL registered for the app.
    public var redirectURI: URL
    /// A small service that holds the secret and does the exchange. See `docs/wpcom-oauth.md`.
    public var brokerURL: URL?

    public init(clientID: String, clientSecret: String? = nil, redirectURI: URL, brokerURL: URL? = nil) {
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.redirectURI = redirectURI
        self.brokerURL = brokerURL
    }

    /// Info.plist keys.
    public enum InfoKey {
        public static let clientID = "NPWPComClientID"
        public static let clientSecret = "NPWPComClientSecret"
        public static let redirectURI = "NPWPComRedirectURI"
        public static let brokerURL = "NPWPComBrokerURL"
    }

    /// Reads the config from the app's Info.plist. Nil when the client id or redirect URL is missing.
    public static func load(from bundle: Bundle = .main) -> WPComOAuthConfig? {
        load(fromInfo: bundle.infoDictionary ?? [:])
    }

    /// Reads the config from an Info.plist-style dictionary.
    public static func load(fromInfo info: [String: Any]) -> WPComOAuthConfig? {
        func value(_ key: String) -> String? {
            guard let raw = info[key] as? String else { return nil }
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.isEmpty || isPlaceholder(s) { return nil }
            return s
        }
        guard let clientID = value(InfoKey.clientID),
              let redirect = value(InfoKey.redirectURI).flatMap(URL.init(string:)),
              redirect.scheme != nil
        else { return nil }
        let broker = value(InfoKey.brokerURL).flatMap(URL.init(string:)).flatMap { $0.scheme == nil ? nil : $0 }
        return WPComOAuthConfig(clientID: clientID, clientSecret: value(InfoKey.clientSecret),
                                redirectURI: redirect, brokerURL: broker)
    }

    /// An unreplaced build setting such as `$(NP_WPCOM_CLIENT_ID)` or `__CLIENT_ID__`.
    static func isPlaceholder(_ s: String) -> Bool {
        (s.hasPrefix("$(") && s.hasSuffix(")")) || (s.hasPrefix("${") && s.hasSuffix("}"))
            || (s.count > 4 && s.hasPrefix("__") && s.hasSuffix("__"))
    }

    /// True when sign-in can complete: a client id, and either a secret or a broker.
    public var isUsable: Bool {
        !clientID.isEmpty && redirectURI.scheme != nil && (clientSecret?.isEmpty == false || brokerURL != nil)
    }

    /// True when the redirect is `http://127.0.0.1:<port>/…` or `http://localhost:<port>/…`,
    /// meaning the app should run a `LoopbackCallbackServer` instead of waiting for a URL scheme.
    public var usesLoopbackRedirect: Bool {
        redirectURI.scheme == "http" && ["127.0.0.1", "localhost"].contains(redirectURI.host() ?? "")
    }
}

/// A PKCE-style verifier and challenge (RFC 7636 S256). WordPress.com itself doesn't check PKCE;
/// NotchPress uses it so a broker can tell that the code exchange comes from the app that started sign-in.
public struct PKCEPair: Sendable, Equatable {
    public let verifier: String
    public let challenge: String

    public init(verifier: String) {
        self.verifier = verifier
        self.challenge = PKCEPair.challenge(for: verifier)
    }

    public static func generate() -> PKCEPair {
        PKCEPair(verifier: randomURLSafeString(bytes: 32))
    }

    public static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func randomURLSafeString(bytes count: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        if SecRandomCopyBytes(kSecRandomDefault, count, &bytes) != errSecSuccess {
            var rng = SystemRandomNumberGenerator()
            bytes = (0..<count).map { _ in UInt8.random(in: .min ... .max, using: &rng) }
        }
        return base64URL(Data(bytes))
    }
}

/// WordPress.com OAuth2, authorization-code flow, `scope=global`.
///
/// Use one instance per sign-in attempt: it holds the PKCE verifier for that attempt.
public struct WPComOAuth: Sendable {
    public static let authorizeEndpoint = URL(string: "https://public-api.wordpress.com/oauth2/authorize")!
    public static let tokenEndpoint = URL(string: "https://public-api.wordpress.com/oauth2/token")!

    public let config: WPComOAuthConfig
    public let pkce: PKCEPair
    private let session: URLSession

    public init(config: WPComOAuthConfig, session: URLSession = .shared, pkce: PKCEPair = .generate()) {
        self.config = config
        self.session = session
        self.pkce = pkce
    }

    /// A fresh `state` value: a random nonce, a dot, and the PKCE challenge.
    /// Keep it and pass it to `parseCallback(_:expectedState:)` and `exchange(code:state:)`.
    public func makeState() -> String {
        "\(PKCEPair.randomURLSafeString(bytes: 16)).\(pkce.challenge)"
    }

    public func authorizationURL(state: String) -> URL {
        var c = URLComponents(url: Self.authorizeEndpoint, resolvingAgainstBaseURL: false)!
        c.queryItems = [
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "redirect_uri", value: config.redirectURI.absoluteString),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "global"),
            URLQueryItem(name: "state", value: state),
        ]
        c.percentEncodedQuery = c.queryItems.map { items in
            items.map { "\($0.name)=\(HTTP.formEscape($0.value ?? ""))" }.joined(separator: "&")
        }
        return c.url!
    }

    /// Reads the code out of the redirect, whether it came by URL scheme or loopback.
    public func parseCallback(_ url: URL, expectedState: String) throws -> String {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func item(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = item("error") {
            if error == "access_denied" { throw AuthError.cancelled }
            throw AuthError.oauthError(code: error)
        }
        guard let state = item("state"), constantTimeEqual(state, expectedState) else {
            throw AuthError.stateMismatch
        }
        guard let code = item("code"), !code.isEmpty else { throw AuthError.invalidCallback }
        return code
    }

    /// Trades the code for an access token. Uses the client secret when the build has one,
    /// otherwise the broker.
    ///
    /// - Parameter state: The state sent with the authorize request. Brokers use it to check the PKCE verifier.
    public func exchange(code: String, state: String? = nil) async throws -> String {
        if let secret = config.clientSecret, !secret.isEmpty {
            return try await exchangeDirect(code: code, secret: secret)
        }
        if let broker = config.brokerURL {
            return try await exchangeViaBroker(code: code, state: state, broker: broker)
        }
        throw AuthError.wpcomNotConfigured
    }

    private func exchangeDirect(code: String, secret: String) async throws -> String {
        var request = URLRequest(url: Self.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = HTTP.formBody([
            ("client_id", config.clientID),
            ("client_secret", secret),
            ("redirect_uri", config.redirectURI.absoluteString),
            ("code", code),
            ("grant_type", "authorization_code"),
        ])
        let (data, response) = try await HTTP.send(request, session: session)
        return try Self.readToken(data, response)
    }

    private func exchangeViaBroker(code: String, state: String?, broker: URL) async throws -> String {
        var request = URLRequest(url: broker.appending(path: "exchange"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        var body: [String: String] = [
            "code": code,
            "redirect_uri": config.redirectURI.absoluteString,
            "verifier": pkce.verifier,
        ]
        if let state { body["state"] = state }
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        let (data, response) = try await HTTP.send(request, session: session)
        return try Self.readToken(data, response)
    }

    static func readToken(_ data: Data, _ response: HTTPURLResponse) throws -> String {
        let json = HTTP.jsonObject(data)
        if (200..<300).contains(response.statusCode), let token = json?["access_token"] as? String, !token.isEmpty {
            return token
        }
        if let code = json?["error"] as? String {
            if code == "access_denied" { throw AuthError.cancelled }
            throw AuthError.tokenExchangeFailed(code: code)
        }
        if (200..<300).contains(response.statusCode) { throw AuthError.unexpectedResponse }
        throw AuthError.tokenExchangeFailed(code: nil)
    }

    /// For a loopback redirect, a server listening on the registered port and path.
    public func makeLoopbackServer(timeout: Duration = .seconds(300)) -> LoopbackCallbackServer? {
        guard config.usesLoopbackRedirect, let port = config.redirectURI.port, port > 0, port <= Int(UInt16.max) else {
            return nil
        }
        let path = config.redirectURI.path().isEmpty ? "/" : config.redirectURI.path()
        return LoopbackCallbackServer(port: UInt16(port), path: path, timeout: timeout)
    }
}

/// Compares without short-circuiting, so timing doesn't hint at how much matched.
func constantTimeEqual(_ a: String, _ b: String) -> Bool {
    let x = Array(a.utf8), y = Array(b.utf8)
    guard x.count == y.count else { return false }
    var diff: UInt8 = 0
    for i in 0..<x.count { diff |= x[i] ^ y[i] }
    return diff == 0
}
