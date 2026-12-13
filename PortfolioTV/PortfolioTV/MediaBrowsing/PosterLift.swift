import PortfolioSharedUI
import SwiftUI

/// How a poster lifts while focused: tvOS's highlight hover effect, with its tilt, shadow and shine, and
/// a scale of the poster's own around it, so that in all it grows `liftBoost` times as much as the
/// highlight alone (`RelatedMediaGroupCarouselView.Metrics.liftScale(for:)`), and the poster focus
/// is on stands out more. The scale is around the highlight, not inside it, so it enlarges the shadow
/// and shine with the poster, and the highlight still measures the poster at its own size.
struct PosterLift: ViewModifier {
    /// The poster's size at rest, whose longer side the highlight's growth follows.
    let size: CGSize
    /// Whether it lifts with focus. Turned off rather than taken away, so nothing is built anew.
    let isEnabled: Bool

    @Environment(\.isFocused) private var isFocused

    private typealias Metrics = RelatedMediaGroupCarouselView.Metrics

    func body(content: Content) -> some View {
        let isLifted = isEnabled && isFocused
        let added = Metrics.addedLiftScale(for: size)
        content
            .contentShape(.hoverEffect, .rect(cornerRadius: MediaCardView.Metrics.posterCornerRadius))
            .hoverEffect(.highlight, isEnabled: isEnabled)
            // Two scales: what the lift is for the poster's size, which changes as a poster widens, in
            // whatever animation widens it; and that taken back off while it isn't lifted, on the
            // highlight's own timing as focus comes and goes, scoped to that scale so nothing else that
            // changes as focus moves takes its curve. One scale on the highlight's timing shrank a
            // widening poster's lift in its first 0.14 s while the poster had barely started to widen,
            // so the poster's edge, held in view by the row scrolling as it widened, went back, then
            // jumped on as the lift stopped shrinking.
            .scaleEffect(added)
            .animation(isLifted ? Metrics.liftGrowth : Metrics.liftShrink) { content in
                content.scaleEffect(isLifted ? 1 : 1 / added)
            }
    }
}

extension View {
    /// Lifts a poster of `size` while it has focus, as tvOS's highlight does, but more
    /// (`PosterLift`). Inside the poster's button, around its card: what reads the poster's frame after
    /// it reads it at rest, as a card growing out of the poster wants it.
    func posterLift(size: CGSize, isEnabled: Bool = true) -> some View {
        modifier(PosterLift(size: size, isEnabled: isEnabled))
    }
}
