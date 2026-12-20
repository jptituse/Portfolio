import PortfolioShared
import PortfolioSharedUI
import SwiftUI

extension View {
    /// Lets the posters in this view widen in place as the pointer rests on them
    /// (`CardExpansionViewModel`).
    func expandsCards(_ expansion: CardExpansionViewModel) -> some View {
        modifier(CardExpansion(expansion: expansion))
    }
}

extension EnvironmentValues {
    /// Where posters widen under the pointer: nil where they don't.
    @Entry var cardExpansion: CardExpansionViewModel?
}

struct CardExpansion: ViewModifier {
    let expansion: CardExpansionViewModel

    @Environment(\.trailerPreviews) private var trailers
    @Environment(\.prepareDetails) private var prepareDetails
    @Environment(\.preparePlayback) private var preparePlayback

    func body(content: Content) -> some View {
        content
            .environment(\.cardExpansion, expansion)
            .onAppear {
                expansion.trailers = trailers
                expansion.prepare = { [prepareDetails, preparePlayback] card in
                    prepareDetails(card)
                    preparePlayback(card.item)
                }
            }
            .onPageDisappear(perform: expansion.collapseAtOnce)
    }
}
