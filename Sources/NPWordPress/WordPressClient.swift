import Foundation
import NPCore

/// Talks to one WordPress site's REST API.
///
/// WordPress.com sites go through `public-api.wordpress.com` with a bearer token.
/// Self-hosted sites go to their own REST root with an Application Password.
public struct WordPressClient: Sendable {
    public let site: Site
    let credential: SiteCredential
    let session: URLSession

    static let wpcomHost = "https://public-api.wordpress.com/"

    public init(site: Site, credential: SiteCredential, session: URLSession = .shared) {
        self.site = site
        self.credential = credential
        self.session = session
    }

    // MARK: Routing

    /// The full URL for `namespace/path` on this site, such as `wp/v2` + `posts/12`.
    func url(namespace: String, path: String = "", query: [URLQueryItem] = []) throws -> URL {
        let route = [namespace, path].map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
            .filter { !$0.isEmpty }
        switch site.kind {
        case .wpcom:
            guard let blogID = site.wpcomSiteID else { throw WordPressError.misconfiguredSite(reason: "no WordPress.com site id") }
            // {namespace}/sites/{id}/{path}
            var parts: [String] = []
            if !namespace.isEmpty { parts.append(namespace.trimmingCharacters(in: CharacterSet(charactersIn: "/"))) }
            parts.append("sites/\(blogID)")
            let p = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !p.isEmpty { parts.append(p) }
            return try build(Self.wpcomHost + parts.map(Self.encodePath).joined(separator: "/"), query: query)

        case .selfHosted:
            guard let root = site.apiRoot, var comps = URLComponents(url: root, resolvingAgainstBaseURL: false) else {
                throw WordPressError.misconfiguredSite(reason: "no REST API address")
            }
            let existing = Self.parseQuery(comps.percentEncodedQuery)
            if let restRoute = existing.first(where: { $0.name == "rest_route" }) {
                // https://host/?rest_route=/ form: the route goes in the query value.
                var base = restRoute.value
                if !base.hasSuffix("/") { base += "/" }
                let value = base + route.joined(separator: "/")
                var items = [(name: "rest_route", value: value)]
                items += existing.filter { $0.name != "rest_route" }
                items += query.map { ($0.name, $0.value ?? "") }
                comps.percentEncodedQuery = Self.encodeQuery(items)
            } else {
                var basePath = comps.percentEncodedPath
                if !basePath.hasSuffix("/") { basePath += "/" }
                comps.percentEncodedPath = basePath + route.map(Self.encodePath).joined(separator: "/")
                let items = existing + query.map { ($0.name, $0.value ?? "") }
                comps.percentEncodedQuery = items.isEmpty ? nil : Self.encodeQuery(items)
            }
            guard let url = comps.url else { throw WordPressError.misconfiguredSite(reason: "a REST API address that isn't valid") }
            return url
        }
    }

    private func build(_ base: String, query: [URLQueryItem]) throws -> URL {
        let q = query.isEmpty ? "" : "?" + Self.encodeQuery(query.map { ($0.name, $0.value ?? "") })
        guard let url = URL(string: base + q) else { throw WordPressError.misconfiguredSite(reason: "an address that isn't valid") }
        return url
    }

    private static let queryAllowed: CharacterSet = {
        CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/")
    }()

    static func encodeQuery(_ items: [(name: String, value: String)]) -> String {
        items.map { item in
            let n = item.name.addingPercentEncoding(withAllowedCharacters: queryAllowed.union(["[", "]"])) ?? item.name
            let v = item.value.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? item.value
            return "\(n)=\(v)"
        }.joined(separator: "&")
    }

    static func encodePath(_ path: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/!$&'()*+,;=:@%")
        return path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path
    }

    static func parseQuery(_ percentEncoded: String?) -> [(name: String, value: String)] {
        guard let q = percentEncoded, !q.isEmpty else { return [] }
        return q.split(separator: "&").map { pair in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let decode = { (s: Substring) in (s.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(s)) }
            return (decode(parts[0]), parts.count > 1 ? decode(parts[1]) : "")
        }
    }

    // MARK: Requests

    func request(_ method: String, _ url: URL, json body: Data? = nil) -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue(authorizationHeader, forHTTPHeaderField: "Authorization")
        if let body {
            r.httpBody = body
            r.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        return r
    }

    var authorizationHeader: String {
        switch credential {
        case .bearer(let token):
            return "Bearer \(token)"
        case .applicationPassword(let username, let password):
            return "Basic " + Data("\(username):\(password)".utf8).base64EncodedString()
        }
    }

    /// Sends a request and returns the body and status, without judging the status.
    func raw(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw Self.transportError(error)
        }
        guard let http = response as? HTTPURLResponse else {
            throw WordPressError.unexpectedResponse(detail: "not an HTTP response")
        }
        return (data, http)
    }

    static func transportError(_ error: URLError) -> WordPressError {
        if error.code == .userAuthenticationRequired { return .signedOut(message: nil) }
        return .unreachable(reason: error.localizedDescription)
    }

    /// Checks the status and turns WordPress error bodies into `WordPressError`.
    static func check(_ data: Data, _ http: HTTPURLResponse) throws -> Data {
        if (200..<300).contains(http.statusCode) { return data }
        if let body = APIErrorBody(data: data, httpStatus: http.statusCode) { throw body.wordPressError }
        switch http.statusCode {
        case 401: throw WordPressError.signedOut(message: nil)
        case 403: throw WordPressError.notAllowed(message: nil)
        case 404: throw WordPressError.notFound(message: nil)
        default:
            throw WordPressError.site(code: "http_\(http.statusCode)",
                                      message: HTTPURLResponse.localizedString(forStatusCode: http.statusCode).capitalized,
                                      status: http.statusCode)
        }
    }

    static func decodeJSON(_ data: Data) throws -> JSONValue {
        // Some hosts print PHP notices before the JSON. Skip to the first { or [.
        if let v = try? JSONDecoder().decode(JSONValue.self, from: data) { return v }
        if let start = data.firstIndex(where: { $0 == UInt8(ascii: "{") || $0 == UInt8(ascii: "[") }),
           let v = try? JSONDecoder().decode(JSONValue.self, from: data[start...]) {
            return v
        }
        let snippet = String(decoding: data.prefix(80), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        throw WordPressError.unexpectedResponse(detail: snippet.isEmpty ? "an empty reply" : "a reply that isn't JSON")
    }

    /// Sends a JSON request and returns the decoded reply.
    func send(_ method: String, _ namespace: String, _ path: String = "", query: [URLQueryItem] = [],
              body: Data? = nil) async throws -> JSONValue {
        let url = try url(namespace: namespace, path: path, query: query)
        let (data, http) = try await raw(request(method, url, json: body))
        return try Self.decodeJSON(Self.check(data, http))
    }
}

extension WordPressClient: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    // Keep the credential out of logs, `print`, and `dump`.
    public var description: String { "WordPressClient(\(site.host), \(site.kind.rawValue))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["site": site.host, "kind": site.kind.rawValue]) }
}
