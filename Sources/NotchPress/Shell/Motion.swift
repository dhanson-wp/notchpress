import SwiftUI

/// Every animation in the app comes from here, so the notch moves like one object.
///
/// The rules: things enter with ease-out or a spring and leave faster than they arrived.
/// Springs carry anything a person can interrupt (the notch opening, format changes) because a
/// spring keeps its velocity when it is retargeted mid-flight. Nothing lasts longer than about
/// 400 ms. Small controls scale from 0.97, never from zero. With Reduce Motion on, shape changes
/// become plain fades.
enum Motion {
    static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The shared ease-out curve for everything inside the notch: quick to start, soft to land.
    static func ease(_ duration: Double) -> Animation { .timingCurve(0.22, 1, 0.36, 1, duration: duration) }

    /// The notch growing into the composer by hover, drop, or a notice. A little bounce sells the "drop".
    static var open: Animation { reduce ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.8) }
    /// Opening by hotkey or click. Used all day, so quicker and with no bounce.
    static var openQuick: Animation { reduce ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 1.0) }
    /// The notch closing. No bounce: leaving should never call attention to itself.
    static var close: Animation { reduce ? .easeOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 1.0) }
    /// The swell when the pointer first reaches the notch or a drag begins.
    static var peek: Animation { reduce ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.85) }
    /// Size changes while open: switching formats, a tray appearing, text growing.
    static var resize: Animation { reduce ? .easeOut(duration: 0.15) : ease(0.3) }
    /// Content arriving inside the notch, a beat after the shape starts moving.
    static var contentIn: Animation { ease(0.26).delay(reduce ? 0 : 0.08) }
    /// Content leaving. Gone before the shape finishes closing.
    static var contentOut: Animation { .easeOut(duration: 0.12) }
    /// Hover and press feedback.
    static var micro: Animation { .easeOut(duration: 0.16) }
    /// The sliding selection pill and other quick state changes.
    static var snap: Animation { reduce ? .easeOut(duration: 0.12) : ease(0.25) }
    /// List rows arriving one after another, the first time a list appears. Capped at five steps.
    static func stagger(_ index: Int) -> Animation { ease(0.35).delay(reduce ? 0 : Double(min(index, 5)) * 0.04) }

    /// The glint that crosses a placeholder while something loads. The one animation that repeats.
    static var shimmer: Animation { .linear(duration: 1.3).repeatForever(autoreverses: false) }

    /// How long the pointer must rest on the notch before it opens.
    static let hoverDwell: TimeInterval = 0.28
    /// How long the pointer can be away before a hover-opened notch closes.
    static let hoverGrace: TimeInterval = 0.5
}

/// Fades and sharpens content in from just under the notch.
struct NotchContentTransition: ViewModifier {
    let visible: Bool
    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .blur(radius: visible || Motion.reduce ? 0 : 6)
            .scaleEffect(visible || Motion.reduce ? 1 : 0.97, anchor: .top)
    }
}

extension AnyTransition {
    /// For pieces that swap inside the open notch: blur and fade, with a small rise.
    static var notchSwap: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: SwapModifier(progress: 0, offset: 6), identity: SwapModifier(progress: 1, offset: 6)).animation(Motion.ease(0.26)),
            // The old view leaves at once, so two views never share the layout.
            removal: .opacity.animation(.linear(duration: 0.01))
        )
    }
}

private struct SwapModifier: ViewModifier {
    let progress: Double
    let offset: CGFloat
    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: Motion.reduce ? 0 : (1 - progress) * 2)
            .scaleEffect(Motion.reduce ? 1 : 0.98 + 0.02 * progress)
            .offset(y: Motion.reduce ? 0 : (1 - progress) * offset)
    }
}

/// Press feedback for every button in the notch: a quick scale to 0.97 and a dim.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(Motion.micro, value: configuration.isPressed)
    }
}
