import PortfolioSharedUI
import SwiftUI

/// A column of facts at a page's end, such as Information: its title, then each fact's label in gray over
/// its value, a long one cut short. Clicking or tapping it opens it whole in a popover.
struct MediaDetailFactsColumnView: View {
    let column: MediaDetailViewModel.Column

    @State private var showsPanel = false

    var body: some View {
        Button { showsPanel = true } label: {
            VStack(alignment: .leading, spacing: Metrics.factSpacing) {
                Text(column.title)
                    .font(.app(.headline))
                    .padding(.bottom, Metrics.titleSpacing)
                ForEach(column.facts) { fact in
                    VStack(alignment: .leading, spacing: Metrics.labelSpacing) {
                        Text(fact.label)
                            .foregroundStyle(.secondary)
                        Text(fact.value)
                            .lineLimit(Metrics.valueLineLimit)
                    }
                    .font(.app(.subheadline))
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows every fact whole")
        .popover(isPresented: $showsPanel) {
            MediaDetailPanelView(panel: .column(column))
        }
    }
}

extension MediaDetailFactsColumnView {
    struct Metrics {
        static let titleSpacing: CGFloat = 2
        static let factSpacing: CGFloat = 12
        static let labelSpacing: CGFloat = 2
        static let valueLineLimit = 3
    }
}
