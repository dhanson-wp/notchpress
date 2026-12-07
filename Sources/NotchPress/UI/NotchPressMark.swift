import AppKit

/// The NotchPress logo as a template image: a rounded square with the notch and two lines of text
/// knocked out. Drawn from paths, so it's crisp at any size and tints like any menu bar icon.
enum NotchPressMark {
    static func image(size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            // The artwork is a 108-unit box with y pointing down, like the SVG it comes from.
            let scale = rect.width / 108
            let transform = NSAffineTransform()
            transform.scale(by: scale)
            transform.concat()

            let path = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 108, height: 108), xRadius: 26, yRadius: 26)
            path.append(notch())
            path.append(NSBezierPath(roundedRect: NSRect(x: 22, y: 43, width: 64, height: 11), xRadius: 5.5, yRadius: 5.5))
            path.append(NSBezierPath(roundedRect: NSRect(x: 22, y: 64, width: 42, height: 11), xRadius: 5.5, yRadius: 5.5))
            path.windingRule = .evenOdd
            NSColor.black.setFill()
            path.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "NotchPress"
        return image
    }

    /// M27 0h54v11a9 9 0 0 1-9 9H36a9 9 0 0 1-9-9z
    private static func notch() -> NSBezierPath {
        let k: CGFloat = 9 * 0.5523
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 27, y: 0))
        p.line(to: NSPoint(x: 81, y: 0))
        p.line(to: NSPoint(x: 81, y: 11))
        p.curve(to: NSPoint(x: 72, y: 20), controlPoint1: NSPoint(x: 81, y: 11 + k), controlPoint2: NSPoint(x: 72 + k, y: 20))
        p.line(to: NSPoint(x: 36, y: 20))
        p.curve(to: NSPoint(x: 27, y: 11), controlPoint1: NSPoint(x: 36 - k, y: 20), controlPoint2: NSPoint(x: 27, y: 11 + k))
        p.close()
        return p
    }
}
