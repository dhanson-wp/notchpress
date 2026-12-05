import Foundation

/// Small networking helpers shared by the sign-in flows.
enum HTTP {
    static let userAgent = "NotchPress"

    /// Sends a request and maps transport failures to `AuthError`.
    static func send(_ request: URLRequest, session: URLSession,
                     delegate: (any URLSessionTaskDelegate)? = nil) async throws -> (Data, HTTPURLResponse) {
        var request = request
        if request.value(forHTTPHeaderField: "User-Agent") == nil {
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }
        do {
            let (data, response) = try await session.data(for: request, delegate: delegate)
            guard let http = response as? HTTPURLResponse else { throw AuthError.unexpectedResponse }
            return (data, http)
        } catch let error as AuthError {
            throw error
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw AuthError.cancelled
            case .timedOut: throw AuthError.timedOut
            default: throw AuthError.cantReach(host: request.url?.host() ?? "the site")
            }
        } catch is CancellationError {
            throw AuthError.cancelled
        }
    }

    static func jsonObject(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// `application/x-www-form-urlencoded` body. Encodes everything outside the unreserved set.
    static func formBody(_ fields: [(String, String)]) -> Data {
        fields.map { "\(formEscape($0.0))=\(formEscape($0.1))" }.joined(separator: "&").data(using: .utf8) ?? Data()
    }

    static func formEscape(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// Hosts where sending a password over plain http is acceptable: this Mac and local dev names.
    static func isLocalHost(_ host: String?) -> Bool {
        guard var host = host?.lowercased(), !host.isEmpty else { return false }
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if ["localhost", "127.0.0.1", "::1"].contains(host) { return true }
        return host.hasSuffix(".local") || host.hasSuffix(".test") || host.hasSuffix(".localhost")
    }
}

/// Refuses redirects that change host or drop from https to http, so credentials
/// in the original request never travel somewhere the person didn't choose.
final class SameHostRedirectsOnly: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let from = task.originalRequest?.url, let to = request.url,
              from.host()?.lowercased() == to.host()?.lowercased(),
              !(from.scheme == "https" && to.scheme != "https")
        else { return nil }
        return request
    }
}

/// Builds URLs under a WordPress REST root, for both `/wp-json/` and `?rest_route=/` roots.
public enum RESTRoute {
    /// - Parameters:
    ///   - apiRoot: The REST root, such as `https://example.com/wp-json/` or `https://example.com/?rest_route=/`.
    ///   - route: A route without a leading slash, such as `wp/v2/users/me`. Empty means the index.
    ///   - query: Extra query items.
    public static func url(apiRoot: URL, route: String, query: [URLQueryItem] = []) -> URL {
        let route = route.hasPrefix("/") ? String(route.dropFirst()) : route
        guard var c = URLComponents(url: apiRoot, resolvingAgainstBaseURL: false) else { return apiRoot }
        var items = c.queryItems ?? []
        if let i = items.firstIndex(where: { $0.name == "rest_route" }) {
            items[i].value = "/" + route
        } else {
            var path = c.path.isEmpty ? "/" : c.path
            if !path.hasSuffix("/") { path += "/" }
            c.path = path + route
        }
        items += query
        c.queryItems = items.isEmpty ? nil : items
        // `+` in a query is read as a space by PHP; keep it literal.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url ?? apiRoot
    }
}
