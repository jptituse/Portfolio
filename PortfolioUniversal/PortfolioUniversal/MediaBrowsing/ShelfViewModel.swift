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
    /// Whether its cards are wide whatever its style, as what was added last is under Home's featured
    /// item.
    @ObservationIgnored private let isWide: Bool
    /// Where a collection's row finds the collection's backdrop and logo.
    @ObservationIgnored let images: (any MediaImageResolver)?

    var id: RelatedMediaGroup.ID { group.id }

    /// - Parameters:
    ///   - isWide: whether its cards show their landscape art and logo rather than their posters,
    ///     whatever its style. Continue Watching's always do.
    ///   - images: where a collection's row finds the collection's backdrop and logo.
    init(
        group: RelatedMediaGroup,
        isWide: Bool = false,
        images: (any MediaImageResolver)? = nil,
        makeCard: @escaping (MediaItem) -> MediaCardViewModel
    ) {
        self.group = group
        self.isWide = isWide
        self.images = images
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

    /// Whether its cards show their landscape art and logo rather than their posters: Continue
    /// Watching's, and those it was made wide.
    var showsWideCards: Bool {
        isWide || group.style == .inProgress
    }

    /// Whether selecting a card plays it rather than opening its page: Continue Watching's resume, as on
    /// the TV.
    var playsOnSelect: Bool {
        group.style == .inProgress
    }

    /// Whether its cards play their trailers as they expand under the pointer: not Continue Watching's,
    /// whose cards play none on the TV either.
    var playsTrailers: Bool {
        group.style != .inProgress
    }
}
