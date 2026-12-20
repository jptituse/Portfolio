import CoreGraphics
@testable import PortfolioUniversal
import Testing

/// Where a row moves as a poster widens under the pointer: its middle under the pointer, as far as all of
/// it shows.
@MainActor
struct ShelfViewWideningTests {
    let margin = ShelfView.Metrics.margin
    let clearance = ShelfView.Metrics.pointerClearance
    /// A 230-point poster, 153 wide, widened to 16:9.
    let width: CGFloat = 409
    let shown = CGRect(x: 0, y: 0, width: 1000, height: 300)

    private func offset(leading: CGFloat, pointer: CGFloat?, shown: CGRect? = nil, end: CGFloat = 5000) -> CGFloat? {
        ShelfView.widenedOffset(cardLeading: leading, width: width, pointerX: pointer, shown: shown ?? self.shown, end: end)
    }

    @Test func itsMiddleEndsUnderThePointer() throws {
        let pointer = margin + 300 + 76

        let offset = try #require(offset(leading: 300, pointer: pointer))

        #expect(abs(margin + 300 + width / 2 - offset - pointer) < 0.001)
    }

    @Test func atTheRowsStartItWidensTowardItsEnd() {
        #expect(offset(leading: 0, pointer: margin + 76) == nil)
    }

    @Test func nearTheRowsEdgeItWidensAwayFromIt() throws {
        let offset = try #require(offset(leading: 800, pointer: 900))

        // All of it shows, with the margin beside it.
        #expect(offset == 800 + width + 2 * margin - shown.width)
    }

    @Test func withoutAPointerItMovesOnlyAsFarAsShowsAllOfIt() {
        #expect(offset(leading: 800, pointer: nil) == 800 + width + 2 * margin - shown.width)
        #expect(offset(leading: 300, pointer: nil) == nil)
    }

    @Test func thePointerStaysOnItEvenWhereSomeOfItStaysPastTheEdge() throws {
        let pointer: CGFloat = 990

        let offset = try #require(offset(leading: 900, pointer: pointer))

        #expect(offset == margin + 900 + width - clearance - pointer)
    }

    @Test func itNeverGoesPastTheRowsEnd() {
        #expect(offset(leading: 300, pointer: margin + 300 + 76, end: 100) == 100)
    }
}
