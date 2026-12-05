import Foundation
import NPCore

public struct WPComUser: Codable, Hashable, Sendable {
    public var id: Int
    public var username: String
    public var displayName: String
    public var avatarURL: URL?

    public init(id: Int, username: String, displayName: String, avatarURL: URL? = nil) {
        self.id = id; self.username = username; self.displayName = displayName; self.avatarURL = avatarURL
    }
}

/// Reads the signed-in WordPress.com account and the sites it can post to.
public struct WPComAccount: Sendable {
    public static let apiBase = URL(string: "https://public-api.wordpress.com/rest/")!
    /// Fields requested from `me/sites`.
    static let siteFields = "ID,name,URL,icon,capabilities,jetpack,is_deleted,is_expired,options"

    private let token: String
    private let session: URLSession

    public init(token: String, session: URLSession = .shared) {
        self.token = token
        self.session = session
    }

    /// `GET /rest/v1.1/me`
    public func me() async throws -> WPComUser {
        let json = try await get("v1.1/me")
        guard let id = (json["ID"] as? NSNumber)?.intValue, let username = json["username"] as? String else {
            throw AuthError.unexpectedResponse
        }
        let display = (json["display_name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? username
        let avatar = (json["avatar_URL"] as? String).flatMap(URL.init(string:))
        return WPComUser(id: id, username: username, displayName: display, avatarURL: avatar)
    }

    /// `GET /rest/v1.2/me/sites`, keeping sites the person can at least edit posts on.
    ///
    /// - Parameter accountID: Stored on each site as `Site.accountID`. Pass `String(me().id)`;
    ///   when nil, `me()` is called to get it.
    public func sites(accountID: String? = nil) async throws -> [Site] {
        let account: String
        if let accountID { account = accountID } else { account = String(try await me().id) }
        let json = try await get("v1.2/me/sites", query: [
            URLQueryItem(name: "fields", value: Self.siteFields),
            URLQueryItem(name: "include_domain_only", value: "false"),
            URLQueryItem(name: "site_visibility", value: "all"),
        ])
        guard let list = json["sites"] as? [[String: Any]] else { throw AuthError.unexpectedResponse }
        return list.compactMap { Self.site(from: $0, accountID: account) }
    }

    /// Maps one `me/sites` entry, or nil when it should be skipped.
    static func site(from s: [String: Any], accountID: String) -> Site? {
        guard let id = (s["ID"] as? NSNumber)?.intValue,
              let urlString = s["URL"] as? String, let url = URL(string: urlString)
        else { return nil }
        if (s["is_deleted"] as? Bool) == true || (s["is_expired"] as? Bool) == true { return nil }
        let options = s["options"] as? [String: Any] ?? [:]
        if (options["is_domain_only"] as? Bool) == true || (options["is_redirect"] as? Bool) == true { return nil }
        let caps = s["capabilities"] as? [String: Any] ?? [:]
        guard (caps["edit_posts"] as? Bool) == true else { return nil }

        let icon = s["icon"] as? [String: Any]
        let iconURL = ((icon?["img"] as? String) ?? (icon?["ico"] as? String)).flatMap(URL.init(string:))
        let rawName = (s["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let name = rawName.isEmpty ? (url.host() ?? urlString) : decodeEntities(rawName)
        return Site(name: name, url: url, kind: .wpcom, wpcomSiteID: id, accountID: accountID, iconURL: iconURL)
    }

    /// WordPress.com returns site names HTML-escaped.
    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        let map = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#039;": "'", "&#39;": "'",
                   "&#8217;": "\u{2019}", "&#8216;": "\u{2018}", "&#8220;": "\u{201C}", "&#8221;": "\u{201D}",
                   "&#8211;": "\u{2013}", "&#8212;": "\u{2014}", "&nbsp;": "\u{00A0}"]
        var out = s
        for (k, v) in map where k != "&amp;" { out = out.replacingOccurrences(of: k, with: v) }
        return out.replacingOccurrences(of: "&amp;", with: "&")
    }

    private func get(_ path: String, query: [URLQueryItem] = []) async throws -> [String: Any] {
        var c = URLComponents(url: Self.apiBase.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { c.queryItems = query }
        var request = URLRequest(url: c.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await HTTP.send(request, session: session)
        switch response.statusCode {
        case 200..<300: break
        case 401, 403: throw AuthError.invalidCredentials
        default: throw AuthError.server(status: response.statusCode)
        }
        guard let json = HTTP.jsonObject(data) else { throw AuthError.unexpectedResponse }
        return json
    }
}
