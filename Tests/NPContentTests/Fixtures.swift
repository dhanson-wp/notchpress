import Foundation
import NPCore
@testable import NPContent

enum Fixtures {
    static func site(videoPress: Bool = false, formats: [PostFormat] = PostFormat.allCases) -> Site {
        var caps = SiteCapabilities()
        caps.hasVideoPress = videoPress
        caps.postFormats = formats
        return Site(name: "Example", url: URL(string: "https://example.com")!, kind: .selfHosted, capabilities: caps)
    }

    static func image(_ id: Int, _ file: String = "photo.jpg", alt: String = "", caption: String = "") -> MediaAttachment {
        MediaAttachment(kind: .image, filename: file, mimeType: "image/jpeg", remoteID: id,
                        remoteURL: URL(string: "https://example.com/wp-content/uploads/\(file)")!,
                        alt: alt, caption: caption, state: .uploaded)
    }

    static func video(_ id: Int, guid: String? = nil, caption: String = "") -> MediaAttachment {
        MediaAttachment(kind: .video, filename: "clip.mp4", mimeType: "video/mp4", remoteID: id,
                        remoteURL: URL(string: "https://example.com/wp-content/uploads/clip.mp4")!,
                        videoPressGUID: guid, caption: caption, state: .uploaded)
    }

    static func audio(_ id: Int, caption: String = "") -> MediaAttachment {
        MediaAttachment(kind: .audio, filename: "song.mp3", mimeType: "audio/mpeg", remoteID: id,
                        remoteURL: URL(string: "https://example.com/wp-content/uploads/song.mp3")!,
                        caption: caption, state: .uploaded)
    }

    static func draft(_ format: PostFormat, body: String = "", media: [MediaAttachment] = []) -> Draft {
        var d = Draft(format: format)
        d.body = body
        d.media = media
        return d
    }

    static func p(_ inner: String) -> String { "<!-- wp:paragraph -->\n<p>\(inner)</p>\n<!-- /wp:paragraph -->" }

    static func img(_ id: Int, _ file: String = "photo.jpg", alt: String = "", caption: String = "") -> String {
        let cap = caption.isEmpty ? "" : "<figcaption class=\"wp-element-caption\">\(caption)</figcaption>"
        return "<!-- wp:image {\"id\":\(id),\"sizeSlug\":\"large\",\"linkDestination\":\"none\"} -->\n<figure class=\"wp-block-image size-large\"><img src=\"https://example.com/wp-content/uploads/\(file)\" alt=\"\(alt)\" class=\"wp-image-\(id)\"/>\(cap)</figure>\n<!-- /wp:image -->"
    }
}
