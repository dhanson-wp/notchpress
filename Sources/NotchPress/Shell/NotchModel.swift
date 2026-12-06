import SwiftUI

/// What the notch is doing right now. The views read this; the controller changes it.
@Observable
final class NotchModel {
    enum Phase: Equatable {
        /// Sitting exactly on the hardware notch. Nothing to see.
        case collapsed
        /// Slightly swollen: the pointer arrived, a drag started, or something just landed.
        case peek
        /// Open with content.
        case expanded
    }

    /// Why the notch opened, which decides how eagerly it closes again.
    enum OpenReason: Equatable {
        case hover, hotkey, drag, command, menu
        /// Something arrived that the person should see. Opens without taking the keyboard.
        case notice
    }

    var phase: Phase = .collapsed
    var reason: OpenReason = .hover
    var geometry: NotchGeometry
    /// True while a drag carrying something droppable is over the notch.
    var isDropTargeted = false
    /// True while any drag with content is in flight anywhere on screen.
    var dragInFlight = false
    /// The open shape's frame in the panel's coordinate space, reported by the view.
    var shapeFrame: CGRect = .zero
    /// Set when the person has clicked or typed, so moving the pointer away no longer closes the notch.
    var engaged = false
    /// A short message shown in the peek state ("Screenshot ready", "Posted").
    var peekMessage: PeekMessage?
    /// The most height the open notch may use below the menu bar strip, so it always fits the screen.
    var maxContentHeight: CGFloat = 600

    init(geometry: NotchGeometry) { self.geometry = geometry }
}

struct PeekMessage: Equatable, Identifiable {
    enum Tone { case neutral, success, failure }
    let id = UUID()
    var symbol: String
    var text: String
    var tone: Tone = .neutral
    /// When set, the message sits in the strip beside the camera housing: text on the left, this on the right.
    var detail: String?
}
