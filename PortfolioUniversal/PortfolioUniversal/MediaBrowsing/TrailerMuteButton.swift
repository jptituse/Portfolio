import PortfolioSharedUI
import SwiftUI

/// Mutes or unmutes the trailer playing in a card (the owner's asks: on the card the pointer widens, then
/// wherever trailers play, so on iPhone and iPad too), which is Settings' Mute Previews, so trailers that
/// play next follow it too (mine). It shows only while the card's trailer plays, and `isShown`.
struct TrailerMuteButton: View {
    let card: MediaCardViewModel
    var isShown = true

    @Environment(\.trailerPreviews) private var trailers

    var body: some View {
        if let trailers {
            let isMuted = trailers.isMuted
            let shows = card.showsTrailer && isShown
            Button {
                trailers.setMuted(!isMuted)
            } label: {
                Label(isMuted ? "Unmute" : "Mute", systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .contentTransition(.symbolEffect(.replace))
            }
            .labelStyle(.roundIcon)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .help(isMuted ? "Unmute" : "Mute")
            .opacity(shows ? 1 : 0)
            .allowsHitTesting(shows)
            .accessibilityHidden(!shows)
            .accessibilityIdentifier("trailer.mute")
            // Light over the art, whatever the page's appearance.
            .environment(\.colorScheme, .dark)
        }
    }
}
