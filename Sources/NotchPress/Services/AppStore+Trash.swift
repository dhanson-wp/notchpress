import NPCore
import NPWordPress
import SwiftUI

/// What the person asked to delete: a draft kept on this Mac, or a post from the site's list.
enum TrashTarget: Equatable {
    /// A draft kept on this Mac, which may also be on its site.
    case draft(Draft)
    /// A post that's only on the site, from the Drafts list.
    case remote(RemotePost, siteID: UUID)

    var draftID: UUID? { if case .draft(let d) = self { d.id } else { nil } }
    var remoteID: Int? {
        switch self {
        case .draft(let d): d.remoteID
        case .remote(let p, _): p.id
        }
    }
}

/// Something put in the trash a moment ago. Nothing is removed for good until the undo window
/// closes, so Undo only has to put it back in the list.
struct PendingTrash: Identifiable, Equatable {
    typealias Item = TrashTarget

    /// What happens on the site when the undo window closes.
    enum SiteAction: Equatable {
        /// Nothing: only the copy on this Mac goes.
        case leaveOnSite
        /// Moved to the site's trash, but only if the site still has it as a draft at that moment.
        case trashIfStillDraft
        /// Moved to the site's trash even though readers can see it. Only after the person confirmed.
        case trashLive
    }

    let id = UUID()
    var item: Item
    var siteAction: SiteAction = .trashIfStillDraft
    /// Whether the composer was showing it, so Undo can put it back there.
    var wasInComposer = false
    /// Edits to a live post that the person cancelled. The post on the site was never touched.
    var discardedEdits = false

    /// What the undo bar says.
    var label: String {
        if discardedEdits { return "Changes discarded" }
        return switch (item, siteAction) {
        case (_, .trashLive): "Post moved to the trash"
        case (.draft(let d), .leaveOnSite) where d.remoteID != nil: "Removed from NotchPress"
        case (.draft(let d), _) where d.remoteID == nil: "Draft deleted"
        case (.remote, .leaveOnSite): "Removed"
        default: "Draft moved to the trash"
        }
    }
}

/// A post that's live on its site and was about to be deleted. Nothing happens until the person picks.
struct TrashConfirmation: Identifiable, Equatable {
    let id = UUID()
    var target: TrashTarget
    /// The post as the site has it right now.
    var post: RemotePost
    var host: String

    var headline: String {
        switch post.status {
        case "future": "Scheduled on \(host)"
        case "private": "Private post on \(host)"
        default: "Live on \(host)"
        }
    }

    /// Whether there's a copy on this Mac that can go on its own, leaving the post alone.
    var hasLocalCopy: Bool { target.draftID != nil }
}

extension AppStore {
    /// How long Undo is offered before the draft is really gone.
    static let trashUndoWindow: TimeInterval = 6

    /// What trashing this draft does, in words for a button or menu, or nil when it can't be trashed now.
    /// Anything that's on a site is checked there first, and a post readers can see always asks before it goes.
    func trashTitle(for d: Draft) -> String? {
        guard !sending.contains(d.id) else { return nil }
        if d.remoteID != nil { return d.isLiveOnSite ? "Delete…" : "Move to Trash" }
        return d.isEmpty ? nil : "Delete draft"
    }

    /// What deleting a post from the site's list says, or nil when it's already in the trash.
    func trashTitle(for post: RemotePost) -> String? {
        if post.status == "trash" { return nil }
        return post.isLive ? "Delete…" : "Move to Trash"
    }

    /// Deletes a draft. One that's only on this Mac goes at once, with Undo. One that's on a site is
    /// looked up there first, because it may have been published since NotchPress last looked: a draft
    /// goes to the site's trash, and a post readers can see waits for the person to confirm.
    func trash(_ target: Draft) {
        guard trashTitle(for: target) != nil else { return }
        let latest = draft.id == target.id ? draft : target
        guard let remoteID = latest.remoteID, let site = site(id: latest.siteID) else {
            removeLocally(latest, siteAction: .leaveOnSite)
            return
        }
        checkThenTrash(.draft(latest), remoteID: remoteID, site: site)
    }

    /// Deletes a post from the site's list, after the same check.
    func trash(_ post: RemotePost) {
        guard let site, trashTitle(for: post) != nil else { return }
        // A copy on this Mac goes too, so it can't send the post again.
        if let local = drafts.first(where: { $0.remoteID == post.id && $0.siteID == site.id }) { trash(local); return }
        checkThenTrash(.remote(post, siteID: site.id), remoteID: post.id, site: site)
    }

    private func checkThenTrash(_ target: TrashTarget, remoteID: Int, site: Site) {
        guard trashChecking == nil else { return }
        commitPendingTrash()
        withAnimation(Motion.resize) { trashConfirmation = nil; trashChecking = target }
        Task {
            let current: RemotePost?
            do {
                current = try await currentPosts([remoteID], on: site).first { $0.id == remoteID }
            } catch {
                withAnimation(Motion.resize) { trashChecking = nil }
                let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                say("Couldn't check \(site.host) for this post, so nothing was deleted. \(reason)", isError: true)
                return
            }
            withAnimation(Motion.resize) { trashChecking = nil }
            if let current { noteSiteState([current], gone: [], site: site, letGo: false) }
            switch target {
            case .draft(let d):
                // The composer's copy can have moved on while the site was asked.
                let fresh = draft.id == d.id ? draft : (drafts.first { $0.id == d.id } ?? d)
                guard let current, current.status != "trash" else {
                    // The site doesn't have it any more: only the copy here is left.
                    removeLocally(fresh, siteAction: .leaveOnSite)
                    return
                }
                if current.isLive {
                    withAnimation(Motion.resize) { trashConfirmation = TrashConfirmation(target: .draft(fresh), post: current, host: site.host) }
                } else {
                    removeLocally(fresh, siteAction: .trashIfStillDraft)
                }
            case .remote(let post, let siteID):
                guard let current, current.status != "trash" else { loadPosts(force: true); return }
                if current.isLive {
                    withAnimation(Motion.resize) { trashConfirmation = TrashConfirmation(target: target, post: current, host: site.host) }
                } else {
                    removeRemote(post, siteID: siteID, siteAction: .trashIfStillDraft)
                }
            }
        }
    }

    /// The person chose to keep the live post and remove only the copy in NotchPress.
    func confirmTrashKeepingPost() {
        guard let confirmation = trashConfirmation else { return }
        withAnimation(Motion.resize) { trashConfirmation = nil }
        if case .draft(let d) = confirmation.target {
            removeLocally(draft.id == d.id ? draft : d, siteAction: .leaveOnSite)
        }
    }

    /// The person confirmed that the live post itself goes to the site's trash.
    func confirmTrashLivePost() {
        guard let confirmation = trashConfirmation else { return }
        withAnimation(Motion.resize) { trashConfirmation = nil }
        switch confirmation.target {
        case .draft(let d): removeLocally(draft.id == d.id ? draft : d, siteAction: .trashLive)
        case .remote(let post, let siteID): removeRemote(post, siteID: siteID, siteAction: .trashLive)
        }
    }

    /// Cancel on a published, scheduled or private post opened in the composer: the post stays on
    /// the site exactly as it is, and the composer goes back to a fresh post. Nothing is sent.
    /// An untouched copy simply goes (the post can be opened again from the list); edits typed here
    /// are discarded with Undo, so a stray click loses nothing.
    func cancelLivePostEdit() {
        guard draft.isLiveOnSite, !publish.isWorking, !sending.contains(draft.id) else { return }
        let old = draft
        superseded.removeValue(forKey: old.id)
        if old.sync == .synced {
            cancelPendingSave()
            persistence.delete(old)
            withAnimation(Motion.resize) {
                drafts.removeAll { $0.id == old.id }
                resetComposer()
            }
        } else {
            removeLocally(old, siteAction: .leaveOnSite, discardedEdits: true)
        }
    }

    func cancelTrashConfirmation() {
        withAnimation(Motion.resize) { trashConfirmation = nil }
    }

    /// Takes a draft out of the list and the composer, with Undo. What happens on the site, if anything,
    /// waits until the undo window closes.
    private func removeLocally(_ latest: Draft, siteAction: PendingTrash.SiteAction, discardedEdits: Bool = false) {
        commitPendingTrash()
        let inComposer = draft.id == latest.id
        if inComposer { cancelPendingSave() }
        // Keeps a late autosave from writing it back while Undo is still offered.
        finished.insert(latest.id)
        withAnimation(Motion.resize) {
            drafts.removeAll { $0.id == latest.id }
            if let remoteID = latest.remoteID, siteAction != .leaveOnSite, latest.siteID == site?.id {
                recentPosts.removeAll { $0.id == remoteID }
                scheduledPosts.removeAll { $0.id == remoteID }
            }
            if inComposer {
                draft = Draft(siteID: latest.siteID ?? settings.selectedSiteID, format: latest.format)
                showOptions = false
                publish = .idle
                approvalDraftID = nil
            }
            pendingTrash = PendingTrash(item: .draft(latest), siteAction: siteAction, wasInComposer: inComposer, discardedEdits: discardedEdits)
        }
        scheduleTrashCommit()
    }

    private func removeRemote(_ post: RemotePost, siteID: UUID, siteAction: PendingTrash.SiteAction) {
        commitPendingTrash()
        withAnimation(Motion.resize) {
            recentPosts.removeAll { $0.id == post.id }
            scheduledPosts.removeAll { $0.id == post.id }
            pendingTrash = PendingTrash(item: .remote(post, siteID: siteID), siteAction: siteAction)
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
                loadPosts(force: true)
            case .remote:
                loadPosts(force: true)
            }
        }
    }

    /// Finishes the pending trash now: deletes the local copy and, if that was the plan, trashes the post on the site.
    func commitPendingTrash() {
        trashWork?.cancel()
        trashWork = nil
        guard let pending = pendingTrash else { return }
        withAnimation(Motion.resize) { pendingTrash = nil }
        let allowLive = pending.siteAction == .trashLive
        switch pending.item {
        case .draft(let d):
            if let remoteID = d.remoteID, pending.siteAction != .leaveOnSite, let site = site(id: d.siteID) {
                // The copy here stays on disk until the site agrees, so a refusal loses nothing.
                trashOnSite(remoteID, site: site, restoring: d, allowLive: allowLive)
            } else {
                persistence.delete(d)
            }
        case .remote(let post, let siteID):
            if pending.siteAction != .leaveOnSite, let site = site(id: siteID) {
                trashOnSite(post.id, site: site, restoring: nil, allowLive: allowLive)
            }
        }
    }

    /// The site no longer has the post, or it's already in the trash: the job is done.
    static func isAlreadyGone(_ error: WordPressError) -> Bool {
        if case .notFound = error { return true }
        return error.code == "rest_already_trashed"
    }

    /// Reads posts from their site as they are right now.
    func currentPosts(_ ids: [Int], on site: Site) async throws -> [RemotePost] {
        if let lookUpPosts { return try await lookUpPosts(site, ids) }
        return try await services.client(for: site).posts(ids: ids)
    }

    private func scheduleTrashCommit() {
        trashWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.commitPendingTrash() }
        trashWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.trashUndoWindow, execute: work)
    }

    /// Sends the post to the site's trash, then deletes the copy here. Unless the person confirmed
    /// trashing a live post, the site is asked once more first, and a post that went live in the
    /// meantime stays where it is. If the site says no, the local draft comes back so nothing is lost.
    private func trashOnSite(_ postID: Int, site: Site, restoring local: Draft?, allowLive: Bool) {
        Task {
            do {
                if !allowLive {
                    let now = try await currentPosts([postID], on: site).first { $0.id == postID }
                    if let now, now.isLive {
                        if let local { persistence.delete(local) }
                        if site.id == self.site?.id { loadPosts(force: true) }
                        say("It's live on \(site.host), so it stayed there. Only the copy in NotchPress was removed.")
                        return
                    }
                }
                try await services.client(for: site).trashPost(id: postID)
                if let local { persistence.delete(local) }
                if site.id == self.site?.id { loadPosts(force: true) }
            } catch let error as WordPressError where Self.isAlreadyGone(error) {
                if let local { persistence.delete(local) }
                if site.id == self.site?.id { loadPosts(force: true) }
            } catch {
                if let local {
                    finished.remove(local.id)
                    store(local)
                }
                if site.id == self.site?.id { loadPosts(force: true) }
                let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                say("Couldn't move it to the trash on \(site.host). \(reason)", isError: true)
            }
        }
    }
}
