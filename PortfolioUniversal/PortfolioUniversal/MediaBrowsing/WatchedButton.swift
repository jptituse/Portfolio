import PortfolioSharedUI
import SwiftUI

/// Mark as Watched as a round glass button among a card's or page's actions: a plain checkmark, since a
/// circled one sat in a circle inside the button's own (the owner's ask: "use the check without the
/// circle"). With no filled checkmark to say it's watched, the button fills with the accent color
/// once it is (mine), as a button that's on does. Its title says what it will do.
struct WatchedButton: View {
    let card: MediaCardViewModel
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Label(card.watchedActionTitle, systemImage: "checkmark")
        }
        .labelStyle(.roundIcon)
        .buttonBorderShape(.circle)
        .help(card.watchedActionTitle)
        .accessibilityValue(card.isWatched ? Text("Watched") : Text("Not Watched"))
        if card.isWatched {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.glass)
        }
    }
}
