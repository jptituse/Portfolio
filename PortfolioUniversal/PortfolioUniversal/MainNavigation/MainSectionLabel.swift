import SwiftUI
#if os(iOS)
import UIKit
#endif

/// A section's title and symbol, as its tab or sidebar row shows them. While an iPhone offers its sidebar
/// the symbol is outlined (`isOutlined`), as a Mac's and an iPad's sidebars draw them (the owner's ask):
/// an iPhone's sidebar, like any tab bar, fills a system symbol by its name whatever it's given (seen in
/// the simulator: `symbolVariant(.none)`, the `symbolVariants` environment and a `UIImage` of the symbol
/// all came out filled), so there it's a picture of the outline (`outlinedSymbol(_:dynamicTypeSize:)`),
/// drawn for the sidebar's rows. A tab bar with no sidebar keeps the system's filled symbols (the
/// owner's ask).
struct MainSectionLabel: View {
    let section: MainSection
    /// Whether the symbol is drawn outlined.
    var isOutlined = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        #if os(iOS)
        if isOutlined, let image = Self.outlinedSymbol(section.systemImage, dynamicTypeSize: dynamicTypeSize) {
            Label {
                Text(section.title)
            } icon: {
                Image(uiImage: image)
            }
        } else {
            Label(section.title, systemImage: section.systemImage)
        }
        #else
        Label(section.title, systemImage: section.systemImage)
        #endif
    }

    #if os(iOS)
    /// Pictures already drawn, by symbol and text size.
    private static var outlines: [String: UIImage] = [:]

    /// The symbol, outlined, drawn as a template picture as an iPhone's sidebar draws its symbols: at
    /// the body text style's size, large scale, centered in a column its titles follow (measured at
    /// the default text size: its house's view was 30⅔ by 26⅓ points, a body large-scale symbol's
    /// size, every symbol was centered 14 points past where it draws a picture, and every title began
    /// 10⅓ points past a picture's end, so a picture 28 points wide lines up with both).
    ///
    /// The sidebar lays a symbol out by its alignment rect and a picture whole, so a picture is only as
    /// tall as its glyph's ink: a row is its picture's height and 21 points, at least (measured), so a
    /// picture of the whole symbol grew each row about 5 points, and one cut to the alignment rect cut
    /// off the top of Discover's sparkles. A glyph taller than a row leaves room for is drawn a little
    /// smaller.
    static func outlinedSymbol(_ name: String, dynamicTypeSize: DynamicTypeSize) -> UIImage? {
        let category = UIContentSizeCategory(dynamicTypeSize)
        let key = "\(name) \(category.rawValue)"
        if let drawn = outlines[key] { return drawn }
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        let pointSize = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits).pointSize
        let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular, scale: .large)
        guard let symbol = UIImage(systemName: name, withConfiguration: configuration)?
            .withTintColor(.black, renderingMode: .alwaysOriginal),
              let ink = inkBounds(of: symbol) else { return nil }
        let ratio = pointSize / Metrics.bodySize
        let scale = min(1, Metrics.tallestGlyph * ratio / ink.height)
        // The column grows with the text; a glyph wider than it keeps its own width.
        let size = CGSize(width: max(Metrics.columnWidth * ratio, ink.width * scale), height: ink.height * scale)
        let picture = UIGraphicsImageRenderer(size: size).image { context in
            context.cgContext.translateBy(x: size.width / 2, y: size.height / 2)
            context.cgContext.scaleBy(x: scale, y: scale)
            symbol.draw(at: CGPoint(x: -ink.midX, y: -ink.midY))
        }
        .withRenderingMode(.alwaysTemplate)
        outlines[key] = picture
        return picture
    }

    /// Where a picture has any ink, in points.
    private static func inkBounds(of symbol: UIImage) -> CGRect? {
        let format = UIGraphicsImageRendererFormat.preferred()
        let drawn = UIGraphicsImageRenderer(size: symbol.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: symbol.size))
            symbol.draw(at: .zero)
        }
        guard let image = drawn.cgImage else { return nil }
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 255, count: width * height)
        let painted: Bool = pixels.withUnsafeMutableBytes { bytes in
            guard let gray = CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            gray.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard painted else { return nil }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[y * width + x] < Metrics.inkThreshold {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX else { return nil }
        let pixel = 1 / drawn.scale
        return CGRect(x: CGFloat(minX) * pixel, y: CGFloat(minY) * pixel, width: CGFloat(maxX - minX + 1) * pixel, height: CGFloat(maxY - minY + 1) * pixel)
    }
    #endif
}

extension MainSectionLabel {
    struct Metrics {
        #if os(macOS)
        /// A Mac's sidebar's titles, set around the tab view: a size down from the app's body, which they
        /// took (the owner's ask: "a bit smaller"; 15 points, mine).
        static let rowFont = Font.app(.subheadline)
        /// Its sections' headers, smaller again and medium (the owner's ask).
        static let sectionHeaderFont = Font.app(.caption2).weight(.medium)
        #endif
        /// The column an iPhone's sidebar centers its symbols in, at the body text style's default
        /// size (measured).
        static let columnWidth: CGFloat = 28
        static let bodySize: CGFloat = 17
        /// The tallest a picture can be without its row growing, at that size: a row's least height,
        /// less the 21 points it adds to a picture (measured).
        static let tallestGlyph: CGFloat = 21.5
        /// How dark a pixel must be to count as ink.
        static let inkThreshold: UInt8 = 250
    }
}
