import SwiftUI
@testable import PortfolioUniversal
import Testing

/// The height Home's featured item and an item page's art share: the taller of the two rules, from the
/// window's whole size.
@MainActor
struct PageSpaceBackdropTests {
    @Test func takesThePagesWhereItsTaller() {
        // An iPhone Duo's open screen, upright: 78% of the window beats 70%.
        let space = PageSpace(size: CGSize(width: 669, height: 857), insets: EdgeInsets(top: 74, leading: 0, bottom: 20, trailing: 0))
        #expect(abs(space.backdropHeight - 951 * 0.78) < 0.001)
    }

    @Test func isTheSameOnHomeAndAPageWhateverBarsEachMeasures() {
        // An iPad Air's window, 1180 points tall, as Home and a page pushed over it measured it.
        let home = PageSpace(size: CGSize(width: 820, height: 958), insets: EdgeInsets(top: 202, leading: 0, bottom: 20, trailing: 0))
        let page = PageSpace(size: CGSize(width: 820, height: 1180), insets: EdgeInsets())
        #expect(home.backdropHeight == page.backdropHeight)
        #expect(abs(page.backdropHeight - 1180 * 0.78) < 0.001)
    }

    @Test func takesHomesWhereItsTaller() {
        // An iPhone upright, where the page stacks with its art at 4:3: Home's 70% is taller.
        let phone = PageSpace(size: CGSize(width: 402, height: 778), insets: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0))
        #expect(abs(phone.backdropHeight - 874 * 0.7) < 0.001)
        // A Mac's window, where Home's art at 4:3 is taller, as far as leaves the next row its peek.
        let window = PageSpace(size: CGSize(width: 1200, height: 748), insets: EdgeInsets(top: 52, leading: 0, bottom: 0, trailing: 0))
        #expect(window.backdropHeight == 800 - HomeFeatureView.Metrics.peek)
        // An iPhone Duo open on its side, 951 by 669 (its 78% is 522).
        let duo = PageSpace(size: CGSize(width: 951, height: 609), insets: EdgeInsets(top: 40, leading: 0, bottom: 20, trailing: 0))
        #expect(duo.backdropHeight == 669 - HomeFeatureView.Metrics.peek)
    }

    @Test func takesThePagesLeastHeightOnAShortScreen() {
        // An iPhone on its side, shorter than the page's least height of 460, which wins over Home's peek.
        let space = PageSpace(size: CGSize(width: 750, height: 381), insets: EdgeInsets(top: 0, leading: 62, bottom: 21, trailing: 62))
        #expect(space.backdropHeight == PageSpace.Backdrop.minimumWideHeight)
    }
}
