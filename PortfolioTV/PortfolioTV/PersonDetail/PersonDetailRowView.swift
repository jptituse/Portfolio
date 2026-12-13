import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A row of what someone is in, on their page: titled, scrolling sideways to the screen's edges, as an
/// item page's. Not lazy, as Home's rows aren't: the posters past those drawn are space of their own
/// size, so it lays out exactly as it would. Coming into it lands on the poster focus left there, else
/// its first.
///
/// It's equal to another for the same row with the same poster left behind, so the page drawing itself
/// again as focus moves, which it does, doesn't build both rows again, every poster of every movie and
/// show they're in enumerated afresh on each press.
struct PersonDetailRowView: View, Equatable {
    let viewModel: PersonDetailViewModel
    let row: PersonDetailViewModel.Row
    let expansion: MediaCardExpansionViewModel
    var focus: FocusState<PersonDetailFocus?>.Binding
    /// The poster focus left in the row, which coming back into it lands on.
    let posterLeftBehind: MediaItem.ID?

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.viewModel === rhs.viewModel && lhs.expansion === rhs.expansion && lhs.row == rhs.row
            && lhs.posterLeftBehind == rhs.posterLeftBehind
    }

    var body: some View {
        let cards = viewModel.cards(in: row)
        VStack(alignment: .leading, spacing: Metrics.titleSpacing + Metrics.posterLiftRoom) {
            Text(viewModel.title(of: row))
                .font(Metrics.rowTitleFont)
                .vibrantTitle()
                .padding(.horizontal, Metrics.margin)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Metrics.itemSpacing) {
                    ForEach(Array(cards.enumerated()), id: \.element.item.id) { index, card in
                        if viewModel.isDrawn(index, in: row) {
                            poster(card)
                        } else {
                            Color.clear
                                .frame(width: Metrics.posterSize.width, height: Metrics.posterSize.height)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .contentMargins(.horizontal, Metrics.margin, for: .scrollContent)
        }
        .focusSection()
        .defaultFocus(focus, (posterLeftBehind ?? cards.first?.item.id).map(PersonDetailFocus.poster), priority: .userInitiated)
    }

    /// A poster, which grows to full screen when selected, as an item page's Related row's.
    private func poster(_ card: MediaCardViewModel) -> some View {
        Button {
            expansion.select(card)
        } label: {
            MediaCardView(viewModel: card)
                .frame(width: Metrics.posterSize.width, height: Metrics.posterSize.height)
                .posterLift(size: Metrics.posterSize)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    expansion.posterMoved(card.item.id, to: frame)
                }
        }
        .buttonStyle(MediaCardButtonStyle())
        // Hidden under its card while that's open, as faint as still takes focus, for its card to hand
        // focus back to.
        .opacity(expansion.item == card.item.id ? MediaCardExpansionViewModel.hiddenPosterOpacity : 1)
        .focused(focus, equals: .poster(card.item.id))
        .environment(\.viewState, .root)
        .accessibilityIdentifier("person.poster")
        .accessibilityLabel(card.item.name)
    }

    private typealias Metrics = PersonDetailPageView.Metrics
}
