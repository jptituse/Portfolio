import AetherEngine
import CoreGraphics
import CoreMedia
import Foundation
import Metal
import QuartzCore
import Testing

@testable import PortfolioSharedAetherPlaybackEngine

struct ASSRendererTests {
    /// A script 640 by 360 with one style, as a Matroska track's header has it: no [Events] section.
    let header = """
        [Script Info]
        ScriptType: v4.00+
        PlayResX: 640
        PlayResY: 360

        [V4+ Styles]
        Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
        Style: Default,Arial,36,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,0,0,2,10,10,10,1
        """

    let frame = CGSize(width: 640, height: 360)

    func renderer(_ events: [ASSRenderer.Event]) throws -> ASSRenderer {
        let renderer = try #require(ASSRenderer(header: header, fonts: []))
        renderer.add(events)
        return renderer
    }

    /// A 64 by 36 box at the frame's top leading corner, red (ASS colors are BGR), from 1 to 3 seconds.
    let box = ASSRenderer.Event(line: "0,0,Default,,0,0,0,,{\\an7\\pos(0,0)\\bord0\\shad0\\c&H0000FF&\\p1}m 0 0 l 64 0 64 36 0 36", start: 1, end: 3)

    func drawn(_ rendered: ASSRenderer.Rendered) -> ASSRenderer.Frame? {
        guard case .frame(let frame) = rendered else { return nil }
        return frame
    }

    /// What a frame draws, its images laid over each other on nothing as the presenter's shaders lay them,
    /// in premultiplied RGBA from 0 to 1, over the frame's bounds.
    struct Canvas {
        let bounds: CGRect
        var pixels: [SIMD4<Float>]

        init(_ frame: ASSRenderer.Frame) {
            bounds = frame.bounds
            let width = Int(bounds.width)
            pixels = Array(repeating: .zero, count: width * Int(bounds.height))
            for image in frame.images {
                for row in 0..<image.height {
                    for column in 0..<image.width {
                        let atlas = Float(frame.atlas[image.atlasX + column, image.atlasY + row]) / 255
                        let coverage = atlas * image.color.w
                        let index = (image.y - Int(bounds.minY) + row) * width + image.x - Int(bounds.minX) + column
                        let source = SIMD4(image.color.x * coverage, image.color.y * coverage, image.color.z * coverage, coverage)
                        pixels[index] = source + pixels[index] * (1 - coverage)
                    }
                }
            }
        }

        /// The color at `x`, `y` in the frame, in 8 bits, clear outside its bounds.
        func color(x: Int, y: Int) -> [UInt8] {
            guard bounds.contains(CGPoint(x: x, y: y)) else { return [0, 0, 0, 0] }
            let pixel = pixels[(y - Int(bounds.minY)) * Int(bounds.width) + x - Int(bounds.minX)]
            return [pixel.x, pixel.y, pixel.z, pixel.w].map { UInt8(($0 * 255).rounded()) }
        }
    }

    /// Where `frame`'s ink starts along `row`, from the frame's leading edge: libass's bitmaps run a
    /// little past what they draw.
    func inkStart(of frame: ASSRenderer.Frame, row: Int) -> Int? {
        let canvas = Canvas(frame)
        return (Int(canvas.bounds.minX)..<Int(canvas.bounds.maxX)).first { canvas.color(x: $0, y: row)[3] > 127 }
    }

    /// `frame`'s color at `x`, `y` in the frame, clear where it draws nothing.
    func color(of frame: ASSRenderer.Frame, x: Int, y: Int) -> [UInt8] {
        Canvas(frame).color(x: x, y: y)
    }

    /// A 64 by 36 box at `x`, `y` in `color` (ASS's BGR), with ReadOrder `readOrder`, from 0 to `end`.
    func box(at x: Int, _ y: Int, color: String, readOrder: Int = 0, from start: Double = 0, to end: Double = 10) -> ASSRenderer.Event {
        ASSRenderer.Event(
            line: "\(readOrder),0,Default,,0,0,0,,{\\an7\\pos(\(x),\(y))\\bord0\\shad0\\c&H\(color)&\\p1}m 0 0 l 64 0 64 36 0 36",
            start: start, end: end
        )
    }

    @Test func drawsADrawingInItsColorWhereItGoes() throws {
        let frame = try #require(drawn(try renderer([box]).rendered(at: 2, frameSize: frame)))

        #expect(color(of: frame, x: 32, y: 18) == [255, 0, 0, 255])
        #expect(color(of: frame, x: 1, y: 1) == [255, 0, 0, 255])
        #expect(color(of: frame, x: 66, y: 18) == [0, 0, 0, 0])
        #expect(color(of: frame, x: 32, y: 38) == [0, 0, 0, 0])
    }

    @Test func drawsNothingOutsideAnEventsTime() throws {
        let renderer = try renderer([box])

        #expect(drawn(renderer.rendered(at: 0.5, frameSize: frame)) == nil)
        #expect(drawn(renderer.rendered(at: 3.5, frameSize: frame)) == nil)
    }

    @Test func scalesTheScriptToTheFrame() throws {
        let frame = try #require(drawn(try renderer([box]).rendered(at: 2, frameSize: CGSize(width: 1920, height: 1080))))

        #expect(color(of: frame, x: 188, y: 104) == [255, 0, 0, 255])
        #expect(color(of: frame, x: 196, y: 54) == [0, 0, 0, 0])
        #expect(color(of: frame, x: 96, y: 112) == [0, 0, 0, 0])
    }

    @Test func drawsEveryEventThoughTheirReadOrdersRepeat() throws {
        let other = ASSRenderer.Event(line: "0,0,Default,,0,0,0,,{\\an7\\pos(320,0)\\bord0\\shad0\\p1}m 0 0 l 64 0 64 36 0 36", start: 1, end: 3)
        let frame = try #require(drawn(try renderer([box, other]).rendered(at: 2, frameSize: frame)))

        #expect(color(of: frame, x: 32, y: 18) == [255, 0, 0, 255])
        #expect(color(of: frame, x: 352, y: 18)[3] == 255)
    }

    @Test func drawsEventsWhoseReadOrdersTieInTheOrderTheyreAdded() throws {
        // A stack of boxes tied at ReadOrder 0, green last, under others coming and going beside it: libass
        // sorts every event showing together, and Apple's sort isn't stable.
        let stack = (0..<12).map { box(at: 0, 0, color: $0 == 11 ? "00FF00" : "0000FF") }
        let comings = (0..<9).map { box(at: 320, 0, color: "FF0000", from: Double($0) + 1, to: Double($0) + 1.5) }
        let renderer = try renderer(stack + comings)

        var showing: ASSRenderer.Frame?
        for half in 0..<20 {
            let seconds = Double(half) / 2 + 0.25
            if case .frame(let frame) = renderer.rendered(at: seconds, frameSize: frame) { showing = frame }
            let frame = try #require(showing)
            #expect(color(of: frame, x: 32, y: 18) == [0, 255, 0, 255], "at \(seconds)s")
        }
    }

    @Test func keepsTheFilesOrderWhereItsReadOrdersDiffer() throws {
        // Added in another order than the file's, as events starting later can come earlier in a file.
        // ASS colors are BGR.
        let events = [
            box(at: 0, 0, color: "00FF00", readOrder: 7),
            box(at: 40, 0, color: "0000FF", readOrder: 2),
            box(at: 80, 0, color: "FF0000", readOrder: 2),
        ]
        let frame = try #require(drawn(try renderer(events).rendered(at: 1, frameSize: frame)))

        // Green, 7th in the file, over red; red and blue tie at 2, and blue, added last, is over red.
        #expect(color(of: frame, x: 20, y: 18) == [0, 255, 0, 255])
        #expect(color(of: frame, x: 50, y: 18) == [0, 255, 0, 255])
        #expect(color(of: frame, x: 70, y: 18) == [255, 0, 0, 255])
        #expect(color(of: frame, x: 90, y: 18) == [0, 0, 255, 255])
        #expect(color(of: frame, x: 130, y: 18) == [0, 0, 255, 255])
    }

    @Test func givesTiesRoomInLibassReadOrders() {
        #expect(ASSRenderer.readOrder(of: "12,0,Default,,0,0,0,,Hi") == 12)
        #expect(ASSRenderer.readOrder(of: " 3 ,0,Default,,0,0,0,,Hi") == 3)
        #expect(ASSRenderer.readOrder(of: "x,0,Default,,0,0,0,,Hi") == 0)
        #expect(ASSRenderer.readOrder(of: "-4,0,Default,,0,0,0,,Hi") == 0)
        #expect(ASSRenderer.readOrder(file: 5, tie: 0, room: 1) == 5)
        #expect(ASSRenderer.readOrder(file: 5, tie: 1, room: 1) == nil)
        #expect(ASSRenderer.readOrder(file: 5, tie: 3, room: 4) == 23)
        #expect(ASSRenderer.readOrder(file: Int32.max / 2, tie: 0, room: 4) == nil)
    }

    @Test func movesWithTimeAndSaysWhenNothingHasChanged() throws {
        let moving = ASSRenderer.Event(line: "0,0,Default,,0,0,0,,{\\an7\\move(0,0,320,0)\\bord0\\shad0\\p1}m 0 0 l 64 0 64 36 0 36", start: 0, end: 2)
        let renderer = try renderer([moving])

        let early = try #require(drawn(renderer.rendered(at: 0.5, frameSize: frame)))
        let later = try #require(drawn(renderer.rendered(at: 0.516, frameSize: frame)))
        // A 16th of the way from 0 to 320, then a refresh later.
        let earlyStart = try #require(inkStart(of: early, row: 18))
        let laterStart = try #require(inkStart(of: later, row: 18))
        #expect(abs(earlyStart - 80) <= 1)
        #expect(laterStart > earlyStart)
        guard case .unchanged = renderer.rendered(at: 0.516, frameSize: frame) else {
            Issue.record("Drew the same frame again")
            return
        }
    }

    @Test func drawsTextInASystemFontWhereTheFileHasNone() throws {
        let line = ASSRenderer.Event(line: "0,0,Default,,0,0,0,,Hello", start: 0, end: 2)

        #expect(drawn(try renderer([line]).rendered(at: 1, frameSize: frame)) != nil)
    }

    @MainActor
    @Test func presentsAFrameWhereItGoesTheRightWayUp() throws {
        let frame = try #require(drawn(try renderer([box]).rendered(at: 2, frameSize: frame)))
        let presenter = try #require(ASSSubtitlesView.Presenter(layer: CAMetalLayer()))
        let device = try #require(MTLCreateSystemDefaultDevice())
        let target = try drawnOnTheGPU(frame, width: 640, height: 360, by: presenter, on: device)

        func bgra(x: Int, y: Int) -> [UInt8] {
            var pixel = [UInt8](repeating: 0, count: 4)
            target.getBytes(&pixel, bytesPerRow: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
            return pixel
        }
        #expect(bgra(x: 1, y: 1) == [0, 0, 255, 255])
        #expect(bgra(x: 32, y: 34) == [0, 0, 255, 255])
        #expect(bgra(x: 32, y: 40) == [0, 0, 0, 0])
        #expect(bgra(x: 70, y: 18) == [0, 0, 0, 0])
    }

    /// `frame` drawn by `presenter` into a clear texture `width` by `height`.
    func drawnOnTheGPU(_ frame: ASSRenderer.Frame, width: Int, height: Int, by presenter: ASSSubtitlesView.Presenter,
                       on device: any MTLDevice) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: ASSSubtitlesView.Presenter.pixelFormat, width: width, height: height, mipmapped: false
        )
        descriptor.storageMode = .shared
        descriptor.usage = [.renderTarget, .shaderRead]
        let target = try #require(device.makeTexture(descriptor: descriptor))
        let buffer = try #require(device.makeCommandQueue()?.makeCommandBuffer())
        presenter.encode(frame, into: target, with: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        return target
    }

    @MainActor
    @Test func drawsOnTheGPUAsTheImagesAreLaidOverEachOther() throws {
        // Soft edges, an outline, a shadow and see-through fill, overlapping.
        let events = [
            ASSRenderer.Event(line: "0,0,Default,,0,0,0,,{\\an7\\pos(20,20)\\bord4\\shad3\\blur2\\3c&H00FFFF&\\4c&HFF0000&\\4a&H40&}Karaoke", start: 0, end: 2),
            ASSRenderer.Event(line: "1,0,Default,,0,0,0,,{\\an7\\pos(60,30)\\bord2\\shad0\\1a&H80&\\c&H0080FF&}Karaoke", start: 0, end: 2),
        ]
        let frame = try #require(drawn(try renderer(events).rendered(at: 1, frameSize: frame)))
        let presenter = try #require(ASSSubtitlesView.Presenter(layer: CAMetalLayer()))
        let device = try #require(MTLCreateSystemDefaultDevice())
        let target = try drawnOnTheGPU(frame, width: 640, height: 360, by: presenter, on: device)
        var drawn = [UInt8](repeating: 0, count: 640 * 360 * 4)
        target.getBytes(&drawn, bytesPerRow: 640 * 4, from: MTLRegionMake2D(0, 0, 640, 360), mipmapLevel: 0)
        let canvas = Canvas(frame)

        var largestDifference = 0
        for y in 0..<360 {
            for x in 0..<640 {
                let expected = canvas.color(x: x, y: y)
                let index = (y * 640 + x) * 4
                // BGRA against RGBA.
                let got = [drawn[index + 2], drawn[index + 1], drawn[index], drawn[index + 3]]
                largestDifference = max(largestDifference, zip(expected, got).map { abs(Int($0) - Int($1)) }.max()!)
            }
        }
        #expect(frame.images.count > 4)
        #expect(largestDifference <= 1)
    }

    @Test func readsWhereATimebaseIsWhenAFrameShows() throws {
        var made: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: nil, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &made)
        let timebase = try #require(made)
        CMTimebaseSetTime(timebase, time: CMTime(seconds: 10, preferredTimescale: 600))
        CMTimebaseSetRate(timebase, rate: 1)

        let ahead = try #require(SubtitlesViewModel.seconds(of: timebase, atHostTime: CACurrentMediaTime() + 0.5))
        #expect(abs(ahead - 10.5) < 0.05)
        CMTimebaseSetRate(timebase, rate: 0)
        let paused = try #require(SubtitlesViewModel.seconds(of: timebase, atHostTime: CACurrentMediaTime() + 0.5))
        #expect(abs(paused - 10) < 0.05)
    }
}
