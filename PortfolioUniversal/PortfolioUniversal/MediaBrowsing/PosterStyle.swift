import CoreGraphics
import PortfolioShared

/// How big a row's posters are drawn on each platform: a movie poster's height, from which every
/// shape's width follows, a ranking's and a collection's taller, as on the TV, and on Home sized by the
/// window (`specialSectionHeight(inWindowOfHeight:)`).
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
        case .inProgress: wideCardHeight
        case .ranked, .collection: height * Metrics.rankedScale
        }
    }

    /// Continue Watching's wide cards' height, in points.
    static var wideCardHeight: CGFloat {
        #if os(macOS)
        Metrics.macWideCardHeight
        #else
        Metrics.touchWideCardHeight
        #endif
    }

    /// How tall Home draws a special section's posters, a ranking's and a collection's, in a window
    /// `windowHeight` tall: half of it (the owner's ask: "let's make the posters 50% height instead of
    /// 60", after 65%, "instead of 40%"), but never shorter than an ordinary row's (mine).
    static func specialSectionHeight(inWindowOfHeight windowHeight: CGFloat) -> CGFloat {
        max((windowHeight * Metrics.specialSectionShare).rounded(), height)
    }

    /// Posters' sizes are mine, made bigger at the owner's asks ("lets make poster bigger on all
    /// platforms", from 240 and 195, then "let's make normal posters in the poster row a little bit
    /// taller", from 285 and 230, about 9%).
    struct Metrics {
        static let macHeight: CGFloat = 310
        static let touchHeight: CGFloat = 250
        /// Continue Watching's wide cards are a little shorter than posters, so they're as wide as
        /// they're tall at about 16:9: three quarters of the posters' height before they grew taller,
        /// which only posters did.
        static let macWideCardHeight: CGFloat = 285 * 0.75
        static let touchWideCardHeight: CGFloat = 230 * 0.75
        static let rankedScale: CGFloat = 1.5
        static let specialSectionShare: CGFloat = 0.5
    }
}
