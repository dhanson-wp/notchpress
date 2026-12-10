import NPCore
import NPWordPress
import SwiftUI

/// Something put in the trash a moment ago. Nothing is removed for good until the undo window
/// closes, so Undo only has to put it back in the list.
struct PendingTrash: Identifiable, Equatable {
    enum Item: Equatable {
        /// A draft kept on this Mac, which may also be a draft on its site.
        case draft(Draft)
        /// A draft that's only on the site, from the Drafts list.
        case remote(RemotePost, siteID: UUID)
    }

    let id = UUID()
    var item: Item
    /// Whether the composer was showing it, so Undo can put it back there.
    var wasInComposer = false

    /// What the undo bar says.
    var label: String {
        switch item {
        case .draft(let d) where d.remoteID != nil && !d.isLiveOnSite: "Draft moved to the trash"
        case .draft(let d) where d.isLiveOnSite: "Changes discarded"
        case .draft: "Draft deleted"
        case .remote: "Draft moved to the trash"
        }
    }
}

extension AppStore {
    /// How long Undo is offered before the draft is really gone.
    static let trashUndoWindow: TimeInterval = 6

    /// What trashing this draft does, in words for a button or menu, or nil when it can't be trashed now.
    func trashTitle(for d: Draft) -> String? {
        guard !sending.contains(d.id) else { return nil }
        // A post that's live on the site stays there: only the edits kept here go.
        if d.isLiveOnSite { return d.sync == .modified ? "Discard changes" : nil }
        if d.remoteID != nil { return "Move to Trash" }
        return d.isEmpty ? nil : "Delete draft"
    }

    /// Takes a draft out of the list and, if it's a draft on its site, moves it to the site's trash
    /// once the undo window closes. A post that's live on the site is never touched there.
    func trash(_ target: Draft) {
        guard trashTitle(for: target) != nil else { return }
        commitPendingTrash()
        let inComposer = draft.id == target.id
        // The composer's copy can be newer than the list's.
        let latest = inComposer ? draft : target
        if inComposer { cancelPendingSave() }
        // Keeps a late autosave from writing it back while Undo is still offered.
        finished.insert(latest.id)
        withAnimation(Motion.resize) {
            drafts.removeAll { $0.id == latest.id }
            if latest.remoteID != nil, !latest.isLiveOnSite {
                recentPosts.removeAll { $0.id == latest.remoteID && latest.siteID == site?.id }
            }
            if inComposer {
                draft = Draft(siteID: latest.siteID ?? settings.selectedSiteID, format: latest.format)
                showOptions = false
                publish = .idle
                approvalDraftID = nil
            }
            pendingTrash = PendingTrash(item: .draft(latest), wasInComposer: inComposer)
        }
        scheduleTrashCommit()
    }

    /// Moves a draft that lives only on the site to its trash, after the undo window.
    func trash(_ post: RemotePost) {
        guard let site, ["draft", "pending"].contains(post.status) else { return }
        // A copy on this Mac goes too, so it can't send the post again.
        if let local = drafts.first(where: { $0.remoteID == post.id && $0.siteID == site.id }) { trash(local); return }
        commitPendingTrash()
        withAnimation(Motion.resize) {
            recentPosts.removeAll { $0.id == post.id }
            pendingTrash = PendingTrash(item: .remote(post, siteID: site.id))
        }
        scheduleTrashCommit()
    }

    /// Puts the last trashed draft back where it was.
    func undoTrash() {
        guard let pending = pendingTrash else { return }
        trashWork?.cancel()
        trashWork = nil
        withAnimation(Motion.resize) {
            pendingTrash = nil
            switch pending.item {
            case .draft(let d):
                finished.remove(d.id)
                if pending.wasInComposer, draft.isEmpty { open(d) } else { store(d) }
                loadPosts()
            case .remote:
                loadPosts()
            }
        }
    }

    /// Finishes the pending trash now: deletes the local copy and trashes the post on the site.
    func commitPendingTrash() {
        trashWork?.cancel()
        trashWork = nil
        guard let pending = pendingTrash else { return }
        withAnimation(Motion.resize) { pendingTrash = nil }
        switch pending.item {
        case .draft(let d):
            if let remoteID = d.remoteID, !d.isLiveOnSite, let site = site(id: d.siteID) {
                // The copy here stays on disk until the site agrees, so a refusal loses nothing.
                trashOnSite(remoteID, site: site, restoring: d)
            } else {
                persistence.delete(d)
            }
        case .remote(let post, let siteID):
            if let site = site(id: siteID) { trashOnSite(post.id, site: site, restoring: nil) }
        }
    }

    /// The site no longer has the post, or it's already in the trash: the job is done.
    static func isAlreadyGone(_ error: WordPressError) -> Bool {
        if case .notFound = error { return true }
        return error.code == "rest_already_trashed"
    }

    private func scheduleTrashCommit() {
        trashWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.commitPendingTrash() }
        trashWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.trashUndoWindow, execute: work)
    }

    /// Sends the post to the site's trash, then deletes the copy here. If the site says no,
    /// the local draft comes back to the list so nothing is lost.
    private func trashOnSite(_ postID: Int, site: Site, restoring local: Draft?) {
        Task {
            do {
                try await services.client(for: site).trashPost(id: postID)
                if let local { persistence.delete(local) }
                if site.id == self.site?.id { loadPosts() }
            } catch let error as WordPressError where Self.isAlreadyGone(error) {
                if let local { persistence.delete(local) }
                if site.id == self.site?.id { loadPosts() }
            } catch {
                if let local {
                    finished.remove(local.id)
                    store(local)
                }
                if site.id == self.site?.id { loadPosts() }
                let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                say("Couldn't move it to the trash on \(site.host). \(reason)", isError: true)
            }
        }
    }
}
