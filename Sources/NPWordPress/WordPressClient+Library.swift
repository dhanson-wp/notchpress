import Foundation
import NPCore

/// An item already in the site's media library.
public struct LibraryMedia: Sendable, Hashable, Identifiable {
    public var id: Int
    public var sourceURL: URL
    /// A small image to show in a grid: a resized copy for images, the poster for VideoPress videos.
    public var thumbnailURL: URL?
    public var mimeType: String
    public var kind: MediaKind
    public var title: String
    public var alt: String
    public var caption: String
    public var width: Int?
    public var height: Int?
    public var videoPressGUID: String?

    public init(id: Int, sourceURL: URL, thumbnailURL: URL? = nil, mimeType: String, kind: MediaKind, title: String = "",
                alt: String = "", caption: String = "", width: Int? = nil, height: Int? = nil, videoPressGUID: String? = nil) {
        self.id = id; self.sourceURL = sourceURL; self.thumbnailURL = thumbnailURL; self.mimeType = mimeType; self.kind = kind
        self.title = title; self.alt = alt; self.caption = caption; self.width = width; self.height = height
        self.videoPressGUID = videoPressGUID
    }

    /// The attachment to put in a draft: already on the site, nothing to upload.
    public func attachment(siteID: UUID) -> MediaAttachment {
        MediaAttachment(kind: kind, filename: sourceURL.lastPathComponent.isEmpty ? title : sourceURL.lastPathComponent, mimeType: mimeType,
                        remoteID: id, remoteURL: sourceURL, remoteSiteID: siteID, videoPressGUID: videoPressGUID,
                        alt: alt, caption: caption, width: width, height: height, state: .uploaded)
    }
}

extension WordPressClient {
    /// Lists the media library, newest first.
    /// - Parameters:
    ///   - kind: `.image`, `.video`, or `.audio` to filter; nil for everything.
    ///   - search: Words to look for in titles and file names.
    public func mediaLibrary(kind: MediaKind?, search: String?, page: Int = 1, perPage: Int = 40) async throws -> [LibraryMedia] {
        var query = [
            URLQueryItem(name: "per_page", value: String(min(max(perPage, 1), 100))),
            URLQueryItem(name: "page", value: String(max(page, 1))),
            URLQueryItem(name: "orderby", value: "date"),
            URLQueryItem(name: "order", value: "desc"),
        ]
        switch kind {
        case .image: query.append(URLQueryItem(name: "media_type", value: "image"))
        case .video: query.append(URLQueryItem(name: "media_type", value: "video"))
        case .audio: query.append(URLQueryItem(name: "media_type", value: "audio"))
        case .file, nil: break
        }
        if let search = search?.trimmingCharacters(in: .whitespacesAndNewlines), !search.isEmpty {
            query.append(URLQueryItem(name: "search", value: search))
        }
        let reply: JSONValue
        do {
            reply = try await send("GET", "wp/v2", "media", query: query)
        } catch let error as WordPressError {
            // Asking for a page past the end is how WordPress says "no more".
            if error.code == "rest_post_invalid_page_number" { return [] }
            throw error
        }
        return (reply.arrayValue ?? []).compactMap(Self.libraryMedia)
    }

    static func libraryMedia(_ json: JSONValue) -> LibraryMedia? {
        guard let media = try? Mapping.media(json), let obj = json.objectValue else { return nil }
        let mime = media.mimeType.lowercased()
        let type = obj["media_type"]?.stringValue ?? ""
        let kind: MediaKind = mime.hasPrefix("image/") || type == "image" ? .image
            : mime.hasPrefix("video/") || media.videoPressGUID != nil ? .video
            : mime.hasPrefix("audio/") ? .audio : .file
        let sizes = obj["media_details"]?["sizes"]
        var thumbnail = (sizes?["medium"] ?? sizes?["thumbnail"] ?? sizes?["medium_large"])?["source_url"]?.stringValue.flatMap(URL.init(string:))
        if thumbnail == nil, kind == .video {
            thumbnail = obj["jetpack_videopress"]?["poster"]?.stringValue.flatMap(URL.init(string:))
        }
        if thumbnail == nil, kind == .image { thumbnail = media.sourceURL }
        func text(_ key: String) -> String {
            let value = obj[key]
            let raw = value?["raw"]?.stringValue ?? value?["rendered"]?.stringValue ?? value?.stringValue ?? ""
            return HTMLText.plain(raw)
        }
        return LibraryMedia(id: media.id, sourceURL: media.sourceURL, thumbnailURL: thumbnail, mimeType: media.mimeType, kind: kind,
                            title: text("title"), alt: obj["alt_text"]?.stringValue ?? "", caption: text("caption"),
                            width: media.width, height: media.height, videoPressGUID: media.videoPressGUID)
    }
}
