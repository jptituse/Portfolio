import CoreGraphics
import Foundation
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

struct ImagePipelineTests {
    let mock = MockJellyfinServer(items: [.init(name: "Arrival", imageTags: ["Primary": "p1"])])
    let pipeline = ImagePipeline(configuration: MockJellyfinServer.sessionConfiguration)

    var posterURL: URL {
        mock.url.appending(path: "Items/\(mock.items[0].id)/Images/Primary")
    }

    var imageRequests: Int {
        mock.requests.count { $0.url?.path.contains("/Images/") == true }
    }

    @Test func loadsAndDecodesAnImage() async throws {
        let image = try await pipeline.image(for: posterURL)

        #expect(image.width == 4)
        #expect(image.height == 6)
    }

    @Test func keepsDecodedImagesInMemory() async throws {
        #expect(pipeline.cachedImage(for: posterURL) == nil)

        let first = try await pipeline.image(for: posterURL)
        let second = try await pipeline.image(for: posterURL)

        #expect(second === first)
        #expect(pipeline.cachedImage(for: posterURL) === first)
        #expect(imageRequests == 1)
    }

    @Test func keepsAnImageAViewShowsInMemoryWhenMemoryRunsShort() async throws {
        let image = try await pipeline.image(for: posterURL)
        let lease = pipeline.lease(image, for: posterURL)

        pipeline.removeUnseenImagesFromMemory()

        #expect(pipeline.cachedImage(for: posterURL) === image)
        #expect(try await pipeline.image(for: posterURL) === image)
        #expect(imageRequests == 1)
        withExtendedLifetime(lease) {}
    }

    @Test func letsAnImageGoOnceNoViewShowsIt() async throws {
        let image = try await pipeline.image(for: posterURL)
        do {
            let first = pipeline.lease(image, for: posterURL)
            let second = pipeline.lease(image, for: posterURL)
            withExtendedLifetime(first) {}
            pipeline.removeUnseenImagesFromMemory()
            #expect(pipeline.cachedImage(for: posterURL) === image, "One view still shows it")
            withExtendedLifetime(second) {}
        }

        pipeline.removeUnseenImagesFromMemory()

        #expect(pipeline.cachedImage(for: posterURL) == nil)
    }

    @Test func downloadsOnceForEveryoneAskingAtOnce() async throws {
        async let first = pipeline.image(for: posterURL)
        async let second = pipeline.image(for: posterURL)

        #expect(try await first === second)
        #expect(imageRequests == 1)
    }

    @Test func reportsAnImageTheServerDoesNotHave() async {
        let missing = mock.url.appending(path: "Items/\(mock.items[0].id)/Images/Logo")

        await #expect(throws: ImagePipeline.LoadingError.status(404)) { try await pipeline.image(for: missing) }
    }

    @Test func reportsDataThatIsNotAnImage() async {
        let broken = MockJellyfinServer(items: [.init(name: "Arrival", imageTags: ["Primary": "p1"])], imageData: Data("not an image".utf8))
        let url = broken.url.appending(path: "Items/\(broken.items[0].id)/Images/Primary")

        await #expect(throws: ImagePipeline.LoadingError.undecodable) { try await pipeline.image(for: url) }
    }

    @Test func setsAnImageOutAsCoreAnimationDrawsIt() throws {
        // As ImageIO sets out a JPEG: red, green, blue and a byte left over, in that order.
        let pixels: [UInt8] = [255, 0, 0, 0, 0, 255, 0, 0, 0, 0, 255, 0, 10, 20, 30, 0]
        let rgbx = try #require(CGImage(
            width: 2, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: CGDataProvider(data: Data(pixels) as CFData)!,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ))

        let ready = ImagePipeline.displayReady(rgbx)

        #expect(ready.bitmapInfo.intersection(.byteOrderMask) == .byteOrder32Little)
        #expect(ready.alphaInfo == .noneSkipFirst)
        #expect(ready.width == 2 && ready.height == 2)
        let data = try #require(ready.dataProvider?.data as Data?)
        // Blue, green, red, then the byte left over: the first pixel red, the last (10, 20, 30).
        #expect(Array(data[0..<3]) == [0, 0, 255])
        let last = ready.bytesPerRow + 4
        #expect(Array(data[last..<last + 3]) == [30, 20, 10])
        #expect(ImagePipeline.displayReady(ready) === ready, "Set out so already, it stays as it is")
    }

    @Test func triesAFailedImageAgainNextTime() async {
        let missing = mock.url.appending(path: "Items/\(mock.items[0].id)/Images/Logo")

        _ = try? await pipeline.image(for: missing)
        _ = try? await pipeline.image(for: missing)

        #expect(imageRequests == 2)
    }
}
