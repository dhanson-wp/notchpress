import AppKit
import NPAI
import NPCore
import SwiftUI

/// Lets AI apps connected through MCP work with NotchPress. Every call hops to the main actor,
/// where the store lives.
final class MCPHost: MCPToolHost, @unchecked Sendable {
    private let store: AppStore
    nonisolated init(store: AppStore) { self.store = store }

    nonisolated func listSites() async throws -> [Site] { await MainActor.run { store.sites } }

    nonisolated func listDrafts() async throws -> [Draft] {
        await MainActor.run {
            var all = store.drafts
            if !store.draft.isEmpty, !all.contains(where: { $0.id == store.draft.id }) { all.insert(store.draft, at: 0) }
            return all
        }
    }

    nonisolated func draft(id: UUID) async throws -> Draft? {
        await MainActor.run { store.draft.id == id ? store.draft : store.drafts.first { $0.id == id } }
    }

    nonisolated func saveDraft(_ draft: Draft) async throws -> Draft {
        await MainActor.run {
            var d = draft
            d.origin = "mcp"
            d.updatedAt = Date()
            if d.siteID == nil { d.siteID = store.site?.id }
            // A changed draft is a new thing to approve, and no longer what was queued to retry.
            if case .queued = d.sync { d.sync = .modified }
            if store.approvalDraftID == d.id { store.approvalDraftID = nil }
            if store.draft.id == d.id {
                withAnimation(Motion.resize) { store.draft = d }
                store.flushSave()
            } else if store.draft.isEmpty {
                // Nothing in progress: show the AI's draft in the composer right away.
                store.open(d)
                store.flushSave()
            } else {
                store.store(d)
            }
            store.notch?.peek(PeekMessage(symbol: "sparkles", text: "Draft from your AI app: \(d.displayTitle)"), for: 3)
            return d
        }
    }

    nonisolated func attachMedia(draftID: UUID, source: MCPMediaSource, alt: String?, caption: String?) async throws -> Draft {
        let file: URL
        var downloaded: URL?
        switch source {
        case .file(let url):
            file = url
        case .remote(let url):
            try Self.checkRemote(url)
            var head = URLRequest(url: url)
            head.httpMethod = "HEAD"
            if let (_, response) = try? await URLSession.shared.data(for: head), response.expectedContentLength > Self.maxDownloadBytes {
                throw MCPHostError.message("That file is too large to attach (over 250 MB).")
            }
            let (temp, response) = try await URLSession.shared.download(from: url)
            let size = (try? FileManager.default.attributesOfItem(atPath: temp.path)[.size] as? Int64) ?? 0
            let type = response.mimeType ?? ""
            guard size <= Self.maxDownloadBytes, type.hasPrefix("image/") || type.hasPrefix("video/") || type.hasPrefix("audio/") else {
                try? FileManager.default.removeItem(at: temp)
                throw MCPHostError.message(size > Self.maxDownloadBytes ? "That file is too large to attach (over 250 MB)." : "That address isn't an image, video, or audio file.")
            }
            let name = response.suggestedFilename ?? url.lastPathComponent
            let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "-" + name)
            try FileManager.default.moveItem(at: temp, to: target)
            file = target
            downloaded = target
        }
        defer { if let downloaded { try? FileManager.default.removeItem(at: downloaded) } }
        if case .file(let url) = source { try Self.checkLocal(url) }
        return try await MainActor.run {
            guard var d = store.draft.id == draftID ? store.draft : store.drafts.first(where: { $0.id == draftID }) else {
                throw MCPHostError.notFound("No draft with that id.")
            }
            guard let kind = Media.kind(for: file) else { throw MCPHostError.message("That file isn't an image, video, or audio file.") }
            guard let copy = try? store.persistence.importMedia(from: file, draftID: d.id) else { throw MCPHostError.message("Couldn't read that file.") }
            let size = Media.pixelSize(of: copy)
            d.media.append(MediaAttachment(kind: kind, localURL: copy, filename: copy.lastPathComponent, mimeType: Media.mimeType(for: copy),
                                           alt: alt ?? "", caption: caption ?? "", width: size?.width, height: size?.height))
            d.updatedAt = Date()
            if store.draft.id == d.id { withAnimation(Motion.resize) { store.draft = d } }
            store.store(d)
            return d
        }
    }

    private static let maxDownloadBytes: Int64 = 250 * 1024 * 1024

    /// Web addresses only, and never this Mac or the local network.
    private nonisolated static func checkRemote(_ url: URL) throws {
        let host = url.host()?.lowercased() ?? ""
        let isPrivate = host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".localhost") || host.hasSuffix(".internal")
            || host.hasPrefix("127.") || host.hasPrefix("10.") || host.hasPrefix("192.168.") || host.hasPrefix("169.254.")
            || host == "::1" || host == "[::1]" || host.hasPrefix("172.16.") || host.hasPrefix("172.17.") || host.hasPrefix("172.18.") || host.hasPrefix("172.19.")
            || host.hasPrefix("172.2") || host.hasPrefix("172.30.") || host.hasPrefix("172.31.") || host.hasPrefix("fd") && host.contains(":") || !host.contains(".")
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), !host.isEmpty, !isPrivate else {
            throw MCPHostError.message("Media can only be fetched from public web addresses.")
        }
    }

    /// Files the person keeps in their own folders, not app data such as Messages attachments.
    private nonisolated static func checkLocal(_ url: URL) throws {
        let path = url.resolvingSymlinksInPath().path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let allowed = (path.hasPrefix(home + "/") && !path.hasPrefix(home + "/Library/")) || path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/") || path.hasPrefix("/private/var/folders/") || path.hasPrefix("/Volumes/")
        guard allowed else { throw MCPHostError.message("That file is outside the folders NotchPress attaches from.") }
    }

    nonisolated func requestPublish(draftID: UUID) async throws -> MCPPublishOutcome {
        let needsApproval = try await MainActor.run { () -> Bool in
            guard let d = store.draft.id == draftID ? store.draft : store.drafts.first(where: { $0.id == draftID }) else {
                throw MCPHostError.notFound("No draft with that id.")
            }
            guard store.settings.aiNeedsApproval else { return false }
            if store.draft.id != d.id { store.open(d) }
            withAnimation(Motion.resize) { store.approvalDraftID = d.id }
            store.notch?.open(.notice)
            return true
        }
        if needsApproval { return .waitingForApproval }
        switch await store.send(draftID: draftID) {
        case .published(let url): return .published(url)
        case .scheduled(let date): return .scheduled(date)
        case .savedAsDraft: return .savedAsDraft
        case .failed(let message): throw MCPHostError.message(message)
        }
    }

    nonisolated func searchTerms(siteID: UUID, taxonomy: String, query: String) async throws -> [String] {
        let lookup = await MainActor.run { () -> (Site, TaxonomyInfo)? in
            guard let site = store.site(id: siteID), let tax = site.capabilities.taxonomies.first(where: { $0.slug == taxonomy || $0.restBase == taxonomy }) else { return nil }
            return (site, tax)
        }
        guard let (site, tax) = lookup else { throw MCPHostError.notFound("That site doesn't have a taxonomy called \(taxonomy).") }
        let client = try await MainActor.run { try store.services.client(for: site) }
        return try await client.terms(in: tax, search: query.isEmpty ? nil : query, perPage: 30).map(\.name)
    }
}

/// Starts and stops the local MCP listener and publishes where to reach it.
final class MCPController {
    private var listener: MCPHTTPListener?
    private let endpointFile = MCPEndpointFile()

    func start(store: AppStore) {
        guard listener == nil else { return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let server = MCPServer(host: MCPHost(store: store), version: version)
        let token = MCPEndpoint.makeToken()
        let listener = MCPHTTPListener(server: server, token: token)
        self.listener = listener
        Task {
            do {
                let port = try await listener.start()
                // Turned off (or restarted) while starting: this listener is no longer the one in use.
                guard self.listener === listener else { listener.stop(); return }
                try endpointFile.write(MCPEndpoint(port: port, token: token))
                store.mcpPort = port
            } catch {
                guard self.listener === listener else { return }
                listener.stop()
                self.listener = nil
                store.mcpPort = nil
            }
        }
    }

    func stop(store: AppStore) {
        listener?.stop()
        listener = nil
        endpointFile.remove()
        store.mcpPort = nil
    }
}
