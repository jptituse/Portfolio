import SwiftUI

/// How wide a poster widens under the pointer, in place in its shelf (`CardExpansionViewModel`), as the TV
/// widens a poster focus rests on: to its landscape art at 16:9, at the poster's height, never narrower
/// than it was. Its logo, details and actions are inside it.
enum ExpandedCardLayout {
    /// The widened card's size, for a poster of `size`.
    static func size(forPoster size: CGSize) -> CGSize {
        CGSize(width: max(size.height * Metrics.artAspectRatio, size.width), height: size.height)
    }

    /// The most the logo over the art takes up, for a widened card of `size`.
    static func logoSize(forArt size: CGSize) -> CGSize {
        CGSize(width: size.width * Metrics.logoWidthShare, height: size.height * Metrics.logoHeightShare)
    }

    struct Metrics {
        static let artAspectRatio: CGFloat = 16 / 9
        static let logoWidthShare: CGFloat = 0.45
        /// Less than a full-screen card's, for the details and actions under it inside the art.
        static let logoHeightShare: CGFloat = 0.24
    }
}
