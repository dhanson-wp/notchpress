import Foundation
import NPCore

extension WordPressClient {
    // MARK: Posts

    public func createPost(_ payload: PostPayload) async throws -> RemotePost {
        let json = try await send("POST", "wp/v2", "posts", body: payload.jsonData())
        return try Mapping.post(json, site: site)
    }

    public func updatePost(id: Int, _ payload: PostPayload) async throws -> RemotePost {
        let json = try await send("POST", "wp/v2", "posts/\(id)", body: payload.jsonData())
        return try Mapping.post(json, site: site)
    }

    /// One post in edit context, so the raw block markup comes back.
    public func post(id: Int) async throws -> RemotePost {
        let json = try await send("GET", "wp/v2", "posts/\(id)", query: [URLQueryItem(name: "context", value: "edit")])
        return try Mapping.post(json, site: site)
    }

    /// Posts with the given statuses, newest first.
    public func posts(statuses: [String], perPage: Int, search: String?) async throws -> [RemotePost] {
        var query = [
            URLQueryItem(name: "context", value: "edit"),
            URLQueryItem(name: "status", value: (statuses.isEmpty ? ["publish"] : statuses).joined(separator: ",")),
            URLQueryItem(name: "per_page", value: String(min(max(perPage, 1), 100))),
            URLQueryItem(name: "orderby", value: "date"),
            URLQueryItem(name: "order", value: "desc"),
        ]
        if let search, !search.trimmingCharacters(in: .whitespaces).isEmpty {
            query.append(URLQueryItem(name: "search", value: search))
        }
        let json = try await send("GET", "wp/v2", "posts", query: query)
        guard let items = json.arrayValue else { throw WordPressError.unexpectedResponse(detail: "a post list that isn't a list") }
        return items.compactMap { try? Mapping.post($0, site: site) }
    }

    /// The posts with these ids as the site has them now, whatever their status, the trash included.
    /// Ids the site no longer has are left out.
    public func posts(ids: [Int]) async throws -> [RemotePost] {
        let unique = Array(Set(ids)).sorted()
        guard !unique.isEmpty else { return [] }
        var found: [RemotePost] = []
        for start in stride(from: 0, to: unique.count, by: 100) {
            let chunk = unique[start..<min(start + 100, unique.count)]
            let query = [
                URLQueryItem(name: "context", value: "edit"),
                URLQueryItem(name: "include", value: chunk.map(String.init).joined(separator: ",")),
                URLQueryItem(name: "status", value: "publish,future,draft,pending,private,trash"),
                URLQueryItem(name: "per_page", value: String(chunk.count)),
            ]
            let json = try await send("GET", "wp/v2", "posts", query: query)
            guard let items = json.arrayValue else { throw WordPressError.unexpectedResponse(detail: "a post list that isn't a list") }
            found += items.compactMap { try? Mapping.post($0, site: site) }
        }
        return found
    }

    /// Moves a post to the trash. It can be restored from the site's admin.
    public func trashPost(id: Int) async throws {
        _ = try await send("DELETE", "wp/v2", "posts/\(id)")
    }

    // MARK: Terms

    public func terms(in taxonomy: TaxonomyInfo, search: String?, perPage: Int) async throws -> [Term] {
        var query = [URLQueryItem(name: "per_page", value: String(min(max(perPage, 1), 100)))]
        if let search, !search.trimmingCharacters(in: .whitespaces).isEmpty {
            query.append(URLQueryItem(name: "search", value: search))
        } else {
            query += [URLQueryItem(name: "orderby", value: "count"), URLQueryItem(name: "order", value: "desc")]
        }
        let json = try await send("GET", "wp/v2", taxonomy.restBase, query: query)
        guard let items = json.arrayValue else { throw WordPressError.unexpectedResponse(detail: "a term list that isn't a list") }
        return items.compactMap { try? Mapping.term($0) }
    }

    /// Creates a term. If the site says it already exists, returns the existing one.
    public func createTerm(in taxonomy: TaxonomyInfo, name: String) async throws -> Term {
        let body = try JSONEncoder().encode(["name": name])
        let url = try url(namespace: "wp/v2", path: taxonomy.restBase)
        let (data, http) = try await raw(request("POST", url, json: body))
        if !(200..<300).contains(http.statusCode),
           let err = APIErrorBody(data: data, httpStatus: http.statusCode), err.code == "term_exists" {
            guard let existingID = err.data?["term_id"]?.flexInt ?? err.data?.flexInt else { throw err.wordPressError }
            if let existing = try? await send("GET", "wp/v2", "\(taxonomy.restBase)/\(existingID)"),
               let term = try? Mapping.term(existing) {
                return term
            }
            return Term(id: existingID, name: name, slug: "")
        }
        return try Mapping.term(Self.decodeJSON(Self.check(data, http)))
    }

    // MARK: Jetpack Social

    /// The site's Jetpack Social connections.
    public func socialConnections() async throws -> [SocialConnection] {
        let json = try await send("GET", "wpcom/v2", "publicize/connections")
        let items = json.arrayValue ?? json["connections"]?.arrayValue ?? []
        return items.compactMap(Mapping.socialConnection)
    }

    // MARK: Media

    /// Uploads a file from disk, streaming it, then sets its alt text and caption.
    public func uploadMedia(fileURL: URL, filename: String, mimeType: String, alt: String, caption: String,
                            progress: @escaping @Sendable (Double) -> Void) async throws -> RemoteMedia {
        guard FileManager.default.isReadableFile(atPath: fileURL.path) else {
            throw WordPressError.unreadableFile(path: fileURL.path)
        }
        let url = try url(namespace: "wp/v2", path: "media")
        var req = request("POST", url)
        req.setValue(mimeType.isEmpty ? "application/octet-stream" : mimeType, forHTTPHeaderField: "Content-Type")
        req.setValue(Self.contentDisposition(filename: filename), forHTTPHeaderField: "Content-Disposition")
        req.timeoutInterval = 600

        let delegate = UploadProgressDelegate(progress)
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.upload(for: req, fromFile: fileURL, delegate: delegate)
        } catch let error as URLError {
            throw Self.transportError(error)
        }
        guard let http = response as? HTTPURLResponse else { throw WordPressError.unexpectedResponse(detail: "not an HTTP response") }
        var media = try Mapping.media(Self.decodeJSON(Self.check(data, http)))
        progress(1)

        if !alt.isEmpty || !caption.isEmpty {
            var fields: [String: String] = [:]
            if !alt.isEmpty { fields["alt_text"] = alt }
            if !caption.isEmpty { fields["caption"] = caption }
            let updated = try await send("POST", "wp/v2", "media/\(media.id)", body: JSONEncoder().encode(fields))
            if let m = try? Mapping.media(updated) {
                media = RemoteMedia(id: m.id, sourceURL: m.sourceURL, mimeType: m.mimeType.isEmpty ? media.mimeType : m.mimeType,
                                    width: m.width ?? media.width, height: m.height ?? media.height,
                                    videoPressGUID: m.videoPressGUID ?? media.videoPressGUID)
            }
        }
        return media
    }

    /// `attachment; filename="..."`, with an RFC 5987 form for names that aren't plain ASCII.
    static func contentDisposition(filename: String) -> String {
        let cleaned = filename.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: "\\", with: "-")
        let ascii = String(cleaned.unicodeScalars.map { $0.isASCII && $0 != "\"" && $0.value >= 0x20 ? Character($0) : "_" })
        var header = "attachment; filename=\"\(ascii.isEmpty ? "upload" : ascii)\""
        if ascii != cleaned {
            let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
            let encoded = cleaned.addingPercentEncoding(withAllowedCharacters: allowed) ?? ascii
            header += "; filename*=UTF-8''\(encoded)"
        }
        return header
    }
}

/// Reports upload progress for one task.
final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    // Immutable after init; the closure itself is Sendable.
    private let report: @Sendable (Double) -> Void

    init(_ report: @escaping @Sendable (Double) -> Void) { self.report = report }

    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                    totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0 else { return }
        // Hold back the last bit until the site has answered.
        report(min(Double(totalBytesSent) / Double(totalBytesExpectedToSend), 1) * 0.99)
    }
}
