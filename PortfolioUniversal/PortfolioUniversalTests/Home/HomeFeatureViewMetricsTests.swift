import CoreGraphics
@testable import PortfolioUniversal
import Testing

/// How tall Home's featured item is: its art's height cropped to 4:3 at Home's width, at least 70% of
/// Home, and leaving room for the next row to peek in under it.
@MainActor
struct HomeFeatureViewMetricsTests {
    typealias Metrics = HomeFeatureView.Metrics

    @Test func isAsTallAsItsArtAt4By3WhereThatFits() {
        // A Mac window: 1200 wide shows the art at 4:3 900 tall, between 70% of 1100 and 1100 less the peek.
        #expect(Metrics.height(forWidth: 1200, viewHeight: 1100) == 900)
    }

    @Test func isAtLeast70PercentOfHome() {
        // An iPhone upright: 393 wide would be 295 tall.
        #expect(abs(Metrics.height(forWidth: 393, viewHeight: 852) - 852 * 0.7) < 0.001)
        // An iPhone Duo closed, 466 by 678: 350.
        #expect(abs(Metrics.height(forWidth: 466, viewHeight: 678) - 678 * 0.7) < 0.001)
    }

    @Test func leavesRoomForTheNextRowToPeekIn() {
        // A wide, short window: its art would be 1200 tall.
        #expect(Metrics.height(forWidth: 1600, viewHeight: 700) == 700 - Metrics.peek)
        // An iPhone Duo open on its side, and an iPad Pro 11-inch on its side: 713 and 896.
        #expect(Metrics.height(forWidth: 951, viewHeight: 669) == 669 - Metrics.peek)
        #expect(Metrics.height(forWidth: 1194, viewHeight: 834) == 834 - Metrics.peek)
    }

    @Test func thePeekWinsOnAViewTooShortForBoth() {
        // An iPhone on its side, 852 by 393: its art would be 479, but only 348 leaves the peek.
        #expect(Metrics.height(forWidth: 852, viewHeight: 393) == 393 - Metrics.peek)
        #expect(Metrics.height(forWidth: 852, viewHeight: 200) == 155)
        #expect(Metrics.height(forWidth: 852, viewHeight: 40) == 0)
    }

    @Test func isAsTallAsItsArtAt4By3BeforeHomeIsMeasured() {
        #expect(Metrics.height(forWidth: 1600, viewHeight: 0) == 1200)
    }
}
