import CoreGraphics
@testable import PortfolioUniversal
import Testing

@MainActor
struct PosterGridLayoutTests {
    @Test func fillsTheWidthWithAsManyColumnsAsFit() {
        let layout = PosterGridLayout(width: 353, aspectRatio: 2 / 3, minimumPosterWidth: 105, spacing: 12)

        #expect(layout.columnCount == 3)
        #expect(layout.cellSize.width == 109)
        #expect(layout.cellSize.height == 164)
        #expect(CGFloat(layout.columnCount) * layout.cellSize.width + CGFloat(layout.columnCount - 1) * layout.spacing <= 353)
    }

    @Test func addsColumnsAsTheWindowWidens() {
        let narrow = PosterGridLayout(width: 800, aspectRatio: 2 / 3, minimumPosterWidth: 160, spacing: 20)
        let wide = PosterGridLayout(width: 1700, aspectRatio: 2 / 3, minimumPosterWidth: 160, spacing: 20)

        #expect(narrow.columnCount == 4)
        #expect(wide.columnCount == 9)
        #expect(narrow.cellSize.width >= 160)
        #expect(wide.cellSize.width >= 160)
    }

    @Test func keepsOneColumnNarrowerThanItsLeastWidth() {
        let layout = PosterGridLayout(width: 80, aspectRatio: 2 / 3, minimumPosterWidth: 105, spacing: 12)

        #expect(layout.columnCount == 1)
        #expect(layout.cellSize.width == 80)
    }

    @Test func laysNothingOutUntilItsWidthIsKnown() {
        let layout = PosterGridLayout(width: 0, aspectRatio: 2 / 3, minimumPosterWidth: 105, spacing: 12)

        #expect(!layout.isMeasured)
        #expect(layout.columnCount == 1)
    }

    @Test func givesStillsWiderColumnsAsTallAsALittleUnderAPoster() {
        let minimum = PosterGridLayout.minimumWidth(aspectRatio: 16 / 9, posterWidth: 120)

        #expect(minimum > 120)
        #expect(minimum / (16 / 9) < 120 * 3 / 2)
    }

    @Test func drawsAWideStillAmongPostersAsWideAsItsCell() {
        let cell = CGSize(width: 120, height: 180)

        #expect(PosterGridLayout.posterHeight(aspectRatio: 16 / 9, fitting: cell) == 67)
        #expect(PosterGridLayout.posterHeight(aspectRatio: 2 / 3, fitting: cell) == 180)
        #expect(PosterGridLayout.posterHeight(aspectRatio: 0.5, fitting: cell) == 180)
    }
}
