import AppKit
import NPAuth
import NPContent
import NPCore

/// Developer flags for driving the real app without touching saved sites or the Keychain.
///
///   --test-site <address> <user> <password-file>   connect a site with throwaway storage
///   --test-body <text>                             put text in the composer once connected
///   --test-url <notchpress://…>                    handle a URL command once connected
///   --test-library [--test-upload <file>]          open the media library, optionally upload a file to it
///   --test-send                                    send the post and print the outcome
enum DebugHarness {
    static var isActive: Bool { CommandLine.arguments.contains("--test-site") }

    private static func value(after flag: String, offset: Int = 1) -> String? {
        guard let i = CommandLine.arguments.firstIndex(of: flag), CommandLine.arguments.count > i + offset else { return nil }
        return CommandLine.arguments[i + offset]
    }

    static func makeStore() -> AppStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NotchPressTest-\(UUID().uuidString)")
        let suite = "com.derekhanson.notchpress.test"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return AppStore(settings: AppSettings(defaults: defaults), persistence: Persistence(root: root))
    }

    static func memoryStore() -> CredentialStore { InMemoryCredentialStore() }

    static func makeServices(settings: AppSettings) -> Services { Services(settings: settings, credentials: InMemoryCredentialStore()) }

    static func run(store: AppStore, notch: NotchController) {
        guard let address = value(after: "--test-site"), let user = value(after: "--test-site", offset: 2),
              let file = value(after: "--test-site", offset: 3),
              let password = try? String(contentsOfFile: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) else {
            print("test: missing arguments"); exit(2)
        }
        store.connectManually(address: address, username: user, password: password)
        Task {
            for _ in 0..<100 {
                try? await Task.sleep(for: .milliseconds(100))
                if !store.sites.isEmpty { break }
                if case .failed(let message) = store.addSiteState { print("test: connect failed: \(message)"); exit(1) }
            }
            guard let site = store.site else { print("test: connect timed out"); exit(1) }
            print("test: connected \(site.host) formats=\(site.capabilities.postFormats.count)")
            try? await Task.sleep(for: .milliseconds(900))
            if let url = value(after: "--test-url").flatMap(URL.init(string:)), let command = NotchPressURL.parse(url) {
                store.handle(command)
                print("test: handled url, format=\(store.draft.format.rawValue) link=\(store.draft.linkURL?.absoluteString ?? "-") body=\(store.draft.body.prefix(60)) offer=\(store.shotOffer != nil)")
            }
            if CommandLine.arguments.contains("--test-grab") {
                do { let tab = try await BrowserTab.current(); print("test: grabbed host=\(tab.url.host() ?? "?") titleLength=\(tab.title.count)") }
                catch { print("test: grab failed: \((error as? LocalizedError)?.errorDescription ?? "\(error)")") }
                fflush(stdout)
            }
            if let body = value(after: "--test-body") { store.draft.body = body; store.touch() }
            if CommandLine.arguments.contains("--test-library") {
                store.openLibrary()
                notch.open(.notice)
                if let file = value(after: "--test-upload") { store.uploadToLibrary([URL(fileURLWithPath: file)]) }
                try? await Task.sleep(for: .seconds(3))
                print("test: library items=\(store.library.count) uploads=\(store.libraryUploads.count) error=\(store.libraryError ?? "-")")
                if let first = store.library.first { store.toggleInPost(first); print("test: picked \(first.kind.rawValue), post media=\(store.draft.media.count) format=\(store.draft.format.rawValue)") }
            }
            guard CommandLine.arguments.contains("--test-send") else { return }
            try? await Task.sleep(for: .seconds(2))
            store.draft.intent = .draft
            let outcome = await store.send(draftID: store.draft.id)
            print("test: send outcome \(outcome)")
            try? await Task.sleep(for: .seconds(4))
            exit(0)
        }
    }
}
