import AppKit
import NPContent
import NPCore
import NPWordPress
import SwiftUI

enum SendOutcome {
    case published(URL?)
    case scheduled(Date)
    case savedAsDraft
    case failed(String)
}

extension AppStore {
    /// Sends the post in the composer.
    func send() {
        guard !publish.isWorking, !draft.isEmpty else { return }
        guard site != nil else { say("Connect a site first.", isError: true); return }
        if case .schedule(let date) = draft.intent, date <= Date().addingTimeInterval(30) {
            say("That time has passed. Pick a new time, or choose Publish now.", isError: true)
            withAnimation(Motion.resize) { showOptions = true }
            return
        }
        flushSave()
        approvalDraftID = nil
        let id = draft.id
        Task { await send(draftID: id) }
    }

    /// Saves the post in the composer to the site as a draft, whatever the send button is set to.
    /// The choice of Publish or Schedule stays, so the same post can go out later from the notch.
    func saveDraftToSite() {
        guard !publish.isWorking, draft.canSaveAsSiteDraft else { return }
        guard site != nil else { say("Connect a site first.", isError: true); return }
        flushSave()
        let id = draft.id
        Task { await send(draftID: id, asDraft: true) }
    }

    /// Runs the whole send for one draft: uploads, terms, markup, then the post itself.
    /// With `asDraft`, the post goes to the site as a draft and the draft's own intent is left as it was.
    @discardableResult
    func send(draftID id: UUID, asDraft: Bool = false) async -> SendOutcome {
        guard var d = (draft.id == id ? draft : drafts.first { $0.id == id }) else { return .failed("That draft is gone.") }
        // Never turn a live post back into a draft: that would take it off the site.
        if asDraft, d.isLiveOnSite { return .failed("This post is already on the site, so it can't be saved as a draft.") }
        let intent: PublishIntent = asDraft ? .draft : d.intent
        // The draft as it goes out: the same post, with the intent of this send.
        func outgoing(_ d: Draft) -> Draft { var copy = d; copy.intent = intent; return copy }
        // Never guess the site: a post id only means something on the site it came from.
        guard let site = site(id: d.siteID) else {
            let message = "This draft's site isn't connected any more. Pick a site and send it again."
            if draft.id == id { withAnimation(Motion.snap) { publish = .failed(message: message) } }
            return .failed(message)
        }
        guard !sending.contains(id) else { return .failed("This post is already being sent.") }
        sending.insert(id)
        defer { sending.remove(id) }
        let inComposer = { self.draft.id == id }
        func progress(_ label: String, _ value: Double? = nil) {
            if inComposer() { withAnimation(Motion.snap) { publish = .working(label: label, progress: value) } }
        }
        func commit(_ updated: Draft) {
            d = updated
            if inComposer() { draft = updated }
            store(updated)
        }

        do {
            let client = try services.client(for: site)

            // 1. Media that isn't on this site yet.
            let pending = d.media.indices.filter { d.media[$0].remoteID == nil || d.media[$0].remoteSiteID != site.id }
            for (n, index) in pending.enumerated() {
                let item = d.media[index]
                guard let file = item.localURL, FileManager.default.fileExists(atPath: file.path) else {
                    if item.remoteID != nil, item.remoteSiteID == nil { continue }
                    throw WordPressError.unreadableFile(path: item.filename)
                }
                progress(pending.count > 1 ? "Uploading \(n + 1) of \(pending.count)" : "Uploading", 0)
                d.media[index].state = .uploading(progress: 0)
                commit(d)
                let mediaID = item.id
                let report: @Sendable (Double) -> Void = { value in
                    Task { @MainActor in
                        guard self.draft.id == id, let i = self.draft.media.firstIndex(where: { $0.id == mediaID }) else { return }
                        if case .uploading = self.draft.media[i].state { self.draft.media[i].state = .uploading(progress: value) }
                    }
                }
                var remote: RemoteMedia?
                // Where the site has VideoPress, video goes there, not into the media library as a plain file.
                if item.kind == .video, site.capabilities.hasVideoPress {
                    do {
                        remote = try await client.uploadVideoToVideoPress(fileURL: file, filename: item.filename, mimeType: item.mimeType, caption: item.caption, progress: report)
                    } catch let error as WordPressError {
                        // Can't reach the site, or signed out: stop. Anything else means VideoPress said no, so use a plain upload.
                        switch error {
                        case .unreachable, .signedOut, .unreadableFile: throw error
                        default: say("VideoPress didn't take this video, so it was uploaded as a regular video.", isError: true)
                        }
                    }
                }
                if remote == nil {
                    remote = try await client.uploadMedia(fileURL: file, filename: item.filename, mimeType: item.mimeType, alt: item.alt, caption: item.caption, progress: report)
                }
                guard let remote else { continue }
                d.media[index].remoteID = remote.id
                d.media[index].remoteURL = remote.sourceURL
                d.media[index].remoteSiteID = site.id
                d.media[index].videoPressGUID = remote.videoPressGUID
                if d.media[index].width == nil { d.media[index].width = remote.width; d.media[index].height = remote.height }
                d.media[index].state = .uploaded
                commit(d)
            }

            // 2. Terms typed by name become ids, created on the site when new.
            progress(label(for: intent, done: false))
            var termIDs = d.termIDs
            for (slug, names) in d.termNames {
                guard let taxonomy = site.capabilities.taxonomies.first(where: { $0.slug == slug }) else { continue }
                let known = knownTerms[site.id]?[slug] ?? []
                for name in names {
                    let termID: Int
                    if let match = known.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { termID = match.id }
                    else {
                        let created = try await client.createTerm(in: taxonomy, name: name)
                        knownTerms[site.id, default: [:]][slug, default: []].append(created)
                        termID = created.id
                    }
                    if !(termIDs[slug] ?? []).contains(termID) { termIDs[slug, default: []].append(termID) }
                }
            }

            // 3. Jetpack's "Auto-generate metadata" only runs in the block editor, so do its job here:
            // fill a blank SEO title or description from Jetpack AI when the site has it turned on.
            // Best effort: the post still goes out if Jetpack AI is out of requests or unreachable.
            let wants = outgoing(d).wantsGeneratedSEO(on: site.capabilities)
            if wants.title || wants.description {
                let auto = await client.jetpackSEOAutoSettings()
                if auto.enabled {
                    progress("Writing SEO details")
                    let generated = await client.generateSEO(content: d.seoSourceText, postID: d.remoteID,
                                                             wantTitle: wants.title, wantDescription: wants.description,
                                                             language: auto.language)
                    if let t = generated.title { d.seoTitle = t }
                    if let s = generated.description { d.seoDescription = s }
                    if generated.title != nil || generated.description != nil { commit(d) }
                    progress(label(for: intent, done: false))
                }
            }

            // 4. Markup and the post.
            let content = BlockSerializer.content(for: d, site: site)
            let featured = d.featuredMediaID.flatMap { fid in d.media.first { $0.id == fid }?.remoteID }
            var payload = PostPayloadBuilder.payload(for: outgoing(d), site: site, content: content, termIDs: termIDs, featuredMediaID: featured)
            // Updating a post that has a featured image NotchPress didn't set: leave it alone.
            if d.remoteID != nil, featured == nil { payload.featuredMedia = nil }
            let remote: RemotePost
            if let existing = d.remoteID { remote = try await client.updatePost(id: existing, payload) }
            else { remote = try await client.createPost(payload) }

            d.remoteID = remote.id
            d.remoteLink = remote.link
            d.remoteStatus = remote.status
            d.sync = .synced
            d.updatedAt = Date()
            commit(d)
            let outcome: SendOutcome = switch intent {
            case .draft: .savedAsDraft
            case .schedule(let date): .scheduled(date)
            case .publish, .privatePost: .published(remote.link)
            }
            finish(d, intent: intent, site: site, outcome: outcome, inComposer: inComposer())
            return outcome
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            for i in d.media.indices { if case .uploading = d.media[i].state { d.media[i].state = .failed(message: message) } }
            // A site we couldn't reach gets another try later. Anything else needs the person.
            // A one-off draft save isn't queued: the retry would send it with the draft's own intent and publish it.
            if case WordPressError.unreachable = error, !asDraft { d.sync = .queued(message: message) }
            commit(d)
            if inComposer() { withAnimation(Motion.snap) { publish = .failed(message: message) } }
            return .failed(message)
        }
    }

    private func label(for intent: PublishIntent, done: Bool) -> String {
        switch intent {
        case .draft: done ? "Saved" : "Saving"
        case .publish, .privatePost: done ? "Posted" : "Posting"
        case .schedule: done ? "Scheduled" : "Scheduling"
        }
    }

    private func finish(_ d: Draft, intent: PublishIntent, site: Site, outcome: SendOutcome, inComposer: Bool) {
        let doneLabel = label(for: intent, done: true)
        if inComposer {
            withAnimation(Motion.snap) { publish = .done(label: doneLabel, link: d.remoteLink) }
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        // A post that went out is finished here: it lives on the site now.
        let keepLocal = intent == .draft
        if !keepLocal {
            cancelPendingSave()
            finished.insert(d.id)
            persistence.delete(d)
            drafts.removeAll { $0.id == d.id }
        }
        let message: PeekMessage = switch outcome {
        case .scheduled(let date): PeekMessage(symbol: "clock.fill", text: "Scheduled", tone: .success, detail: date.formatted(date: .abbreviated, time: .shortened))
        case .savedAsDraft: PeekMessage(symbol: "checkmark.circle.fill", text: "Draft saved", tone: .success, detail: site.host)
        default: PeekMessage(symbol: "checkmark.circle.fill", text: "Published", tone: .success, detail: site.host)
        }
        guard inComposer else { notch?.peek(message); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [self] in
            guard draft.id == d.id else { return }
            if !keepLocal {
                let format = draft.format
                cancelPendingSave()
                draft = Draft(siteID: site.id, format: format)
                showOptions = false
                aiTitleIdeas = []; aiTagIdeas = []
            }
            publish = .idle
            notch?.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in notch?.peek(message, for: 2.6) }
        }
    }

    /// Tries again for drafts that couldn't reach their site.
    func retryQueued() {
        // The draft in the composer is the person's to send. Everything else that's waiting gets one pass at a time.
        let waiting = drafts.filter { d in
            guard d.id != draft.id, !sending.contains(d.id) else { return false }
            if case .queued = d.sync { return true } else { return false }
        }
        guard !waiting.isEmpty, !retrying else { return }
        retrying = true
        Task {
            defer { retrying = false }
            for d in waiting { await send(draftID: d.id) }
        }
    }

    // MARK: Site content

    func loadTerms(_ taxonomy: TaxonomyInfo, search: String? = nil) {
        guard let site else { return }
        let key = "\(site.id)/\(taxonomy.slug)"
        if search == nil, knownTerms[site.id]?[taxonomy.slug] != nil || termsLoading.contains(key) { return }
        if search == nil { termsLoading.insert(key) }
        Task {
            defer { if search == nil { termsLoading.remove(key) } }
            guard let client = try? services.client(for: site),
                  let terms = try? await client.terms(in: taxonomy, search: search, perPage: search == nil ? 100 : 20) else { return }
            var merged = knownTerms[site.id]?[taxonomy.slug] ?? []
            for term in terms where !merged.contains(where: { $0.id == term.id }) { merged.append(term) }
            knownTerms[site.id, default: [:]][taxonomy.slug] = merged
        }
    }

    /// How long the site's answer about NotchPress's posts is trusted before opening the notch asks again.
    static let postsCheckInterval: TimeInterval = 30

    /// Reads the recent and scheduled lists, and where every post with a copy on this Mac stands now.
    /// `force: false` skips the request if the site was asked a moment ago.
    func loadPosts(force: Bool = true) {
        guard let site, !postsLoading else { return }
        if !force, Date().timeIntervalSince(postsCheckedAt) < Self.postsCheckInterval { return }
        postsLoading = true
        Task {
            defer { postsLoading = false }
            guard let client = try? services.client(for: site) else { return }
            async let recent = try? client.posts(statuses: ["publish", "draft", "private", "pending"], perPage: 12, search: nil)
            async let scheduled = try? client.posts(statuses: ["future"], perPage: 10, search: nil)
            let (r, s) = await (recent, scheduled)
            var known = (r ?? []) + (s ?? [])
            // Copies here of posts that aren't in those lists are looked up by id, so none is missed.
            let mine = Set(drafts.filter { $0.siteID == site.id }.compactMap(\.remoteID) + (draft.siteID == site.id ? [draft.remoteID].compactMap { $0 } : []))
            let missing = mine.subtracting(known.map(\.id))
            var gone: Set<Int> = []
            if !missing.isEmpty, let found = try? await currentPosts(Array(missing), on: site) {
                known += found
                gone = missing.subtracting(found.map(\.id))
            }
            if r != nil { postsCheckedAt = Date() }
            noteSiteState(known, gone: gone, site: site, letGo: r != nil)
            withAnimation(Motion.resize) {
                if let r { recentPosts = r }
                if let s { scheduledPosts = s.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) } }
            }
        }
    }

    /// Whether the copy of a post on this Mac has nothing left to offer: the site has the post live
    /// (published, scheduled or private) and nothing typed here is newer than the site's last change.
    /// That's the case for a draft started here and then published from the block editor.
    static func siteHasMovedPast(_ d: Draft, site post: RemotePost) -> Bool {
        guard post.isLive else { return false }
        if d.sync == .synced { return true }
        guard let modified = post.modified else { return false }
        return modified >= d.updatedAt
    }

    /// Keeps what NotchPress knows about its posts in step with the site. A post saved here as a draft
    /// and then published elsewhere is marked as published, and with `letGo` its copy here goes
    /// (see `siteHasMovedPast`), as does an untouched copy of a post the site no longer has.
    /// Copies with edits newer than the site's are kept, so nothing typed is lost.
    func noteSiteState(_ posts: [RemotePost], gone: Set<Int>, site: Site, letGo: Bool) {
        let byID = Dictionary(posts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var dropped: [Draft] = []
        for i in drafts.indices where drafts[i].siteID == site.id && drafts[i].id != draft.id {
            guard let id = drafts[i].remoteID, !sending.contains(drafts[i].id) else { continue }
            if let post = byID[id] {
                if letGo, Self.siteHasMovedPast(drafts[i], site: post) { dropped.append(drafts[i]); continue }
                if drafts[i].remoteStatus != post.status || (post.link != nil && drafts[i].remoteLink != post.link) {
                    drafts[i].remoteStatus = post.status
                    if let link = post.link { drafts[i].remoteLink = link }
                    persistence.save(drafts[i])
                }
            } else if letGo, gone.contains(id), drafts[i].sync == .synced {
                dropped.append(drafts[i])
            }
        }
        if !dropped.isEmpty {
            let ids = Set(dropped.map(\.id))
            for d in dropped { persistence.delete(d) }
            withAnimation(Motion.resize) { drafts.removeAll { ids.contains($0.id) } }
        }
        // The composer's post is never pulled out from under the person. It's marked, and it goes
        // once the notch is closed (or as it next opens), unless it was edited after this.
        if draft.siteID == site.id, let id = draft.remoteID, let post = byID[id], !sending.contains(draft.id) {
            if draft.remoteStatus != post.status { draft.remoteStatus = post.status }
            if let link = post.link, draft.remoteLink != link { draft.remoteLink = link }
            if letGo, Self.siteHasMovedPast(draft, site: post) {
                superseded[draft.id] = draft.updatedAt
                // With the notch closed nobody is looking at it, so it can go now.
                if let notch, !notch.isOpen, route != .welcome { dropSupersededComposerPost(); return }
            }
            if let i = drafts.firstIndex(where: { $0.id == draft.id }), drafts[i].remoteStatus != post.status {
                drafts[i].remoteStatus = post.status
                if let link = post.link { drafts[i].remoteLink = link }
                persistence.save(drafts[i])
            }
        }
    }

    /// Reopens a post from the site in the composer, when its content is something NotchPress can edit safely.
    func openRemote(_ post: RemotePost) {
        guard let site else { return }
        if let existing = drafts.first(where: { $0.remoteID == post.id && $0.siteID == site.id }) {
            // Edits not sent yet are the person's work: pick up where they left off.
            if existing.sync != .synced { open(existing); return }
            // An untouched copy may be older than the site's: read the post again instead.
            persistence.delete(existing)
            drafts.removeAll { $0.id == existing.id }
        }
        let result = BlockReader.read(post.rawContent, format: post.format)
        guard result.isLossless else {
            say("This post uses blocks NotchPress can't edit safely. Opening it in the block editor.")
            NSWorkspace.shared.open(editorURL(for: post.id, site: site))
            return
        }
        var d = Draft(siteID: site.id, format: formats.contains(post.format) ? post.format : .standard)
        d.remoteID = post.id
        d.remoteLink = post.link
        d.title = post.title
        d.excerpt = post.excerpt
        d.sticky = post.sticky
        d.termIDs = post.termIDs
        // Carry over what the post already has, so sending an edit doesn't blank it.
        let caps = site.capabilities
        d.seoTitle = post.meta[WPKeys.seoTitle]?.stringValue ?? ""
        d.seoDescription = post.meta[WPKeys.seoDescription]?.stringValue ?? ""
        d.social.message = post.meta[WPKeys.publicizeMessage]?.stringValue ?? ""
        if let on = post.meta[WPKeys.publicizeEnabled]?.boolValue { d.social.enabled = on }
        if let access = post.meta[WPKeys.newsletterAccess]?.stringValue.flatMap(NewsletterAccess.init(rawValue:)) { d.newsletter.access = access }
        if let skip = post.meta[WPKeys.dontEmailSubscribers]?.boolValue { d.newsletter.sendEmail = !skip }
        d.activityPub.contentWarning = post.meta[WPKeys.activityPubContentWarning]?.stringValue ?? ""
        if let v = post.meta[WPKeys.activityPubVisibility]?.stringValue, let visibility = ActivityPubOptions.Visibility(rawValue: v) { d.activityPub.visibility = visibility }
        for field in caps.metaFields { if let value = post.meta[field.key] { d.meta[field.key] = value } }
        result.apply(to: &d, siteID: site.id)
        // A draft from the site opens ready to publish, with Save draft beside the button to keep working on it.
        d.intent = switch post.status {
        case "future": .schedule(post.date ?? Date().addingTimeInterval(3600))
        case "private": .privatePost
        default: .publish
        }
        d.remoteStatus = post.status
        d.sync = .synced
        d.origin = "site"
        open(d)
    }

    func editorURL(for postID: Int, site: Site) -> URL {
        switch site.kind {
        case .wpcom: URL(string: "https://wordpress.com/post/\(site.host)/\(postID)") ?? site.url
        case .selfHosted: URL(string: "wp-admin/post.php?post=\(postID)&action=edit", relativeTo: site.url.appendingPathComponent("/")) ?? site.url
        }
    }

    func publishNow(_ post: RemotePost) {
        guard let site else { return }
        Task {
            do {
                var payload = PostPayload(status: "publish")
                // A scheduled post keeps its future date unless the date moves to now.
                payload.dateGMT = Self.gmtString(Date())
                _ = try await services.client(for: site).updatePost(id: post.id, payload)
                notch?.peek(PeekMessage(symbol: "checkmark.circle.fill", text: "Published", tone: .success, detail: site.host), for: 2.6)
                loadPosts()
            } catch {
                say((error as? LocalizedError)?.errorDescription ?? error.localizedDescription, isError: true)
            }
        }
    }

    static func gmtString(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f.string(from: date)
    }

    // MARK: Link previews

    func fetchLinkPreview() {
        linkPreviewTask?.cancel()
        guard let url = draft.linkURL else { linkPreviewLoading = false; return }
        let id = draft.id
        linkPreviewTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            linkPreviewLoading = true
            let preview = try? await services.previews.preview(for: url)
            guard !Task.isCancelled else { return }
            linkPreviewLoading = false
            guard draft.id == id, draft.linkURL == url, let preview else { return }
            withAnimation(Motion.resize) { draft.linkPreview = preview }
        }
    }
}
