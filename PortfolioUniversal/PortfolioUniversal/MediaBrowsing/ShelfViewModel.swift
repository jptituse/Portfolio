import Observation
import PortfolioShared
import PortfolioSharedUI

/// A row of posters, a shelf, as Apple's apps on iPhone, iPad and Mac lay out a row: scrolled by hand,
/// never opening into a carousel. It keeps one card per item, so a row loaded again keeps its cards
/// and what they've found, as the TV's rows do.
@MainActor
@Observable
final class ShelfViewModel: Identifiable {
    private(set) var group: RelatedMediaGroup
    private(set) var cards: [MediaCardViewModel] = []

    @ObservationIgnored private let makeCard: (MediaItem) -> MediaCardViewModel
    @ObservationIgnored private var cardsByItem: [MediaItem.ID: MediaCardViewModel] = [:]

    var id: RelatedMediaGroup.ID { group.id }

    init(group: RelatedMediaGroup, makeCard: @escaping (MediaItem) -> MediaCardViewModel) {
        self.group = group
        self.makeCard = makeCard
        update(to: group)
    }

    /// Brings the row up to date, keeping the cards of items still in it and giving them the items as
    /// loaded again.
    func update(to group: RelatedMediaGroup) {
        self.group = group
        var kept: [MediaItem.ID: MediaCardViewModel] = [:]
        cards = group.items.enumerated().map { index, item in
            let card = cardsByItem[item.id] ?? makeCard(item)
            if card.item != item { card.item = item }
            card.showsProgress = group.style == .inProgress
            card.rank = group.style == .ranked ? index + 1 : nil
            kept[item.id] = card
            return card
        }
        cardsByItem = kept
    }
}
