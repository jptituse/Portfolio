import CoreGraphics
import PortfolioShared

/// How big a row's posters are drawn on each platform: a movie poster's height, from which every
/// shape's width follows, a ranking's twice as tall, as on the TV.
enum PosterStyle {
    /// A movie poster's height, in points.
    static var height: CGFloat {
        #if os(macOS)
        Metrics.macHeight
        #else
        Metrics.touchHeight
        #endif
    }

    /// The height a row of `style` draws its posters at.
    static func height(for style: RelatedMediaGroup.Style) -> CGFloat {
        switch style {
        case .posters: height
        case .inProgress: height * Metrics.inProgressShare
        case .ranked: height * Metrics.rankedScale
        }
    }

    /// Posters' sizes are mine, made bigger at the owner's ask ("lets make poster bigger on all
    /// platforms"), from 240 and 195.
    struct Metrics {
        static let macHeight: CGFloat = 285
        static let touchHeight: CGFloat = 230
        /// Continue Watching's wide cards are a little shorter than posters, so they're as wide as
        /// they're tall at about 16:9.
        static let inProgressShare: CGFloat = 0.75
        static let rankedScale: CGFloat = 1.5
    }
}
