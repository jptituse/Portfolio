import SwiftUI

extension View {
    /// Lifts the view under the pointer, as the system lifts a button on iPad, and grows it a little on a
    /// Mac, where views don't lift on their own: the pointer's version of the TV's focus.
    func pointerLift<LiftShape: Shape>(in shape: LiftShape, scale: CGFloat = PointerLift<LiftShape>.Metrics.scale) -> some View {
        modifier(PointerLift(shape: shape, scale: scale))
    }
}

struct PointerLift<LiftShape: Shape>: ViewModifier {
    let shape: LiftShape
    let scale: CGFloat

    @State private var isHovered = false

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .scaleEffect(isHovered ? scale : 1)
            .shadow(color: .black.opacity(isHovered ? Metrics.shadowOpacity : 0), radius: Metrics.shadowRadius, y: Metrics.shadowOffset)
            .animation(Metrics.lift, value: isHovered)
            .onHover { isHovered = $0 }
        #else
        content
            .contentShape(.hoverEffect, shape)
            .hoverEffect(.lift)
        #endif
    }
}

extension PointerLift {
    struct Metrics {
        static var scale: CGFloat { 1.05 }
        static var shadowOpacity: Double { 0.35 }
        static var shadowRadius: CGFloat { 12 }
        static var shadowOffset: CGFloat { 6 }
        static var lift: Animation { Animation.smooth(duration: 0.2) }
    }
}
