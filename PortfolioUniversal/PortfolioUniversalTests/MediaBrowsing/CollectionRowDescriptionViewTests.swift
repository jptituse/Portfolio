import CoreGraphics
@testable import PortfolioUniversal
import Testing

@MainActor
struct CollectionRowDescriptionViewTests {
    @Test func itsTextGrowsWithItsWidthWithinLimits() {
        #expect(CollectionRowDescriptionView.textScale(forWidth: 200) == 1)
        #expect(CollectionRowDescriptionView.textScale(forWidth: 540) == 1.125)
        #expect(CollectionRowDescriptionView.textScale(forWidth: 2000) == CollectionRowDescriptionView.Metrics.maximumTextScale)
    }

    @Test func itsTitleTakesItsWidthAndAShareOfItsRow() {
        let size = CollectionRowDescriptionView.logoSize(forWidth: 600, rowHeight: 500)

        #expect(size == CGSize(width: 600, height: 250))
    }

    @Test func aboveItsPostersItsTitleLeavesRoomAroundIt() {
        // An iPhone upright: 956 tall, its posters 478, leaving 478: 40% of it.
        #expect(CollectionRowDescriptionView.aboveTitleHeight(inRoom: 478) == 191)
        // Less, where that would leave less than 40 points above, between and below.
        #expect(CollectionRowDescriptionView.aboveTitleHeight(inRoom: 180) == 60)
        // Never less than a quarter of it.
        #expect(CollectionRowDescriptionView.aboveTitleHeight(inRoom: 140) == 35)
    }

    @Test func itsDescriptionGoesBesideThePostersOnlyWhereThereIsRoom() {
        // An iPad on its side, its posters half as tall as the window.
        #expect(placement(showing: 1194).isSideBySide(postersOfHeight: 417))
        // Upright, and a small window on a Mac with its sidebar hidden.
        #expect(!placement(showing: 834).isSideBySide(postersOfHeight: 597))
        #expect(!placement(showing: 800).isSideBySide(postersOfHeight: 450))
        // Too narrow whatever its posters.
        #expect(!placement(showing: 600).isSideBySide(postersOfHeight: 100))
    }

    private func placement(showing width: CGFloat) -> ShelfView.CollectionPlacement {
        ShelfView.CollectionPlacement(leadingInset: 0, width: width, shownWidth: width)
    }

    @Test func specialSectionsPostersAreHalfTheWindowsHeight() {
        #expect(PosterStyle.specialSectionHeight(inWindowOfHeight: 1000) == 500)
        #expect(PosterStyle.specialSectionHeight(inWindowOfHeight: 100) == PosterStyle.height)
    }

    @Test func postersWidenOnlyWhereTheRowShowsThemWidened() {
        // 500 tall widens to 889 wide, with the margins either side.
        let widened = 500 * 16 / 9 + 2 * ShelfView.Metrics.margin

        #expect(ShelfView.widens(postersOfHeight: 500, inRowShowing: widened.rounded(.up)))
        #expect(!ShelfView.widens(postersOfHeight: 500, inRowShowing: widened - 1))
    }
}
