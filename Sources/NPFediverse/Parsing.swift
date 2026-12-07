import Foundation

/// What a page's `<head>` says about the site and its fediverse accounts.
struct PageInfo: Sendable, Equatable {
    var siteName: String?
    var iconURL: URL?
    var feedURL: URL?
    /// The `<link rel="alternate" type="application/activity+json">` address.
    var activityURL: URL?
    /// The `fediverse:creator` handle, as written.
    var creator: String?
}

/// An actor document, reduced to what discovery shows.
struct ActorDocument: Sendable, Equatable {
    var id: URL
    var types: [String]
    var name: String?
    var preferredUsername: String?
    var webfinger: String?
    var iconURL: URL?
}

/// Pure parsing, kept apart from networking so it can be tested on fixtures.
enum Parsing {
    static let actorTypes: Set<String> = ["Person", "Service", "Organization", "Group", "Application"]
    static let blogTypes: Set<String> = ["Service", "Organization", "Group", "Application"]

    static func isWeb(_ url: URL) -> Bool {
        guard let s = url.scheme?.lowercased(), s == "http" || s == "https", let h = url.host(), !h.isEmpty else { return false }
        return true
    }

    /// `scheme://host[:port]/` for any web address.
    static func origin(of url: URL) -> URL? {
        guard isWeb(url), let scheme = url.scheme?.lowercased(), let host = url.host()?.lowercased() else { return nil }
        let port = url.port.map { ":\($0)" } ?? ""
        return URL(string: "\(scheme)://\(host)\(port)/")
    }

    static func isHomePage(_ url: URL) -> Bool {
        let path = url.path()
        return (path.isEmpty || path == "/") && url.query() == nil
    }

    /// Resolves a link against a base, keeping only http and https.
    static func webURL(_ raw: String?, base: URL?, decodingEntities: Bool = true) -> URL? {
        guard let raw = raw.map({ (decodingEntities ? decodeEntities($0) : $0).trimmingCharacters(in: .whitespacesAndNewlines) }), !raw.isEmpty,
              let url = URL(string: raw, relativeTo: base)?.absoluteURL, isWeb(url) else { return nil }
        return url
    }

    // MARK: Text

    /// UTF-8 first (forgiving a sequence cut off at the size cap), then Latin-1.
    static func decode(_ data: Data) -> String {
        if let s = String(data: data, encoding: .utf8) { return s }
        for cut in 1...3 where data.count > cut {
            if let s = String(data: data.dropLast(cut), encoding: .utf8) { return s }
        }
        return String(data: data, encoding: .isoLatin1) ?? String(decoding: data, as: UTF8.self)
    }

    static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "raquo": "»", "laquo": "«", "ndash": "–", "mdash": "—", "hellip": "…",
        "rsquo": "’", "lsquo": "‘", "rdquo": "”", "ldquo": "“", "middot": "·",
    ]

    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        var rest = Substring(s)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            let tail = rest[amp...]
            if let semi = tail.prefix(12).firstIndex(of: ";") {
                let name = tail[tail.index(after: amp)..<semi]
                var replacement: String?
                if name.hasPrefix("#x") || name.hasPrefix("#X") {
                    replacement = UInt32(name.dropFirst(2), radix: 16).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
                } else if name.hasPrefix("#") {
                    replacement = UInt32(name.dropFirst()).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
                } else {
                    replacement = namedEntities[name.lowercased()]
                }
                if let replacement {
                    out += replacement
                    rest = tail[tail.index(after: semi)...]
                    continue
                }
            }
            out += "&"
            rest = tail.dropFirst()
        }
        out += rest
        return out
    }

    /// Strips tags, decodes entities, and collapses whitespace.
    static func clean(_ s: String) -> String {
        let noTags = s.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        return decodeEntities(noTags)
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Attribute names (lowercased) to raw values.
    static func attributes(_ s: String) -> [String: String] {
        var out: [String: String] = [:]
        for m in s.matches(of: /([A-Za-z_:][-A-Za-z0-9_:.]*)\s*(?:=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?/) {
            let name = m.1.lowercased()
            guard out[name] == nil else { continue }
            out[name] = String(m.2 ?? m.3 ?? m.4 ?? "")
        }
        return out
    }

    // MARK: HTML

    static func pageInfo(html raw: String, base: URL) -> PageInfo {
        // Scripts, styles, and comments can hold tag-like text; drop them first.
        let html = raw
            .replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<script\\b[^>]*>.*?</script>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<style\\b[^>]*>.*?</style>", with: "", options: .regularExpression)

        var meta: [String: String] = [:]
        var icons: [(rel: String, href: String)] = []
        var feeds: [(href: String, title: String)] = []
        var activity: String?
        var base = base

        for tag in html.matches(of: /(?i)<(meta|link|base)\b([^>]*)>/) {
            let attrs = attributes(String(tag.2))
            switch tag.1.lowercased() {
            case "meta":
                guard let content = attrs["content"] else { continue }
                for key in [attrs["property"], attrs["name"]].compactMap({ $0?.lowercased() }) where meta[key] == nil {
                    meta[key] = content
                }
            case "link":
                guard let rel = attrs["rel"]?.lowercased(), let href = attrs["href"] else { continue }
                let rels = rel.split(separator: " ")
                let type = attrs["type"]?.lowercased() ?? ""
                if rels.contains("icon") || rels.contains("apple-touch-icon") || rels.contains("apple-touch-icon-precomposed") {
                    icons.append((rel, href))
                }
                if rels.contains("alternate") {
                    if type.hasPrefix("application/activity+json") || (type.hasPrefix("application/ld+json") && type.contains("activitystreams")) {
                        if activity == nil { activity = href }
                    } else if type.hasPrefix("application/rss+xml") || type.hasPrefix("application/atom+xml") {
                        feeds.append((href, attrs["title"] ?? ""))
                    }
                }
            default:
                if let u = webURL(attrs["href"], base: base) { base = u }
            }
        }

        func text(_ keys: String...) -> String? {
            for k in keys {
                if let v = meta[k].map(clean), !v.isEmpty { return v }
            }
            return nil
        }
        let titleTag = html.firstMatch(of: /(?is)<title[^>]*>(.*?)<\/title>/).map { clean(String($0.1)) }
        let siteName = text("og:site_name", "application-name") ?? titleTag.flatMap { $0.isEmpty ? nil : $0 }
        let touch = icons.first { $0.rel.contains("apple-touch-icon") }
        // WordPress lists the comments feed beside the posts feed; skip it.
        let feed = feeds.first { !$0.href.lowercased().contains("/comments/feed") && !$0.title.lowercased().contains("comments feed") }
            ?? feeds.first

        return PageInfo(
            siteName: siteName,
            iconURL: webURL((touch ?? icons.first)?.href, base: base),
            feedURL: webURL(feed?.href, base: base),
            activityURL: webURL(activity, base: base),
            creator: meta["fediverse:creator"].map { decodeEntities($0).trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        )
    }

    // MARK: Feeds

    static func looksLikeFeed(_ text: String) -> Bool {
        let head = text.prefix(2048).lowercased()
        return head.contains("<rss") || head.contains("<feed") || head.contains("<rdf:rdf")
    }

    /// The links of the first `limit` items in an RSS or Atom feed, in feed order (newest first on WordPress).
    static func feedItemLinks(_ text: String, base: URL, limit: Int) -> [URL] {
        var out: [URL] = []
        func add(_ url: URL?) {
            guard let url, !out.contains(url), out.count < limit else { return }
            out.append(url)
        }
        for item in text.matches(of: /(?is)<item\b[^>]*>(.*?)<\/item>/) where out.count < limit {
            let body = String(item.1)
            if let link = body.firstMatch(of: /(?is)<link>\s*(?:<!\[CDATA\[)?\s*(.*?)\s*(?:\]\]>)?\s*<\/link>/) {
                add(webURL(String(link.1), base: base))
            }
        }
        for entry in text.matches(of: /(?is)<entry\b[^>]*>(.*?)<\/entry>/) where out.count < limit {
            for tag in String(entry.1).matches(of: /(?i)<link\b([^>]*)>/) {
                let attrs = attributes(String(tag.1))
                let rel = attrs["rel"]?.lowercased() ?? "alternate"
                if rel == "alternate", let u = webURL(attrs["href"], base: base) { add(u); break }
            }
        }
        return out
    }

    // MARK: ActivityStreams

    static func types(_ value: Any?) -> [String] {
        if let s = value as? String { return [s] }
        if let a = value as? [Any] { return a.compactMap { $0 as? String } }
        return []
    }

    /// Reads an actor, or nil when the object is not one of the actor types.
    static func actor(_ obj: [String: Any], fallbackID: URL) -> ActorDocument? {
        let types = types(obj["type"])
        guard types.contains(where: actorTypes.contains) else { return nil }
        let id = webURL(obj["id"] as? String, base: nil, decodingEntities: false) ?? fallbackID
        func string(_ key: String) -> String? {
            (obj[key] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        }
        return ActorDocument(id: id, types: types, name: string("name"), preferredUsername: string("preferredUsername"),
                             webfinger: string("webfinger"), iconURL: imageURL(obj["icon"]))
    }

    /// `icon` can be a string, an Image object whose `url` is a string, a Link, or a list, or an array of any of these.
    static func imageURL(_ value: Any?) -> URL? {
        if let s = value as? String { return webURL(s, base: nil, decodingEntities: false) }
        if let o = value as? [String: Any] {
            return imageURL(o["url"]) ?? webURL(o["href"] as? String, base: nil, decodingEntities: false)
        }
        if let a = value as? [Any] {
            for v in a { if let u = imageURL(v) { return u } }
        }
        return nil
    }

    /// Every address `attributedTo` names. It can be a string, an object with an `id`, or an array of either.
    static func attributedTo(_ obj: [String: Any]) -> [URL] {
        var out: [URL] = []
        func walk(_ v: Any?) {
            if let s = v as? String, let u = webURL(s, base: nil, decodingEntities: false) {
                if !out.contains(u) { out.append(u) }
            } else if let o = v as? [String: Any] {
                walk(o["id"])
            } else if let a = v as? [Any] {
                a.forEach(walk)
            }
        }
        walk(obj["attributedTo"])
        return out
    }

    /// Whether an actor id is the WordPress ActivityPub plugin's blog actor (`?author=0`, or a path ending in `/actors/0`).
    static func isWordPressBlogActor(_ id: URL) -> Bool {
        if let items = URLComponents(url: id, resolvingAgainstBaseURL: false)?.queryItems,
           items.contains(where: { $0.name == "author" && $0.value == "0" }) { return true }
        var path = id.path()
        while path.hasSuffix("/") { path.removeLast() }
        return path.hasSuffix("/actors/0")
    }

    /// `user@host` from `acct:user@host`, `@user@host`, or `user@host`.
    static func bareHandle(_ raw: String?) -> String? {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if s.lowercased().hasPrefix("acct:") { s.removeFirst(5) }
        if s.hasPrefix("@") { s.removeFirst() }
        let parts = s.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return s
    }

    // MARK: WebFinger

    static func webfingerURL(origin: URL, resource: String) -> URL? {
        guard let base = URL(string: ".well-known/webfinger", relativeTo: origin)?.absoluteURL else { return nil }
        return URL(string: base.absoluteString + "?resource=" + percentEncode(resource))
    }

    /// Encodes everything outside the unreserved characters, so `:` `/` `?` `=` `&` `@` are all encoded.
    static func percentEncode(_ s: String) -> String {
        var allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        allowed.formIntersection(.urlQueryAllowed)
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    static func webfingerLinks(_ data: Data) -> (subject: String?, links: [[String: Any]])? {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return (obj["subject"] as? String, obj["links"] as? [[String: Any]] ?? [])
    }

    /// The actor address in a WebFinger reply (the `self` link typed as ActivityPub), and its subject.
    static func selfLink(inWebFinger data: Data) -> (actor: URL, subject: String?)? {
        guard let wf = webfingerLinks(data) else { return nil }
        for link in wf.links where (link["rel"] as? String) == "self" {
            let type = (link["type"] as? String)?.lowercased() ?? ""
            let isActivity = type.hasPrefix("application/activity+json")
                || (type.hasPrefix("application/ld+json") && type.contains("https://www.w3.org/ns/activitystreams"))
            if isActivity, let href = webURL(link["href"] as? String, base: nil, decodingEntities: false) {
                return (href, wf.subject)
            }
        }
        return nil
    }
}
