import PortfolioShared
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

/// What an expanded card and a card's menu say.
@MainActor
struct MediaCardViewModelExtrasTests {
    func item(kind: MediaItem.Kind = .movie, isPlayed: Bool = false, isOnServer: Bool = true) -> MediaItem {
        MediaItem(
            id: "item",
            name: "Arrival",
            kind: kind,
            productionYear: 2016,
            runtime: .seconds(116 * 60),
            officialRating: "PG-13",
            genres: ["Drama", "Science Fiction", "Mystery"],
            userData: UserData(isPlayed: isPlayed),
            isOnServer: isOnServer
        )
    }

    @Test func marksAnUnwatchedItemWatched() {
        let card = MediaCardViewModel(item: item())

        #expect(card.watchedActionTitle == "Mark as Watched")
        #expect(card.watchedActionSymbol == "checkmark.circle")
    }

    @Test func marksAWatchedItemUnwatched() {
        let card = MediaCardViewModel(item: item(isPlayed: true))

        #expect(card.watchedActionTitle == "Mark as Unwatched")
        #expect(card.watchedActionSymbol == "checkmark.circle.fill")
    }

    @Test func namesItsPageByWhatItIs() {
        #expect(MediaCardViewModel(item: item()).pageActionTitle == "Go to Movie")
        #expect(MediaCardViewModel(item: item(kind: .series)).pageActionTitle == "Go to Show")
        #expect(MediaCardViewModel(item: item(kind: .boxSet)).pageActionTitle == "Go to Collection")
    }

    @Test func playsOnlyWhatsOnTheServer() {
        #expect(MediaCardViewModel(item: item()).canPlay)
        #expect(!MediaCardViewModel(item: item(isOnServer: false)).canPlay)
    }

    @Test func detailsItsYearLengthRatingAndFirstTwoGenres() {
        let card = MediaCardViewModel(item: item())

        #expect(card.expandedDetails.hasPrefix("2016 · "))
        #expect(card.expandedDetails.hasSuffix(" · PG-13 · Drama, Science Fiction"))
    }
}
