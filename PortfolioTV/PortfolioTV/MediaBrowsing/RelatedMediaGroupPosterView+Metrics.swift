import PortfolioShared
import SwiftUI

extension RelatedMediaGroupPosterView {
    struct Metrics {
        /// A movie poster's size. Every poster is this tall, and as wide as its own shape makes it.
        static let posterSize = CGSize(width: 250, height: 375)
        /// A card in a row of items in progress: wide, as a poster becomes once it has widened, but
        /// smaller, so more of them fit.
        static let inProgressCardSize = CGSize(width: 480, height: 270)
        /// Wide enough to show a 16:9 thumbnail at the poster's height. A narrower poster widens to it;
        /// a wider one stays as it is.
        static var extendedPosterWidth: CGFloat { posterSize.height * 16 / 9 }
        /// Long enough for the row to be laid out with that room before a poster grows into it.
        static let makingRoomDelay: Duration = .milliseconds(50)
        static let posterSpacing: CGFloat = 40
        /// Between the row's title and its posters, on top of `verticalPadding`, which leaves room for
        /// a focused poster's lift: 30 points each way on a poster, or on a ranking's
        /// (`RelatedMediaGroupCarouselView.Metrics.liftScale(for:)`).
        static let titleSpacing: CGFloat = 4
        static let verticalPadding: CGFloat = 32
        /// A row's strip of posters, which the page scrolls to the screen's middle for a special section.
        static func postersID(_ row: RelatedMediaGroup.ID) -> String { "browsing.posters.\(row)" }

        /// A ranking's posters (today's Top 10s): twice as tall as a row's, and twice as far apart (the
        /// owner's ask: "about 2 times the amount of vertical space normal rows take", with
        /// "proportionately more spacing between titles").
        static let rankedScale: CGFloat = 2
        static var rankedPosterHeight: CGFloat { posterSize.height * rankedScale }
        static var rankedPosterSpacing: CGFloat { posterSpacing * rankedScale }

        // A collection's row (#107; the owner's ask: "tall rows with tall posters like top 10 but with a
        // backdrop that colors the section entirely and the posters offset from leading by a third of the
        // screen") has a ranking's posters, in a section as tall as the screen
        // (`RelatedMediaGroupViewModel.CollectionPlacement`).

        /// Under a collection's backdrop, and all it shows until the backdrop has loaded, or without one.
        static let collectionBandOpacity = 0.35
        /// Over a collection's backdrop, darkest behind its description (mine).
        static let collectionScrim: [Gradient.Stop] = [
            .init(color: .black.opacity(0.8), location: 0),
            .init(color: .black.opacity(0.55), location: 0.3),
            .init(color: .black.opacity(0.2), location: 0.6),
            .init(color: .black.opacity(0.1), location: 1),
        ]

        /// How many posters a row draws past the furthest one focus has reached, and from its start: more
        /// than fit on the screen beside it, so it never shows one that isn't drawn.
        static let postersDrawnAhead = 8
        /// How long focus stays on a poster before it widens.
        static let idleDelay: Duration = .seconds(5)
        /// How long focus stays on a poster before its trailer starts getting ready, to play once it widens:
        /// long enough that going along a row asks for none, as a trailer from YouTube costs the server a
        /// lookup there, and leaving a trailer from YouTube 2 s to get ready before the poster widens. The
        /// owner's call, after 1 s (mine).
        static let trailerPrepareDelay: Duration = .seconds(3)
        /// A poster widening or going back to its normal width.
        static var extend: Animation { .smooth(duration: 0.44) }
    }
}
