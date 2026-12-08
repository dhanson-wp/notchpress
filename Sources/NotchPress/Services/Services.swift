import AppKit
import NPAI
import NPAuth
import NPContent
import NPCore
import NPFediverse
import NPWordPress

/// The app's connections to the outside: the Keychain, WordPress, link previews, and AI.
final class Services {
    let credentials: CredentialStore
    let previews = LinkPreviewFetcher()
    /// Finds a blog's fediverse accounts and feed.
    let discovery = ActorDiscovery()
    /// Follows a fediverse account from one of the person's sites.
    let follower: any FediverseFollower = BrowserHandoffFollower()
    let wpcomConfig: WPComOAuthConfig?
    /// Opens Settings on a pane, or on the pane last shown when nil.
    var showSettings: (SettingsTab?) -> Void = { _ in }
    private let settings: AppSettings

    /// A sign-in waiting for the browser to hand control back through the notchpress:// scheme.
    var pendingAppPassword: (flow: ApplicationPasswordFlow, site: DiscoveredSite, state: String)?
    var pendingOAuth: (oauth: WPComOAuth, state: String)?

    init(settings: AppSettings, credentials: CredentialStore = KeychainCredentialStore()) {
        self.settings = settings
        self.credentials = credentials
        wpcomConfig = WPComOAuthConfig.load()
    }

    var wpcomAvailable: Bool { wpcomConfig?.isUsable == true }

    func client(for site: Site) throws -> WordPressClient {
        guard let credential = try credentials.load(for: site.credentialKey) else {
            throw WordPressError.signedOut(message: "NotchPress has no saved sign-in for \(site.host). Reconnect it in Settings.")
        }
        return WordPressClient(site: site, credential: credential)
    }

    /// The Reader belongs to a WordPress.com account, not to a site. This uses the active site's
    /// account when it has one, else any connected WordPress.com account. Nil when there is none.
    func reader(preferring site: Site?, among sites: [Site], accounts: [WPComAccountRecord] = []) -> WPComReader? {
        for key in WPComReader.credentialKeys(active: site, sites: sites, accounts: accounts) {
            if case .bearer(let token)? = try? credentials.load(for: key) { return WPComReader(token: token) }
        }
        return nil
    }

    // MARK: AI

    var aiConfig: AIProviderConfig? {
        get {
            guard let data = settings.aiProviderJSON.data(using: .utf8), !data.isEmpty else { return nil }
            return try? JSONDecoder().decode(AIProviderConfig.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) { settings.aiProviderJSON = String(decoding: data, as: UTF8.self) }
            else { settings.aiProviderJSON = "" }
        }
    }

    var aiAvailable: Bool { !settings.aiProviderJSON.isEmpty }

    static func aiKeyName(_ kind: AIProviderKind) -> String { "ai:\(kind.rawValue)" }

    func aiKey(for kind: AIProviderKind) -> String? { try? credentials.loadSecret(for: Self.aiKeyName(kind)) }

    func actions() throws -> ComposerActions {
        guard let config = aiConfig else { throw AIError.noModelChosen(provider: "AI") }
        let provider = try AIProviderFactory.make(config, apiKey: aiKey(for: config.kind))
        return ComposerActions(provider: provider)
    }
}
