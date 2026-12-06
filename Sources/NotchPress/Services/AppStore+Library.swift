import AppKit
import NPCore
import NPWordPress
import SwiftUI

extension AppStore {
    func openLibrary() {
        withAnimation(Motion.resize) { route = .library }
        if library.isEmpty { loadLibrary(reset: true) }
    }

    /// Loads the first page, or the next one.
    func loadLibrary(reset: Bool) {
        guard let site else { return }
        if reset { libraryTask?.cancel(); libraryPage = 1 } else if libraryLoading || !libraryHasMore { return }
        let page = reset ? 1 : libraryPage + 1
        let filter = libraryFilter, search = librarySearch
        libraryLoading = true
        libraryError = nil
        libraryTask = Task {
            // Wait for typing to pause before searching.
            if reset, !search.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            do {
                let items = try await services.client(for: site).mediaLibrary(kind: filter, search: search, page: page, perPage: 40)
                guard !Task.isCancelled else { return }
                withAnimation(Motion.resize) {
                    library = reset ? items : library + items.filter { new in !library.contains { $0.id == new.id } }
                }
                libraryPage = page
                libraryHasMore = items.count == 40
            } catch {
                guard !Task.isCancelled else { return }
                libraryError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            libraryLoading = false
        }
    }

    func isInPost(_ item: LibraryMedia) -> Bool {
        draft.media.contains { $0.remoteID == item.id && $0.remoteSiteID == site?.id }
    }

    /// Adds a library item to the post, or takes it back out.
    func toggleInPost(_ item: LibraryMedia) {
        guard let site else { return }
        if let existing = draft.media.first(where: { $0.remoteID == item.id && $0.remoteSiteID == site.id }) {
            removeMedia(existing.id)
            return
        }
        guard item.kind != .file else { say("Only images, video, and audio can go in a post from here.", isError: true); return }
        var attachment = item.attachment(siteID: site.id)
        if attachment.kind == .image, activeGallery > 0 { attachment.gallery = activeGallery }
        withAnimation(Motion.resize) { draft.media.append(attachment) }
        if draft.format != .standard {
            let images = draft.media.filter { $0.kind == .image }.count
            let wanted: PostFormat = draft.media.contains { $0.kind == .video } ? .video
                : images > 1 ? .gallery : images == 1 ? .image : draft.media.contains { $0.kind == .audio } ? .audio : draft.format
            if formats.contains(wanted), draft.linkURL == nil { draft.format = wanted }
        }
        touch()
    }

    func pickFilesForLibrary() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image, .movie, .audio]
        panel.prompt = "Upload"
        panel.message = "Upload to your media library without making a post"
        notch?.close()
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.notch?.open(.command)
                if response == .OK { self.uploadToLibrary(panel.urls) }
            }
        }
    }

    /// Sends files straight to the media library. Video goes to VideoPress where the site has it.
    func uploadToLibrary(_ files: [URL]) {
        guard let site else { return }
        let media = files.filter { Media.kind(for: $0) != nil }
        guard !media.isEmpty else { say("Drop images, video, or audio to add them to your library.", isError: true); return }
        for file in media {
            let upload = LibraryUpload(name: file.lastPathComponent)
            withAnimation(Motion.resize) { libraryUploads.append(upload) }
            let uploadID = upload.id
            let report: @Sendable (Double) -> Void = { value in
                Task { @MainActor in
                    if let i = self.libraryUploads.firstIndex(where: { $0.id == uploadID }) { self.libraryUploads[i].progress = value }
                }
            }
            Task {
                do {
                    let client = try services.client(for: site)
                    let mime = Media.mimeType(for: file)
                    var remote: RemoteMedia?
                    if Media.kind(for: file) == .video, site.capabilities.hasVideoPress {
                        do { remote = try await client.uploadVideoToVideoPress(fileURL: file, filename: file.lastPathComponent, mimeType: mime, caption: "", progress: report) }
                        catch let error as WordPressError {
                            switch error {
                            case .unreachable, .signedOut, .unreadableFile: throw error
                            default: break
                            }
                        }
                    }
                    if remote == nil {
                        remote = try await client.uploadMedia(fileURL: file, filename: file.lastPathComponent, mimeType: mime, alt: "", caption: "", progress: report)
                    }
                    guard let remote else { return }
                    withAnimation(Motion.resize) { libraryUploads.removeAll { $0.id == uploadID } }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(remote.sourceURL.absoluteString, forType: .string)
                    say("Uploaded \(file.lastPathComponent). Link copied.")
                    NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                    if libraryUploads.isEmpty { loadLibrary(reset: true) }
                } catch {
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    if let i = libraryUploads.firstIndex(where: { $0.id == uploadID }) { libraryUploads[i].failure = message }
                }
            }
        }
    }
}
