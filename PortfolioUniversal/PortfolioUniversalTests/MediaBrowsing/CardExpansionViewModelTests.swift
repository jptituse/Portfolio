import CoreGraphics
import Foundation
import PortfolioShared
import PortfolioSharedUI
@testable import PortfolioUniversal
import SwiftUI
import Testing

/// Posters widening in place under the pointer.
@MainActor
struct CardExpansionViewModelTests {
    /// Trailers that find none, waiting long enough before looking that a test sees them about to play.
    let trailers = TrailerPreviews { _ in nil }

    func makeExpansion(expandDelay: Duration = .milliseconds(60), pointerFadeRest: Duration = CardExpansionViewModel.Metrics.pointerFadeRest) -> CardExpansionViewModel {
        let expansion = CardExpansionViewModel(expandDelay: expandDelay, prefetchDelay: .milliseconds(10), trailerDelay: .seconds(3600), pointerFadeRest: pointerFadeRest)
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

    @Test func aPageOpeningOverItTakesTheCardAwayAtOnce() async throws {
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

/// Scrolling goes by where the pointer is on the window, not by its hover.
@MainActor
struct CardExpansionScrollingTests {
    let base = CardExpansionViewModelTests()
    let page: AnyHashable = "page"

    @Test func aCardWidenedStaysWhileThePageScrollsUnderThePointerOnIt() async throws {
        let expansion = base.makeExpansion()
        let card = base.card()
        try await base.expand(card, in: expansion)
        expansion.pointerMoved(to: CGPoint(x: 100, y: 100))
        expansion.expandedCardMoved(card, to: CGRect(x: 50, y: 50, width: 400, height: 200))

        expansion.scrollPhaseChanged(of: page, to: .interacting)
        // The hover's word is left out meanwhile.
        expansion.pointerLeft(card)
        expansion.expandedCardMoved(card, to: CGRect(x: 50, y: 0, width: 400, height: 200))

        #expect(expansion.expanded?.isGrown == true)
        #expect(base.trailers.isPlaying(in: card))
    }

    @Test func itNarrowsBackOnceTheScrollHasStoppedWithItFromUnderThePointer() async throws {
        let expansion = base.makeExpansion()
        let card = base.card()
        try await base.expand(card, in: expansion)
        expansion.pointerMoved(to: CGPoint(x: 100, y: 100))
        expansion.expandedCardMoved(card, to: CGRect(x: 50, y: 50, width: 400, height: 200))

        expansion.scrollPhaseChanged(of: page, to: .interacting)
        expansion.expandedCardMoved(card, to: CGRect(x: 50, y: -150, width: 400, height: 200))
        expansion.scrollPhaseChanged(of: page, to: .decelerating)
        // Not while it scrolls, coasting included, as narrowing moves its row.
        #expect(expansion.expanded?.isGrown == true)

        expansion.scrollPhaseChanged(of: page, to: .idle)
        #expect(expansion.expanded?.isGrown != true)
        #expect(!base.trailers.isPlaying(in: card))
    }

    @Test func itsRowMovesOnlyOnceTheRowHasStoppedScrolling() async throws {
        let expansion = base.makeExpansion()
        let card = base.card()
        var moves: [Bool] = []
        expansion.registerShelf("row", cardAt: { _ in nil }, moves: { _, widens in moves.append(widens) })
        try await base.expand(card, in: expansion)
        expansion.pointerMoved(to: CGPoint(x: 100, y: 100))
        expansion.expandedCardMoved(card, to: CGRect(x: 50, y: 50, width: 400, height: 200))
        moves = []

        // Scrolled sideways by hand, from under the pointer, and coasting.
        expansion.scrollPhaseChanged(of: "row", to: .interacting)
        expansion.expandedCardMoved(card, to: CGRect(x: -400, y: 50, width: 400, height: 200))
        expansion.pointerMoved(to: CGPoint(x: 101, y: 100))
        expansion.scrollPhaseChanged(of: "row", to: .decelerating)
        expansion.expandedCardMoved(card, to: CGRect(x: -700, y: 50, width: 400, height: 200))
        #expect(moves.isEmpty)

        expansion.scrollPhaseChanged(of: "row", to: .idle)
        #expect(moves == [false])
    }

    @Test func nothingStartsWideningWhileThePageScrolls() async throws {
        let expansion = base.makeExpansion()
        let card = base.card()
        expansion.pointerEntered(card, playsTrailer: true)

        expansion.scrollPhaseChanged(of: page, to: .interacting)
        expansion.pointerEntered(base.card(1), playsTrailer: true)
        try await base.waitForExpansion()

        #expect(expansion.expanded == nil)
        #expect(!expansion.isActive)
    }

    @Test func oncePageStopsThePosterUnderThePointerWidens() async throws {
        let expansion = base.makeExpansion()
        let under = base.card(1)
        expansion.registerShelf("row") { point in
            point.y > 300 ? CardExpansionViewModel.PointedCard(card: under, playsTrailer: true) : nil
        }
        expansion.pointerMoved(to: CGPoint(x: 100, y: 400))

        expansion.scrollPhaseChanged(of: page, to: .interacting)
        expansion.scrollPhaseChanged(of: page, to: .decelerating)
        expansion.scrollPhaseChanged(of: page, to: .idle)
        try await base.waitForExpansion()

        #expect(expansion.expanded?.card === under)
    }

    @Test func itWaitsForEveryScrollToStop() async throws {
        let expansion = base.makeExpansion()
        let under = base.card(1)
        expansion.registerShelf("row") { _ in CardExpansionViewModel.PointedCard(card: under, playsTrailer: true) }
        expansion.pointerMoved(to: CGPoint(x: 100, y: 400))

        expansion.scrollPhaseChanged(of: page, to: .interacting)
        expansion.scrollPhaseChanged(of: "shelf", to: .decelerating)
        expansion.scrollPhaseChanged(of: page, to: .idle)
        try await base.waitForExpansion()
        #expect(expansion.expanded == nil)

        expansion.scrollPhaseChanged(of: "shelf", to: .idle)
        try await base.waitForExpansion()
        #expect(expansion.expanded?.card === under)
    }

    @Test func aScrollTheAppMakesIsntThePointers() async throws {
        let expansion = base.makeExpansion()
        let card = base.card()

        expansion.scrollPhaseChanged(of: "shelf", to: .animating)
        expansion.pointerEntered(card, playsTrailer: true)
        try await base.waitForExpansion()

        #expect(expansion.expanded?.card === card)
    }

    @Test func thePointerLeavingThePageWhileItScrollsNarrowsTheCardBackOnceItStops() async throws {
        let expansion = base.makeExpansion()
        let card = base.card()
        try await base.expand(card, in: expansion)
        expansion.pointerMoved(to: CGPoint(x: 100, y: 100))
        expansion.expandedCardMoved(card, to: CGRect(x: 50, y: 50, width: 400, height: 200))

        expansion.scrollPhaseChanged(of: page, to: .interacting)
        expansion.pointerMoved(to: nil)
        expansion.scrollPhaseChanged(of: page, to: .idle)

        #expect(expansion.expanded?.isGrown != true)
    }
}

/// The pointer fading out over a card widened, as an iPad's does once it has rested a few seconds, ends its
/// hover without it leaving.
@MainActor
struct CardExpansionPointerFadeTests {
    let base = CardExpansionViewModelTests()
    let frame = CGRect(x: 50, y: 50, width: 400, height: 200)

    /// A card widened under the pointer at (100, 100), the pointer then still for longer than it takes
    /// to read as fading.
    func widenedUnderStillPointer() async throws -> (CardExpansionViewModel, MediaCardViewModel) {
        let expansion = base.makeExpansion(pointerFadeRest: .milliseconds(100))
        let card = base.card()
        try await base.expand(card, in: expansion)
        expansion.pointerMoved(to: CGPoint(x: 100, y: 100))
        expansion.expandedCardMoved(card, to: frame)
        try await Task.sleep(for: .milliseconds(250))
        return (expansion, card)
    }

    /// Its hover ending as the pointer fades out, and the page's.
    func pointerFades(over card: MediaCardViewModel, in expansion: CardExpansionViewModel) {
        expansion.pointerLeft(card)
        expansion.pointerMoved(to: nil)
    }

    @Test func thePointerFadingOutOverItKeepsItWidenedAndPlaying() async throws {
        let (expansion, card) = try await widenedUnderStillPointer()

        pointerFades(over: card, in: expansion)

        #expect(expansion.expanded?.isGrown == true)
        #expect(expansion.expanded?.pointerFaded == true)
        #expect(base.trailers.isPlaying(in: card))
    }

    @Test func thePointerMovingOffItStillNarrowsItBack() async throws {
        let (expansion, card) = try await widenedUnderStillPointer()

        // Moved just now, to its edge, then off it.
        expansion.pointerMoved(to: CGPoint(x: 448, y: 100))
        expansion.pointerLeft(card)

        #expect(expansion.expanded?.isGrown != true)
        #expect(!base.trailers.isPlaying(in: card))
    }

    @Test func itsHoverEndingWithThePointerLastSeenOffItNarrowsItBack() async throws {
        let (expansion, card) = try await widenedUnderStillPointer()
        // The card moved from under the still pointer, as the window turning would move it.
        expansion.expandedCardMoved(card, to: CGRect(x: 500, y: 50, width: 400, height: 200))

        pointerFades(over: card, in: expansion)

        #expect(expansion.expanded?.isGrown != true)
    }

    @Test func thePointerShowingAgainOffItNarrowsItBack() async throws {
        let (expansion, card) = try await widenedUnderStillPointer()
        pointerFades(over: card, in: expansion)

        expansion.pointerMoved(to: CGPoint(x: 600, y: 100))

        #expect(expansion.expanded?.isGrown != true)
        #expect(expansion.expanded?.pointerFaded != true)
        #expect(!base.trailers.isPlaying(in: card))
    }

    @Test func thePointerShowingAgainOverItKeepsIt() async throws {
        let (expansion, card) = try await widenedUnderStillPointer()
        pointerFades(over: card, in: expansion)

        expansion.pointerMoved(to: CGPoint(x: 120, y: 110))
        expansion.pointerEntered(card, playsTrailer: true)

        #expect(expansion.expanded?.isGrown == true)
        #expect(expansion.expanded?.pointerFaded == false)
        #expect(base.trailers.isPlaying(in: card))

        // Its hover back, the pointer leaving it narrows it back as ever.
        expansion.pointerMoved(to: CGPoint(x: 448, y: 110))
        expansion.pointerLeft(card)
        #expect(expansion.expanded?.isGrown != true)
    }

    @Test func scrollingByTouchWithThePointerFadedNarrowsItBackOnceItStops() async throws {
        let (expansion, card) = try await widenedUnderStillPointer()
        pointerFades(over: card, in: expansion)

        expansion.scrollPhaseChanged(of: "page", to: .interacting)
        expansion.expandedCardMoved(card, to: CGRect(x: 50, y: 0, width: 400, height: 200))
        #expect(expansion.expanded?.isGrown == true)

        expansion.scrollPhaseChanged(of: "page", to: .idle)
        #expect(expansion.expanded?.isGrown != true)
    }

    /// A poster the pointer rests on at (100, 100), found there by its shelf, which widens after 400 ms,
    /// the pointer reading as faded after 100 ms still.
    func pendingUnderStillPointer() -> (CardExpansionViewModel, MediaCardViewModel) {
        let expansion = base.makeExpansion(expandDelay: .milliseconds(400), pointerFadeRest: .milliseconds(100))
        let card = base.card()
        expansion.registerShelf("row") { point in
            CGRect(x: 50, y: 50, width: 150, height: 225).contains(point) ? CardExpansionViewModel.PointedCard(card: card, playsTrailer: true) : nil
        }
        expansion.pointerMoved(to: CGPoint(x: 100, y: 100))
        expansion.pointerEntered(card, playsTrailer: true)
        return (expansion, card)
    }

    @Test func aPosterAboutToWidenStillWidensAsThePointerFadesOutOverIt() async throws {
        let (expansion, card) = pendingUnderStillPointer()
        try await Task.sleep(for: .milliseconds(200))

        pointerFades(over: card, in: expansion)
        try await Task.sleep(for: .milliseconds(400))

        #expect(expansion.expanded?.card === card)
        // Kept widened, as under a pointer that has faded, until the pointer shows again.
        #expect(expansion.expanded?.pointerFaded == true)
    }

    @Test func aPosterAboutToWidenDoesntOnceThePointerShowsAgainOffIt() async throws {
        let (expansion, card) = pendingUnderStillPointer()
        try await Task.sleep(for: .milliseconds(200))
        pointerFades(over: card, in: expansion)

        expansion.pointerMoved(to: CGPoint(x: 400, y: 100))
        try await Task.sleep(for: .milliseconds(400))

        #expect(expansion.expanded == nil)
        #expect(!expansion.isActive)
    }

    @Test func thePointerLeavingAPosterAboutToWidenStillStopsIt() async throws {
        let (expansion, card) = pendingUnderStillPointer()
        try await Task.sleep(for: .milliseconds(200))

        // Moved just now, off it.
        expansion.pointerMoved(to: CGPoint(x: 210, y: 100))
        expansion.pointerLeft(card)
        try await Task.sleep(for: .milliseconds(400))

        #expect(expansion.expanded == nil)
    }
}
