import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A photo someone chose for their picture on iPhone, iPad or Mac (the owner's ask: "allow users to
/// upload photos in the profile settings"), made what their server keeps: its middle square, upright as
/// it was taken, at most `pixels` across, as a PNG, which the server takes as `ProfilePicture`'s are.
/// Its own crop is left out: the system's photo picker has none on a Mac, and a picture shows in a
/// circle, which the middle square fills.
public enum ProfilePhoto {
    /// `data`, an image in any format ImageIO reads (HEIC, JPEG, PNG and others), as its middle square,
    /// no larger than it was, nor than `pixels` across; nil if it isn't an image.
    public static func squarePNG(from data: Data, pixels: Int = 512) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else {
            return nil
        }
        // Decoded no larger than it needs, its shorter side at most `pixels`, and turned upright.
        let shorter = min(width, height)
        let longer = max(width, height)
        let side = min(shorter, pixels)
        let decodedSize = Int((Double(longer) * Double(side) / Double(shorter)).rounded(.up))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: decodedSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let cropSide = min(image.width, image.height)
        let crop = CGRect(x: (image.width - cropSide) / 2, y: (image.height - cropSide) / 2, width: cropSide, height: cropSide)
        let outputSide = min(cropSide, pixels)
        guard let square = image.cropping(to: crop),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: outputSide, height: outputSide, bitsPerComponent: 8, bytesPerRow: 0,
                  space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(square, in: CGRect(x: 0, y: 0, width: outputSide, height: outputSide))
        let png = NSMutableData()
        guard let output = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, output, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return png as Data
    }
}
