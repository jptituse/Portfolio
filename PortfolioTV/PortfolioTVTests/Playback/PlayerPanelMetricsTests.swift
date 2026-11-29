import CoreGraphics
import Testing

@testable import PortfolioTV

/// How far the player's info panel rises: as far as its chosen tab's content needs.
@MainActor
struct PlayerPanelMetricsTests {
    typealias Panel = PlayerView.PanelMetrics

    @Test func endsTheContentWhereTheClosedTabsEnd() {
        #expect(Panel.bottomMargin == 46)
        for height in [CGFloat(264), 300, 432] {
            let contentBottom = Panel.closedTop - Panel.rise(forContentHeight: height) + PlayerInfoPanelView.Metrics.tabRowHeight + height
            #expect(contentBottom == Panel.screenHeight - Panel.bottomMargin)
        }
    }

    @Test func risesLessForShorterContent() {
        // Info's card, 14 points under the tabs and 250 tall, rises 294; AVKit's 432-point sample, 462.
        #expect(Panel.rise(forContentHeight: 264) == 294)
        #expect(Panel.rise(forContentHeight: 432) == 462)
    }

    @Test func followsAnotherTabsHeightAtOnce() {
        #expect(Panel.contentHeight(showing: 264, measured: 380, isAnotherTab: true) == 380)
        #expect(Panel.contentHeight(showing: 264, measured: 270, isAnotherTab: true) == 270)
    }

    @Test func followsTheSameTabOnlyByAWholeRow() {
        // A value wrapping, or the text growing with focus, leaves it where it is.
        #expect(Panel.contentHeight(showing: 300, measured: 330, isAnotherTab: false) == 300)
        #expect(Panel.contentHeight(showing: 300, measured: 280, isAnotherTab: false) == 300)
        // A row appearing or going moves it.
        #expect(Panel.contentHeight(showing: 300, measured: 338, isAnotherTab: false) == 338)
        #expect(Panel.contentHeight(showing: 338, measured: 300, isAnotherTab: false) == 300)
    }
}
