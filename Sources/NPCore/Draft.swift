import Foundation

public enum MediaKind: String, Codable, Sendable { case image, video, audio, file }

public struct MediaAttachment: Codable, Hashable, Sendable, Identifiable {
    public enum UploadState: Codable, Hashable, Sendable {
        case local
        case uploading(progress: Double)
        case uploaded
        case failed(message: String)
    }
    public var id: UUID
    public var kind: MediaKind
    /// A file on this Mac, copied into the NotchPress drafts folder so it survives the source going away.
    public var localURL: URL?
    public var filename: String
    public var mimeType: String
    /// The attachment id on the site once uploaded.
    public var remoteID: Int?
    public var remoteURL: URL?
    /// The id of the site `remoteID` belongs to. Media is re-uploaded if the draft moves to another site.
    public var remoteSiteID: UUID?
    public var videoPressGUID: String?
    public var alt: String
    public var caption: String
    public var width: Int?
    public var height: Int?
    public var state: UploadState
    /// Which gallery an image belongs to, counting from 0. Nil means the first. Images that share a
    /// number are shown together; a post can hold several galleries.
    public var gallery: Int?

    public init(id: UUID = UUID(), kind: MediaKind, localURL: URL? = nil, filename: String, mimeType: String,
                remoteID: Int? = nil, remoteURL: URL? = nil, remoteSiteID: UUID? = nil, videoPressGUID: String? = nil,
                alt: String = "", caption: String = "", width: Int? = nil, height: Int? = nil, state: UploadState = .local) {
        self.id = id; self.kind = kind; self.localURL = localURL; self.filename = filename; self.mimeType = mimeType
        self.remoteID = remoteID; self.remoteURL = remoteURL; self.remoteSiteID = remoteSiteID
        self.videoPressGUID = videoPressGUID; self.alt = alt; self.caption = caption
        self.width = width; self.height = height; self.state = state
    }

    public var isUploaded: Bool { remoteID != nil }
}

public struct LinkPreview: Codable, Hashable, Sendable {
    public var url: URL
    public var title: String?
    public var summary: String?
    public var siteName: String?
    public var imageURL: URL?
    public var iconURL: URL?
    public init(url: URL, title: String? = nil, summary: String? = nil, siteName: String? = nil, imageURL: URL? = nil, iconURL: URL? = nil) {
        self.url = url; self.title = title; self.summary = summary; self.siteName = siteName
        self.imageURL = imageURL; self.iconURL = iconURL
    }
}

/// What should happen when the draft is sent to the site.
public enum PublishIntent: Codable, Hashable, Sendable {
    case draft
    case publish
    case schedule(Date)
    case privatePost

    public var wpStatus: String {
        switch self {
        case .draft: "draft"
        case .publish: "publish"
        case .schedule: "future"
        case .privatePost: "private"
        }
    }
}

public struct SocialOptions: Codable, Hashable, Sendable {
    public var enabled = true
    public var message = ""
    /// Connection ids to skip. Empty means share to every connection that is on by default.
    public var skippedConnectionIDs: Set<String> = []
    public init() {}
}

public enum NewsletterAccess: String, Codable, CaseIterable, Sendable {
    case everybody
    case subscribers
    case paidSubscribers = "paid_subscribers"
}

public struct NewsletterOptions: Codable, Hashable, Sendable {
    public var sendEmail = true
    public var access: NewsletterAccess = .everybody
    public init() {}
}

public struct ActivityPubOptions: Codable, Hashable, Sendable {
    public enum Visibility: String, Codable, CaseIterable, Sendable {
        case `public`
        case quietPublic = "quiet_public"
        case local
    }
    public var contentWarning = ""
    public var visibility: Visibility = .public
    public init() {}
}

/// A post being written in NotchPress. Saved locally first; `remoteID` is set once the site has it.
public struct Draft: Codable, Hashable, Sendable, Identifiable {
    public enum SyncState: Codable, Hashable, Sendable {
        /// Only on this Mac.
        case local
        /// Matches the copy on the site.
        case synced
        /// Changed here since the last sync.
        case modified
        /// Waiting in the retry queue after a failed send.
        case queued(message: String)
    }

    public var id: UUID
    public var siteID: UUID?
    public var remoteID: Int?
    public var remoteLink: URL?
    /// The post's status on the site after the last send or when it was opened from the site
    /// (`draft`, `publish`, `future`, ...). Nil for drafts that never reached the site, and for
    /// drafts saved before this field existed.
    public var remoteStatus: String?
    public var format: PostFormat
    public var title: String
    /// The text the person typed. Blank lines separate paragraphs. Light Markdown is allowed
    /// (**bold**, _italic_, `code`, [links](url), lines starting with `> `, `- ` and `# `).
    /// A line that is only `[gallery]` marks where the next gallery goes.
    public var body: String
    /// For link posts: the URL being shared.
    public var linkURL: URL?
    public var linkPreview: LinkPreview?
    /// For link posts: whether to add a Bookmark Card style embed under the URL.
    public var linkAsEmbed = false
    /// For quote posts.
    public var quoteCitation: String
    /// For quote posts: anything after the quote and citation, in the same light Markdown as `body`.
    /// Stored optional so drafts saved before this field existed still load.
    public var afterQuoteText: String?
    public var afterQuote: String {
        get { afterQuoteText ?? "" }
        set { afterQuoteText = newValue.isEmpty ? nil : newValue }
    }
    public var media: [MediaAttachment]
    public var featuredMediaID: UUID?
    public var excerpt: String
    /// Term ids by taxonomy slug, for taxonomies where terms already exist on the site.
    public var termIDs: [String: [Int]]
    /// Term names by taxonomy slug, created on the site at send time when they don't exist yet.
    public var termNames: [String: [String]]
    public var intent: PublishIntent
    public var sticky: Bool
    public var social: SocialOptions
    public var newsletter: NewsletterOptions
    public var activityPub: ActivityPubOptions
    public var seoTitle: String
    public var seoDescription: String
    /// Other custom fields from the site's registered schema.
    public var meta: [String: JSONValue]
    public var createdAt: Date
    public var updatedAt: Date
    public var sync: SyncState
    /// Where this draft came from: `composer`, `mcp`, `share`, `shortcut`, `pressshot`.
    public var origin: String
    /// True once the person picked the format by hand. A picked format is kept when content or
    /// media arrives, even while the draft is still empty. Nil in drafts saved before this existed.
    public var formatPicked: Bool?

    public init(id: UUID = UUID(), siteID: UUID? = nil, format: PostFormat = .status) {
        self.id = id; self.siteID = siteID; self.format = format
        self.title = ""; self.body = ""; self.quoteCitation = ""; self.media = []; self.excerpt = ""
        self.termIDs = [:]; self.termNames = [:]; self.intent = .publish; self.sticky = false
        self.social = .init(); self.newsletter = .init(); self.activityPub = .init()
        self.seoTitle = ""; self.seoDescription = ""; self.meta = [:]
        self.createdAt = Date(); self.updatedAt = Date(); self.sync = .local; self.origin = "composer"
    }

    /// True when there is nothing worth saving.
    public var isEmpty: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && linkURL == nil && media.isEmpty
            && quoteCitation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && afterQuote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Whether incoming content may choose the format: only for an empty draft whose format
    /// the person hasn't picked.
    public var formatIsOpen: Bool { isEmpty && formatPicked != true }

    /// True when the site has this post as something readers can see or will see: published,
    /// private, or scheduled. Saving such a post as a draft would take it down, so that isn't offered.
    public var isLiveOnSite: Bool {
        guard remoteID != nil else { return false }
        if let remoteStatus { return !["draft", "pending", "auto-draft"].contains(remoteStatus) }
        // Older drafts don't know their site status: anything sent with an intent other than draft went out.
        return sync != .local && intent != .draft
    }

    /// Where the post stands, for lists and the composer: "Only on this Mac", "Draft on site",
    /// "Published", and so on. Read from what the site said last, so it is only as fresh as that.
    public var siteStatusLabel: String {
        guard remoteID != nil else { return "Only on this Mac" }
        return RemotePost.statusLabel(remoteStatus ?? (isLiveOnSite ? "publish" : "draft"))
    }

    /// Whether "Save draft" should be offered next to the send button: there's something to save,
    /// the send button doesn't already save a draft, and the post isn't live on the site.
    public var canSaveAsSiteDraft: Bool {
        !isEmpty && intent != .draft && !isLiveOnSite
    }

    /// A one-line label for lists: the title, or the start of the body, or the link.
    public var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        let b = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !b.isEmpty { return String(b.prefix(80)).components(separatedBy: .newlines).first ?? b }
        if let p = linkPreview?.title, !p.isEmpty { return p }
        if let u = linkURL { return u.host() ?? u.absoluteString }
        if !media.isEmpty { return media.count == 1 ? media[0].filename : "\(media.count) items" }
        return "Untitled"
    }
}

/// A post as the site reports it, for the recent and scheduled lists.
public struct RemotePost: Codable, Hashable, Sendable, Identifiable {
    public var id: Int
    public var link: URL?
    public var status: String
    public var format: PostFormat
    public var title: String
    /// Raw block markup when the API returned it (edit context), otherwise empty.
    public var rawContent: String
    /// The manual excerpt, as the site stores it. Empty unless someone wrote one.
    public var excerpt: String
    /// The start of the post as plain text, for lists. Taken from the content when there's no excerpt.
    public var snippet: String
    public var date: Date?
    public var modified: Date?
    public var sticky: Bool
    public var termIDs: [String: [Int]]
    public var featuredMediaID: Int?
    public var meta: [String: JSONValue]

    public init(id: Int, link: URL? = nil, status: String, format: PostFormat = .standard, title: String = "",
                rawContent: String = "", excerpt: String = "", snippet: String = "", date: Date? = nil, modified: Date? = nil,
                sticky: Bool = false, termIDs: [String: [Int]] = [:], featuredMediaID: Int? = nil, meta: [String: JSONValue] = [:]) {
        self.id = id; self.link = link; self.status = status; self.format = format; self.title = title
        self.rawContent = rawContent; self.excerpt = excerpt; self.snippet = snippet; self.date = date; self.modified = modified
        self.sticky = sticky; self.termIDs = termIDs; self.featuredMediaID = featuredMediaID; self.meta = meta
    }

    /// Statuses readers can see now or will see on their own: published, scheduled, or private.
    public static let liveStatuses: Set<String> = ["publish", "future", "private"]

    /// Whether readers can see this post now, or will once its date comes.
    public var isLive: Bool { Self.liveStatuses.contains(status) }

    /// The status in words, for lists.
    public static func statusLabel(_ status: String) -> String {
        switch status {
        case "publish": "Published"
        case "future": "Scheduled"
        case "private": "Private"
        case "pending": "Pending review"
        case "trash": "In the site's trash"
        default: "Draft on site"
        }
    }

    /// What a list shows for this post: its title, else the start of its text, else "Untitled".
    public var listTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        let e = excerpt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !e.isEmpty { return e }
        return snippet.isEmpty ? "Untitled" : snippet
    }
}

public struct RemoteMedia: Codable, Hashable, Sendable, Identifiable {
    public var id: Int
    public var sourceURL: URL
    public var mimeType: String
    public var width: Int?
    public var height: Int?
    public var videoPressGUID: String?
    public init(id: Int, sourceURL: URL, mimeType: String, width: Int? = nil, height: Int? = nil, videoPressGUID: String? = nil) {
        self.id = id; self.sourceURL = sourceURL; self.mimeType = mimeType
        self.width = width; self.height = height; self.videoPressGUID = videoPressGUID
    }
}

public struct Term: Codable, Hashable, Sendable, Identifiable {
    public var id: Int
    public var name: String
    public var slug: String
    public var parent: Int?
    public var count: Int?
    public init(id: Int, name: String, slug: String, parent: Int? = nil, count: Int? = nil) {
        self.id = id; self.name = name; self.slug = slug; self.parent = parent; self.count = count
    }
}
