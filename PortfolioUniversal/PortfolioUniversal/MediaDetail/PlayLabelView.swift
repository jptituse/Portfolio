import PortfolioSharedUI
import SwiftUI

/// Play's label: a play icon and "Play", or, where the user left off, a play icon, a bar of how far along
/// they are and the time remaining ("1h 12m"), as Apple's TV app's resume button has it. It reads
/// "Resume" to accessibility, with the time left. Without the item's length, it reads "Resume" on screen
/// too. Without its bar (`showsProgress`), it's the play icon and the time left, as narrow as it gets.
struct PlayLabelView: View {
    let card: MediaCardViewModel
    /// Whether it shows the bar of how far along they are.
    var showsProgress = true

    var body: some View {
        if card.canResume, let progress = card.progress, let remaining = card.timeRemainingLabel {
            HStack(spacing: Metrics.spacing) {
                Image(systemName: "play.fill")
                if showsProgress {
                    // Hierarchical styles, so the bar takes the label's color.
                    Capsule()
                        .fill(.tertiary)
                        .frame(width: Metrics.barWidth, height: Metrics.barHeight)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(.primary)
                                .frame(width: Metrics.barWidth * progress)
                        }
                }
                Text(remaining)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(card.playLabel)
            .accessibilityValue(card.timeLeftLabel ?? remaining)
        } else {
            Label(card.playLabel, systemImage: "play.fill")
        }
    }
}

extension PlayLabelView {
    struct Metrics {
        static let spacing: CGFloat = 8
        static let barWidth: CGFloat = 36
        static let barHeight: CGFloat = 4
    }
}
