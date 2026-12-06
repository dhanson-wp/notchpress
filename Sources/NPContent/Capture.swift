import Foundation
import NPCore
import UniformTypeIdentifiers

/// Something dropped on the notch, shared to NotchPress, or pasted.
public enum CapturedItem: Sendable, Hashable {
    case url(URL, title: String?)
    case text(String)
    case file(URL)
    case imageData(Data, suggestedName: String?)
}

public enum CaptureClassifier {
    /// The post format that fits what was captured, limited to formats the site supports.
    /// Quotes are never guessed; the quote route asks for them explicitly.
    public static func suggestedFormat(for items: [CapturedItem], site: Site?) -> PostFormat {
        var urls = 0, texts = 0, images = 0, videos = 0, audio = 0, files = 0
        for item in items {
            switch item {
            case .url: urls += 1
            case .text(let s):
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if t.isEmpty { continue }
                if loneURL(t) != nil { urls += 1 } else { texts += 1 }
            case .imageData: images += 1
            case .file(let f):
                switch mediaKind(forFile: f) {
                case .image: images += 1
                case .video: videos += 1
                case .audio: audio += 1
                case .file, nil: files += 1
                }
            }
        }

        let guess: PostFormat
        if videos > 0 && images == 0 && audio == 0 { guess = videos == 1 ? .video : .standard }
        else if audio > 0 && images == 0 && videos == 0 { guess = audio == 1 ? .audio : .standard }
        else if videos + audio > 0 { guess = .standard }
        else if images > 1 { guess = .gallery }
        else if images == 1 { guess = .image }
        else if files > 0 { guess = .standard }
        else if urls == 1 { guess = .link }
        else { guess = .status }

        guard let site else { return guess }
        let supported = Set(site.capabilities.postFormats)
        let chain: [PostFormat] = switch guess {
        case .gallery: [.gallery, .image]
        case .status: [.status, .aside]
        default: [guess]
        }
        return chain.first(where: supported.contains) ?? .standard
    }

    /// Image, video, or audio by the file's type; `.file` for other documents; nil for folders
    /// and paths with no recognizable type.
    public static func mediaKind(forFile url: URL) -> MediaKind? {
        if url.hasDirectoryPath { return nil }
        guard !url.pathExtension.isEmpty, let type = UTType(filenameExtension: url.pathExtension) else { return nil }
        if type.isDynamic { return nil }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .movie) || type.conforms(to: .video) || type.conforms(to: .audiovisualContent) { return .video }
        if type.conforms(to: .folder) || type.conforms(to: .directory) { return nil }
        return .file
    }

    public static func mimeType(forFile url: URL) -> String {
        guard !url.pathExtension.isEmpty, let type = UTType(filenameExtension: url.pathExtension) else {
            return "application/octet-stream"
        }
        return type.preferredMIMEType ?? "application/octet-stream"
    }

    /// The http and https links in `text`, in order.
    public static func urls(in text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { m in
            guard let u = m.url, let s = u.scheme?.lowercased(), s == "http" || s == "https" else { return nil }
            return u
        }
    }

    /// The URL when `text` is nothing but one http(s) link.
    static func loneURL(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(where: \.isWhitespace),
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let matches = detector.matches(in: t, range: NSRange(t.startIndex..., in: t))
        guard matches.count == 1, let m = matches.first, m.range.location == 0, m.range.length == (t as NSString).length,
              let u = m.url, let s = u.scheme?.lowercased(), s == "http" || s == "https",
              t.lowercased().hasPrefix("http") else { return nil }
        return u
    }
}

public extension Draft {
    /// The format this draft should have given what is attached, out of the formats the site offers.
    ///
    /// Standard and quote posts hold any media under their text, so they never change. A format the
    /// person picked is kept too, except that a picked image post becomes a gallery when a second
    /// image arrives. Otherwise video makes a video post, several images a gallery, and so on.
    func formatSettledForMedia(available: [PostFormat]) -> PostFormat {
        guard format != .standard, format != .quote else { return format }
        let images = media.filter { $0.kind == .image }.count
        let hasVideo = media.contains { $0.kind == .video }
        let hasAudio = media.contains { $0.kind == .audio }
        var wanted = format
        if formatPicked == true {
            if format == .image, images > 1 { wanted = .gallery }
        } else if hasVideo { wanted = .video }
        else if hasAudio, images == 0 { wanted = .audio }
        else if images > 1 { wanted = .gallery }
        else if images == 1, [.status, .aside, .gallery, .link].contains(format), linkURL == nil { wanted = .image }
        else if images == 1, format == .gallery { wanted = .image }
        return available.contains(wanted) ? wanted : format
    }

    /// Folds captured links and text into the draft and returns the files and image data, which the
    /// app copies into its store and attaches itself.
    ///
    /// A link goes into `linkURL` when this is a link post with no link yet; otherwise links and text
    /// are appended to the body as new paragraphs.
    @discardableResult
    mutating func apply(_ items: [CapturedItem], site: Site?, replacingFormat: Bool) -> [CapturedItem] {
        if replacingFormat {
            format = CaptureClassifier.suggestedFormat(for: items, site: site)
        }
        var media: [CapturedItem] = []
        var changed = false

        func append(_ s: String) {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return }
            let current = body.trimmingCharacters(in: .whitespacesAndNewlines)
            body = current.isEmpty ? t : current + "\n\n" + t
            changed = true
        }
        func takeLink(_ url: URL, title: String?) -> Bool {
            guard format == .link, linkURL == nil else { return false }
            linkURL = url
            if let title, !title.isEmpty, linkPreview == nil { linkPreview = LinkPreview(url: url, title: title) }
            changed = true
            return true
        }

        for item in items {
            switch item {
            case .url(let url, let title):
                if takeLink(url, title: title) { continue }
                let t = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if t.isEmpty {
                    append(url.absoluteString)
                } else {
                    let label = t.replacingOccurrences(of: "\\", with: "\\\\")
                        .replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
                    append("[\(label)](\(url.absoluteString))")
                }
            case .text(let s):
                if let url = CaptureClassifier.loneURL(s), takeLink(url, title: nil) { continue }
                append(s)
            case .file, .imageData:
                media.append(item)
            }
        }
        if changed || replacingFormat { updatedAt = Date() }
        return media
    }
}
