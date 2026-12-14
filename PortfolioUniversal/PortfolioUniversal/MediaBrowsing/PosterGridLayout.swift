import CoreGraphics

/// How a grid that fills the width lays out cells of one shape, as Apple's apps lay out posters on iPhone,
/// iPad and Mac: as many columns as fit at their least width, each as wide as fills the row, so the
/// posters grow with the window rather than leaving a gap at its edge (`PosterGridView`).
struct PosterGridLayout: Equatable {
    /// How many columns there are, at least one.
    let columnCount: Int
    /// Each cell's size, its column's width and as tall as its shape makes it.
    let cellSize: CGSize
    let spacing: CGFloat
    /// Whether the width is known, so the cells can be laid out: until it is, none are made, so no
    /// poster asks for its artwork at no size.
    let isMeasured: Bool

    /// - Parameters:
    ///   - width: the width the grid fills.
    ///   - aspectRatio: the cells' shape, width over height.
    ///   - minimumPosterWidth: how narrow a 2:3 poster may be; other shapes' cells are as tall
    ///     (`minimumWidth(aspectRatio:posterWidth:)`).
    ///   - spacing: between columns.
    init(width: CGFloat, aspectRatio: CGFloat, minimumPosterWidth: CGFloat, spacing: CGFloat) {
        self.spacing = spacing
        let minimum = Self.minimumWidth(aspectRatio: aspectRatio, posterWidth: minimumPosterWidth)
        guard width > 0, minimum > 0, aspectRatio > 0 else {
            columnCount = 1
            cellSize = .zero
            isMeasured = false
            return
        }
        let count = max(1, Int(((width + spacing) / (minimum + spacing)).rounded(.down)))
        // Whole points, so rounding never makes the row wider than the grid.
        let cellWidth = ((width - spacing * CGFloat(count - 1)) / CGFloat(count)).rounded(.down)
        columnCount = count
        cellSize = CGSize(width: cellWidth, height: (cellWidth / aspectRatio).rounded())
        isMeasured = true
    }

    /// The least width of a cell of `aspectRatio`: as tall as a 2:3 poster `posterWidth` wide, so a
    /// library of squares keeps about the size of one of movies; a wider shape a little shorter
    /// (`wideShare`), and no wider than a 16:9 still.
    static func minimumWidth(aspectRatio: CGFloat, posterWidth: CGFloat) -> CGFloat {
        let height = posterWidth / Metrics.posterAspectRatio
        return height * min(aspectRatio, Metrics.widestAspectRatio) * (aspectRatio > 1 ? Metrics.wideShare : 1)
    }

    /// The height of a poster of `aspectRatio` drawn as large as fits `cell`: as tall as the cell, unless
    /// it's wider than the cell's shape, when it's as wide, such as a music video's 16:9 still among
    /// movie posters, so the grid's columns stay even.
    static func posterHeight(aspectRatio: CGFloat, fitting cell: CGSize) -> CGFloat {
        guard aspectRatio > 0 else { return cell.height }
        return min(cell.height, (cell.width / aspectRatio).rounded(.down))
    }

    struct Metrics {
        static let posterAspectRatio: CGFloat = 2 / 3
        static let widestAspectRatio: CGFloat = 16 / 9
        /// How tall a wide cell is beside a poster's (mine): at a poster's whole height, a still is nearly
        /// three posters wide.
        static let wideShare: CGFloat = 0.9
    }
}
