import CoreGraphics
import Foundation
import PortfolioShared
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

/// Posters widening in place under the pointer.
@MainActor
struct CardExpansionViewModelTests {
    /// Trailers that find none, waiting long enough before looking that a test sees them about to play.
    let trailers = TrailerPreviews { _ in nil }

    func makeExpansion() -> CardExpansionViewModel {
        let expansion = CardExpansionViewModel(expandDelay: .milliseconds(60), prefetchDelay: .milliseconds(10), trailerDelay: .seconds(3600))
        expansion.trailers = trailers
        return expansion
    }

    func card(_ index: Int = 0) -> MediaCardViewModel {
        MediaCardViewModel(item: MediaItem.samples[index])
    }

    /// Waits for the expansion to expand, or the time it would take.
    func waitForExpansion() async throws {
        try await Task.sleep(for: .milliseconds(200))
    }

    /// Expands `card` and lets it grow.
    func expand(_ card: MediaCardViewModel, in expansion: CardExpansionViewModel, playsTrailer: Bool = true) async throws {
        expansion.pointerEntered(card, playsTrailer: playsTrailer)
        try await waitForExpansion()
        expansion.cardAppeared()
        expansion.cardSettled()
    }

    @Test func aPosterExpandsOnlyOnceThePointerHasRestedOnIt() async throws {
        let expansion = makeExpansion()
        let card = card()

        expansion.pointerEntered(card, playsTrailer: true)
        #expect(expansion.expanded == nil)
        try await waitForExpansion()

        #expect(expansion.expanded?.card === card)
        #expect(expansion.expansion(of: card) != nil)
        #expect(card.isWarm)
    }

    @Test func passingOverAPosterExpandsNothing() async throws {
        let expansion = makeExpansion()
        let card = card()

        expansion.pointerEntered(card, playsTrailer: true)
        expansion.pointerLeft(card)
        try await waitForExpansion()

        #expect(expansion.expanded == nil)
        #expect(!expansion.isActive)
    }

    @Test func onlyThePosterThePointerRestsOnLastExpands() async throws {
        let expansion = makeExpansion()
        let first = card(0)
        let second = card(1)

        expansion.pointerEntered(first, playsTrailer: true)
        expansion.pointerEntered(second, playsTrailer: true)
        try await waitForExpansion()

        #expect(expansion.expanded?.card === second)
    }

    @Test func anotherPosterExpandingTakesTheFirstCardAway() async throws {
        let expansion = makeExpansion()
        let first = card(0)
        let second = card(1)
        try await expand(first, in: expansion)

        expansion.pointerEntered(second, playsTrailer: true)
        try await waitForExpansion()

        #expect(expansion.expanded?.card === second)
        #expect(!trailers.isPlaying(in: first))
        #expect(!first.isWarm)
    }

    @Test func itsTrailerPlaysOnceTheCardHasGrown() async throws {
        let expansion = makeExpansion()
        let card = card()
        expansion.pointerEntered(card, playsTrailer: true)
        try await waitForExpansion()
        #expect(!trailers.isPlaying(in: card))

        expansion.cardAppeared()
        expansion.cardSettled()

        #expect(expansion.expanded?.isGrown == true)
        #expect(trailers.isPlaying(in: card))
    }

    @Test func aCardThatPlaysNoTrailersPlaysNone() async throws {
        let expansion = makeExpansion()
        let card = card()

        try await expand(card, in: expansion, playsTrailer: false)

        #expect(expansion.expanded?.isGrown == true)
        #expect(!trailers.isPlaying(in: card))
    }

    @Test func thePointerLeavingTheCardNarrowsItBackAndStopsItsTrailerAtOnce() async throws {
        let expansion = makeExpansion()
        let card = card()
        try await expand(card, in: expansion)
        #expect(trailers.isPlaying(in: card))

        expansion.pointerLeft(card)

        // Narrowing back, or gone once it has.
        #expect(expansion.expanded?.isGrown != true)
        #expect(!trailers.isPlaying(in: card))
        #expect(!card.isWarm)
    }

    @Test func thePageScrollingTakesTheCardAwayAtOnce() async throws {
        let expansion = makeExpansion()
        let card = card()
        try await expand(card, in: expansion)

        expansion.collapseAtOnce()

        #expect(expansion.expanded == nil)
        #expect(!trailers.isPlaying(in: card))
    }

    @Test func whileRequestsChoicesAreOpenThePointerWidensNothing() async throws {
        let expansion = makeExpansion()
        let card = card()
        expansion.isPaused = true

        expansion.pointerEntered(card, playsTrailer: true)
        try await waitForExpansion()

        #expect(expansion.expanded == nil)
    }

    @Test func homeHoldsItsRowsWhileACardIsExpanded() async throws {
        let expansion = makeExpansion()
        let card = card()
        #expect(!expansion.holdsRows)

        try await expand(card, in: expansion)
        #expect(expansion.holdsRows)

        expansion.collapseAtOnce()
        #expect(!expansion.holdsRows)
    }

    @Test func collapsingAtOnceForgetsAPosterAboutToExpand() async throws {
        let expansion = makeExpansion()
        let card = card()

        expansion.pointerEntered(card, playsTrailer: true)
        expansion.collapseAtOnce()
        try await waitForExpansion()

        #expect(expansion.expanded == nil)
    }
}
