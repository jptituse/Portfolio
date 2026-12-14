import CoreGraphics
@testable import PortfolioUniversal
import Testing

/// How wide a poster widens under the pointer, in place in its shelf.
@MainActor
struct ExpandedCardLayoutTests {
    @Test func aPosterWidensToItsLandscapeArtAtItsHeight() {
        let size = ExpandedCardLayout.size(forPoster: CGSize(width: 160, height: 240))

        #expect(size.height == 240)
        #expect(abs(size.width / size.height - 16 / 9) < 0.001)
    }

    @Test func aPosterWiderThanItsArtStaysAsWideAsItIs() {
        let size = ExpandedCardLayout.size(forPoster: CGSize(width: 500, height: 240))

        #expect(size == CGSize(width: 500, height: 240))
    }

    @Test func itsLogoFitsWithinItsArt() {
        let art = ExpandedCardLayout.size(forPoster: CGSize(width: 160, height: 240))
        let logo = ExpandedCardLayout.logoSize(forArt: art)

        #expect(logo.width < art.width)
        #expect(logo.height < art.height)
    }
}
