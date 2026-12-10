import Foundation
import NPCore

// Forgiving readers for WordPress JSON. Sites vary: fields go missing, numbers arrive as
// strings, and text comes either as `{ "raw", "rendered" }` or as a plain string.

extension JSONValue {
    /// A string, a number written as a string, or the `raw` (else `rendered`) of a text object.
    var flexString: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return n.rounded() == n && abs(n) < 1e15 ? String(Int64(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        case .object(let o):
            if let raw = o["raw"]?.stringValue { return raw }
            if let rendered = o["rendered"]?.stringValue { return HTMLText.plain(rendered) }
            return nil
        default: return nil
        }
    }

    /// Only the `raw` value of a text object, or a plain string.
    var rawString: String? {
        switch self {
        case .string(let s): return s
        case .object(let o): return o["raw"]?.stringValue
        default: return nil
        }
    }

    var flexInt: Int? {
        switch self {
        case .number(let n): return n.isFinite ? Int(n) : nil
        case .string(let s):
            let t = s.trimmingCharacters(in: .whitespaces)
            return Int(t) ?? Double(t).flatMap { $0.isFinite ? Int($0) : nil }
        case .bool(let b): return b ? 1 : 0
        default: return nil
        }
    }

    var flexDouble: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    var flexBool: Bool? {
        switch self {
        case .bool(let b): return b
        case .number(let n): return n != 0
        case .string(let s):
            switch s.lowercased() {
            case "1", "true", "yes", "on": return true
            case "0", "false", "no", "off", "": return false
            default: return nil
            }
        default: return nil
        }
    }

    var flexIntArray: [Int]? {
        if let a = arrayValue { return a.compactMap(\.flexInt) }
        if case .string(let s) = self { return s.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) } }
        return nil
    }

    var flexURL: URL? {
        guard let s = flexString?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        return URL(string: s)
    }
}

/// WordPress dates: `2026-12-05T09:30:00` (no zone) in either site-local or GMT form,
/// and full ISO 8601 with an offset from WordPress.com's v1.1 API.
enum WPDate {
    /// Parses a WordPress date. Strings without a zone are read in `timeZone`.
    static func parse(_ string: String?, timeZone: TimeZone) -> Date? {
        guard var s = string?.trimmingCharacters(in: .whitespaces), !s.isEmpty, !s.hasPrefix("0000-00-00") else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        if s.count == 19, s.dropFirst(10).first == " " {
            s = String(s.prefix(10)) + "T" + String(s.dropFirst(11))
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = timeZone
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    /// The GMT form WordPress expects in `date_gmt`: `2026-12-05T15:30:00`, no zone suffix.
    static func gmtString(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f.string(from: date)
    }
}

/// Turns rendered HTML snippets (titles, error messages) into plain text.
enum HTMLText {
    static func plain(_ html: String) -> String {
        guard html.contains("<") || html.contains("&") else { return html }
        var s = html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let named: [String: String] = [
            "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#039;": "'", "&apos;": "'",
            "&nbsp;": " ", "&hellip;": "…", "&ndash;": "–", "&mdash;": "—",
            "&lsquo;": "‘", "&rsquo;": "’", "&ldquo;": "“", "&rdquo;": "”",
        ]
        // Numeric entities first, then named ones, with &amp; last so "&amp;lt;" stays "&lt;".
        if let regex = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") {
            let ns = s as NSString
            var out = ""
            var last = 0
            for m in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                let hex = ns.substring(with: m.range(at: 1)) == "x"
                let digits = ns.substring(with: m.range(at: 2))
                if let v = UInt32(digits, radix: hex ? 16 : 10), let scalar = Unicode.Scalar(v) {
                    out.append(Character(scalar))
                } else {
                    out += ns.substring(with: m.range)
                }
                last = m.range.location + m.range.length
            }
            out += ns.substring(from: last)
            s = out
        }
        for (entity, char) in named where entity != "&amp;" { s = s.replacingOccurrences(of: entity, with: char) }
        s = s.replacingOccurrences(of: "&amp;", with: "&")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Model mapping

enum Mapping {
    static func post(_ json: JSONValue, site: Site) throws -> RemotePost {
        guard let obj = json.objectValue, let id = obj["id"]?.flexInt else {
            throw WordPressError.unexpectedResponse(detail: "a post without an id")
        }
        let tz = site.capabilities.timeZone
        let gmt = TimeZone(identifier: "UTC")!
        let date = WPDate.parse(obj["date_gmt"]?.flexString, timeZone: gmt) ?? WPDate.parse(obj["date"]?.flexString, timeZone: tz)
        let modified = WPDate.parse(obj["modified_gmt"]?.flexString, timeZone: gmt) ?? WPDate.parse(obj["modified"]?.flexString, timeZone: tz)

        var terms: [String: [Int]] = [:]
        let taxonomies = site.capabilities.taxonomies.isEmpty ? TaxonomyDefaults.core : site.capabilities.taxonomies
        for tax in taxonomies {
            if let ids = obj[tax.restBase]?.flexIntArray { terms[tax.slug] = ids }
        }
        let featured = obj["featured_media"]?.flexInt.flatMap { $0 > 0 ? $0 : nil }
        let format = obj["format"]?.flexString.flatMap(PostFormat.init(rawValue:)) ?? .standard
        return RemotePost(
            id: id,
            link: obj["link"]?.flexURL,
            status: obj["status"]?.flexString ?? "publish",
            format: format,
            title: obj["title"]?.flexString ?? "",
            rawContent: obj["content"]?.rawString ?? "",
            excerpt: obj["excerpt"]?.flexString ?? "",
            snippet: snippet(obj),
            date: date,
            modified: modified,
            sticky: obj["sticky"]?.flexBool ?? false,
            termIDs: terms,
            featuredMediaID: featured,
            meta: obj["meta"]?.objectValue ?? [:]
        )
    }

    /// The start of a post as one line of plain text, for lists. In edit context the manual excerpt
    /// is usually empty, so this reads the rendered content, then the rendered excerpt, then the raw markup.
    static func snippet(_ obj: [String: JSONValue], limit: Int = 140) -> String {
        func rendered(_ key: String) -> String? { obj[key]?.objectValue?["rendered"]?.stringValue ?? obj[key]?.stringValue }
        let sources = [rendered("content"), rendered("excerpt"), obj["content"]?.rawString]
        for source in sources.compactMap({ $0 }) {
            // Comments, scripts and styles go entirely; other tags become spaces so paragraphs don't run together.
            let stripped = source
                .replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "<(script|style)[^>]*>[\\s\\S]*?</\\1>", with: " ", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            let text = HTMLText.plain(stripped)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            return text.count > limit ? String(text.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…" : text
        }
        return ""
    }

    static func media(_ json: JSONValue) throws -> RemoteMedia {
        guard let obj = json.objectValue, let id = obj["id"]?.flexInt else {
            throw WordPressError.unexpectedResponse(detail: "an upload without an id")
        }
        guard let url = obj["source_url"]?.flexURL ?? obj["guid"]?.flexURL else {
            throw WordPressError.unexpectedResponse(detail: "an upload without a file address")
        }
        let details = obj["media_details"]
        let guid = obj["jetpack_videopress_guid"]?.flexString?.nilIfEmpty
            ?? obj["jetpack_videopress"]?["guid"]?.flexString?.nilIfEmpty
        return RemoteMedia(
            id: id,
            sourceURL: url,
            mimeType: obj["mime_type"]?.flexString ?? "",
            width: details?["width"]?.flexInt,
            height: details?["height"]?.flexInt,
            videoPressGUID: guid
        )
    }

    static func term(_ json: JSONValue) throws -> Term {
        guard let obj = json.objectValue, let id = obj["id"]?.flexInt ?? obj["ID"]?.flexInt else {
            throw WordPressError.unexpectedResponse(detail: "a term without an id")
        }
        let parent = obj["parent"]?.flexInt.flatMap { $0 > 0 ? $0 : nil }
        return Term(id: id, name: HTMLText.plain(obj["name"]?.flexString ?? ""), slug: obj["slug"]?.flexString ?? "",
                    parent: parent, count: obj["count"]?.flexInt)
    }

    static func socialConnection(_ json: JSONValue) -> SocialConnection? {
        guard let obj = json.objectValue,
              let id = obj["connection_id"]?.flexString?.nilIfEmpty ?? obj["id"]?.flexString?.nilIfEmpty else { return nil }
        let service = obj["service_name"]?.flexString ?? obj["service"]?.flexString ?? ""
        let name = obj["display_name"]?.flexString?.nilIfEmpty
            ?? obj["external_display"]?.flexString?.nilIfEmpty
            ?? obj["external_handle"]?.flexString?.nilIfEmpty
            ?? obj["username"]?.flexString?.nilIfEmpty
            ?? obj["service_label"]?.flexString?.nilIfEmpty
            ?? service
        // Broken connections can't share, so they aren't on by default.
        let status = obj["status"]?.stringValue
        let ok = status == nil || status == "ok"
        let enabled = ok && (obj["enabled"]?.flexBool ?? true)
        return SocialConnection(id: id, service: service, displayName: HTMLText.plain(name),
                                profilePictureURL: obj["profile_picture"]?.flexURL, enabledByDefault: enabled)
    }
}

enum TaxonomyDefaults {
    static let core: [TaxonomyInfo] = [
        TaxonomyInfo(slug: "category", name: "Categories", restBase: "categories", hierarchical: true),
        TaxonomyInfo(slug: "post_tag", name: "Tags", restBase: "tags", hierarchical: false),
    ]
}
