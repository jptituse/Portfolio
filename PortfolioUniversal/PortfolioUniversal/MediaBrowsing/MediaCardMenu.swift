import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// What a card's context menu offers, on a long press, a secondary click or Control-click: an item on the
/// server's Play or Resume, Start from the Beginning while there's somewhere to resume from, and Mark as
/// Watched or Unwatched; a title beyond the server's Request; then its page.
struct MediaCardMenu: View {
    let card: MediaCardViewModel
    /// Opens Request's choices where the menu was shown (#100). Without it, Request opens the title's
    /// page, where they are.
    var request: (() -> Void)?

    @Environment(\.openPage) private var openPage
    @Environment(\.playItem) private var playItem
    @Environment(\.markWatched) private var markWatched
    @Environment(\.requestsServerName) private var serverName
    @Environment(\.cardExpansion) private var expansion

    var body: some View {
        if card.canPlay {
            Button(card.playLabel, systemImage: "play.fill") {
                expansion?.collapseAtOnce()
                playItem(card.item, from: card.playStart)
            }
            if card.canResume {
                Button("Start from the Beginning", systemImage: "arrow.counterclockwise") {
                    expansion?.collapseAtOnce()
                    playItem(card.item, from: .beginning)
                }
            }
        }
        if card.canMarkWatched {
            Button(card.watchedActionTitle, systemImage: card.watchedActionSymbol) {
                Task { await markWatched(!card.isWatched, card.item) }
            }
        }
        if card.isRequestable {
            let actions = card.requestActions(serverName: serverName)
            Button(actions.title, systemImage: "plus.circle") {
                if let request { request() } else { openPage(card) }
            }
            .disabled(!actions.isEnabled)
        }
        Divider()
        Button(card.pageActionTitle, systemImage: "info.circle") {
            openPage(card)
        }
    }
}
