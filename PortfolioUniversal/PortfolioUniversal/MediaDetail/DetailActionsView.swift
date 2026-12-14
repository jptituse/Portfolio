import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// An item's actions at the top of its page, as the TV's full-screen card has them: Play, or where the
/// user left off, how far along they are and the time left (`PlayLabelView`), then, as round glass
/// buttons, Start from the Beginning while there's somewhere to resume from, Mark as Watched or
/// Unwatched, the profile's own rating, and Add to My Watchlist. As they come into use,
/// they ask where the item plays from, so Play starts sooner.
///
/// Play always shows its whole label, the time left too (the owner's ask: it was squeezed): where it
/// wouldn't fit beside the round buttons, as on an iPhone held upright, it takes a line of its own over
/// them.
struct DetailActionsView: View {
    let card: MediaCardViewModel

    @Environment(\.playItem) private var play
    @Environment(\.markWatched) private var markWatched
    @Environment(\.preparePlayback) private var preparePlayback
    @Environment(\.profilePreferences) private var preferences

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Metrics.spacing) {
                playButton(maxWidth: Metrics.playMaxWidth)
                    .layoutPriority(1)
                roundButtons
            }
            VStack(spacing: Metrics.spacing) {
                playButton(maxWidth: .infinity)
                HStack(spacing: Metrics.spacing) { roundButtons }
            }
        }
        .controlSize(.actions)
        .onAppear { preparePlayback(card.item) }
    }

    private func playButton(maxWidth: CGFloat) -> some View {
        Button {
            play(card.item, from: card.playStart)
        } label: {
            PlayLabelView(card: card)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: Metrics.playMinWidth, maxWidth: maxWidth)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
    }

    private var roundButtons: some View {
        Group {
            if card.canResume {
                Button("Start from the Beginning", systemImage: "arrow.counterclockwise") {
                    play(card.item, from: .beginning)
                }
                .help("Start from the Beginning")
            }
            if card.canMarkWatched {
                WatchedButton(card: card) {
                    Task { await markWatched(!card.isWatched, card.item) }
                }
            }
            if let preferences {
                MediaDetailRatingView(viewModel: MediaDetailRatingViewModel(item: card.item, preferences: preferences))
                    .menuStyle(.button)
            }
            // FIXME: Add the item to the user's "My Watchlist" playlist, and show it's there (#39).
            Button("Add to My Watchlist", systemImage: "plus") {}
                .disabled(true)
                .help("Add to My Watchlist")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }
}

extension DetailActionsView {
    struct Metrics {
        static let spacing: CGFloat = 10
        /// Play takes what's left beside the round buttons, within reason: as wide as Apple's TV app's
        /// on a wide window, and never narrower than its label.
        static let playMinWidth: CGFloat = 96
        static let playMaxWidth: CGFloat = 200
    }
}
