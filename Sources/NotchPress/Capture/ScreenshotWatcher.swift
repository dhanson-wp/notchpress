import AppKit

/// Watches the folder macOS saves screenshots to and reports each new one, for people who don't
/// use a screenshot tool that hands captures over itself. Off unless turned on in Settings,
/// because reading that folder (usually the Desktop) needs the person's permission.
final class ScreenshotWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var seen: Set<String> = []
    private var folder: URL?
    var onScreenshot: (URL, _ isRecording: Bool) -> Void = { _, _ in }

    /// Where macOS puts screenshots: the Screenshot app's chosen folder, or the Desktop.
    static var screenshotFolder: URL {
        if let path = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    func start() {
        guard source == nil else { return }
        let folder = Self.screenshotFolder
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        self.folder = folder
        seen = Set(candidates(in: folder).map(\.lastPathComponent))
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.changed() } }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    func stop() {
        source?.cancel()
        source = nil
        seen = []
    }

    private func candidates(in folder: URL) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles])) ?? []
        return files.filter { ["png", "jpg", "jpeg", "heic", "mov", "mp4"].contains($0.pathExtension.lowercased()) }
    }

    private func changed() {
        guard let folder else { return }
        // The file appears under a hidden name first, then is renamed: give it a moment to settle.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            for file in self.candidates(in: folder) where !self.seen.contains(file.lastPathComponent) {
                self.seen.insert(file.lastPathComponent)
                let created = (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                guard created > Date().addingTimeInterval(-15), Self.looksLikeScreenshot(file) else { continue }
                self.onScreenshot(file, ["mov", "mp4"].contains(file.pathExtension.lowercased()))
            }
        }
    }

    /// macOS marks its own captures with a Spotlight attribute; fall back to the file name.
    private static func looksLikeScreenshot(_ file: URL) -> Bool {
        if let item = NSMetadataItem(url: file), (item.value(forAttribute: "kMDItemIsScreenCapture") as? Bool) == true { return true }
        let name = file.lastPathComponent.lowercased()
        return name.hasPrefix("screenshot") || name.hasPrefix("screen recording") || name.hasPrefix("screen shot") || name.hasPrefix("cleanshot")
    }
}
