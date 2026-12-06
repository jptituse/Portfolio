import Accelerate
import CoreGraphics
import Foundation
import Observation

/// What a browsing view's backdrop shows (`BrowsingBackdropView`): the landscape art of the item focus
/// rests on, frosted, filling the view behind everything, so the view takes on its colors. It follows
/// focus only once focus has rested on an item for `settleDelay`, so sweeping along a row doesn't go
/// through every item's art, and cross-fades to it. While focus is elsewhere, such as in the sidebar, it
/// keeps what it shows.
///
/// The art is the very image the focused card has loaded already to grow into (it's warm), asked of the
/// image pipeline, which has it in memory or waits for its download, so nothing more is fetched. It's
/// frosted once, off the main thread, at `frostedSize`, and drawn scaled up: blurred that much, it looks
/// the same scaled up. A static image costs nothing as the rows scroll over it, where the system's
/// material over the art would blur it again on every frame they move.
@MainActor
@Observable
public final class BrowsingBackdropViewModel {
    /// A frosted image to draw.
    public struct Layer: Identifiable {
        public let image: CGImage
        public let id: Int
    }

    /// The images to draw, bottom to top: the one showing, and while it fades in, a newer one on top.
    /// Nothing until focus has first rested on an item.
    public private(set) var layers: [Layer] = []
    /// How long the newest layer takes to fade in over the one showing.
    public let crossFade: Duration

    @ObservationIgnored private let pipeline: ImagePipeline
    @ObservationIgnored private let settleDelay: Duration
    /// The art asked for last, and the art showing.
    @ObservationIgnored private var requestedURL: URL?
    @ObservationIgnored private(set) var shownURL: URL?
    /// Waiting for focus to settle, then frosting the art, for the art asked for last.
    @ObservationIgnored private var showing: Task<Void, Never>?
    /// Lets go of the layers beneath once the newest has faded in.
    @ObservationIgnored private var fading: Task<Void, Never>?
    /// The art frosted lately, so going back to an item shows it without frosting it again.
    @ObservationIgnored private var frosted: [URL: CGImage] = [:]
    @ObservationIgnored private var frostedOrder: [URL] = []
    @ObservationIgnored private var nextLayerID = 0

    /// - Parameters:
    ///   - settleDelay: how long focus rests on an item before the backdrop follows it.
    ///   - crossFade: how long the backdrop takes to fade to the next item's art.
    public init(
        pipeline: ImagePipeline = .shared,
        settleDelay: Duration = BrowsingBackdropViewModel.settleDelay,
        crossFade: Duration = BrowsingBackdropViewModel.crossFade
    ) {
        self.pipeline = pipeline
        self.settleDelay = settleDelay
        self.crossFade = crossFade
    }

    /// Focus came to an item whose landscape art is at `url`: the card's own, which it has loaded to grow
    /// into. Once focus has rested there for `settleDelay`, and the art is frosted, the backdrop fades to
    /// it. Without art, it keeps what it shows.
    public func focusMoved(toArtworkAt url: URL?) {
        guard url != requestedURL else { return }
        requestedURL = url
        showing?.cancel()
        showing = nil
        guard let url, url != shownURL else { return }
        showing = Task { [weak self, settleDelay] in
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled, let self, let image = await frostedImage(for: url), !Task.isCancelled else { return }
            display(image, for: url)
        }
    }

    /// Returns once the art asked for last shows, or can't.
    func settled() async {
        await showing?.value
    }

    private func frostedImage(for url: URL) async -> CGImage? {
        if let image = frosted[url] { return image }
        guard let art = try? await pipeline.image(for: url, priority: .low) else { return nil }
        let image = await Task.detached(priority: .userInitiated) { Self.frost(art) }.value
        guard let image else { return nil }
        frosted[url] = image
        frostedOrder.removeAll { $0 == url }
        frostedOrder.append(url)
        if frostedOrder.count > Self.frostedKept {
            frosted[frostedOrder.removeFirst()] = nil
        }
        return image
    }

    private func display(_ image: CGImage, for url: URL) {
        guard url != shownURL else { return }
        shownURL = url
        nextLayerID += 1
        // A fade under way carries on under the new one, which covers it.
        layers = Array(layers.suffix(Self.layersKept - 1)) + [Layer(image: image, id: nextLayerID)]
        fading?.cancel()
        fading = Task { [weak self, crossFade] in
            try? await Task.sleep(for: crossFade)
            guard !Task.isCancelled, let self else { return }
            layers = Array(layers.suffix(1))
        }
    }

    // MARK: Frosting

    /// `art` frosted: scaled down to fill `frostedSize`, blurred, more saturated and darker, as the
    /// system's dark material draws what's behind it. Nil if it can't be drawn.
    nonisolated static func frost(_ art: CGImage) -> CGImage? {
        let width = Int(frostedSize.width), height = Int(frostedSize.height)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ),
            let pixels = context.data else {
            return nil
        }
        // Filling it, as the art fills the screen.
        let scale = max(CGFloat(width) / CGFloat(art.width), CGFloat(height) / CGFloat(art.height))
        let drawn = CGSize(width: CGFloat(art.width) * scale, height: CGFloat(art.height) * scale)
        context.interpolationQuality = .medium
        context.draw(art, in: CGRect(x: (CGFloat(width) - drawn.width) / 2, y: (CGFloat(height) - drawn.height) / 2, width: drawn.width, height: drawn.height))

        var image = vImage_Buffer(data: pixels, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: context.bytesPerRow)
        guard let scratch = malloc(context.bytesPerRow * height) else { return nil }
        defer { free(scratch) }
        var blurred = vImage_Buffer(data: scratch, height: image.height, width: image.width, rowBytes: image.rowBytes)
        let kernel = UInt32(blurKernel)
        let flags = vImage_Flags(kvImageEdgeExtend)
        // Two tent blurs, close to a Gaussian one: there and back, ending where it started.
        guard vImageTentConvolve_ARGB8888(&image, &blurred, nil, 0, 0, kernel, kernel, nil, flags) == kvImageNoError,
            vImageTentConvolve_ARGB8888(&blurred, &image, nil, 0, 0, kernel, kernel, nil, flags) == kvImageNoError,
            vImageMatrixMultiply_ARGB8888(&image, &image, colorMatrix, colorMatrixDivisor, nil, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError else {
            return nil
        }
        return context.makeImage()
    }

    /// The color change frosting makes, for pixels laid out blue, green, red, then unused, as the context
    /// draws them: saturation raised by `saturation`, then brightness scaled by `brightness`. Each output
    /// channel sums each input channel times its row of the matrix, over the divisor.
    nonisolated private static var colorMatrix: [Int16] {
        // Rec. 709's weights for how bright each channel looks.
        let weights: [Double] = [0.0722, 0.7152, 0.2126, 0]
        var matrix = [Int16](repeating: 0, count: 16)
        for input in 0..<3 {
            for output in 0..<3 {
                let gray = weights[input] * (1 - saturation)
                let value = (input == output ? gray + saturation : gray) * brightness
                matrix[input * 4 + output] = Int16((value * Double(colorMatrixDivisor)).rounded())
            }
        }
        matrix[15] = Int16(colorMatrixDivisor)
        return matrix
    }

    nonisolated private static let colorMatrixDivisor: Int32 = 256

    // MARK: Metrics

    /// How long focus rests on an item before the backdrop follows it.
    public nonisolated static let settleDelay = Duration.milliseconds(400)
    public nonisolated static let crossFade = Duration.milliseconds(600)
    /// The size, in pixels, the art is frosted at: 16:9, as the screen. Blurred as far as it is, it looks
    /// the same scaled up to fill it.
    nonisolated static let frostedSize = CGSize(width: 320, height: 180)
    /// The blur's reach, in pixels at `frostedSize`, each way: two tent blurs this wide come to about 120
    /// points across the screen, twice what the item page blurs its backdrop while it fades (the owner's
    /// call: at 60, the art behind still read as a picture).
    nonisolated static let blurKernel = 33
    /// A little more saturated, as the system's materials draw what's behind them, and half as bright, so
    /// the posters over it stand out: brighter, a saturated poster's backdrop drowned out the row.
    nonisolated static let saturation = 1.2
    nonisolated static let brightness = 0.5
    /// How many items' frosted art is kept, to go back to without frosting it again: each is about 230 KB,
    /// and each browsing view keeps its own.
    nonisolated static let frostedKept = 8
    /// The most layers drawn at once, while focus moves on during a fade.
    nonisolated static let layersKept = 3
}
