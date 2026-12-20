import PortfolioSharedUI
import SwiftUI

/// The block at a page's end, as the TV's: Information, Languages, Accessibility and the file, side by side
/// on a band of glass as wide as the window allows (the owner's ask: "the platters and special areas inside
/// the detail view should also get the glass treatment"; it was a faint gray), wrapping under each other
/// as it narrows.
struct MediaDetailFactsView: View {
    let columns: [MediaDetailViewModel.Column]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Metrics.columnMinimumWidth), spacing: Metrics.columnSpacing, alignment: .topLeading)], alignment: .leading, spacing: Metrics.rowSpacing) {
            ForEach(columns) { column in
                MediaDetailFactsColumnView(column: column)
            }
        }
        .padding(.horizontal, ShelfView.Metrics.margin)
        .padding(.vertical, Metrics.verticalPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect)
    }
}

extension MediaDetailFactsView {
    struct Metrics {
        static let columnMinimumWidth: CGFloat = 220
        static let columnSpacing: CGFloat = 24
        static let rowSpacing: CGFloat = 28
        static let verticalPadding: CGFloat = 32
    }
}
