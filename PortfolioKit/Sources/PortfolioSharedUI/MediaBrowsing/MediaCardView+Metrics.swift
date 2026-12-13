import SwiftUI

extension MediaCardView {
    public struct Metrics {
        /// A label leaving as its card starts to move. Cards reach their top speed about 70 ms into a
        /// move, so it's gone by then.
        public static var labelFadeOut: Animation { .easeOut(duration: 0.064) }
        /// A label arriving once its card has stopped moving.
        public static var labelFadeIn: Animation { .easeInOut(duration: 0.25) }
        /// Landscape art covering the poster over the first two thirds of a card's 0.44 s widening or
        /// growth, starting slowly. Over its first 0.2 s, on an ease out, it was at 38% by 50 ms: a few
        /// frames dropped as the motion started, as an Apple TV drops them while focus moves, and the
        /// picture seemed to jump. This is at 6% by then and at half by 0.15 s, when the card is nearly two
        /// thirds of the way, and at its steepest a third gentler, so the poster, zooming in as its card
        /// widens, shows a little longer.
        static var landscapeFadeIn: Animation { .easeInOut(duration: 0.3) }
        /// Landscape art uncovering the poster as a card narrows or shrinks back to one, the same way,
        /// so the poster comes back while the card shrinks, without a jump as the motion starts.
        static var landscapeFadeOut: Animation { .easeInOut(duration: 0.3) }
        /// Where a row opening into platters crossfades its posters' landscape art over them, and back,
        /// as how far the row has opened: late, from 80% open to 88% (the owner's call), as the platters
        /// settle, and closing, early, just as they start to shrink. On the motion's curve that's 210 to
        /// 254 ms into 0.44 s opening, and 39 to 56 ms closing.
        public static let landscapeCrossfade: ClosedRange<CGFloat> = 0.8...0.88

        /// How much a poster's landscape art covers it with its row `progress` of the way open, easing in
        /// and out across `landscapeCrossfade` (a smoothstep), so it has no hard edges either way.
        public static func landscapeOpacity(opened progress: CGFloat) -> Double {
            let span = landscapeCrossfade.upperBound - landscapeCrossfade.lowerBound
            let t = min(1, max(0, (progress - landscapeCrossfade.lowerBound) / span))
            return Double(t * t * (3 - 2 * t))
        }

        public static let posterCornerRadius: CGFloat = 16

        /// A ranked poster's place in its ranking: its numerals' size, as a share of the poster's height
        /// (120 points on a 750-point poster), and how far in they sit from its leading edge, as a share
        /// of its height too, so a poster that has widened draws them just as it did (22.5 points).
        static let rankHeightShare: CGFloat = 0.16
        static let rankInsetShare: CGFloat = 0.03
        /// The dark corner behind them, from the poster's top-leading corner, reaching this share of its
        /// height (350 points, 70% of a 500 by 750 poster's width), whether or not it has widened.
        static let rankCornerOpacity = 0.6
        static let rankCornerReach: CGFloat = 0.467
        static let rankShadowOpacity = 0.45
        static let rankShadowRadius: CGFloat = 10
        static let platterCornerRadius: CGFloat = 24

        static let scrimOpacity = 0.85
        static let dimmedOpacity = 0.35
        /// Enough to hide what happens in an episode's still, leaving its colors.
        public static let spoilerBlur: CGFloat = 40
        static let titleLineLimit = 2
        /// The most a wide poster's logo takes up, at its bottom-leading corner.
        public static let logoSize = CGSize(width: 240, height: 90)
        /// The most a logo takes up on a card that shows its progress, which also has to fit.
        static let compactLogoSize = CGSize(width: 180, height: 60)
        static let progressSpacing: CGFloat = 10
        static let progressScrimOpacity = 0.6
        /// The most the logo takes up in the details of a platter or full screen, its largest. Logos are
        /// fetched at this size and drawn smaller on wide posters.
        public static let detailsLogoSize = CGSize(width: 520, height: 160)
        static let logoPadding: CGFloat = 20
        static let logoShadowOpacity = 0.5
        static let logoShadowRadius: CGFloat = 6

        public static let fullScreenDetailsLeadingPadding: CGFloat = 96
        public static let platterDetailsLeadingPadding: CGFloat = 64
        /// Space between the bottom of the screen and the actions under a card's details.
        public static let detailsBottomMargin: CGFloat = 96
        /// Space a platter or full-screen card leaves below its details for the actions drawn above it.
        public static let actionsReservedHeight: CGFloat = 110


        static func cornerRadii(for form: MediaCardForm) -> RectangleCornerRadii {
            switch form {
            case .poster:
                RectangleCornerRadii(
                    topLeading: posterCornerRadius,
                    bottomLeading: posterCornerRadius,
                    bottomTrailing: posterCornerRadius,
                    topTrailing: posterCornerRadius
                )
            // Platters run off the bottom of the screen, so only their top corners show.
            case .platter:
                RectangleCornerRadii(topLeading: platterCornerRadius, topTrailing: platterCornerRadius)
            case .fullScreen:
                RectangleCornerRadii()
            }
        }

        static func detailsLeadingPadding(for form: MediaCardForm) -> CGFloat {
            form == .fullScreen ? fullScreenDetailsLeadingPadding : platterDetailsLeadingPadding
        }

        /// The details sit above the actions, on a platter as at full screen, so neither moves up or down
        /// as a platter grows to full screen.
        static var detailsBottomPadding: CGFloat { detailsBottomMargin + actionsReservedHeight }
    }
}
