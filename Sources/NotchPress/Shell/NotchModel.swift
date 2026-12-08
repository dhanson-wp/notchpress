import NPCore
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

    /// The parts of the drop zone a drag can be let go on.
    enum DropTarget: Hashable {
        /// Add to the draft in progress.
        case current
        /// Start a post in this format.
        case format(PostFormat)
        /// Upload to the media library without making a post.
        case library
        /// Follow the blog a dragged link points at.
        case follow
    }
    /// The drop target under the pointer while a drag is over the drop zone.
    var dropTarget: DropTarget?
    /// Where each drop target sits, in the shape's own coordinate space, reported by the drop zone.
    var dropTargetFrames: [DropTarget: CGRect] = [:]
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

/// What the drop zone offers: the draft in progress (if it has content), the site's formats, and the
/// media library when it's open.
struct DropChoices: Equatable {
    var formats: [PostFormat]
    /// The format of the draft in progress, or nil when there is nothing in it yet.
    var current: PostFormat?
    var library: Bool
    /// The host of a dragged web link. When set, the drop zone offers to post about it or follow it.
    var followHost: String? = nil

    static let none = DropChoices(formats: [], current: nil, library: false)
}
