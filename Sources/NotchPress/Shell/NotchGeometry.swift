import AppKit
import NPCore

/// Where the notch is on a screen, in that screen's coordinates.
struct NotchGeometry: Equatable {
    /// The hardware notch, or a stand-in strip at the top center on screens without one.
    var notchSize: CGSize
    var hasHardwareNotch: Bool
    var screenFrame: CGRect
    /// Where the notch is centered across the screen: the middle, except when it opens from the menu bar icon.
    var centerX: CGFloat

    /// The notch rectangle in global screen coordinates (origin bottom-left).
    var notchRect: CGRect {
        CGRect(x: centerX - notchSize.width / 2, y: screenFrame.maxY - notchSize.height,
               width: notchSize.width, height: notchSize.height)
    }

    init(screen: NSScreen, centerX: CGFloat? = nil) {
        screenFrame = screen.frame
        self.centerX = centerX ?? screen.frame.midX
        if Self.hasNotch(screen), let left = screen.auxiliaryTopLeftArea?.width, let right = screen.auxiliaryTopRightArea?.width {
            notchSize = CGSize(width: screen.frame.width - left - right, height: screen.safeAreaInsets.top)
            hasHardwareNotch = true
        } else {
            let menuBar = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
            notchSize = CGSize(width: 190, height: menuBar)
            hasHardwareNotch = false
        }
    }

    static func hasNotch(_ screen: NSScreen) -> Bool {
        screen.safeAreaInsets.top > 0 && screen.auxiliaryTopLeftArea != nil && screen.auxiliaryTopRightArea != nil
    }

    /// The screen the notch lives on: the built-in display when it has a notch, else the main screen.
    static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first(where: hasNotch) ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// A screen as the display rules see it.
    static func describe(_ screen: NSScreen) -> DisplayDescription {
        DisplayDescription(id: displayID(screen), name: screen.localizedName, frame: screen.frame,
                           hasNotch: hasNotch(screen), isMain: screen == NSScreen.main)
    }

    /// Stays the same across launches and reconnections: the display's UUID, or its name when macOS has none.
    static func displayID(_ screen: NSScreen) -> String {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
           let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
           let text = CFUUIDCreateString(nil, uuid) as String? {
            return text
        }
        return screen.localizedName
    }

    static func screen(withID id: String) -> NSScreen? {
        NSScreen.screens.first { displayID($0) == id }
    }
}
