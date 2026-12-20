import SwiftUI

/// Text cut short after a few lines, with More after it once it is, which opens it whole in a popover
/// (`MediaDetailPanelView`), as the TV app's MORE does: an item's overview, someone's biography.
struct ExpandableTextView: View {
    let text: Text
    let lineLimit: Int
    /// What More opens.
    let panel: MediaDetailPanel
    /// Where its lines and More sit: centered under someone's picture on an iPhone.
    var alignment: HorizontalAlignment = .leading

    /// How tall the text is cut short, and whole, to tell whether it's cut short.
    @State private var shownHeight: CGFloat = 0
    @State private var wholeHeight: CGFloat = 0
    @State private var showsPanel = false

    var body: some View {
        VStack(alignment: alignment, spacing: Metrics.spacing) {
            text
                .lineLimit(lineLimit)
                .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { shownHeight = $0 }
                // The whole text at the same width, unseen, to measure.
                .background(alignment: .topLeading) {
                    text
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { wholeHeight = $0 }
                        .accessibilityHidden(true)
                }
            if wholeHeight > shownHeight + Metrics.tolerance {
                Button("More") { showsPanel = true }
                    .buttonStyle(.plain)
                    .font(.app(.subheadline).bold())
                    .popover(isPresented: $showsPanel) {
                        MediaDetailPanelView(panel: panel)
                    }
            }
        }
    }
}

extension ExpandableTextView {
    struct Metrics {
        /// Between its text and More: 6, from 4, with the details around it relaxed (mine).
        static let spacing: CGFloat = 6
        /// How much taller the whole text can be and still count as whole, for rounding.
        static let tolerance: CGFloat = 1
    }
}
