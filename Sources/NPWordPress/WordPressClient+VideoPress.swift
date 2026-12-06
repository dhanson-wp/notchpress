import Foundation
import NPCore

// Sending a video to VideoPress.
//
// A plain `POST wp/v2/media` leaves the file on the site as an ordinary video, even where VideoPress
// is on. VideoPress has its own door: the site hands out a short-lived upload token, and the file
// goes to WordPress.com in pieces (the tus resumable-upload protocol). The last piece's reply names
// the new video. Sources for each step are in docs/wordpress-api-notes.md.

extension WordPressClient {
    /// The size of each piece sent to VideoPress. Matches what Jetpack's own uploader uses.
    public static let videoPressChunkSize = 10_000_000

    struct VideoPressTicket {
        var token: String
        var endpoint: URL
    }

    /// Uploads a video to VideoPress and returns it with its `videoPressGUID` set.
    ///
    /// Throws `WordPressError.notFound` or `.notAllowed` when the site can't hand out an upload token
    /// (VideoPress is off, or the plan doesn't include it), so the caller can fall back to `uploadMedia`.
    public func uploadVideoToVideoPress(fileURL: URL, filename: String, mimeType: String, caption: String,
                                        chunkSize: Int = WordPressClient.videoPressChunkSize,
                                        progress: @escaping @Sendable (Double) -> Void) async throws -> RemoteMedia {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber)?.int64Value, size > 0,
              let handle = try? FileHandle(forReadingFrom: fileURL) else {
            throw WordPressError.unreadableFile(path: fileURL.path)
        }
        defer { try? handle.close() }
        let ticket = try await videoPressTicket()

        // 1. Announce the upload. The reply says where the pieces go and gives a token for them.
        var create = URLRequest(url: ticket.endpoint)
        create.httpMethod = "POST"
        create.setValue("1.0.0", forHTTPHeaderField: "Tus-Resumable")
        create.setValue(String(size), forHTTPHeaderField: "Upload-Length")
        create.setValue(Self.tusMetadata(["filename": filename, "filetype": mimeType.isEmpty ? "video/mp4" : mimeType]), forHTTPHeaderField: "Upload-Metadata")
        create.setValue(ticket.token, forHTTPHeaderField: "x-videopress-upload-token")
        let (createData, created) = try await videoPressSend(create, body: nil, delegate: nil)
        guard (200..<300).contains(created.statusCode), let location = created.value(forHTTPHeaderField: "Location"),
              let target = URL(string: location, relativeTo: ticket.endpoint)?.absoluteURL else {
            throw Self.videoPressFailure(createData, created)
        }
        let pieceToken = created.value(forHTTPHeaderField: "x-videopress-upload-key-token") ?? ticket.token

        // 2. Send the pieces in order. A piece that fails is asked about and sent again.
        var offset: Int64 = 0
        var attempts = 0
        var finished: HTTPURLResponse?
        while offset < size {
            try Task.checkCancellation()
            try handle.seek(toOffset: UInt64(offset))
            let chunk = try handle.read(upToCount: max(1, chunkSize)) ?? Data()
            guard !chunk.isEmpty else { throw WordPressError.unreadableFile(path: fileURL.path) }

            // WordPress.com wants PATCH sent as POST with an override header.
            var patch = URLRequest(url: target)
            patch.httpMethod = "POST"
            patch.setValue("PATCH", forHTTPHeaderField: "X-HTTP-Method-Override")
            patch.setValue("1.0.0", forHTTPHeaderField: "Tus-Resumable")
            patch.setValue(String(offset), forHTTPHeaderField: "Upload-Offset")
            patch.setValue("application/offset+octet-stream", forHTTPHeaderField: "Content-Type")
            patch.setValue(pieceToken, forHTTPHeaderField: "x-videopress-upload-token")
            patch.timeoutInterval = 300
            let base = offset
            let delegate = UploadProgressDelegate { fraction in
                progress(min(0.99, (Double(base) + fraction / 0.99 * Double(chunk.count)) / Double(size)))
            }
            do {
                let (data, http) = try await videoPressSend(patch, body: chunk, delegate: delegate)
                if (200..<300).contains(http.statusCode) {
                    offset = Int64(http.value(forHTTPHeaderField: "Upload-Offset") ?? "") ?? (offset + Int64(chunk.count))
                    attempts = 0
                    finished = http
                    continue
                }
                guard [408, 409, 423, 429, 500, 502, 503, 504].contains(http.statusCode), attempts < 4 else { throw Self.videoPressFailure(data, http) }
            } catch let error as WordPressError {
                guard case .unreachable = error, attempts < 4 else { throw error }
            }
            attempts += 1
            try await Task.sleep(for: .seconds(Double(attempts)))
            // Ask how much arrived, and carry on from there.
            var head = URLRequest(url: target)
            head.httpMethod = "GET"
            head.setValue("HEAD", forHTTPHeaderField: "X-HTTP-Method-Override")
            head.setValue("1.0.0", forHTTPHeaderField: "Tus-Resumable")
            head.setValue(pieceToken, forHTTPHeaderField: "x-videopress-upload-token")
            if let (_, http) = try? await videoPressSend(head, body: nil, delegate: nil),
               let known = Int64(http.value(forHTTPHeaderField: "Upload-Offset") ?? "") {
                offset = known
            }
        }

        // 3. The reply to the last piece names the video.
        guard let finished, let guid = finished.value(forHTTPHeaderField: "x-videopress-upload-guid"), !guid.isEmpty,
              let id = Int(finished.value(forHTTPHeaderField: "x-videopress-upload-media-id") ?? ""),
              let source = URL(string: finished.value(forHTTPHeaderField: "x-videopress-upload-src-url") ?? "") else {
            throw WordPressError.unexpectedResponse(detail: "VideoPress took the file but didn't say where it put it")
        }
        progress(1)
        if !caption.isEmpty, let body = try? JSONEncoder().encode(["caption": caption]) {
            // Best effort: the video is already safe if this fails.
            _ = try? await send("POST", "wp/v2", "media/\(id)", body: body)
        }
        return RemoteMedia(id: id, sourceURL: source, mimeType: "video/videopress", videoPressGUID: guid)
    }

    /// Asks the site for a VideoPress upload token and the address to send to.
    func videoPressTicket() async throws -> VideoPressTicket {
        let path = site.kind == .wpcom ? "media/videopress-upload-jwt" : "videopress/upload-jwt"
        let reply = try await send("POST", "wpcom/v2", path)
        guard let token = reply["upload_token"]?.stringValue, !token.isEmpty else {
            throw WordPressError.notAllowed(message: reply["message"]?.stringValue ?? "This site didn't offer a VideoPress upload.")
        }
        if let raw = reply["upload_url"]?.stringValue, let url = URL(string: raw), url.scheme == "https",
           url.host()?.hasSuffix("wordpress.com") == true {
            return VideoPressTicket(token: token, endpoint: url)
        }
        let blog = reply["upload_blog_id"]?.intValue ?? reply["upload_blog_id"]?.stringValue.flatMap(Int.init) ?? site.wpcomSiteID
        guard let blog, let url = URL(string: "https://public-api.wordpress.com/rest/v1.1/video-uploads/\(blog)/") else {
            throw WordPressError.unexpectedResponse(detail: "no VideoPress upload address")
        }
        return VideoPressTicket(token: token, endpoint: url)
    }

    /// One request to WordPress.com's upload service. It carries only the upload token, never the site's own credential.
    private func videoPressSend(_ request: URLRequest, body: Data?, delegate: URLSessionTaskDelegate?) async throws -> (Data, HTTPURLResponse) {
        do {
            let data: Data, response: URLResponse
            if let body { (data, response) = try await session.upload(for: request, from: body, delegate: delegate) }
            else { (data, response) = try await session.data(for: request, delegate: delegate) }
            guard let http = response as? HTTPURLResponse else { throw WordPressError.unexpectedResponse(detail: "not an HTTP response") }
            return (data, http)
        } catch let error as URLError {
            throw Self.transportError(error)
        }
    }

    private static func videoPressFailure(_ data: Data, _ http: HTTPURLResponse) -> WordPressError {
        if (200..<300).contains(http.statusCode) { return .unexpectedResponse(detail: "VideoPress didn't say where to send the file") }
        do { _ = try check(data, http) } catch let error as WordPressError { return error } catch {}
        return .site(code: "videopress_upload_failed", message: "VideoPress couldn't take the upload (HTTP \(http.statusCode)).", status: http.statusCode)
    }

    /// tus metadata: `key base64(value)` pairs joined by commas.
    static func tusMetadata(_ pairs: KeyValuePairs<String, String>) -> String {
        pairs.map { "\($0.key) \(Data($0.value.utf8).base64EncodedString())" }.joined(separator: ",")
    }
}
