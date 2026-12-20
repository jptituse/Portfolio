import CoreGraphics
@testable import PortfolioUniversal
import SwiftUI
import Testing

/// Where a row moves as a widened poster narrows back: the edge the pointer left it by stays where it is.
struct ShelfViewNarrowingTests {
    /// A 230-point poster widened to 16:9, 409 wide, on the row's scroll view.
    let card = CGRect(x: 300, y: 12, width: 409, height: 230)

    @Test(arguments: [
        // Beside it.
        (CGPoint(x: 290, y: 100), HorizontalEdge?.some(.leading)),
        (CGPoint(x: 720, y: 100), HorizontalEdge?.some(.trailing)),
        // Above or below it.
        (CGPoint(x: 500, y: 4), nil),
        (CGPoint(x: 310, y: 250), nil),
        // Past a corner, by the way it's furthest past.
        (CGPoint(x: 280, y: 6), .leading),
        (CGPoint(x: 712, y: 260), nil),
        // Still over it as last seen: the edge it's nearest.
        (CGPoint(x: 305, y: 100), .leading),
        (CGPoint(x: 700, y: 100), .trailing),
        (CGPoint(x: 500, y: 240), nil),
    ])
    func findsTheEdgeThePointerLeftBy(pointer: CGPoint, edge: HorizontalEdge?) {
        #expect(ShelfView.edge(leaving: card, pointer: pointer) == edge)
    }

    @Test func aPointerGoneFromTheRowLeftByNeitherEnd() {
        #expect(ShelfView.edge(leaving: card, pointer: nil) == nil)
    }

    @Test func leftByItsLeadingEdgeTheRowStays() {
        #expect(ShelfView.narrowedOffset(current: 600, narrowing: 256, leaving: .leading) == 600)
    }

    @Test func leftByItsTrailingEdgeTheRowMovesBackByAllItNarrows() {
        #expect(ShelfView.narrowedOffset(current: 600, narrowing: 256, leaving: .trailing) == 344)
    }

    @Test func leftUpOrDownItsMiddleStays() {
        #expect(ShelfView.narrowedOffset(current: 600, narrowing: 256, leaving: nil) == 472)
    }

    @Test func withinTheRowItScrollsThere() {
        #expect(ShelfView.narrowedScroll(to: 344, end: 5000) == 344)
    }

    /// The first poster left by its trailing edge: the row can't scroll back, so it stays at its start,
    /// and the poster narrows toward its leading edge.
    @Test func pastTheRowsStartItStaysThere() {
        #expect(ShelfView.narrowedScroll(to: -256, end: 5000) == 0)
    }

    /// The last poster left by its leading edge: the row scrolls back to its end once narrow, so the
    /// poster narrows toward its trailing edge.
    @Test func pastTheRowsEndOnceNarrowItScrollsBackToIt() {
        #expect(ShelfView.narrowedScroll(to: 600, end: 400) == 400)
    }
}
