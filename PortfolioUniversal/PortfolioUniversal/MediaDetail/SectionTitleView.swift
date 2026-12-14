import SwiftUI

/// A page's section's title, as a shelf's (`ShelfView`): "Cast & Crew", "About".
struct SectionTitleView: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.app(.title2))
            .bold()
            .padding(.horizontal, ShelfView.Metrics.margin)
            .accessibilityAddTraits(.isHeader)
    }
}
