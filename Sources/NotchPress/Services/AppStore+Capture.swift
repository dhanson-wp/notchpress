import AppKit
import NPContent
import NPCore
import SwiftUI
import UniformTypeIdentifiers

extension AppStore {
    enum ShotTarget { case current, new }

    /// Brings captured links, text, files, and images into the post. Starts a fresh post when asked
    /// or when it suits better (a link dropped on an empty composer becomes a link post).
    func ingest(_ items: [CapturedItem], startNew: Bool = false) {
        guard !items.isEmpty else { return }
        if sites.isEmpty { say("Connect a site first.", isError: true); return }
        if startNew, !draft.isEmpty { newDraft() }
        let wasEmpty = draft.isEmpty
        let formatOpen = draft.formatIsOpen
        var d = draft
        var media = d.apply(items, site: site, replacingFormat: formatOpen)
        if formatOpen, !formats.contains(d.format) { d.format = formats.contains(.standard) ? .standard : (formats.first ?? .standard) }
        // A lone link landing on an empty link post should fill the link field, not the note.
        if wasEmpty, d.format == .link, d.linkURL == nil, let first = CaptureClassifier.urls(in: d.body).first, d.body.trimmingCharacters(in: .whitespacesAndNewlines) == first.absoluteString {
            d.linkURL = first; d.body = ""
        }
        withAnimation(Motion.resize) {
            draft = d
            route = .composer
        }
        media.sort { a, _ in if case .file = a { true } else { false } }
        var files: [URL] = []
        for item in media {
            switch item {
            case .file(let url): files.append(url)
            case .imageData(let data, let name): attach(imageData: data, suggestedName: name)
            default: break
            }
        }
        if !files.isEmpty { attach(fileURLs: files) }
        if draft.linkURL != nil, draft.linkPreview?.summary == nil { fetchLinkPreview() }
        touch()
    }

    /// Handles a paste into the editor. Returns true when the paste was something other than plain text.
    func handlePaste(_ pasteboard: NSPasteboard) -> Bool {
        let files = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        let mediaFiles = files.filter { Media.kind(for: $0) != nil }
        if !mediaFiles.isEmpty { attach(fileURLs: mediaFiles); return true }
        let text = pasteboard.string(forType: .string)
        if text == nil || text?.isEmpty == true, let png = Media.pngData(from: pasteboard) {
            attach(imageData: png)
            return true
        }
        if let text, draft.isEmpty, formats.contains(.link),
           let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), ["http", "https"].contains(url.scheme ?? ""), url.host() != nil,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).contains(" ") {
            ingest([.url(url, title: nil)])
            return true
        }
        return false
    }

    /// What the drop zone offers while something is dragged toward the notch.
    var dropChoices: DropChoices {
        DropChoices(formats: Array(formats.prefix(7)),
                    // A post you started counts, even before anything is in it, once you picked its format.
                    current: draft.formatIsOpen ? nil : draft.format,
                    library: route == .library,
                    followHost: sites.isEmpty ? nil : Self.draggedLinkHost())
    }

    /// The host of the web link being dragged, when a link is all the drag carries.
    static func draggedLinkHost() -> String? {
        let items = capturedItems(from: NSPasteboard(name: .drag))
        guard !items.isEmpty, case .url(let url, _)? = items.first,
              items.allSatisfy({ if case .url = $0 { true } else { false } }) else { return nil }
        return FollowModel.host(url)
    }

    /// Handles a drop on the notch.
    ///
    /// - Parameter target: Where in the drop zone it was let go. A format starts a post in that
    ///   format (a fresh one if the current draft has content); `.current` adds to the draft as it is;
    ///   `.library` uploads files without making a post. Nil means a drop on the open composer.
    func handleDrop(_ providers: [NSItemProvider], target: NotchModel.DropTarget? = nil) -> Bool {
        // Read the drag pasteboard now, while the drop is still being performed. Item providers
        // loaded later, after the drag has finished, can come back empty.
        let immediate = Self.capturedItems(from: NSPasteboard(name: .drag))
        DropLog.log.notice("handleDrop target=\(String(describing: target), privacy: .public) providers=\(providers.count) immediate=\(immediate.count)")
        guard !providers.isEmpty || !immediate.isEmpty else { return false }
        // Open the composer only now that the drop has landed. Opening it while the drag was still
        // over the drop zone resized the window under the pointer, and the drop was lost.
        DispatchQueue.main.async { [weak self] in self?.notch?.open(.command) }
        Task {
            var items = immediate
            if items.isEmpty {
                for provider in providers {
                    if let item = await Self.capturedItem(from: provider) { items.append(item) }
                }
            }
            DropLog.log.notice("handleDrop items=\(items.map { String(describing: $0).prefix(120) }.joined(separator: " | "), privacy: .public)")
            if items.isEmpty {
                say("That couldn't be read. Try dragging it again.", isError: true)
                return
            }
            switch target {
            case .library:
                uploadToLibrary(items.compactMap { if case .file(let url) = $0 { url } else { nil } })
                return
            case .follow:
                if let url = items.lazy.compactMap({ if case .url(let url, _) = $0 { url } else { nil } }).first {
                    openFollow(url.absoluteString)
                } else {
                    say("That isn't a web link, so there's no blog to follow.", isError: true)
                }
                return
            case .format(let format):
                if !draft.isEmpty { newDraft(format: format) }
                setFormat(format)
                withAnimation(Motion.resize) { route = .composer }
            case .current:
                withAnimation(Motion.resize) { route = .composer }
            case nil:
                // With the media library open, a drop goes to the library, not into a post.
                if route == .library {
                    uploadToLibrary(items.compactMap { if case .file(let url) = $0 { url } else { nil } })
                    return
                }
            }
            ingest(items)
            focusToken += 1
        }
        return true
    }

    /// What a drag pasteboard carries, read right away: files first, then web links, then images,
    /// then text.
    static func capturedItems(from pb: NSPasteboard) -> [CapturedItem] {
        let files = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !files.isEmpty {
            return files.compactMap { url in
                if Media.kind(for: url) != nil { return .file(url) }
                if UTType(filenameExtension: url.pathExtension)?.conforms(to: .text) == true,
                   let text = try? String(contentsOf: url, encoding: .utf8), text.count < 20_000 { return .text(text) }
                return nil
            }
        }
        let links = ((pb.readObjects(forClasses: [NSURL.self]) as? [URL]) ?? []).filter { ["http", "https"].contains($0.scheme ?? "") }
        if !links.isEmpty {
            let title = pb.string(forType: NSPasteboard.PasteboardType("public.url-name"))
            return links.map { .url($0, title: links.count == 1 ? title : nil) }
        }
        if pb.string(forType: .string)?.isEmpty != false, let png = Media.pngData(from: pb) {
            return [.imageData(png, suggestedName: nil)]
        }
        if let text = pb.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [.text(text)] }
        return []
    }

    private static func capturedItem(from provider: NSItemProvider) async -> CapturedItem? {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
           let url = await loadURL(provider, type: .fileURL) {
            if Media.kind(for: url) != nil { return .file(url) }
            if let text = try? String(contentsOf: url, encoding: .utf8), text.count < 20_000, UTType(filenameExtension: url.pathExtension)?.conforms(to: .text) == true { return .text(text) }
            return nil
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier), let url = await loadURL(provider, type: .url) {
            return .url(url, title: provider.suggestedName)
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            var data = await loadData(provider, type: .png)
            if data == nil { data = await loadData(provider, type: .image) }
            if let data {
                let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) ?? data
                return .imageData(png, suggestedName: provider.suggestedName.map { $0.hasSuffix(".png") ? $0 : $0 + ".png" })
            }
        }
        if provider.canLoadObject(ofClass: NSString.self) {
            let text: String? = await withCheckedContinuation { cont in
                _ = provider.loadObject(ofClass: NSString.self) { value, _ in cont.resume(returning: value as? String) }
            }
            if let text, !text.isEmpty { return .text(text) }
        }
        return nil
    }

    private static func loadData(_ provider: NSItemProvider, type: UTType) async -> Data? {
        await withCheckedContinuation { cont in
            _ = provider.loadDataRepresentation(for: type) { data, _ in cont.resume(returning: data) }
        }
    }

    private static func loadURL(_ provider: NSItemProvider, type: UTType) async -> URL? {
        guard let data = await loadData(provider, type: type), let string = String(data: data, encoding: .utf8) else { return nil }
        return URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image, .movie, .audio]
        panel.prompt = "Attach"
        // The notch floats above every window, so it steps aside while the file picker is up
        // and comes back when the choice is made.
        flushSave()
        notch?.close()
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            MainActor.assumeIsolated {
                guard let self else { return }
                if response == .OK { self.attach(fileURLs: panel.urls) }
                self.notch?.open(.command)
            }
        }
    }

    // MARK: Clipboard tray

    func insertClipboard(_ item: ClipboardItem) {
        switch item.content {
        case .url(let url): ingest([.url(url, title: nil)])
        case .text(let text): ingest([.text(text)])
        case .image(let file, _): attach(fileURLs: [file])
        }
        withAnimation(Motion.resize) { route = .composer }
        focusToken += 1
    }

    // MARK: Browser

    func grabTab() {
        Task {
            do {
                let tab = try await BrowserTab.current()
                let wasOpen = notch?.isOpen == true
                if !draft.isEmpty, draft.format == .link, draft.linkURL != nil, !wasOpen { newDraft(format: .link) }
                if draft.isEmpty, formats.contains(.link) {
                    withAnimation(Motion.resize) {
                        draft.format = .link
                        draft.linkURL = tab.url
                        draft.linkPreview = LinkPreview(url: tab.url, title: tab.title)
                    }
                    fetchLinkPreview()
                    touch()
                } else {
                    ingest([.url(tab.url, title: tab.title)])
                }
                notch?.open(.command)
                focusToken += 1
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                if notch?.isOpen == true { say(message, isError: true) }
                else { notch?.peek(PeekMessage(symbol: "exclamationmark.triangle.fill", text: message, tone: .failure), for: 3.5) }
            }
        }
    }

    // MARK: Incoming commands (URL scheme, Services menu, screenshot tools)

    func handle(_ command: IncomingCommand) {
        switch command {
        case .open:
            notch?.open(.command)
        case .newPost(let request):
            if !draft.isEmpty { newDraft() }
            if let hint = request.site, let match = NotchPressURL.site(matching: hint, in: sites) { selectSite(match.id) }
            var items: [CapturedItem] = []
            if let url = request.url { items.append(.url(url, title: request.title)) }
            if let text = request.text, !text.isEmpty { items.append(.text(text)) }
            ingest(items)
            if let format = request.format, formats.contains(format) { setFormat(format) }
            if let title = request.title, request.url == nil { draft.title = title }
            if !request.tags.isEmpty, let tags = site?.capabilities.taxonomies.first(where: { $0.slug == "post_tag" }) {
                for tag in request.tags { addTermName(tag, to: tags) }
            }
            draft.origin = "shortcut"
            notch?.open(.command)
            focusToken += 1
        case .quote(let request):
            if !draft.isEmpty { newDraft() }
            withAnimation(Motion.resize) {
                draft.format = formats.contains(.quote) ? .quote : (formats.contains(.status) ? .status : .standard)
                draft.body = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if let url = request.url {
                    let label = request.title?.isEmpty == false ? request.title! : (url.host() ?? url.absoluteString)
                    draft.quoteCitation = "[\(label)](\(url.absoluteString))"
                } else if let title = request.title { draft.quoteCitation = title }
                route = .composer
            }
            touch()
            notch?.open(.command)
        case .shot(let shot):
            guard !sites.isEmpty else { return }
            // Any app or web page can open a notchpress:// link, so only offer real media files,
            // and say exactly which file it is.
            if let file = shot.localFile, Media.kind(for: file) == nil || !FileManager.default.fileExists(atPath: file.path) { return }
            if shot.localFile == nil, shot.mediaURL == nil { return }
            withAnimation(Motion.resize) {
                shotOffer = ShotOffer(localURL: shot.localFile, remoteID: shot.mediaID, remoteURL: shot.mediaURL, siteHint: shot.site,
                                      isRecording: shot.kind == .recording, width: shot.width, height: shot.height)
                if route != .composer, route != .welcome { route = .composer }
            }
            notch?.open(.notice)
        case .follow(let request):
            openFollow(request.url?.absoluteString)
        case .oauthCallback(let url):
            finishWPComSignIn(callback: url)
        case .appPasswordCallback(let url):
            finishApplicationPassword(callback: url)
        }
    }

    func acceptShot(into target: ShotTarget) {
        guard let offer = shotOffer else { return }
        if target == .new, !draft.isEmpty { newDraft() }
        withAnimation(Motion.resize) { shotOffer = nil }
        let kind: MediaKind = offer.isRecording ? .video : .image
        var localCopy: URL?
        if let file = offer.localURL, FileManager.default.fileExists(atPath: file.path) {
            localCopy = try? persistence.importMedia(from: file, draftID: draft.id)
        }
        // The tool that made it may have already uploaded it. Reuse that when it's the same site.
        // Only when the file's address really is on that site: a link can claim anything.
        let hintMatches = offer.siteHint.flatMap { NotchPressURL.site(matching: $0, in: sites) }?.id == site?.id
        let remoteHost = offer.remoteURL?.host()?.lowercased() ?? ""
        let hostIsSites = remoteHost == site?.host.lowercased() || (site?.kind == .wpcom && remoteHost.hasSuffix(".files.wordpress.com"))
        let sameSite = hintMatches && hostIsSites
        let name = localCopy?.lastPathComponent ?? offer.remoteURL?.lastPathComponent ?? (offer.isRecording ? "recording.mp4" : "screenshot.png")
        var item = MediaAttachment(kind: kind, localURL: localCopy, filename: name, mimeType: Media.mimeType(for: URL(fileURLWithPath: name)),
                                   width: offer.width, height: offer.height)
        if sameSite, let id = offer.remoteID, let url = offer.remoteURL {
            item.remoteID = id; item.remoteURL = url; item.remoteSiteID = site?.id; item.state = .uploaded
        } else if localCopy == nil {
            say("That capture's file is gone, so it can't be attached.", isError: true)
            return
        }
        withAnimation(Motion.resize) {
            draft.media.append(item)
            let wanted: PostFormat = draft.media.contains { $0.kind == .video } ? .video : (draft.media.filter { $0.kind == .image }.count > 1 ? .gallery : .image)
            if draft.format != .standard, formats.contains(wanted) { draft.format = wanted }
        }
        draft.origin = "pressshot"
        touch()
        notch?.engage()
        focusToken += 1
    }
}
