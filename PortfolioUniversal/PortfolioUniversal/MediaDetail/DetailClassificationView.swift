import PortfolioSharedUI
import SwiftUI

/// What an item is, on one line, as the TV's details have it: critics' score beside a tomato, the
/// community's beside a star, its kind and genres, and its content rating, boxed.
struct DetailClassificationView: View {
    let info: MediaDetailInfoViewModel

    var body: some View {
        HStack(spacing: Metrics.spacing) {
            if let score = info.criticScore {
                MediaDetailInfoView.CriticScoreView(score: score, size: Metrics.tomatoSize)
            }
            if let rating = info.communityRating {
                HStack(spacing: Metrics.starSpacing) {
                    Image(systemName: "star.fill")
                        .foregroundStyle(.yellow)
                    Text(rating)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Rated \(rating) out of 10")
            }
            if !info.classification.isEmpty {
                Text(info.classification)
                    .lineLimit(1)
            }
            if let rating = info.contentRating {
                DetailBadgeView(label: rating)
            }
        }
        .font(.app(.subheadline).weight(.medium))
    }
}

extension DetailClassificationView {
    struct Metrics {
        static let spacing: CGFloat = 8
        static let starSpacing: CGFloat = 3
        static let tomatoSize: CGFloat = 14
    }
}
