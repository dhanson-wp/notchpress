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
        flushSave()
        approvalDraftID = nil
        let id = draft.id
        Task { await send(draftID: id) }
    }

    /// Runs the whole send for one draft: uploads, terms, markup, then the post itself.
    @discardableResult
    func send(draftID id: UUID) async -> SendOutcome {
        guard var d = (draft.id == id ? draft : drafts.first { $0.id == id }), let site = site(id: d.siteID) ?? site else {
            return .failed("That draft is gone.")
        }
        d.siteID = site.id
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
                let remote = try await client.uploadMedia(fileURL: file, filename: item.filename, mimeType: item.mimeType, alt: item.alt, caption: item.caption) { value in
                    Task { @MainActor in
                        guard self.draft.id == id, let i = self.draft.media.firstIndex(where: { $0.id == mediaID }) else { return }
                        if case .uploading = self.draft.media[i].state { self.draft.media[i].state = .uploading(progress: value) }
                    }
                }
                d.media[index].remoteID = remote.id
                d.media[index].remoteURL = remote.sourceURL
                d.media[index].remoteSiteID = site.id
                d.media[index].videoPressGUID = remote.videoPressGUID
                if d.media[index].width == nil { d.media[index].width = remote.width; d.media[index].height = remote.height }
                d.media[index].state = .uploaded
                commit(d)
            }

            // 2. Terms typed by name become ids, created on the site when new.
            progress(label(for: d.intent, done: false))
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

            // 3. Markup and the post.
            let content = BlockSerializer.content(for: d, site: site)
            let featured = d.featuredMediaID.flatMap { fid in d.media.first { $0.id == fid }?.remoteID }
            let payload = PostPayloadBuilder.payload(for: d, site: site, content: content, termIDs: termIDs, featuredMediaID: featured)
            let remote: RemotePost
            if let existing = d.remoteID { remote = try await client.updatePost(id: existing, payload) }
            else { remote = try await client.createPost(payload) }

            d.remoteID = remote.id
            d.remoteLink = remote.link
            d.sync = .synced
            d.updatedAt = Date()
            commit(d)
            let outcome: SendOutcome = switch d.intent {
            case .draft: .savedAsDraft
            case .schedule(let date): .scheduled(date)
            case .publish, .privatePost: .published(remote.link)
            }
            finish(d, site: site, outcome: outcome, inComposer: inComposer())
            return outcome
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            for i in d.media.indices { if case .uploading = d.media[i].state { d.media[i].state = .failed(message: message) } }
            // A site we couldn't reach gets another try later. Anything else needs the person.
            if case WordPressError.unreachable = error { d.sync = .queued(message: message) }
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

    private func finish(_ d: Draft, site: Site, outcome: SendOutcome, inComposer: Bool) {
        let doneLabel = label(for: d.intent, done: true)
        if inComposer {
            withAnimation(Motion.snap) { publish = .done(label: doneLabel, link: d.remoteLink) }
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        // A post that went out is finished here: it lives on the site now.
        let keepLocal = d.intent == .draft
        if !keepLocal {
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
                draft = Draft(siteID: site.id, format: format)
                showOptions = false
            }
            publish = .idle
            notch?.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in notch?.peek(message, for: 2.6) }
        }
    }

    /// Tries again for drafts that couldn't reach their site.
    func retryQueued() {
        let waiting = drafts.filter { if case .queued = $0.sync { true } else { false } }
        guard !waiting.isEmpty, !publish.isWorking else { return }
        Task {
            for d in waiting { await send(draftID: d.id) }
        }
    }

    // MARK: Site content

    func loadTerms(_ taxonomy: TaxonomyInfo, search: String? = nil) {
        guard let site else { return }
        if search == nil, knownTerms[site.id]?[taxonomy.slug] != nil { return }
        if search == nil { knownTerms[site.id, default: [:]][taxonomy.slug] = knownTerms[site.id]?[taxonomy.slug] ?? [] }
        Task {
            guard let client = try? services.client(for: site),
                  let terms = try? await client.terms(in: taxonomy, search: search, perPage: search == nil ? 100 : 20) else { return }
            var merged = knownTerms[site.id]?[taxonomy.slug] ?? []
            for term in terms where !merged.contains(where: { $0.id == term.id }) { merged.append(term) }
            knownTerms[site.id, default: [:]][taxonomy.slug] = merged
        }
    }

    func loadPosts() {
        guard let site, !postsLoading else { return }
        postsLoading = true
        Task {
            defer { postsLoading = false }
            guard let client = try? services.client(for: site) else { return }
            async let recent = try? client.posts(statuses: ["publish", "draft", "private", "pending"], perPage: 12, search: nil)
            async let scheduled = try? client.posts(statuses: ["future"], perPage: 10, search: nil)
            let (r, s) = await (recent, scheduled)
            withAnimation(Motion.resize) {
                if let r { recentPosts = r }
                if let s { scheduledPosts = s.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) } }
            }
        }
    }

    /// Reopens a post from the site in the composer, when its content is something NotchPress can edit safely.
    func openRemote(_ post: RemotePost) {
        guard let site else { return }
        if let existing = drafts.first(where: { $0.remoteID == post.id && $0.siteID == site.id }) { open(existing); return }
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
        result.apply(to: &d, siteID: site.id)
        d.intent = switch post.status {
        case "future": .schedule(post.date ?? Date().addingTimeInterval(3600))
        case "draft", "pending", "auto-draft": .draft
        case "private": .privatePost
        default: .publish
        }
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
