import CoreGraphics
import Foundation
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

@MainActor
struct BrowsingBackdropViewModelTests {
    let mock = MockJellyfinServer(items: [
        .init(name: "Arrival", imageTags: ["Primary": "p1", "Thumb": "t1"]),
        .init(name: "Dune", imageTags: ["Primary": "p2"]),
    ])
    let pipeline = ImagePipeline(configuration: MockJellyfinServer.sessionConfiguration)

    func art(_ item: Int, _ type: String = "Primary") -> URL {
        mock.url.appending(path: "Items/\(mock.items[item].id)/Images/\(type)")
    }

    func backdrop(settleDelay: Duration = .zero, crossFade: Duration = .milliseconds(50)) -> BrowsingBackdropViewModel {
        BrowsingBackdropViewModel(pipeline: pipeline, settleDelay: settleDelay, crossFade: crossFade)
    }

    @Test func showsNothingUntilFocusHasRestedOnAnItem() {
        #expect(backdrop().layers.isEmpty)
    }

    @Test func showsTheArtOfTheItemFocusRestsOnFrosted() async {
        let backdrop = backdrop()

        backdrop.focusMoved(toArtworkAt: art(0))
        await backdrop.settled()

        #expect(backdrop.shownURL == art(0))
        #expect(backdrop.layers.map(\.image.width) == [Int(BrowsingBackdropViewModel.frostedSize.width)])
        #expect(backdrop.layers.map(\.image.height) == [Int(BrowsingBackdropViewModel.frostedSize.height)])
    }

    @Test func waitsForFocusToRestRatherThanFollowingEveryItemItPasses() async {
        let backdrop = backdrop(settleDelay: .milliseconds(100))

        backdrop.focusMoved(toArtworkAt: art(0))
        backdrop.focusMoved(toArtworkAt: art(1))
        #expect(backdrop.layers.isEmpty)
        await backdrop.settled()

        #expect(backdrop.shownURL == art(1))
        #expect(backdrop.layers.count == 1)
    }

    @Test func keepsWhatItShowsWhileFocusIsOnSomethingWithoutArt() async {
        let backdrop = backdrop()
        backdrop.focusMoved(toArtworkAt: art(0))
        await backdrop.settled()

        backdrop.focusMoved(toArtworkAt: nil)
        await backdrop.settled()

        #expect(backdrop.shownURL == art(0))
        #expect(backdrop.layers.count == 1)
    }

    @Test func keepsWhatItShowsWhenTheArtCantLoad() async {
        let backdrop = backdrop()
        backdrop.focusMoved(toArtworkAt: art(0))
        await backdrop.settled()

        backdrop.focusMoved(toArtworkAt: art(1, "Backdrop/0"))
        await backdrop.settled()

        #expect(backdrop.shownURL == art(0))
        #expect(backdrop.layers.count == 1)
    }

    @Test func fadesTheNextItemsArtInOverTheLastThenLetsTheLastGo() async throws {
        let backdrop = backdrop()
        backdrop.focusMoved(toArtworkAt: art(0))
        await backdrop.settled()
        try await Task.sleep(for: .milliseconds(100))
        let first = try #require(backdrop.layers.last?.id)

        backdrop.focusMoved(toArtworkAt: art(0, "Thumb"))
        await backdrop.settled()
        #expect(backdrop.layers.count == 2)
        #expect(backdrop.layers.first?.id == first)

        try await Task.sleep(for: .milliseconds(200))
        #expect(backdrop.layers.count == 1)
        #expect(backdrop.layers.first?.id != first)
    }

    @Test func goingBackToTheItemShowingChangesNothing() async {
        let backdrop = backdrop(settleDelay: .milliseconds(100))
        backdrop.focusMoved(toArtworkAt: art(0))
        await backdrop.settled()
        let layers = backdrop.layers.map(\.id)

        backdrop.focusMoved(toArtworkAt: art(1))
        backdrop.focusMoved(toArtworkAt: art(0))
        await backdrop.settled()

        #expect(backdrop.layers.map(\.id) == layers)
    }

    @Test func frostingKeepsTheArtsColorsDarker() throws {
        let red = try #require(Self.solidImage(red: 200, green: 40, blue: 40))

        let frosted = try #require(BrowsingBackdropViewModel.frost(red))
        let pixel = try #require(Self.centerPixel(of: frosted))

        #expect(pixel.red < 200)
        #expect(pixel.red > 3 * pixel.green)
        #expect(abs(pixel.green - pixel.blue) <= 1)
    }

    static func solidImage(red: UInt8, green: UInt8, blue: UInt8) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return nil
        }
        context.setFillColor(CGColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        return context.makeImage()
    }

    /// The pixel at the image's center, read back through an RGBA context.
    static func centerPixel(of image: CGImage) -> (red: Int, green: Int, blue: Int)? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
            let data = context.data else {
            return nil
        }
        context.draw(image, in: CGRect(x: -CGFloat(image.width) / 2, y: -CGFloat(image.height) / 2, width: CGFloat(image.width), height: CGFloat(image.height)))
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        return (Int(bytes[0]), Int(bytes[1]), Int(bytes[2]))
    }
}
