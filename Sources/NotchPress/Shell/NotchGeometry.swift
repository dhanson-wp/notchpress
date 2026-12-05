import AppKit

/// Where the notch is on a screen, in that screen's coordinates.
struct NotchGeometry: Equatable {
    /// The hardware notch, or a stand-in strip at the top center on screens without one.
    var notchSize: CGSize
    var hasHardwareNotch: Bool
    var screenFrame: CGRect

    /// The notch rectangle in global screen coordinates (origin bottom-left).
    var notchRect: CGRect {
        CGRect(x: screenFrame.midX - notchSize.width / 2, y: screenFrame.maxY - notchSize.height,
               width: notchSize.width, height: notchSize.height)
    }

    init(screen: NSScreen) {
        screenFrame = screen.frame
        if let left = screen.auxiliaryTopLeftArea?.width, let right = screen.auxiliaryTopRightArea?.width,
           screen.safeAreaInsets.top > 0 {
            notchSize = CGSize(width: screen.frame.width - left - right, height: screen.safeAreaInsets.top)
            hasHardwareNotch = true
        } else {
            let menuBar = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
            notchSize = CGSize(width: 190, height: menuBar)
            hasHardwareNotch = false
        }
    }

    /// The screen the notch lives on: the built-in display when it has a notch, else the main screen.
    static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 && $0.auxiliaryTopLeftArea != nil } ?? NSScreen.main ?? NSScreen.screens.first
    }
}
