import PortfolioSharedUI
import SwiftUI

/// The whole of a text a page cuts short, in a popover on iPad and Mac, which an iPhone shows as a sheet:
/// its title, its subtitle, then the text or each fact. It's as tall as what it holds, up to a point,
/// past which it scrolls.
struct MediaDetailPanelView: View {
    let panel: MediaDetailPanel

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                content
            }
        }
        // A popover's own width; a sheet's, on an iPhone, as it's narrower.
        .frame(idealWidth: Metrics.width, maxWidth: Metrics.width)
        .frame(maxHeight: Metrics.maxHeight)
        // At the top of a sheet taller than it.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            VStack(alignment: .leading, spacing: Metrics.subtitleSpacing) {
                Text(panel.title)
                    .font(.app(.title2))
                    .bold()
                if let subtitle = panel.subtitle {
                    Text(subtitle)
                        .font(.app(.subheadline))
                        .foregroundStyle(.secondary)
                }
            }
            if let text = panel.text {
                Text(text)
                    .textSelection(.enabled)
            }
            ForEach(panel.facts) { fact in
                VStack(alignment: .leading, spacing: Metrics.labelSpacing) {
                    Text(fact.label)
                        .font(.app(.subheadline))
                        .foregroundStyle(.secondary)
                    Text(fact.value)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Metrics.padding)
    }
}

extension MediaDetailPanelView {
    struct Metrics {
        static let width: CGFloat = 440
        static let maxHeight: CGFloat = 600
        static let padding: CGFloat = 24
        static let spacing: CGFloat = 16
        static let subtitleSpacing: CGFloat = 4
        static let labelSpacing: CGFloat = 2
    }
}
