import PortfolioSharedUI
import SwiftUI

/// Lines of a label and names, labels dimmer, as a full-screen card's credits are on the TV: "Starring"
/// and "Director", or a request's "Requested by" and "Quality Profile".
struct DetailCreditLinesView: View {
    let lines: [MediaDetailInfoViewModel.CreditLine]

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.lineSpacing) {
            ForEach(lines, id: \.self) { line in
                Text("\(Text(line.label).foregroundStyle(.secondary)) \(line.names)")
                    .lineLimit(Metrics.lineLimit)
            }
        }
        .font(.app(.subheadline))
        .accessibilityElement(children: .combine)
        // They arrive with the item's details.
        .animation(DetailInfoLineView.Metrics.detailsFade, value: lines)
    }
}

extension DetailCreditLinesView {
    struct Metrics {
        static let lineSpacing: CGFloat = 4
        static let lineLimit = 2
    }
}
