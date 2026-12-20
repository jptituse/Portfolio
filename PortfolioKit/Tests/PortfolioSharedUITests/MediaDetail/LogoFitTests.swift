import CoreGraphics
@testable import PortfolioSharedUI
import Testing

/// Every logo in one place covers as much of the screen as the others, whatever its shape.
struct LogoFitTests {
    let fit = LogoFit(area: 40_000)

    @Test func logosOfEveryShapeBetweenTheLimitsCoverTheSameArea() {
        for ratio in [1.5, 2, 4, 6] as [CGFloat] {
            let size = fit.size(forAspectRatio: ratio)
            #expect(abs(size.width * size.height - 40_000) < 0.01)
            #expect(abs(size.width / size.height - ratio) < 0.0001)
        }
    }

    @Test func aWiderLogoIsAsWideAsTheWidestThatCoversTheArea() {
        let widest = fit.size(forAspectRatio: 6)
        let wider = fit.size(forAspectRatio: 12)

        #expect(abs(wider.width - widest.width) < 0.001)
        #expect(abs(wider.width / wider.height - 12) < 0.0001)
        #expect(wider.width * wider.height < 40_000)
    }

    @Test func aTallerLogoIsAsTallAsTheTallestThatCoversTheArea() {
        let tallest = fit.size(forAspectRatio: 1.5)
        let taller = fit.size(forAspectRatio: 0.5)

        #expect(abs(taller.height - tallest.height) < 0.001)
        #expect(abs(taller.width / taller.height - 0.5) < 0.0001)
    }

    @Test func itStaysWithinTheRoomItHasKeepingItsShape() {
        let size = fit.size(forAspectRatio: 4, within: CGSize(width: 200, height: 500))

        #expect(abs(size.width - 200) < 0.001)
        #expect(abs(size.height - 50) < 0.001)
    }

    @Test func untilItsShapeIsKnownItIsLaidOutAsATypicalLogo() {
        #expect(fit.size(forAspectRatio: nil) == fit.size(forAspectRatio: LogoFit.typicalAspectRatio))
        #expect(fit.size(forAspectRatio: 0) == fit.size(forAspectRatio: LogoFit.typicalAspectRatio))
    }

    @Test func itsAreaIsAShareOfTheScreens() {
        let tv = LogoFit.details(on: LogoFit.tvScreen)
        let bigger = LogoFit.details(on: CGSize(width: 3840, height: 2160))

        #expect(abs(tv.area - LogoFit.detailsShare * 1920 * 1080) < 0.01)
        #expect(abs(bigger.area - 4 * tv.area) < 0.01)
        #expect(LogoFit(share: 0.03, of: .zero).size(forAspectRatio: 4) == .zero)
    }

    @Test func noLogoIsDrawnLargerThanItIsFetched() {
        let tv = LogoFit.details(on: LogoFit.tvScreen)

        for ratio in [0.5, 1, 1.5, 4, 6, 12] as [CGFloat] {
            let size = tv.size(forAspectRatio: ratio)
            #expect(size.width <= tv.maxSize.width + 0.001)
            #expect(size.height <= tv.maxSize.height + 0.001)
        }
    }
}
