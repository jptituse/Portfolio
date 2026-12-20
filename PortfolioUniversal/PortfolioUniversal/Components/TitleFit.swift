import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// A title drawn as large as fits a width: on one line where that's at least `minimumSize`, else on two,
/// broken at the space that leaves them most even, else wrapped at `minimumSize`, and never so large its
/// lines are taller than `maximumHeight`. A collection's name fills its description's width this way
/// (`CollectionRowDescriptionView`). Every rule here is mine.
nonisolated struct TitleFit: Equatable {
    /// The lines, as broken here; one if it's left to wrap.
    let lines: [String]
    let size: CGFloat
    /// Whether it's left to wrap at `minimumSize`, too long for two lines.
    let wraps: Bool

    var text: String { lines.joined(separator: "\n") }

    /// - Parameter width: how wide `text` is, set at a size of 1, as the system font in bold sets it.
    init(_ title: String, in available: CGFloat, minimumSize: CGFloat, maximumHeight: CGFloat, width: (String) -> CGFloat = TitleFit.boldWidth(of:)) {
        let available = available * Metrics.slack
        let oneLine = available / max(width(title), .leastNonzeroMagnitude)
        if oneLine >= minimumSize {
            self.init(lines: [title], size: min(oneLine, Self.largest(lines: 1, in: maximumHeight)), wraps: false)
            return
        }
        let words = title.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        let best = (1..<max(words.count, 1))
            .map { split in
                [words[..<split].joined(separator: " "), words[split...].joined(separator: " ")]
            }
            .map { lines in (lines, available / max(lines.map(width).max() ?? 0, .leastNonzeroMagnitude)) }
            .max { $0.1 < $1.1 }
        if let (lines, size) = best, size >= minimumSize {
            self.init(lines: lines, size: min(size, Self.largest(lines: 2, in: maximumHeight)), wraps: false)
        } else {
            self.init(lines: [title], size: minimumSize, wraps: true)
        }
    }

    private init(lines: [String], size: CGFloat, wraps: Bool) {
        self.lines = lines
        self.size = size.rounded(.down)
        self.wraps = wraps
    }

    /// The largest size `lines` lines fit `height` at, never under 1.
    private static func largest(lines: Int, in height: CGFloat) -> CGFloat {
        max(height / (Metrics.lineHeight * CGFloat(lines)), 1)
    }

    /// How wide `text` is in the system font in bold at a size of 1, measured at 100, where it uses the
    /// display design titles this large do.
    static func boldWidth(of text: String) -> CGFloat {
        #if canImport(UIKit)
        let font = UIFont.systemFont(ofSize: Metrics.measuredSize, weight: .bold)
        #else
        let font = NSFont.systemFont(ofSize: Metrics.measuredSize, weight: .bold)
        #endif
        return (text as NSString).size(withAttributes: [.font: font]).width / Metrics.measuredSize
    }

    enum Metrics {
        /// A little short of the width, so rounding never makes it wrap (mine).
        static let slack: CGFloat = 0.97
        static let measuredSize: CGFloat = 100
        /// A bold line's height for its size, about.
        static let lineHeight: CGFloat = 1.2
    }
}
