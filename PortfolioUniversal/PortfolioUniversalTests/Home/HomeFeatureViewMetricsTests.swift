import CoreGraphics
@testable import PortfolioUniversal
import Testing

/// How tall Home's featured item is: its art's height at Home's width, at least 65% of Home, and leaving
/// room for the next row to peek in under it.
@MainActor
struct HomeFeatureViewMetricsTests {
    typealias Metrics = HomeFeatureView.Metrics

    @Test func isAsTallAsItsArtWhereThatFits() {
        // A Mac window: 1440 wide shows 16:9 art 810 tall, between 65% of 1000 and 1000 less the peek.
        #expect(Metrics.height(forWidth: 1440, viewHeight: 1000) == 810)
    }

    @Test func isAtLeast65PercentOfHome() {
        // An iPhone upright: 393 wide would be 221 tall.
        #expect(abs(Metrics.height(forWidth: 393, viewHeight: 852) - 852 * 0.65) < 0.001)
        // A Mac window wider than tall enough: 1200 wide would be 675 of 1100.
        #expect(abs(Metrics.height(forWidth: 1200, viewHeight: 1100) - 1100 * 0.65) < 0.001)
    }

    @Test func leavesRoomForTheNextRowToPeekIn() {
        // A wide, short window: its art would be 900 tall.
        #expect(Metrics.height(forWidth: 1600, viewHeight: 700) == 700 - Metrics.peek)
    }

    @Test func thePeekWinsOnAViewTooShortForBoth() {
        // An iPhone on its side, 852 by 393: its art would be 479, but only 333 leaves the peek.
        #expect(Metrics.height(forWidth: 852, viewHeight: 393) == 393 - Metrics.peek)
        #expect(Metrics.height(forWidth: 852, viewHeight: 200) == 140)
        #expect(Metrics.height(forWidth: 852, viewHeight: 50) == 0)
    }

    @Test func isAsTallAsItsArtBeforeHomeIsMeasured() {
        #expect(Metrics.height(forWidth: 1600, viewHeight: 0) == 900)
    }
}
