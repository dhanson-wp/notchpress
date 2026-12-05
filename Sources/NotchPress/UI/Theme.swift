import SwiftUI

/// Colors and type for the notch. Everything sits on pure black, so the scale is white at set opacities
/// plus one accent.
enum Theme {
    static let text = Color(red: 0.96, green: 0.96, blue: 0.97)
    static let textSecondary = Color(red: 0.63, green: 0.63, blue: 0.65)
    static let textTertiary = Color(red: 0.56, green: 0.56, blue: 0.58).opacity(0.78)
    static let hairline = Color.white.opacity(0.09)
    static let fill = Color.white.opacity(0.07)
    static let fillHover = Color.white.opacity(0.11)
    static let fillStrong = Color.white.opacity(0.16)
    /// WordPress blueberry.
    static let accent = Color(red: 0.22, green: 0.35, blue: 0.91)
    static let accentBright = Color(red: 0.56, green: 0.64, blue: 1.0)
    static let success = Color(red: 0.20, green: 0.84, blue: 0.29)
    static let warning = Color(red: 1.0, green: 0.62, blue: 0.04)
    static let danger = Color(red: 1.0, green: 0.42, blue: 0.40)

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
    static let body = font(15)
    static let label = font(12.5, .medium)
    static let caption = font(11.5)

    /// Spacing on a 4 pt grid.
    static let s1: CGFloat = 4, s2: CGFloat = 8, s3: CGFloat = 12, s4: CGFloat = 16, s5: CGFloat = 20, s6: CGFloat = 24
}
