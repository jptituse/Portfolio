import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import PortfolioSharedUI

/// A photo someone chose for their picture, made what their server keeps.
struct ProfilePhotoTests {
    @Test func aWidePhotoBecomesItsMiddleSquareAtMost512Across() throws {
        // Red on the left third, green in the middle, blue on the right third.
        let photo = try Self.png(width: 900, height: 600)

        let square = try #require(ProfilePhoto.squarePNG(from: photo))

        #expect(Self.size(of: square) == CGSize(width: 512, height: 512))
        // The middle square is the green third and a little of each side's (decoding moves colors a
        // little).
        let colors = try Self.colors(of: square)
        #expect(colors.middle[1] > 200 && colors.middle[0] < 40 && colors.middle[2] < 40)
        #expect(colors.leftEdge[0] > 200)
        #expect(colors.rightEdge[2] > 200)
    }

    @Test func aSmallPhotoIsntMadeLarger() throws {
        let square = try #require(ProfilePhoto.squarePNG(from: try Self.png(width: 300, height: 200)))

        #expect(Self.size(of: square) == CGSize(width: 200, height: 200))
    }

    @Test func whatIsntAnImageGivesNothing() {
        #expect(ProfilePhoto.squarePNG(from: Data("not a picture".utf8)) == nil)
    }

    // MARK: Photos

    /// A PNG of `width` by `height`, its thirds red, green and blue from left to right.
    static func png(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let third = CGFloat(width) / 3
        for (index, color) in [CGColor(red: 1, green: 0, blue: 0, alpha: 1), CGColor(red: 0, green: 1, blue: 0, alpha: 1), CGColor(red: 0, green: 0, blue: 1, alpha: 1)].enumerated() {
            context.setFillColor(color)
            context.fill(CGRect(x: CGFloat(index) * third, y: 0, width: third, height: CGFloat(height)))
        }
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    static func size(of png: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return CGSize(width: image.width, height: image.height)
    }

    /// The red, green and blue in the middle of `png`'s middle row and at its two ends.
    static func colors(of png: Data) throws -> (leftEdge: [UInt8], middle: [UInt8], rightEdge: [UInt8]) {
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        func pixel(_ x: Int) -> [UInt8] {
            let offset = ((height / 2) * width + x) * 4
            return Array(pixels[offset..<offset + 3])
        }
        return (pixel(1), pixel(width / 2), pixel(width - 2))
    }
}
