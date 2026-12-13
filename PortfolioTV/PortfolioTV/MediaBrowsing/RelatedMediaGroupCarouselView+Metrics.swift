import SwiftUI

extension RelatedMediaGroupCarouselView {
    struct Metrics {
        /// The cards moving between layers: posters, preview and full screen. A curve shaped like
        /// `.smooth(duration: 0.44)`, within 1.5% of it all the way, that stops at its end: a spring is
        /// still settling well after it looks done, and waiting for it to finish before the cards gave
        /// focus back left the screen still for a third of a second.
        static var layerChange: Animation { .timingCurve(0.2, 0.15, 0.25, 1, duration: 0.44) }
        /// The row sliding to another platter.
        static var platterSlide: Animation { .smooth }

        /// Cards drawn beyond the open one on each side, even if their posters are off screen.
        static let neighborsDrawn = 2

        /// How much a focused poster of `size` is enlarged, around its center (`View.posterLift(size:
        /// isEnabled:)`): by `liftBoost` times what tvOS's highlight hover effect enlarges it by, so the
        /// one focus is on stands out more (the owner's ask: "make selections stand out a bit more").
        /// A card growing out of a focused poster starts at this size, so nothing visibly shrinks or grows
        /// as it takes the poster's place.
        static func liftScale(for size: CGSize) -> CGFloat {
            1 + (systemLiftScale(for: size) - 1) * liftBoost
        }
        /// How much a poster's own scale enlarges it while focused, on top of tvOS's highlight, to make
        /// up `liftScale(for:)`.
        static func addedLiftScale(for size: CGSize) -> CGFloat {
            liftScale(for: size) / systemLiftScale(for: size)
        }
        /// How much tvOS enlarges a focused card of `size` (its highlight hover effect), around its
        /// center: its longer side by `liftShare` of it, but by no more than `maxLift`. Measured from 4K
        /// frames: a 250 by 375 poster lifts to 554 px wide against 500 at rest, a 480 by 270 card to
        /// 1040 against 960, a 667 by 375 wide poster to 1414 against 1334, and a 500 by 750 ranked
        /// poster to 1053 against 1000 (from 1094 with `liftBoost`'s share taken out), so it's the longer
        /// side that grows by 40 points, not the width.
        static func systemLiftScale(for size: CGSize) -> CGFloat {
            let side = max(size.width, size.height)
            guard side > 0 else { return 1 }
            return 1 + min(side * liftShare, maxLift) / side
        }
        static let liftShare: CGFloat = 0.108
        static let maxLift: CGFloat = 40
        /// How much more a focused poster grows than tvOS's highlight makes it: half again (mine, the
        /// caller's suggestion), so a poster's longer side grows by 60 points rather than 40: a 250 by 375
        /// poster to 290 by 435, where tvOS alone took it to 277 by 415.
        static let liftBoost: CGFloat = 1.5
        /// A focused poster growing past tvOS's highlight, and going back: as quickly as the highlight
        /// does each way, measured from 60 fps recordings of it, about 0.1 s as focus comes and 0.4 s,
        /// easing out, as it goes.
        static var liftGrowth: Animation { .smooth(duration: 0.14) }
        static var liftShrink: Animation { .easeOut(duration: 0.4) }

        /// Space above the platters; they run to the bottom edge.
        static let topInset: CGFloat = 60
        /// Platter width as a share of the carousel's width; the rest shows the neighbors.
        static let platterWidthShare: CGFloat = 0.88
        static let platterSpacing: CGFloat = 48
        /// How far off center a neighboring platter's artwork sits, toward its side.
        static let artworkParallax: CGFloat = 160
        /// How far open a closing row of wide cards is when their artwork fills them again, and shrinks
        /// with them the rest of the way.
        static let artworkSettling: CGFloat = 0.5
    }
}
