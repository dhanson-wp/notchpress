import Foundation
import NPCore

/// Reads and writes sites, drafts, and draft media under Application Support/NotchPress.
/// Drafts are saved here first, always, so nothing typed is lost when a site is unreachable.
struct Persistence {
    let root: URL

    init(root: URL? = nil) {
        let base = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotchPress", isDirectory: true)
        self.root = base
        for dir in [base, draftsDir, mediaDir] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    var draftsDir: URL { root.appendingPathComponent("drafts", isDirectory: true) }
    var mediaDir: URL { root.appendingPathComponent("media", isDirectory: true) }
    private var sitesFile: URL { root.appendingPathComponent("sites.json") }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; e.dateEncodingStrategy = .iso8601; return e
    }()
    private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    func loadSites() -> [Site] {
        guard let data = try? Data(contentsOf: sitesFile) else { return [] }
        return (try? Self.decoder.decode([Site].self, from: data)) ?? []
    }

    func saveSites(_ sites: [Site]) {
        guard let data = try? Self.encoder.encode(sites) else { return }
        try? data.write(to: sitesFile, options: .atomic)
    }

    private var accountsFile: URL { root.appendingPathComponent("wpcom-accounts.json") }

    /// WordPress.com accounts signed in to, by id and name. Tokens stay in the Keychain.
    func loadWPComAccounts() -> [WPComAccountRecord] {
        guard let data = try? Data(contentsOf: accountsFile) else { return [] }
        return (try? Self.decoder.decode([WPComAccountRecord].self, from: data)) ?? []
    }

    func saveWPComAccounts(_ accounts: [WPComAccountRecord]) {
        guard let data = try? Self.encoder.encode(accounts) else { return }
        try? data.write(to: accountsFile, options: .atomic)
    }

    func loadDrafts() -> [Draft] {
        let files = (try? FileManager.default.contentsOfDirectory(at: draftsDir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? Self.decoder.decode(Draft.self, from: Data(contentsOf: $0)) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func save(_ draft: Draft) {
        guard let data = try? Self.encoder.encode(draft) else { return }
        try? data.write(to: draftsDir.appendingPathComponent("\(draft.id.uuidString).json"), options: .atomic)
    }

    func delete(_ draft: Draft) {
        try? FileManager.default.removeItem(at: draftsDir.appendingPathComponent("\(draft.id.uuidString).json"))
        try? FileManager.default.removeItem(at: mediaDir.appendingPathComponent(draft.id.uuidString, isDirectory: true))
    }

    /// Copies a file into the draft's media folder and returns the copy's location.
    func importMedia(from source: URL, draftID: UUID) throws -> URL {
        let dir = mediaDir.appendingPathComponent(draftID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var target = dir.appendingPathComponent(source.lastPathComponent)
        var n = 2
        while FileManager.default.fileExists(atPath: target.path) {
            let base = source.deletingPathExtension().lastPathComponent
            target = dir.appendingPathComponent("\(base)-\(n).\(source.pathExtension)")
            n += 1
        }
        try FileManager.default.copyItem(at: source, to: target)
        return target
    }

    /// Writes image data into the draft's media folder and returns its location.
    func importMedia(data: Data, filename: String, draftID: UUID) throws -> URL {
        let dir = mediaDir.appendingPathComponent(draftID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var target = dir.appendingPathComponent(filename)
        var n = 2
        while FileManager.default.fileExists(atPath: target.path) {
            let url = URL(fileURLWithPath: filename)
            target = dir.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent)-\(n).\(url.pathExtension)")
            n += 1
        }
        try data.write(to: target, options: .atomic)
        return target
    }
}
