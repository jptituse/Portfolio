import CoreGraphics
import Testing

@testable import PortfolioTV

@MainActor
struct HomeBannerViewTests {
    /// As at 1080p: the artwork moves 244 points further than the page while the page scrolls 606, as far
    /// as Home scrolls to bring the first row's title a quarter of the way down the screen.
    let parallax = HomeBannerView.parallax(onScreenOfHeight: 1_080)

    @Test func theFirstRowGoesAQuarterOfTheWayDownTheScreen() {
        #expect(HomeBannerView.Metrics.firstRowTop(onScreenOfHeight: 1_080) == 270)
    }

    @Test func aRankingGoesASixthOfTheWayDownTheScreenAndTheArtworkStillClearsItsTitle() {
        let titleTop = HomeBannerView.Metrics.firstRowTop(onScreenOfHeight: 1_080, isRanked: true)
        #expect(titleTop == 180)
        // Home scrolls 90 points further to bring it there, and the artwork moves as far beyond the page.
        let ranked = HomeBannerView.parallax(onScreenOfHeight: 1_080, firstRowTop: titleTop)
        #expect(ranked.distance == 696)
        let artworkEnd = 1_080 - ranked.distance - ranked.offset(forScroll: ranked.distance)
        #expect(titleTop - artworkEnd == HomeBannerView.Metrics.artworkClearance)
    }

    @Test func theArtworkMovesFarEnoughToClearTheFirstRowsTitle() {
        // The title overlaps the banner by 204 points, and the artwork ends 40 above it.
        #expect(parallax.travel == 244)
        #expect(parallax.distance == 606)
    }

    @Test func theArtworkEndsItsClearanceAboveTheFirstRowsTitleOnceFocusIsInTheRow() {
        let artworkEnd = 1_080 - parallax.distance - parallax.offset(forScroll: parallax.distance)
        let titleTop = HomeBannerView.Metrics.firstRowTop(onScreenOfHeight: 1_080)
        #expect(titleTop - artworkEnd == HomeBannerView.Metrics.artworkClearance)
        #expect(HomeBannerView.Metrics.artworkClearance == 40)
    }

    @Test func theArtworkStaysWithThePageAtTheTop() {
        #expect(parallax.offset(forScroll: 0) == 0)
        // Pulled down past the top, it doesn't move the other way.
        #expect(parallax.offset(forScroll: -40) == 0)
    }

    @Test func theArtworkHasMovedPastTheFirstRowsTitleOnceFocusIsInTheRow() {
        #expect(parallax.offset(forScroll: 606) == 244)
    }

    @Test func theArtworkMovesWithThePageOnceItsPastTheFirstRow() {
        #expect(parallax.offset(forScroll: 831) == 244)
        #expect(parallax.offset(forScroll: 1_351) == 244)
    }

    @Test func theArtworkMovesAheadOfThePageAllTheWayThere() {
        let offsets = stride(from: 0.0, through: 606, by: 1).map { parallax.offset(forScroll: $0) }
        #expect(zip(offsets, offsets.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(parallax.offset(forScroll: 303) == 122)
    }

    @Test func theArtworkStartsAndEndsMovingAtThePagesPace() {
        // Little further than the page a point from either end, so it never jumps ahead or stops short.
        #expect(parallax.offset(forScroll: 1) < 0.01)
        #expect(244 - parallax.offset(forScroll: 605) < 0.01)
    }

    @Test func thePageIndicatorStaysItsClearanceAboveTheArtworksEndAllTheWay() {
        // It starts 218 points above the artwork's end, which moves 244 further than the page.
        for scroll in stride(from: 0.0, through: 900, by: 4) {
            let room = 218 - parallax.offset(forScroll: scroll) + parallax.offset(forScroll: scroll, keepingAbove: 218, by: 32)
            #expect(room >= 32 - 0.001)
        }
        #expect(parallax.offset(forScroll: 606, keepingAbove: 218, by: 32) == 58)
    }

    @Test func thePageIndicatorMovesInStepWithTheArtwork() {
        #expect(parallax.offset(forScroll: 0, keepingAbove: 218, by: 32) == 0)
        #expect(parallax.offset(forScroll: 303, keepingAbove: 218, by: 32) == 29)
    }

    @Test func thePageIndicatorEndsBelowTheDetailsLeftAtTheTop() {
        // Its bottom ends 198 points down the screen, well below the details' last 98.
        let indicatorBottom = 1_080 - HomeBannerView.Metrics.indicatorBottomInset - 606
            - parallax.offset(forScroll: 606, keepingAbove: HomeBannerView.Metrics.indicatorBottomInset, by: HomeBannerView.Metrics.indicatorClearance)
        #expect(indicatorBottom == 198)
        #expect(indicatorBottom > HomeBannerView.Metrics.detailsShowing)
    }

    @Test func somethingFarEnoughAboveTheArtworksEndDoesntMove() {
        #expect(parallax.offset(forScroll: 606, keepingAbove: 400, by: 32) == 0)
    }

    @Test func theDetailsEndWithTheirLastLinesLeftAtTheTopOfTheScreen() {
        // They end 682 points down the screen at the top; the page goes up 606, so going 22 points less
        // than it leaves their last 98.
        let detailsEnd: CGFloat = 1_080 - HomeBannerView.Metrics.buttonsBottomInset - 110
        let travel = detailsEnd - parallax.distance - HomeBannerView.Metrics.detailsShowing
        #expect(travel == -22)
        #expect(detailsEnd - 606 - parallax.offset(forScroll: 606, travelling: travel) == 98)
        #expect(parallax.offset(forScroll: 0, travelling: travel) == 0)
    }

    @Test func theDetailsNeverEndUpBelowTheArtworksEnd() {
        let travel = 682 - parallax.distance - HomeBannerView.Metrics.detailsShowing
        for scroll in stride(from: 0.0, through: 900, by: 4) {
            let detailsEnd = 682 - scroll - parallax.offset(forScroll: scroll, travelling: travel)
            let artworkEnd = 1_080 - scroll - parallax.offset(forScroll: scroll)
            #expect(detailsEnd < artworkEnd)
        }
    }

    @Test func theButtonsFadeOutOfTheWayButNoFurtherThanFocusCanStay() {
        #expect(parallax.opacity(forScroll: 0, fadedBy: 0.5, atLeast: 0.02) == 1)
        #expect(parallax.opacity(forScroll: 151.5, fadedBy: 0.5, atLeast: 0.02) == 0.5)
        #expect(parallax.opacity(forScroll: 303, fadedBy: 0.5, atLeast: 0.02) == 0.02)
        #expect(parallax.opacity(forScroll: 606, fadedBy: 0.5, atLeast: 0.02) == 0.02)
    }
}
