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

    /// The notch growing into the composer. A little bounce sells the "drop".
    static var open: Animation { reduce ? .easeOut(duration: 0.18) : .spring(response: 0.42, dampingFraction: 0.76) }
    /// The notch closing. Faster, no bounce: leaving should never call attention to itself.
    static var close: Animation { reduce ? .easeOut(duration: 0.14) : .spring(response: 0.30, dampingFraction: 1.0) }
    /// The small swell when the pointer first reaches the notch or a drag begins.
    static var peek: Animation { reduce ? .easeOut(duration: 0.12) : .spring(response: 0.28, dampingFraction: 0.72) }
    /// Size changes while open: switching formats, a tray appearing, text growing.
    static var resize: Animation { reduce ? .easeOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.86) }
    /// Content arriving inside the notch, a beat after the shape starts moving.
    static var contentIn: Animation { .easeOut(duration: 0.24).delay(reduce ? 0 : 0.07) }
    /// Content leaving. Gone before the shape finishes closing.
    static var contentOut: Animation { .easeIn(duration: 0.10) }
    /// Hover and press feedback.
    static var micro: Animation { .easeOut(duration: 0.14) }
    /// The sliding selection pill and other snappy state changes.
    static var snap: Animation { reduce ? .easeOut(duration: 0.12) : .spring(response: 0.26, dampingFraction: 0.82) }
    /// List rows and chips arriving one after another.
    static func stagger(_ index: Int) -> Animation { .easeOut(duration: 0.22).delay(reduce ? 0 : 0.05 + Double(index) * 0.025) }
}

/// Fades and sharpens content in from just under the notch.
struct NotchContentTransition: ViewModifier {
    let visible: Bool
    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .blur(radius: visible || Motion.reduce ? 0 : 8)
            .scaleEffect(visible || Motion.reduce ? 1 : 0.96, anchor: .top)
    }
}

extension AnyTransition {
    /// For pieces that swap inside the open notch: blur and fade, with a small rise.
    static var notchSwap: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: SwapModifier(progress: 0, offset: 6), identity: SwapModifier(progress: 1, offset: 6)),
            removal: .modifier(active: SwapModifier(progress: 0, offset: -4), identity: SwapModifier(progress: 1, offset: -4))
        )
    }
}

private struct SwapModifier: ViewModifier {
    let progress: Double
    let offset: CGFloat
    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: Motion.reduce ? 0 : (1 - progress) * 6)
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
