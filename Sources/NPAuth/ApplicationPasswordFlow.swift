import Foundation
import NPCore

/// A self-hosted WordPress site found from what the person typed.
public struct DiscoveredSite: Codable, Hashable, Sendable {
    public var homeURL: URL
    /// REST root. Either `…/wp-json/` (with trailing slash) or `…/?rest_route=/`.
    public var apiRoot: URL
    public var name: String
    /// `authorize-application.php`, when the site offers Application Passwords.
    public var authorizationEndpoint: URL?

    public init(homeURL: URL, apiRoot: URL, name: String, authorizationEndpoint: URL?) {
        self.homeURL = homeURL; self.apiRoot = apiRoot; self.name = name
        self.authorizationEndpoint = authorizationEndpoint
    }

    public var supportsApplicationPasswords: Bool { authorizationEndpoint != nil }
}

/// What `authorize-application.php` sends back after the person approves.
public struct ApprovedPassword: Hashable, Sendable {
    public var siteURL: URL
    public var username: String
    public var password: String

    public init(siteURL: URL, username: String, password: String) {
        self.siteURL = siteURL; self.username = username; self.password = password
    }
}

extension ApprovedPassword: CustomStringConvertible, CustomDebugStringConvertible {
    // Keep the password out of logs and debugger output.
    public var description: String { "ApprovedPassword(siteURL: \(siteURL), username: \(username), password: <redacted>)" }
    public var debugDescription: String { description }
}

public struct VerifiedUser: Codable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var canPublish: Bool
    public var canUpload: Bool

    public init(id: Int, name: String, canPublish: Bool, canUpload: Bool) {
        self.id = id; self.name = name; self.canPublish = canPublish; self.canUpload = canUpload
    }
}

/// Signs in to self-hosted WordPress 5.6+ with Application Passwords.
///
/// 1. `discover(_:)` turns "example.com" into a REST root.
/// 2. `authorizationURL(for:state:)` opens the site's approval screen in the browser.
/// 3. The site redirects to `notchpress://auth/app-password?…`; `parseCallback(_:expectedState:)` reads it.
/// 4. `verify(apiRoot:username:password:)` checks the password and the account's permissions.
/// 5. `makeSite(from:username:)` builds the `Site`; store the password under `site.credentialKey`.
///
/// When the person pastes a password instead, skip steps 2 and 3.
public struct ApplicationPasswordFlow: Sendable {
    /// Identifies NotchPress to WordPress. The same for every install, per the integration guide.
    public static let appID = "9669b12a-0e8d-4dfd-98cc-9fb8f0e2d0cc"
    public static let appName = "NotchPress"
    public static let callbackScheme = "notchpress"
    public static let callbackHost = "auth"
    public static let callbackPath = "/app-password"

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: Normalizing input

    /// Turns what a person typed into a home URL: adds https when there's no scheme, lowercases the host,
    /// drops query, fragment, and a trailing `wp-admin`, `wp-login.php`, or `wp-json` path, and drops the trailing slash.
    public static func normalize(_ input: String) throws -> URL {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.contains(where: { $0.isWhitespace }) else { throw AuthError.invalidAddress }
        if !s.contains("://") {
            s = "https://" + s
        }
        guard var c = URLComponents(string: s),
              let scheme = c.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = c.host, !host.isEmpty, c.user == nil, c.password == nil
        else { throw AuthError.invalidAddress }
        // A bare word with no dot is only a host when it's a local name.
        guard host.contains(".") || host.contains(":") || host.lowercased() == "localhost" else {
            throw AuthError.invalidAddress
        }
        c.scheme = scheme
        c.host = host.lowercased()
        c.query = nil
        c.fragment = nil
        var parts = c.path.split(separator: "/").map(String.init)
        if let i = parts.firstIndex(where: { ["wp-admin", "wp-login.php", "wp-json"].contains($0.lowercased()) }) {
            parts = Array(parts[..<i])
        }
        if parts.last?.lowercased() == "index.php" { parts.removeLast() }
        c.path = parts.isEmpty ? "" : "/" + parts.joined(separator: "/")
        if (scheme == "https" && c.port == 443) || (scheme == "http" && c.port == 80) { c.port = nil }
        guard let url = c.url else { throw AuthError.invalidAddress }
        return url
    }

    // MARK: Discovery

    /// Finds the site's REST root and reads its name and Application Password endpoint.
    public func discover(_ input: String) async throws -> DiscoveredSite {
        let start = try Self.normalize(input)
        var request = URLRequest(url: start)
        request.setValue("text/html,application/xhtml+xml,*/*", forHTTPHeaderField: "Accept")
        let (pageData, page) = try await HTTP.send(request, session: session)
        let landed = page.url ?? start

        var sawWordPress = Self.looksLikeWordPress(pageData)
        var sawBlocked = false

        var candidates: [URL] = []
        if let link = page.value(forHTTPHeaderField: "Link"), let root = Self.restRoot(fromLinkHeader: link, relativeTo: landed) {
            candidates.append(root)
            sawWordPress = true
        }
        let base = Self.directory(of: landed)
        candidates.append(base.appending(path: "wp-json/"))
        if var c = URLComponents(url: base, resolvingAgainstBaseURL: false) {
            c.queryItems = [URLQueryItem(name: "rest_route", value: "/")]
            if let u = c.url { candidates.append(u) }
        }

        for root in candidates {
            switch try await fetchIndex(root) {
            case .found(let index, let finalRoot):
                return Self.makeDiscovered(index: index, apiRoot: finalRoot, fallbackHome: Self.trimmed(landed))
            case .blocked:
                sawBlocked = true
            case .wordPressButNoREST:
                sawWordPress = true
            case .notFound:
                continue
            }
        }
        if sawBlocked || sawWordPress { throw AuthError.restAPIUnavailable }
        throw AuthError.notWordPress
    }

    private enum IndexResult {
        case found([String: Any], URL)
        case blocked
        case wordPressButNoREST
        case notFound
    }

    private func fetchIndex(_ root: URL) async throws -> IndexResult {
        let url = RESTRoute.url(apiRoot: root, route: "", query: [
            URLQueryItem(name: "_fields", value: "name,url,home,namespaces,authentication"),
        ])
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data, response: HTTPURLResponse
        do {
            (data, response) = try await HTTP.send(request, session: session)
        } catch AuthError.cantReach {
            return .notFound
        }
        let json = HTTP.jsonObject(data)
        if (200..<300).contains(response.statusCode), let json, json["namespaces"] != nil || json["name"] != nil {
            if let ns = json["namespaces"] as? [String], !ns.contains("wp/v2") { return .wordPressButNoREST }
            // Keep the root the server actually answered on (after redirects).
            return .found(json, Self.rootFromIndexResponse(response.url, requested: root))
        }
        if let code = json?["code"] as? String, code.hasPrefix("rest_") { return .blocked }
        if [401, 403].contains(response.statusCode) { return .blocked }
        if Self.looksLikeWordPress(data) { return .wordPressButNoREST }
        return .notFound
    }

    static func makeDiscovered(index: [String: Any], apiRoot: URL, fallbackHome: URL) -> DiscoveredSite {
        let home = (index["home"] as? String ?? index["url"] as? String).flatMap(URL.init(string:)) ?? fallbackHome
        let name = (index["name"] as? String).flatMap { $0.isEmpty ? nil : WPComAccount.decodeEntities($0) }
            ?? home.host() ?? home.absoluteString
        let auth = index["authentication"] as? [String: Any]
        let ap = auth?["application-passwords"] as? [String: Any]
        let endpoints = ap?["endpoints"] as? [String: Any]
        let authorization = (endpoints?["authorization"] as? String).flatMap(URL.init(string:))
        return DiscoveredSite(homeURL: home, apiRoot: apiRoot, name: name, authorizationEndpoint: authorization)
    }

    /// Strips `_fields` (and anything after the route) from the URL the index was served at.
    static func rootFromIndexResponse(_ served: URL?, requested: URL) -> URL {
        guard let served, var c = URLComponents(url: served, resolvingAgainstBaseURL: false) else { return requested }
        if let items = c.queryItems, items.contains(where: { $0.name == "rest_route" }) {
            c.queryItems = [URLQueryItem(name: "rest_route", value: "/")]
        } else {
            c.queryItems = nil
            if !c.path.hasSuffix("/") { c.path += "/" }
        }
        return c.url ?? requested
    }

    /// Parses `Link: <https://example.com/wp-json/>; rel="https://api.w.org/"`.
    public static func restRoot(fromLinkHeader header: String, relativeTo base: URL) -> URL? {
        for part in header.split(separator: ",") {
            let segments = part.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let target = segments.first, target.hasPrefix("<"), target.hasSuffix(">") else { continue }
            let isAPI = segments.dropFirst().contains { seg in
                let lower = seg.lowercased().replacingOccurrences(of: " ", with: "")
                return lower == "rel=\"https://api.w.org/\"" || lower == "rel=https://api.w.org/"
            }
            guard isAPI, let url = URL(string: String(target.dropFirst().dropLast()), relativeTo: base)?.absoluteURL
            else { continue }
            if var c = URLComponents(url: url, resolvingAgainstBaseURL: false),
               c.queryItems?.contains(where: { $0.name == "rest_route" }) != true, !c.path.hasSuffix("/") {
                c.path += "/"
                return c.url ?? url
            }
            return url
        }
        return nil
    }

    static func looksLikeWordPress(_ data: Data) -> Bool {
        let s = String(decoding: data.prefix(200_000), as: UTF8.self)
        return s.contains("/wp-content/") || s.contains("/wp-includes/") || s.contains("api.w.org")
    }

    /// The URL with a trailing slash on its path and no query, for resolving `wp-json/` against.
    static func directory(of url: URL) -> URL {
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        c.query = nil; c.fragment = nil
        if c.path.hasSuffix(".php") { c.path = (c.path as NSString).deletingLastPathComponent }
        if !c.path.hasSuffix("/") { c.path += "/" }
        return c.url ?? url
    }

    static func trimmed(_ url: URL) -> URL {
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        c.query = nil; c.fragment = nil
        if c.path.hasSuffix("/") { c.path.removeLast() }
        return c.url ?? url
    }

    // MARK: Approval in the browser

    /// The site's approval screen, or nil when it doesn't offer Application Passwords.
    public func authorizationURL(for site: DiscoveredSite, state: String) -> URL? {
        guard let endpoint = site.authorizationEndpoint,
              var c = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else { return nil }
        var items = c.queryItems ?? []
        items += [
            URLQueryItem(name: "app_name", value: Self.appName),
            URLQueryItem(name: "app_id", value: Self.appID),
            URLQueryItem(name: "success_url", value: Self.callbackURL(state: state, rejected: false).absoluteString),
            URLQueryItem(name: "reject_url", value: Self.callbackURL(state: state, rejected: true).absoluteString),
        ]
        c.percentEncodedQuery = items.map { "\(HTTP.formEscape($0.name))=\(HTTP.formEscape($0.value ?? ""))" }
            .joined(separator: "&")
        return c.url
    }

    /// Like `authorizationURL(for:state:)`, but explains why when there isn't one.
    public func requireAuthorizationURL(for site: DiscoveredSite, state: String) throws -> URL {
        if let url = authorizationURL(for: site, state: state) { return url }
        throw Self.unavailableError(for: site)
    }

    static func unavailableError(for site: DiscoveredSite) -> AuthError {
        site.homeURL.scheme == "http" && !HTTP.isLocalHost(site.homeURL.host())
            ? .applicationPasswordsUnavailable(.noHTTPS)
            : .applicationPasswordsUnavailable(.disabled)
    }

    static func callbackURL(state: String, rejected: Bool) -> URL {
        var c = URLComponents()
        c.scheme = callbackScheme
        c.host = callbackHost
        c.path = callbackPath
        c.queryItems = [URLQueryItem(name: "state", value: state)] + (rejected ? [URLQueryItem(name: "rejected", value: "1")] : [])
        return c.url!
    }

    /// Reads `notchpress://auth/app-password?state=…&site_url=…&user_login=…&password=…`.
    public func parseCallback(_ url: URL, expectedState: String) throws -> ApprovedPassword {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func item(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard let state = item("state"), constantTimeEqual(state, expectedState) else { throw AuthError.stateMismatch }
        if item("rejected") == "1" || item("success") == "false" { throw AuthError.cancelled }
        guard let site = item("site_url").flatMap(URL.init(string:)),
              let user = item("user_login"), !user.isEmpty,
              let password = item("password"), !password.isEmpty
        else { throw AuthError.invalidCallback }
        return ApprovedPassword(siteURL: site, username: user, password: password)
    }

    // MARK: Verifying

    /// Checks the password with `GET wp/v2/users/me?context=edit`. Also used when a password is pasted in.
    ///
    /// Refuses to send it over plain http unless the host is this Mac or a local dev name.
    public func verify(apiRoot: URL, username: String, password: String) async throws -> VerifiedUser {
        try Self.checkTransport(apiRoot)
        let cleaned = Self.cleanPassword(password)
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, !cleaned.isEmpty else { throw AuthError.invalidCredentials }

        var request = URLRequest(url: RESTRoute.url(apiRoot: apiRoot, route: "wp/v2/users/me", query: [
            URLQueryItem(name: "context", value: "edit"),
        ]))
        request.setValue(Self.basicAuthorization(username: user, password: cleaned), forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Basic auth must never be replayed onto another host by a redirect.
        let (data, response) = try await HTTP.send(request, session: session, delegate: SameHostRedirectsOnly())
        if (300..<400).contains(response.statusCode) {
            // The REST root moved to another address (say, www or https). Discover the site again.
            throw AuthError.restAPIUnavailable
        }
        let json = HTTP.jsonObject(data)

        guard (200..<300).contains(response.statusCode) else {
            let code = json?["code"] as? String
            switch (response.statusCode, code) {
            case (_, "application_passwords_disabled"), (_, "application_passwords_disabled_for_user"):
                throw AuthError.applicationPasswordsUnavailable(.disabled)
            case (401, "rest_not_logged_in"):
                // WordPress saw no credentials at all: the server stripped the header.
                throw AuthError.authorizationHeaderStripped
            case (401, _), (403, "incorrect_password"), (403, "invalid_username"), (403, "invalid_email"):
                throw AuthError.invalidCredentials
            case (_, let c?) where c.hasPrefix("rest_") && response.statusCode == 404:
                throw AuthError.restAPIUnavailable
            default:
                throw AuthError.server(status: response.statusCode)
            }
        }
        guard let json, let id = (json["id"] as? NSNumber)?.intValue else { throw AuthError.unexpectedResponse }
        let name = (json["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? user
        let caps = json["capabilities"] as? [String: Any]
        let roles = json["roles"] as? [String]
        return VerifiedUser(
            id: id, name: name,
            canPublish: Self.capability("publish_posts", caps: caps, roles: roles, roleGrants: ["administrator", "editor", "author"]),
            canUpload: Self.capability("upload_files", caps: caps, roles: roles, roleGrants: ["administrator", "editor", "author"])
        )
    }

    static func capability(_ name: String, caps: [String: Any]?, roles: [String]?, roleGrants: Set<String>) -> Bool {
        if let caps { return (caps[name] as? Bool) == true }
        if let roles { return !roleGrants.isDisjoint(with: roles) }
        // Neither was returned; let the first real request decide.
        return true
    }

    /// Application Passwords are shown in groups of four with spaces; WordPress accepts either form.
    static func cleanPassword(_ password: String) -> String {
        password.filter { !$0.isWhitespace }
    }

    static func basicAuthorization(username: String, password: String) -> String {
        "Basic " + Data("\(username):\(password)".utf8).base64EncodedString()
    }

    /// Throws `insecureConnection` for plain http to anything but a local host.
    public static func checkTransport(_ url: URL) throws {
        switch url.scheme?.lowercased() {
        case "https": return
        case "http" where HTTP.isLocalHost(url.host()): return
        default: throw AuthError.insecureConnection(host: url.host() ?? url.absoluteString)
        }
    }

    /// Whether a password may be sent to this URL.
    public static func allowsCredentials(to url: URL) -> Bool {
        (try? checkTransport(url)) != nil
    }

    // MARK: Site

    public func makeSite(from discovered: DiscoveredSite, username: String) -> Site {
        Site(name: discovered.name, url: discovered.homeURL, kind: .selfHosted,
             apiRoot: discovered.apiRoot, username: username)
    }
}
