import CoreGraphics
import PortfolioShared
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

/// Going through Home's banner's items.
@MainActor
struct HomeFeatureViewModelTests {
    let cards = MediaItem.samples.prefix(3).map { MediaCardViewModel(item: $0) }

    @Test func showsTheFirstItem() {
        let feature = HomeFeatureViewModel()

        feature.setCards(cards)

        #expect(feature.current === cards[0])
        // The items beside it wait either side, going round.
        #expect(feature.layers.map(\.page) == [-1, 0, 1])
        #expect(feature.layers.map(\.id) == [cards[2], cards[0], cards[1]].map(ObjectIdentifier.init))
    }

    // Outside a view, an animation's completion runs at once, so a move ends as it starts here.

    @Test func staysOnTheItemShowingAsItsItemsLoadAgain() {
        let feature = HomeFeatureViewModel()
        feature.setCards(cards)
        feature.show(at: 2)

        feature.setCards([cards[1], cards[2]])

        #expect(feature.current === cards[2])
        #expect(feature.index == 1)
    }

    @Test func startsOverFromTheFirstWhenTheItemShowingHasGone() {
        let feature = HomeFeatureViewModel()
        feature.setCards(cards)
        feature.show(at: 2)

        feature.setCards([cards[1], cards[0]])

        #expect(feature.current === cards[1])
    }

    @Test func movesOnToTheNextItem() {
        let feature = HomeFeatureViewModel()
        feature.setCards(cards)

        feature.showNext()

        #expect(feature.current === cards[1])
        #expect(!feature.isMoving)
        #expect(feature.travel == 0)
        #expect(feature.shownIndex == 1)
        #expect(feature.layers.map(\.id) == [cards[0], cards[1], cards[2]].map(ObjectIdentifier.init))
    }

    @Test func goesRoundFromTheFirstToTheLast() {
        let feature = HomeFeatureViewModel()
        feature.setCards(cards)

        feature.showPrevious()

        #expect(feature.current === cards[2])
    }

    @Test func movesFurtherAwayFromThePageItsOn() async throws {
        let feature = HomeFeatureViewModel()
        feature.pageWidth = 400
        feature.setCards(MediaItem.samples.prefix(5).map { MediaCardViewModel(item: $0) })
        let target = feature.cards[3]

        feature.show(at: 3)

        // It waits a page after the one showing, then slides in.
        #expect(feature.layers.last?.card === target)
        #expect(feature.shownIndex == 3)
        try await Task.sleep(for: .milliseconds(100))
        #expect(feature.current === target)
        #expect(feature.travel == 0)
    }

    // MARK: Dragging

    @Test func followsADragNoFurtherThanAPage() {
        let feature = HomeFeatureViewModel()
        feature.pageWidth = 400
        feature.setCards(cards)

        feature.dragged(to: 10)
        feature.dragged(to: 150)

        // From where it first moved.
        #expect(feature.travel == 140)
        #expect(feature.isMoving)
        #expect(feature.shownIndex == 0)
        feature.dragged(to: 300)
        #expect(feature.shownIndex == 1)
        feature.dragged(to: 900)
        #expect(feature.travel == 400)
    }

    @Test func aDragPastHalfwayMovesOn() {
        let feature = HomeFeatureViewModel()
        feature.pageWidth = 400
        feature.setCards(cards)

        feature.dragged(to: 0)
        feature.dragged(to: 250)
        feature.dragEnded(velocity: 0)

        #expect(feature.current === cards[1])
        #expect(feature.travel == 0)
        #expect(!feature.isMoving)
    }

    @Test func aShortSlowDragGoesBack() {
        let feature = HomeFeatureViewModel()
        feature.pageWidth = 400
        feature.setCards(cards)

        feature.dragged(to: 0)
        feature.dragged(to: 100)
        feature.dragEnded(velocity: 100)

        #expect(feature.current === cards[0])
        #expect(feature.travel == 0)
    }

    @Test func aFlickMovesOnHoweverShort() {
        let feature = HomeFeatureViewModel()
        feature.pageWidth = 400
        feature.setCards(cards)

        feature.dragged(to: 0)
        feature.dragged(to: -40)
        feature.dragEnded(velocity: -800)

        // Toward the trailing side, the one before.
        #expect(feature.current === cards[2])
    }

    @Test func aFlickBackAgainstTheDragGoesBack() {
        let feature = HomeFeatureViewModel()
        feature.pageWidth = 400
        feature.setCards(cards)

        feature.dragged(to: 0)
        feature.dragged(to: 260)
        feature.dragEnded(velocity: -900)

        #expect(feature.current === cards[0])
    }

    @Test func withTwoItemsTheOtherWaitsWhereTheDragPullsItFrom() {
        let feature = HomeFeatureViewModel()
        feature.pageWidth = 400
        feature.setCards(Array(cards.prefix(2)))
        #expect(feature.layers.map(\.page) == [0, 1])

        feature.dragged(to: 0)
        feature.dragged(to: -50)

        #expect(feature.layers.map(\.page) == [-1, 0])
        #expect(feature.layers.first?.card === cards[1])
        feature.dragEnded(velocity: -600)
        #expect(feature.current === cards[1])
        #expect(feature.layers.map(\.page) == [0, 1])
    }

    @Test func aDragStopsTheCountdownAndItStartsAgainOnceSettled() {
        let feature = HomeFeatureViewModel(interval: .seconds(60))
        feature.pageWidth = 400
        feature.setCards(cards)
        feature.setAdvances(true)
        #expect(feature.isCountingDown)

        feature.dragged(to: 0)
        feature.dragged(to: 20)

        #expect(!feature.isCountingDown)
        feature.dragEnded(velocity: 0)
        #expect(feature.isCountingDown)
    }

    @Test func goesRoundFromTheLastToTheFirst() {
        let feature = HomeFeatureViewModel()
        feature.setCards(cards)
        feature.show(at: 2)

        feature.showNext()

        #expect(feature.current === cards[0])
    }

    @Test func movesOnByItselfOnlyWhileItMay() async throws {
        let feature = HomeFeatureViewModel(interval: .milliseconds(50))
        feature.setCards(cards)
        try await Task.sleep(for: .milliseconds(150))
        #expect(!feature.isMoving)

        feature.setAdvances(true)

        #expect(feature.isCountingDown)
        try await Task.sleep(for: .milliseconds(300))
        #expect(feature.index > 0)
    }

    @Test func eachItemShowsForTheSameTimeWithOrWithoutItsTrailer() {
        #expect(HomeFeatureViewModel.Metrics.interval == .seconds(30))
        let feature = HomeFeatureViewModel()
        feature.setCards(cards)
        feature.setAdvances(true)

        // The page indicator's bar fills over the whole of it, from empty.
        #expect(feature.isCountingDown)
        #expect(feature.countdown.progress == 0)
        #expect(feature.countdown.left == .seconds(30))
    }

    @Test func doesntCountDownOnTheLastItem() {
        let feature = HomeFeatureViewModel()
        feature.setCards([cards[0]])

        feature.setAdvances(true)

        #expect(!feature.isCountingDown)
        feature.showNext()
        #expect(feature.current === cards[0])
    }

    @Test func stopsCountingDownAtTheLast() async throws {
        let feature = HomeFeatureViewModel(interval: .milliseconds(30))
        feature.setCards(cards)
        feature.setAdvances(true)

        try await Task.sleep(for: .milliseconds(400))

        #expect(feature.current === cards[2])
        #expect(!feature.isCountingDown)
    }
}
