import Foundation
import NPCore

/// `notchpress://new`: start a post.
public struct NewPostRequest: Sendable, Equatable, Hashable {
    public var format: PostFormat?
    public var text: String?
    public var url: URL?
    public var title: String?
    /// A site URL or host, as given. Match it with `NotchPressURL.site(matching:in:)`.
    public var site: String?
    public var tags: [String]

    public init(format: PostFormat? = nil, text: String? = nil, url: URL? = nil, title: String? = nil, site: String? = nil, tags: [String] = []) {
        self.format = format; self.text = text; self.url = url; self.title = title; self.site = site; self.tags = tags
    }
}

/// `notchpress://quote`: start a quote post from selected text.
public struct QuoteRequest: Sendable, Equatable, Hashable {
    public var text: String
    /// Where the quote came from.
    public var url: URL?
    /// The source's title, used as the citation.
    public var title: String?

    public init(text: String, url: URL? = nil, title: String? = nil) {
        self.text = text; self.url = url; self.title = title
    }
}

/// `notchpress://shot`: a screenshot or recording handed over by another app, usually already uploaded.
public struct ShotHandoff: Sendable, Equatable, Hashable {
    public enum Kind: String, Sendable, Equatable, Hashable { case image, recording }

    /// The site the media was uploaded to, as a URL or host.
    public var site: String?
    public var mediaID: Int?
    public var mediaURL: URL?
    /// The file on this Mac.
    public var localFile: URL?
    public var kind: Kind
    public var width: Int?
    public var height: Int?

    public init(site: String? = nil, mediaID: Int? = nil, mediaURL: URL? = nil, localFile: URL? = nil,
                kind: Kind = .image, width: Int? = nil, height: Int? = nil) {
        self.site = site; self.mediaID = mediaID; self.mediaURL = mediaURL; self.localFile = localFile
        self.kind = kind; self.width = width; self.height = height
    }

    /// True when the media is already on the site and doesn't need uploading.
    public var isUploaded: Bool { mediaID != nil && mediaURL != nil }
}

/// `notchpress://follow`: open the Follow card for a blog.
public struct FollowRequest: Sendable, Equatable, Hashable {
    /// The blog's address, or any page or post on it. Nil opens the card empty.
    public var url: URL?

    public init(url: URL? = nil) {
        self.url = url
    }
}

public enum IncomingCommand: Sendable, Equatable {
    case newPost(NewPostRequest)
    case quote(QuoteRequest)
    case shot(ShotHandoff)
    case follow(FollowRequest)
    case open
    case oauthCallback(URL)
    case appPasswordCallback(URL)
}

/// Parses and builds `notchpress://` URLs. See `docs/url-scheme.md`.
public enum NotchPressURL {
    public static let scheme = "notchpress"
    /// Longest text accepted from a URL, to keep a hostile link from flooding the composer.
    public static let maxTextLength = 100_000

    public static func parse(_ url: URL) -> IncomingCommand? {
        guard url.scheme?.lowercased() == scheme,
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }

        // Accept both notchpress://new?… and notchpress:new?…
        var segments = comps.path.split(separator: "/").map { $0.lowercased() }
        if let host = comps.host?.lowercased(), !host.isEmpty { segments.insert(host, at: 0) }
        guard let command = segments.first else { return nil }
        let sub = segments.dropFirst()

        var query: [String: String] = [:]
        for item in comps.queryItems ?? [] where query[item.name.lowercased()] == nil {
            query[item.name.lowercased()] = item.value ?? ""
        }
        func string(_ key: String) -> String? {
            guard let v = query[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else { return nil }
            return String(v.prefix(maxTextLength))
        }
        func text(_ key: String) -> String? {
            // Body text keeps its inner line breaks; only the ends are trimmed.
            string(key)
        }
        func webURL(_ key: String) -> URL? {
            guard let s = string(key), let u = URL(string: s), let sc = u.scheme?.lowercased(),
                  sc == "http" || sc == "https", u.host() != nil else { return nil }
            return u
        }
        func int(_ key: String) -> Int? { string(key).flatMap { Int($0) } }

        switch (command, Array(sub)) {
        case ("new", []):
            let tags = (string("tags") ?? "").split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            return .newPost(NewPostRequest(format: string("format").flatMap { PostFormat(rawValue: $0.lowercased()) },
                                           text: text("text"), url: webURL("url"), title: string("title"),
                                           site: string("site"), tags: tags))
        case ("quote", []):
            guard let t = text("text") else { return nil }
            return .quote(QuoteRequest(text: t, url: webURL("url"), title: string("title")))
        case ("shot", []):
            let kind: ShotHandoff.Kind
            if let k = string("kind") {
                guard let parsed = ShotHandoff.Kind(rawValue: k.lowercased()) else { return nil }
                kind = parsed
            } else {
                kind = .image
            }
            var file: URL?
            if let path = string("path") {
                let expanded = (path as NSString).expandingTildeInPath
                if path.lowercased().hasPrefix("file://") {
                    file = URL(string: path).flatMap { $0.isFileURL ? $0 : nil }
                } else if expanded.hasPrefix("/") {
                    file = URL(fileURLWithPath: expanded)
                }
            }
            let mediaID = int("media_id").flatMap { $0 > 0 ? $0 : nil }
            let mediaURL = webURL("url")
            // Either the uploaded media (id and URL) or a local file is required.
            guard (mediaID != nil && mediaURL != nil) || file != nil else { return nil }
            return .shot(ShotHandoff(site: string("site"), mediaID: mediaID, mediaURL: mediaURL, localFile: file, kind: kind,
                                     width: int("width").flatMap { $0 > 0 ? $0 : nil },
                                     height: int("height").flatMap { $0 > 0 ? $0 : nil }))
        case ("follow", []):
            // A missing or rejected url still opens the card, empty.
            return .follow(FollowRequest(url: webURL("url")))
        case ("open", []):
            return .open
        case ("oauth", ["callback"]):
            return .oauthCallback(url)
        case ("auth", ["app-password"]):
            return .appPasswordCallback(url)
        default:
            return nil
        }
    }

    /// Builds the URL for a command. Callback commands return their URL unchanged.
    public static func url(for command: IncomingCommand) -> URL {
        var comps = URLComponents()
        comps.scheme = scheme
        var items: [URLQueryItem] = []
        func add(_ name: String, _ value: String?) {
            if let value, !value.isEmpty { items.append(URLQueryItem(name: name, value: value)) }
        }
        switch command {
        case .newPost(let r):
            comps.host = "new"
            add("format", r.format?.rawValue)
            add("text", r.text)
            add("url", r.url?.absoluteString)
            add("title", r.title)
            add("site", r.site)
            add("tags", r.tags.isEmpty ? nil : r.tags.joined(separator: ","))
        case .quote(let r):
            comps.host = "quote"
            add("text", r.text)
            add("url", r.url?.absoluteString)
            add("title", r.title)
        case .shot(let s):
            comps.host = "shot"
            add("site", s.site)
            add("media_id", s.mediaID.map(String.init))
            add("url", s.mediaURL?.absoluteString)
            add("path", s.localFile?.path)
            add("kind", s.kind.rawValue)
            add("width", s.width.map(String.init))
            add("height", s.height.map(String.init))
        case .follow(let f):
            comps.host = "follow"
            add("url", f.url?.absoluteString)
        case .open:
            comps.host = "open"
        case .oauthCallback(let u), .appPasswordCallback(let u):
            return u
        }
        if !items.isEmpty {
            comps.queryItems = items
            // URLComponents leaves `+`, `&`-safe characters alone; encode the ones that change meaning in a query.
            comps.percentEncodedQuery = comps.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
        }
        return comps.url!
    }

    /// The site a request names, matched by host (ignoring `www.`) or full URL.
    public static func site(matching value: String, in sites: [Site]) -> Site? {
        func normalize(_ host: String) -> String {
            let h = host.lowercased()
            return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let host: String
        if let u = URL(string: trimmed), let h = u.host(), u.scheme != nil {
            host = h
        } else {
            host = trimmed.split(separator: "/").first.map(String.init) ?? trimmed
        }
        let wanted = normalize(host)
        let candidates = sites.filter { normalize($0.host) == wanted }
        guard candidates.count > 1, let u = URL(string: trimmed), u.scheme != nil else { return candidates.first }
        // Several sites on one host (subdirectory installs): prefer the longest matching path.
        let path = u.path()
        return candidates.filter { path.hasPrefix($0.url.path()) }.max { $0.url.path().count < $1.url.path().count } ?? candidates.first
    }
}
