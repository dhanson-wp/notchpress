import AppKit
import NPCore
import NPWordPress
import SwiftUI

/// What the open notch is showing.
enum Route: Equatable {
    case composer
    case drafts
    case clipboard
    /// The site's media library: pick something already uploaded, or upload without making a post.
    case library
    case welcome
}

enum PublishState: Equatable {
    case idle
    case working(label: String, progress: Double?)
    case done(label: String, link: URL?)
    case failed(message: String)

    var isWorking: Bool { if case .working = self { true } else { false } }
}

/// Something that arrived from outside and is waiting for the person to choose where it goes.
struct ShotOffer: Equatable, Identifiable {
    let id = UUID()
    var localURL: URL?
    var remoteID: Int?
    var remoteURL: URL?
    var siteHint: String?
    var isRecording: Bool
    var width: Int?
    var height: Int?
}

/// The app's state: sites, drafts, the post being written, and what the notch shows.
@Observable
final class AppStore {
    let settings: AppSettings
    let persistence: Persistence

    var sites: [Site]
    /// Saved drafts, newest first. The draft in the composer is included once it has content.
    var drafts: [Draft]
    /// The post in the composer.
    var draft: Draft
    var route: Route = .composer
    var showOptions = false
    var publish: PublishState = .idle
    /// Bump to move keyboard focus into the main editor.
    var focusToken = 0
    /// Terms already known on each site, by site id then taxonomy slug. Filled lazily for autocomplete.
    var knownTerms: [UUID: [String: [Term]]] = [:]
    var recentPosts: [RemotePost] = []
    var scheduledPosts: [RemotePost] = []
    var postsLoading = false
    var clipboard: [ClipboardItem] = []
    var shotOffer: ShotOffer?
    /// The label of the AI action in flight, if any.
    var aiBusy: String?
    var aiTitleIdeas: [String] = []
    var aiTagIdeas: [String] = []
    /// A short notice shown at the bottom of the composer.
    var notice: Notice?
    /// A draft created by an AI app that is waiting for the person to approve publishing.
    var approvalDraftID: UUID?
    var linkPreviewLoading = false
    var siteBusy: Set<UUID> = []
    var addSiteState: AddSiteState = .idle
    /// WordPress.com sites found after sign-in, waiting for the person to pick which to add.
    var wpcomCandidates: [Site] = []
    var mcpPort: UInt16?

    // Media library
    var library: [LibraryMedia] = []
    var libraryLoading = false
    var libraryFilter: MediaKind?
    var librarySearch = ""
    var libraryHasMore = false
    var libraryError: String?
    var libraryUploads: [LibraryUpload] = []
    @ObservationIgnored var libraryPage = 1
    @ObservationIgnored var libraryTask: Task<Void, Never>?
    /// The gallery new images join. A post can hold several.
    var activeGallery = 0

    /// Drafts with a send in flight, so nothing sends the same draft twice.
    var sending: Set<UUID> = []
    /// Taxonomies being fetched, as "siteID/slug".
    var termsLoading: Set<String> = []
    /// Drafts that went out and must not be saved again by a late autosave.
    @ObservationIgnored var finished: Set<UUID> = []
    @ObservationIgnored var retrying = false

    @ObservationIgnored var notch: NotchController?
    @ObservationIgnored private var saveWork: DispatchWorkItem?
    @ObservationIgnored var linkPreviewTask: Task<Void, Never>?
    @ObservationIgnored var services: Services!

    struct Notice: Equatable, Identifiable {
        let id = UUID()
        var text: String
        var isError = false
    }

    init(settings: AppSettings = AppSettings(), persistence: Persistence = Persistence()) {
        self.settings = settings
        self.persistence = persistence
        sites = persistence.loadSites()
        drafts = persistence.loadDrafts()
        draft = Draft(format: settings.defaultFormat)
        if settings.selectedSiteID == nil || !sites.contains(where: { $0.id == settings.selectedSiteID }) {
            settings.selectedSiteID = sites.first?.id
        }
        draft = makeDraft(format: nil)
        if sites.isEmpty { route = .welcome }
    }

    // MARK: Sites

    var site: Site? { sites.first { $0.id == (draft.siteID ?? settings.selectedSiteID) } ?? sites.first }

    func site(id: UUID?) -> Site? { sites.first { $0.id == id } }

    /// Formats the composer offers for the current site, most used first.
    var formats: [PostFormat] {
        let order: [PostFormat] = [.status, .link, .image, .gallery, .video, .quote, .standard, .aside, .audio]
        let supported = Set(site?.capabilities.postFormats ?? PostFormat.allCases)
        let list = order.filter { supported.contains($0) || $0 == .standard }
        return list.isEmpty ? [.standard] : list
    }

    func selectSite(_ id: UUID) {
        settings.selectedSiteID = id
        guard draft.siteID != id else { return }
        withAnimation(Motion.resize) {
            // Ids belong to the site they came from. A post that already lives on another site becomes
            // a new post here, and that site's category ids are dropped.
            if draft.remoteID != nil { draft.remoteID = nil; draft.remoteLink = nil; draft.sync = .local }
            draft.termIDs = [:]
            draft.siteID = id
            if !formats.contains(draft.format) { draft.format = formats.first ?? .standard }
        }
        touch()
    }

    func saveSites() { persistence.saveSites(sites) }

    func upsert(_ site: Site) {
        if let index = sites.firstIndex(where: { $0.id == site.id }) { sites[index] = site } else { sites.append(site) }
        saveSites()
        if settings.selectedSiteID == nil { settings.selectedSiteID = site.id }
        if draft.siteID == nil { draft.siteID = site.id }
        if route == .welcome { withAnimation(Motion.resize) { route = .composer } }
    }

    // MARK: Drafts

    private func makeDraft(format: PostFormat?) -> Draft {
        var d = Draft(siteID: settings.selectedSiteID ?? sites.first?.id, format: format ?? settings.defaultFormat)
        let supported = site(id: d.siteID)?.capabilities.postFormats ?? PostFormat.allCases
        if !supported.contains(d.format) { d.format = supported.contains(.status) ? .status : .standard }
        return d
    }

    /// Starts a fresh post, keeping the one in the composer as a saved draft if it has content.
    func newDraft(format: PostFormat? = nil) {
        flushSave()
        withAnimation(Motion.resize) {
            draft = makeDraft(format: format ?? draft.format)
            activeGallery = 0
            showOptions = false
            publish = .idle
            aiTitleIdeas = []; aiTagIdeas = []
            route = sites.isEmpty ? .welcome : .composer
        }
        focusToken += 1
    }

    func open(_ saved: Draft) {
        flushSave()
        withAnimation(Motion.resize) {
            draft = saved
            activeGallery = saved.media.compactMap(\.gallery).max() ?? 0
            publish = .idle
            aiTitleIdeas = []; aiTagIdeas = []
            route = .composer
        }
        focusToken += 1
    }

    func delete(_ target: Draft) {
        persistence.delete(target)
        withAnimation(Motion.resize) { drafts.removeAll { $0.id == target.id } }
        if draft.id == target.id { draft = makeDraft(format: nil) }
    }

    /// Call after any edit. Saves to disk shortly after typing stops.
    func touch() {
        draft.updatedAt = Date()
        // An edited draft is no longer the thing that was queued: it waits for the person to send it.
        switch draft.sync {
        case .synced, .queued: draft.sync = .modified
        case .local, .modified: break
        }
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flushSave() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    func flushSave() {
        cancelPendingSave()
        store(draft)
    }

    func cancelPendingSave() {
        saveWork?.cancel()
        saveWork = nil
    }

    /// Saves a draft to disk and the list. Empty drafts that were never sent are dropped instead.
    func store(_ d: Draft) {
        guard !finished.contains(d.id) else { return }
        if d.isEmpty, d.remoteID == nil {
            if drafts.contains(where: { $0.id == d.id }) {
                persistence.delete(d)
                drafts.removeAll { $0.id == d.id }
            }
            return
        }
        persistence.save(d)
        if let index = drafts.firstIndex(where: { $0.id == d.id }) { drafts[index] = d } else { drafts.insert(d, at: 0) }
        drafts.sort { $0.updatedAt > $1.updatedAt }
    }

    func setFormat(_ format: PostFormat) {
        guard draft.format != format else { return }
        withAnimation(Motion.resize) {
            // Moving between link and text formats shouldn't strand what was typed.
            if draft.format == .link, format != .link, let url = draft.linkURL, draft.body.isEmpty { draft.body = url.absoluteString; draft.linkURL = nil; draft.linkPreview = nil }
            // Leaving a quote post keeps what was written after the quote, under the rest of the text.
            if draft.format == .quote, format != .quote, !draft.afterQuote.isEmpty {
                draft.body += (draft.body.isEmpty ? "" : "\n\n") + draft.afterQuote
                draft.afterQuote = ""
            }
            draft.format = format
        }
        touch()
    }

    // MARK: Media

    func attach(fileURLs: [URL]) {
        var added = 0
        for url in fileURLs {
            guard let kind = Media.kind(for: url) else { continue }
            guard let copy = try? persistence.importMedia(from: url, draftID: draft.id) else { continue }
            let size = Media.pixelSize(of: copy)
            var item = MediaAttachment(kind: kind, localURL: copy, filename: copy.lastPathComponent, mimeType: Media.mimeType(for: copy),
                                       width: size?.width, height: size?.height)
            if kind == .image, activeGallery > 0 { item.gallery = activeGallery }
            withAnimation(Motion.resize) { draft.media.append(item) }
            added += 1
        }
        if added > 0 { settleFormatForMedia(); touch() }
    }

    func attach(imageData: Data, suggestedName: String? = nil) {
        let name = suggestedName ?? "image-\(Int(Date().timeIntervalSince1970)).png"
        guard let copy = try? persistence.importMedia(data: imageData, filename: name, draftID: draft.id) else { return }
        let size = Media.pixelSize(of: copy)
        var item = MediaAttachment(kind: .image, localURL: copy, filename: copy.lastPathComponent, mimeType: Media.mimeType(for: copy),
                                   width: size?.width, height: size?.height)
        if activeGallery > 0 { item.gallery = activeGallery }
        withAnimation(Motion.resize) { draft.media.append(item) }
        settleFormatForMedia()
        touch()
    }

    func removeMedia(_ id: UUID) {
        withAnimation(Motion.resize) { draft.media.removeAll { $0.id == id } }
        settleFormatForMedia()
        touch()
    }

    /// Keeps the format in step with what is attached, without overriding a deliberate choice of standard.
    private func settleFormatForMedia() {
        // Standard and quote posts can hold any media under their text without changing format.
        guard draft.format != .standard, draft.format != .quote else { return }
        let images = draft.media.filter { $0.kind == .image }.count
        let hasVideo = draft.media.contains { $0.kind == .video }
        let hasAudio = draft.media.contains { $0.kind == .audio }
        var wanted = draft.format
        if hasVideo { wanted = .video }
        else if hasAudio, images == 0 { wanted = .audio }
        else if images > 1 { wanted = .gallery }
        else if images == 1, [.status, .aside, .gallery, .link].contains(draft.format), draft.linkURL == nil { wanted = .image }
        else if images == 1, draft.format == .gallery { wanted = .image }
        if wanted != draft.format, formats.contains(wanted) {
            withAnimation(Motion.resize) { draft.format = wanted }
        }
    }

    /// Starts another gallery in this post and marks where it goes in the text.
    func startNewGallery() {
        let highest = draft.media.filter { $0.kind == .image }.map { $0.gallery ?? 0 }.max() ?? -1
        guard highest >= 0 else { return }
        withAnimation(Motion.resize) {
            activeGallery = highest + 1
            let body = draft.body.trimmingCharacters(in: .whitespacesAndNewlines)
            draft.body = body.isEmpty ? "[gallery]" : body + "\n\n[gallery]"
            if draft.format == .image, formats.contains(.gallery) { draft.format = .gallery }
        }
        touch()
        say("New gallery started. The [gallery] line in your text marks where it goes.")
    }

    func moveMedia(_ id: UUID, toGallery gallery: Int) {
        guard let i = draft.media.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(Motion.resize) { draft.media[i].gallery = gallery == 0 ? nil : gallery }
        touch()
    }

    // MARK: Notices

    func say(_ text: String, isError: Bool = false) {
        let notice = Notice(text: text, isError: isError)
        withAnimation(Motion.resize) { self.notice = notice }
        DispatchQueue.main.asyncAfter(deadline: .now() + (isError ? 6 : 3)) { [weak self] in
            guard let self, self.notice?.id == notice.id else { return }
            withAnimation(Motion.resize) { self.notice = nil }
        }
    }
}

enum AddSiteState: Equatable {
    case idle
    case working(String)
    case waitingForBrowser(String)
    case failed(String)
}

/// A file on its way to the media library with no post attached.
struct LibraryUpload: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var progress: Double = 0
    var failure: String?
}

struct ClipboardItem: Identifiable, Equatable {
    enum Content: Equatable {
        case url(URL)
        case text(String)
        case image(file: URL, size: CGSize)
    }
    let id = UUID()
    var content: Content
    var date = Date()
}
