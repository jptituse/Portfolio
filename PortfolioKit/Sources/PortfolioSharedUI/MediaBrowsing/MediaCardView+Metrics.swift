import PortfolioSharedPlaybackEngine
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
        /// A row opening into platters crossfading its posters' landscape art over them, and back as it
        /// closes: on its own curve, easing in and out over the middle 70% of the motion's 0.44 s
        /// (`layerChange`), from 15% of the way to 85% (66 ms to 374), both ways (the owner's call, #90),
        /// so it's half done at 220 ms and changes at most 9% a frame. Timed by how far the row had opened
        /// instead, it took on the motion's curve, which is fastest early: even from 10% open to all the
        /// way, the fade was half done at 128 ms, and changed 12% a frame; from 80% open to 88%, it was a
        /// cut.
        static var landscapeCrossfade: Animation {
            .easeInOut(duration: landscapeCrossfadeDuration).delay(landscapeCrossfadeDelay)
        }
        static let landscapeCrossfadeDelay: TimeInterval = 0.066
        static let landscapeCrossfadeDuration: TimeInterval = 0.308
        /// How dark the picture gets midway through that crossfade: black over it at this opacity where
        /// the poster and its landscape art are half and half, and none at either end, so the crossfade
        /// goes through dark (the owner's ask; how dark, mine).
        public static let crossfadeDarkness = 0.5

        /// How much black covers a card's pictures with its landscape art `opacity` of the way over its
        /// poster in a row's crossfade: none at either end and `crossfadeDarkness` halfway, easing in and
        /// out with the crossfade itself.
        public static func crossfadeDarkening(at opacity: Double) -> Double {
            crossfadeDarkness * 4 * opacity * (1 - opacity)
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
        /// The most a special section's wide poster's logo takes up (a Top 10's or a collection's, 1333 by
        /// 750 once widened): two and a half times a row's, a logo 4 times as wide as it's tall about as
        /// big as the platter's details then show it (the owner's ask: "make the logos on expanded big
        /// posters on tvOS way bigger"; the amount mine). Within `detailsLogoSize`, which logos are
        /// fetched at, so it's the very image.
        public static let largePosterLogoSize = CGSize(width: 600, height: 225)
        /// Its room from the poster's edges: twice a row's, as its poster is twice as tall.
        public static let largePosterLogoPadding: CGFloat = 40
        /// The most a logo takes up on a card that shows its progress, which also has to fit.
        public static let compactLogoSize = CGSize(width: 180, height: 60)
        public static let progressSpacing: CGFloat = 10
        public static let progressScrimOpacity = 0.6
        /// The logo in the details of Home's banner, a platter or full screen, as much of the screen
        /// whatever its shape (`LogoFit`), but no wider than the details (`MediaDetailInfoView.Metrics.width`):
        /// one wider than about 4.4 times its height is as wide as the details, and covers less.
        public static let detailsLogoFit: LogoFit = {
            var fit = LogoFit.details(on: LogoFit.tvScreen)
            let width = MediaDetailInfoView.Metrics.width
            fit.widest = min(fit.widest, width * width / fit.area)
            return fit
        }()
        /// The most the logo takes up in the details, its largest: 620 by 241 (from a box of 520 by 160).
        /// Logos are fetched at this size and drawn smaller on wide posters.
        public static var detailsLogoSize: CGSize { detailsLogoFit.maxSize }
        public static let logoPadding: CGFloat = 20
        /// Where a trailer's subtitles go over a card at full screen, and over Home's banner: at the top,
        /// since its details, credits and buttons take its bottom, below the safe area (60 points on tvOS),
        /// smaller than a player's (5% of the picture's height, 54 points at 1080p), as the card shows more
        /// than the picture. Mine.
        public static let fullScreenTrailerSubtitles = SubtitlesPlacement(textSize: 38, topInset: 80, widthShare: 0.6)
        /// Where a trailer's subtitles go over a wide poster or a platter in a row: at the top, as its logo or
        /// details take its bottom, and smaller than at full screen (the owner's call), at about a caption's
        /// size. Mine.
        public static let rowTrailerSubtitles = SubtitlesPlacement(textSize: 26, topInset: 20, widthShare: 0.8)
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
