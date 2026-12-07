import CoreGraphics
import Foundation

/// A connected display, described without AppKit so the placement rules can be tested.
public struct DisplayDescription: Equatable, Sendable, Identifiable {
    /// Stable across launches: the display's UUID when macOS has one, else its name.
    public var id: String
    public var name: String
    /// In global screen coordinates (origin bottom-left, y up).
    public var frame: CGRect
    public var hasNotch: Bool
    /// The screen macOS currently calls main (the one with the key window).
    public var isMain: Bool

    public init(id: String, name: String, frame: CGRect, hasNotch: Bool, isMain: Bool = false) {
        self.id = id
        self.name = name
        self.frame = frame
        self.hasNotch = hasNotch
        self.isMain = isMain
    }

    /// Like `frame.contains`, but counting the very top row, where the pointer sits when pushed
    /// against the top edge.
    public func contains(_ point: CGPoint) -> Bool {
        point.x >= frame.minX && point.x < frame.maxX && point.y >= frame.minY && point.y <= frame.maxY
    }
}

/// Which displays NotchPress lives on.
public enum NotchDisplays: String, CaseIterable, Sendable {
    /// The display with a hardware notch, or the main display when none has one.
    case builtIn
    /// Every connected display, each with its own style when it has no notch.
    case allDisplays
}

/// How NotchPress shows on a display that has no hardware notch.
public enum NoNotchStyle: String, CaseIterable, Sendable {
    /// A small black notch drawn at the top center, which opens on hover or click.
    case pill
    /// Nothing drawn. Pushing the pointer against the top center still opens it.
    case hiddenEdge
    /// Nothing at the top. Opens from the menu bar icon or the shortcut, below the icon.
    case menuBar
    /// Not on this display at all.
    case off
}

/// What a display actually gets, once its notch and the settings are taken into account.
public enum RestingStyle: Equatable, Sendable {
    case notch, pill, hiddenEdge, menuBar

    /// Whether the display gets a hot zone at the top that opens the notch.
    public var hasSensor: Bool { self != .menuBar }
}

/// Where the notch should open: on which display, and in which style.
public struct DisplayPlacement: Equatable, Sendable {
    public var display: DisplayDescription
    public var style: RestingStyle

    public init(display: DisplayDescription, style: RestingStyle) {
        self.display = display
        self.style = style
    }
}

/// The display settings, kept in UserDefaults.
public struct DisplayPreferences: Equatable, Sendable {
    public static let showOnKey = "notchDisplays"
    public static let stylesKey = "noNotchStyles"

    public var showOn: NotchDisplays
    /// Keyed by `DisplayDescription.id`. Displays not listed use `.pill`.
    public var styles: [String: NoNotchStyle]

    public init(showOn: NotchDisplays = .allDisplays, styles: [String: NoNotchStyle] = [:]) {
        self.showOn = showOn
        self.styles = styles
    }

    public init(defaults: UserDefaults) {
        showOn = defaults.string(forKey: Self.showOnKey).flatMap(NotchDisplays.init(rawValue:)) ?? .allDisplays
        let raw = defaults.dictionary(forKey: Self.stylesKey) as? [String: String] ?? [:]
        styles = raw.compactMapValues(NoNotchStyle.init(rawValue:))
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(showOn.rawValue, forKey: Self.showOnKey)
        defaults.set(styles.mapValues(\.rawValue), forKey: Self.stylesKey)
    }

    public func style(for display: DisplayDescription) -> NoNotchStyle {
        styles[display.id] ?? .pill
    }

    /// The display NotchPress has always used: the first with a notch, else the main display.
    public static func primary(of displays: [DisplayDescription]) -> DisplayDescription? {
        displays.first(where: \.hasNotch) ?? displays.first(where: \.isMain) ?? displays.first
    }

    /// Every display NotchPress shows on, with what it shows there. Displays set to off are left out.
    public func resting(on displays: [DisplayDescription]) -> [DisplayPlacement] {
        let eligible: [DisplayDescription]
        switch showOn {
        case .builtIn: eligible = Self.primary(of: displays).map { [$0] } ?? []
        case .allDisplays: eligible = displays
        }
        return eligible.compactMap { display in
            if display.hasNotch { return DisplayPlacement(display: display, style: .notch) }
            switch style(for: display) {
            case .pill: return DisplayPlacement(display: display, style: .pill)
            case .hiddenEdge: return DisplayPlacement(display: display, style: .hiddenEdge)
            case .menuBar: return DisplayPlacement(display: display, style: .menuBar)
            case .off: return nil
            }
        }
    }

    /// Where the notch opens when the pointer is at `pointer`: the display under the pointer when
    /// NotchPress is on it, else the first display it is on. With every display turned off, the
    /// shortcut and menu still open it at the top center of the primary display.
    public func target(pointer: CGPoint, displays: [DisplayDescription]) -> DisplayPlacement? {
        let shown = resting(on: displays)
        if let here = shown.first(where: { $0.display.contains(pointer) }) { return here }
        if let primary = Self.primary(of: displays), let there = shown.first(where: { $0.display.id == primary.id }) { return there }
        if let first = shown.first { return first }
        return Self.primary(of: displays).map { DisplayPlacement(display: $0, style: $0.hasNotch ? .notch : .hiddenEdge) }
    }
}
