import PortfolioSharedUI
import SwiftUI

/// When an item's from and how long it is, or how much is left of it, then its file's format, boxed and
/// small: "2016 · 1h 12m left  4K  Dolby Vision".
struct DetailInfoLineView: View {
    let card: MediaCardViewModel

    var body: some View {
        let info = card.detailInfo.info(timeLeft: card.canResume ? card.timeLeftLabel : nil)
        let badges = card.detailInfo.badges
        if info != nil || !badges.isEmpty {
            HStack(spacing: Metrics.spacing) {
                if let info {
                    Text(info)
                }
                ForEach(badges, id: \.self) { badge in
                    DetailBadgeView(label: badge)
                }
            }
            .font(.app(.subheadline))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            // They arrive with the item's details.
            .animation(Metrics.detailsFade, value: badges)
        }
    }
}

extension DetailInfoLineView {
    struct Metrics {
        static let spacing: CGFloat = 8
        static var detailsFade: Animation { .easeOut(duration: 0.3) }
    }
}
