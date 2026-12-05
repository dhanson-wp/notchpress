import Foundation
import NPCore

public enum LinkPreviewError: Error, Equatable, Sendable {
    /// Only http and https links can be previewed.
    case unsupportedScheme
    /// The server answered with an error status.
    case httpStatus(Int)
}

/// Fetches a page and reads its Open Graph, Twitter card, and plain HTML metadata.
public struct LinkPreviewFetcher: Sendable {
    public static let maxBytes = 512 * 1024
    public static let timeout: TimeInterval = 10
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func preview(for url: URL) async throws -> LinkPreview {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host() != nil else {
            throw LinkPreviewError.unsupportedScheme
        }
        var request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: Self.timeout)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        let finished = request
        let (data, response) = try await withThrowingTaskGroup(of: (Data, URLResponse).self) { group in
            group.addTask { try await self.fetch(finished) }
            group.addTask {
                try await Task.sleep(for: .seconds(Self.timeout))
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw LinkPreviewError.httpStatus(http.statusCode)
        }
        let finalURL = response.url ?? url
        let mime = response.mimeType?.lowercased() ?? "text/html"
        if mime.hasPrefix("image/") {
            return LinkPreview(url: url, siteName: HTMLMetadata.displayHost(finalURL), imageURL: finalURL)
        }
        guard mime.contains("html") || mime.contains("xml") || mime == "text/plain" else {
            return LinkPreview(url: url, siteName: HTMLMetadata.displayHost(finalURL))
        }
        let html = HTMLMetadata.decode(data, headerCharset: response.textEncodingName)
        return HTMLMetadata.preview(html: html, requestedURL: url, baseURL: finalURL)
    }

    private func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        var data = Data()
        data.reserveCapacity(min(Int(response.expectedContentLength > 0 ? response.expectedContentLength : 65_536), Self.maxBytes))
        for try await byte in bytes {
            data.append(byte)
            if data.count >= Self.maxBytes { break }
        }
        bytes.task.cancel()
        return (data, response)
    }
}

/// HTML metadata extraction, kept separate from networking so it can be tested on fixtures.
enum HTMLMetadata {
    static func displayHost(_ url: URL) -> String? {
        guard var host = url.host()?.lowercased() else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    /// Decodes the body using the header charset, then a `<meta charset>`, then UTF-8, then Latin-1.
    static func decode(_ data: Data, headerCharset: String?) -> String {
        if let name = headerCharset, let enc = encoding(named: name), let s = String(data: data, encoding: enc) { return s }
        let head = String(decoding: data.prefix(4096), as: UTF8.self)
        if let m = head.firstMatch(of: /(?i)<meta[^>]+charset\s*=\s*["']?\s*([A-Za-z0-9_:.\-]+)/),
           let enc = encoding(named: String(m.1)), let s = String(data: data, encoding: enc) {
            return s
        }
        if let s = String(data: data, encoding: .utf8) { return s }
        // A truncated read can split a UTF-8 sequence at the end; drop up to three bytes and retry.
        for cut in 1...3 where data.count > cut {
            if let s = String(data: data.dropLast(cut), encoding: .utf8) { return s }
        }
        return String(data: data, encoding: .isoLatin1) ?? String(decoding: data, as: UTF8.self)
    }

    static func encoding(named name: String) -> String.Encoding? {
        let cf = CFStringConvertIANACharSetNameToEncoding(name.trimmingCharacters(in: .whitespaces) as CFString)
        guard cf != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }

    static func preview(html rawHTML: String, requestedURL: URL, baseURL: URL) -> LinkPreview {
        // Scripts, styles, and comments can hold tag-like text; drop them first.
        let html = rawHTML
            .replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<script\\b[^>]*>.*?</script>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?is)<style\\b[^>]*>.*?</style>", with: "", options: .regularExpression)

        var meta: [String: String] = [:]
        var icons: [(rel: String, href: String)] = []
        var base = baseURL

        for tag in html.matches(of: /(?i)<(meta|link|base)\b([^>]*)>/) {
            let kind = tag.1.lowercased()
            let attrs = attributes(String(tag.2))
            switch kind {
            case "meta":
                guard let content = attrs["content"] else { continue }
                for key in [attrs["property"], attrs["name"], attrs["itemprop"]].compactMap({ $0?.lowercased() }) where meta[key] == nil {
                    meta[key] = content
                }
            case "link":
                guard let rel = attrs["rel"]?.lowercased(), let href = attrs["href"] else { continue }
                let rels = rel.split(separator: " ")
                if rels.contains("icon") || rels.contains("apple-touch-icon") || rels.contains("apple-touch-icon-precomposed") {
                    icons.append((rel, href))
                }
            default:
                if let href = attrs["href"], let u = URL(string: href, relativeTo: baseURL)?.absoluteURL { base = u }
            }
        }

        func text(_ keys: String...) -> String? {
            for k in keys {
                if let v = meta[k].map(clean), !v.isEmpty { return v }
            }
            return nil
        }
        func link(_ raw: String?) -> URL? {
            guard let raw = raw.map({ HTMLText.decodeEntities($0).trimmingCharacters(in: .whitespacesAndNewlines) }), !raw.isEmpty,
                  let u = URL(string: raw, relativeTo: base)?.absoluteURL,
                  let s = u.scheme?.lowercased(), s == "http" || s == "https" else { return nil }
            return u
        }

        let titleTag = html.firstMatch(of: /(?is)<title[^>]*>(.*?)<\/title>/).map { clean(String($0.1)) }
        let title = text("og:title", "twitter:title") ?? titleTag.flatMap { $0.isEmpty ? nil : $0 }
        let summary = text("og:description", "twitter:description", "description")
        let siteName = text("og:site_name", "application-name") ?? displayHost(baseURL)
        let image = link(meta["og:image"] ?? meta["og:image:url"] ?? meta["og:image:secure_url"]
                         ?? meta["twitter:image"] ?? meta["twitter:image:src"] ?? meta["image"])
        let touch = icons.first { $0.rel.contains("apple-touch-icon") }
        let icon = link((touch ?? icons.first)?.href)

        return LinkPreview(url: requestedURL, title: title, summary: summary, siteName: siteName, imageURL: image, iconURL: icon)
    }

    static func clean(_ s: String) -> String {
        HTMLText.collapseWhitespace(HTMLText.decodeEntities(HTMLText.stripTags(s)).replacingOccurrences(of: "\u{00A0}", with: " "))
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
}
