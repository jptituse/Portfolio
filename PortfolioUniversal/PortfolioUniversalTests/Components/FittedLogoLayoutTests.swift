import CoreGraphics
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

/// A logo is laid out as big as it's drawn, so the badge over it stays close above it.
@MainActor
struct FittedLogoLayoutTests {
    let box = CGSize(width: 340, height: 120)

    @Test func aWideLogoIsOnlyAsTallAsItsPicture() {
        let size = FittedLogoLayout.size(ofAspectRatio: 340 / 60, fittingIn: box)

        #expect(abs(size.width - 340) < 0.001)
        #expect(abs(size.height - 60) < 0.001)
    }

    @Test func aTallLogoIsOnlyAsWideAsItsPicture() {
        let size = FittedLogoLayout.size(ofAspectRatio: 1, fittingIn: box)

        #expect(size == CGSize(width: 120, height: 120))
    }

    @Test func whereThereIsLessRoomItNarrowsAndShortens() {
        let size = FittedLogoLayout.size(ofAspectRatio: 4, fittingIn: CGSize(width: 200, height: box.height))

        #expect(size == CGSize(width: 200, height: 50))
    }

    @Test func untilItsShapeIsKnownItTakesTheWholeBox() {
        #expect(FittedLogoLayout.size(ofAspectRatio: nil, fittingIn: box) == box)
    }

    /// An item page's and Home's banner's: as much of the window as any other logo, whatever its shape.
    @Test func aPageLogoCoversTheSameShareOfTheWindowWhateverItsShape() {
        let fit = LogoFit.details(on: CGSize(width: 1194, height: 834))
        let wide = FittedLogoLayout.size(ofAspectRatio: 5, fit: fit, maxSize: fit.maxSize, offeredWidth: 600)
        let squarer = FittedLogoLayout.size(ofAspectRatio: 1.5, fit: fit, maxSize: fit.maxSize, offeredWidth: 600)

        #expect(abs(wide.width * wide.height - fit.area) < 0.01)
        #expect(abs(squarer.width * squarer.height - fit.area) < 0.01)
    }

    @Test func aPageLogoNarrowsToTheWidthOffered() {
        let fit = LogoFit.details(on: CGSize(width: 1194, height: 834))
        let size = FittedLogoLayout.size(ofAspectRatio: 5, fit: fit, maxSize: fit.maxSize, offeredWidth: 200)

        #expect(abs(size.width - 200) < 0.001)
        #expect(abs(size.height - 40) < 0.001)
    }
}
