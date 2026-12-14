import PortfolioShared
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

@MainActor
struct ShelfViewModelTests {
    @Test func aRowLoadedAgainKeepsTheCardsOfItemsStillInIt() {
        let items = Array(MediaItem.samples.prefix(3))
        let shelf = ShelfViewModel(group: RelatedMediaGroup(id: "row", title: "Row", items: items)) { MediaCardViewModel(item: $0) }
        let kept = shelf.cards[1]

        shelf.update(to: RelatedMediaGroup(id: "row", title: "Row", items: [items[1], MediaItem.samples[5]]))

        #expect(shelf.cards.map(\.item.id) == [items[1].id, MediaItem.samples[5].id])
        #expect(shelf.cards[0] === kept)
    }

    @Test func aRankingNumbersItsCardsFromOne() {
        let shelf = ShelfViewModel(group: RelatedMediaGroup(id: "top", title: "Top 10", items: Array(MediaItem.samples.prefix(3)), style: .ranked)) {
            MediaCardViewModel(item: $0)
        }

        #expect(shelf.cards.map(\.rank) == [1, 2, 3])
    }

    @Test func continueWatchingShowsHowFarAlongEachCardIs() {
        let shelf = ShelfViewModel(group: RelatedMediaGroup(id: "resume", title: "Continue Watching", items: Array(MediaItem.samples.prefix(2)), style: .inProgress)) {
            MediaCardViewModel(item: $0)
        }

        #expect(shelf.cards.allSatisfy { $0.showsProgress })
    }

    @Test func continueWatchingPlaysWhatsSelectedWithoutTrailersAndWide() {
        let shelf = ShelfViewModel(group: RelatedMediaGroup(id: "resume", title: "Continue Watching", items: Array(MediaItem.samples.prefix(2)), style: .inProgress)) {
            MediaCardViewModel(item: $0)
        }

        #expect(shelf.playsOnSelect)
        #expect(!shelf.playsTrailers)
        #expect(shelf.showsWideCards)
    }

    @Test func aRowOfPostersOpensWhatsSelectedAndPlaysItsTrailers() {
        let shelf = ShelfViewModel(group: RelatedMediaGroup(id: "row", title: "Row", items: Array(MediaItem.samples.prefix(2)))) { MediaCardViewModel(item: $0) }

        #expect(!shelf.playsOnSelect)
        #expect(shelf.playsTrailers)
        #expect(!shelf.showsWideCards)
    }

    @Test func aRowMadeWideShowsWideCardsButOpensWhatsSelected() {
        let shelf = ShelfViewModel(group: RelatedMediaGroup(id: "row", title: "Row", items: Array(MediaItem.samples.prefix(2))), isWide: true) {
            MediaCardViewModel(item: $0)
        }

        #expect(shelf.showsWideCards)
        #expect(!shelf.playsOnSelect)
        #expect(shelf.playsTrailers)
    }
}
