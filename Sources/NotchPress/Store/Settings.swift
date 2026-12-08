import Foundation
import NPCore

/// Preferences kept in UserDefaults. Secrets never go here.
@Observable
final class AppSettings {
    /// Also where the Follow card keeps its emails choice.
    let defaults: UserDefaults

    var hoverOpens: Bool { didSet { defaults.set(hoverOpens, forKey: "hoverOpens") } }
    var clipboardTray: Bool { didSet { defaults.set(clipboardTray, forKey: "clipboardTray") } }
    var watchScreenshots: Bool { didSet { defaults.set(watchScreenshots, forKey: "watchScreenshots") } }
    var defaultFormat: PostFormat { didSet { defaults.set(defaultFormat.rawValue, forKey: "defaultFormat") } }
    var selectedSiteID: UUID? { didSet { defaults.set(selectedSiteID?.uuidString, forKey: "selectedSiteID") } }
    /// AI apps connected through MCP must wait for a click in the notch before anything is published.
    var aiNeedsApproval: Bool { didSet { defaults.set(aiNeedsApproval, forKey: "aiNeedsApproval") } }
    var mcpEnabled: Bool { didSet { defaults.set(mcpEnabled, forKey: "mcpEnabled") } }
    /// JSON of the chosen in-composer AI provider, or empty for none.
    var aiProviderJSON: String { didSet { defaults.set(aiProviderJSON, forKey: "aiProvider") } }
    var hasSeenWelcome: Bool { didSet { defaults.set(hasSeenWelcome, forKey: "hasSeenWelcome") } }
    /// Which displays the notch shows on, and how on those without a notch.
    var displays: DisplayPreferences { didSet { displays.save(to: defaults) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["hoverOpens": true, "clipboardTray": true, "watchScreenshots": false,
                                     "aiNeedsApproval": true, "mcpEnabled": true])
        hoverOpens = defaults.bool(forKey: "hoverOpens")
        clipboardTray = defaults.bool(forKey: "clipboardTray")
        watchScreenshots = defaults.bool(forKey: "watchScreenshots")
        defaultFormat = PostFormat(rawValue: defaults.string(forKey: "defaultFormat") ?? "") ?? .status
        selectedSiteID = defaults.string(forKey: "selectedSiteID").flatMap(UUID.init)
        aiNeedsApproval = defaults.bool(forKey: "aiNeedsApproval")
        mcpEnabled = defaults.bool(forKey: "mcpEnabled")
        aiProviderJSON = defaults.string(forKey: "aiProvider") ?? ""
        hasSeenWelcome = defaults.bool(forKey: "hasSeenWelcome")
        displays = DisplayPreferences(defaults: defaults)
    }
}
