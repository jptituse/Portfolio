import SwiftUI

/// A grid of cells of one shape that fills the width, as Apple's apps lay out posters on iPhone, iPad and
/// Mac: as many columns as fit, each as wide as fills the row (`PosterGridLayout`), more of them on a
/// wider window. Only the cells on screen are made, each handed its size. A library's, Discover's and
/// Search's posters, and the people Search finds.
struct PosterGridView<Data: RandomAccessCollection, ID: Hashable, Cell: View>: View {
    let data: Data
    let id: KeyPath<Data.Element, ID>
    /// The cells' shape, width over height.
    let aspectRatio: CGFloat
    let cell: (Data.Element, CGSize) -> Cell
    /// Told the cells' size whenever it changes, once it's known (`onCellSizeChange(perform:)`).
    private var cellSizeChanged: ((CGSize) -> Void)?

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @State private var width: CGFloat = 0

    init(_ data: Data, id: KeyPath<Data.Element, ID>, aspectRatio: CGFloat, @ViewBuilder cell: @escaping (Data.Element, CGSize) -> Cell) {
        self.data = data
        self.id = id
        self.aspectRatio = aspectRatio
        self.cell = cell
    }

    var body: some View {
        let layout = PosterGridLayout(width: width, aspectRatio: aspectRatio, minimumPosterWidth: minimumPosterWidth, spacing: Metrics.spacing)
        LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(layout.cellSize.width), spacing: layout.spacing, alignment: .top), count: layout.columnCount),
            alignment: .leading,
            spacing: Metrics.rowSpacing
        ) {
            if layout.isMeasured {
                ForEach(data, id: id) { element in
                    cell(element, layout.cellSize)
                }
            }
        }
        // As narrow as it's offered, not as wide as its columns: its columns follow its width, so without
        // that its least width was its width, and a window, as the sidebar opened, grew rather than
        // narrow it (the owner saw it).
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .onChange(of: layout.cellSize, initial: true) { _, size in
            if size != .zero { cellSizeChanged?(size) }
        }
    }

    /// Tells `action` the cells' size whenever it changes, once it's known: a library sizes the posters
    /// it loads ahead by it.
    func onCellSizeChange(perform action: @escaping (CGSize) -> Void) -> Self {
        var grid = self
        grid.cellSizeChanged = action
        return grid
    }

    /// How narrow a 2:3 poster may be: three to a row on an iPhone, more on an iPad or a Mac (mine).
    private var minimumPosterWidth: CGFloat {
        #if os(macOS)
        Metrics.macPosterWidth
        #else
        horizontalSizeClass == .compact ? Metrics.compactPosterWidth : Metrics.regularPosterWidth
        #endif
    }
}

extension PosterGridView where Data.Element: Identifiable, ID == Data.Element.ID {
    init(_ data: Data, aspectRatio: CGFloat, @ViewBuilder cell: @escaping (Data.Element, CGSize) -> Cell) {
        self.init(data, id: \.id, aspectRatio: aspectRatio, cell: cell)
    }
}

extension PosterGridView {
    struct Metrics {
        // Bigger and roomier at the owner's ask, from 105, 150 and 160 wide, 20 (12) apart and rows 24
        // (16) apart; the amounts mine.
        static var compactPosterWidth: CGFloat { 125 }
        static var regularPosterWidth: CGFloat { 180 }
        static var macPosterWidth: CGFloat { 190 }
        static var spacing: CGFloat {
            #if os(macOS)
            28
            #else
            18
            #endif
        }
        static var rowSpacing: CGFloat {
            #if os(macOS)
            36
            #else
            26
            #endif
        }
    }
}
