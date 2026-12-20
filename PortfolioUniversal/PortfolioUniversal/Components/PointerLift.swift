import SwiftUI

extension View {
    /// Lifts the view under the pointer, as the system lifts a button on iPad, and grows it a little on a
    /// Mac, where views don't lift on their own: the pointer's version of the TV's focus.
    ///
    /// - Parameter followsMotion: whether it's lifted as on a Mac on an iPad too, rather than by the
    ///   system, for a view that moves under a pointer resting on it, as a row's posters do while one
    ///   widens or narrows back. The system's lift lost track of one that moved: in the owner's
    ///   recording of an iPad, the poster after one narrowing back slid under the pointer, then for a
    ///   third of a second showed over the poster before it, a gap where it belonged, until it jumped back.
    ///   Drawn here, the lift moves with the view (unchecked on an iPad with a pointer). It also stays as
    ///   an iPad's pointer fades out over the view (`PointerFade`), where the system's goes with its hover.
    func pointerLift<LiftShape: Shape>(
        in shape: LiftShape,
        scale: CGFloat = PointerLift<LiftShape>.Metrics.scale,
        followsMotion: Bool = false
    ) -> some View {
        modifier(PointerLift(shape: shape, scale: scale, followsMotion: followsMotion))
    }
}

struct PointerLift<LiftShape: Shape>: ViewModifier {
    let shape: LiftShape
    let scale: CGFloat
    var followsMotion = false

    @State private var isHovered = false
    /// When its hover last ended, which, as the pointer fades out over it, keeps it lifted until the
    /// pointer shows again.
    @State private var hoverEnded: ContinuousClock.Instant?

    func body(content: Content) -> some View {
        #if os(macOS)
        drawn(content)
        #else
        if followsMotion {
            drawn(content)
        } else {
            content
                .contentShape(.hoverEffect, shape)
                .hoverEffect(.lift)
        }
        #endif
    }

    /// Grown a little over a soft shadow while the pointer is on it, or has faded out over it (the owner's
    /// ask, of posters, which this draws: "keep them lifted too").
    private func drawn(_ content: Content) -> some View {
        let isLifted = isHovered || PointerFade.shared.faded(withHoverEndedAt: hoverEnded)
        return content
            .scaleEffect(isLifted ? scale : 1)
            .shadow(color: .black.opacity(isLifted ? Metrics.shadowOpacity : 0), radius: Metrics.shadowRadius, y: Metrics.shadowOffset)
            .animation(Metrics.lift, value: isLifted)
            .onHover { isOver in
                isHovered = isOver
                hoverEnded = isOver ? nil : .now
            }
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
