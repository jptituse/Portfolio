import CoreGraphics
import Foundation
import PortfolioShared
import Testing

@testable import PortfolioSharedUI

@MainActor
struct PersonDetailViewModelTests {
    let margot = Person(id: "margot", name: "Margot Ellery", imageTag: "i-margot")

    let details = PersonDetails(
        biography: "Margot Ellery is an actor from the coast.",
        birthDate: Date(timeIntervalSince1970: -1_226_448_000),
        deathDate: Date(timeIntervalSince1970: 1_567_468_800),
        birthplace: "Brest, Finistère, France"
    )

    func movies(_ count: Int) -> [MediaItem] {
        (1...count).map { MediaItem(id: "movie-\($0)", name: "Movie \($0)", kind: .movie) }
    }

    func page(
        details: PersonDetails? = nil,
        movies: [MediaItem] = [],
        shows: [MediaItem] = [],
        failingShows: Bool = false,
        asks: PersonAsks = PersonAsks()
    ) -> PersonDetailViewModel {
        PersonDetailViewModel(
            person: margot,
            loadDetails: { [self] in
                asks.details += 1
                return details ?? self.details
            },
            loadMovies: {
                asks.movies += 1
                return movies
            },
            loadShows: {
                asks.shows += 1
                if failingShows { throw URLError(.notConnectedToInternet) }
                return shows
            },
            images: DescribingPictures()
        )
    }

    @Test func showsWhoTheyAreAtOnceFromWhoeverOpenedThePage() {
        let page = page()

        #expect(page.name == "Margot Ellery")
        #expect(page.pictureURL(pixelSize: CGSize(width: 640, height: 640))?.absoluteString == "https://images.test/people/margot/640")
        #expect(page.biography == nil)
        #expect(page.factsLine == nil)
        #expect(page.rows.isEmpty)
        #expect(page.message == nil)
    }

    @Test func asksForWhoTheyAreAndWhatTheyreInOnceTogether() async {
        let asks = PersonAsks()
        let page = page(movies: movies(2), shows: [MediaItem(id: "harbor", name: "The Harbor", kind: .series)], asks: asks)

        await page.load()
        await page.load()

        #expect(asks.details == 1)
        #expect(asks.movies == 1)
        #expect(asks.shows == 1)
        #expect(page.biography == "Margot Ellery is an actor from the coast.")
        #expect(page.rows == [.movies, .shows])
        #expect(page.rows.map(page.title(of:)) == ["Movies", "TV Shows"])
        #expect(page.cards(in: .movies).map(\.item.name) == ["Movie 1", "Movie 2"])
        #expect(page.cards(in: .shows).map(\.item.name) == ["The Harbor"])
        #expect(page.row(of: "harbor") == .shows)
        #expect(page.row(of: "movie-2") == .movies)
        #expect(page.hasLoadedCredits)
    }

    @Test func saysWhenAndWhereTheyWereBornAndWhenTheyDiedInUTC() async {
        let page = page()

        await page.load()

        // Days, the server's midnight in UTC, wherever the TV is.
        let day = Date.FormatStyle(date: .long, time: .omitted, timeZone: .gmt)
        #expect(page.facts.map(\.label) == ["Born", "Died"])
        #expect(page.facts[0].value == "\(details.birthDate!.formatted(day)), in Brest, Finistère, France")
        #expect(page.facts[1].value == details.deathDate!.formatted(day))
        // On one line, under their name in the biography's panel.
        #expect(page.factsLine == "Born \(page.facts[0].value) · Died \(page.facts[1].value)")
    }

    @Test func saysOnlyWhatsKnownOfTheirBirth() async {
        let page = page(details: PersonDetails(birthplace: "Brest, France"))

        await page.load()

        #expect(page.facts.map(\.label) == ["Born"])
        #expect(page.facts.first?.value == "in Brest, France")
    }

    @Test func leavesOutARowWithNothingInIt() async {
        let page = page(shows: [MediaItem(id: "harbor", name: "The Harbor", kind: .series)])

        await page.load()

        #expect(page.rows == [.shows])
    }

    @Test func saysWhenTheyreInNothingOnTheServer() async {
        let page = page()

        await page.load()

        #expect(page.rows.isEmpty)
        #expect(page.message == "Margot Ellery isn't in anything on this server.")
    }

    @Test func saysWhenWhatTheyreInCouldntAllBeLoaded() async {
        let page = page(movies: movies(1), failingShows: true)

        await page.load()

        #expect(page.rows == [.movies])
        #expect(page.message == "Couldn't load everything Margot Ellery is in.")
    }

    @Test func drawsARowsFirstPostersAndMoreAsFocusMovesAlongIt() async {
        let page = page(movies: movies(30), shows: [MediaItem(id: "harbor", name: "The Harbor", kind: .series)])
        await page.load()
        let ahead = PersonDetailViewModel.postersDrawnAhead

        #expect(page.isDrawn(ahead - 1, in: .movies))
        #expect(!page.isDrawn(ahead, in: .movies))

        page.posterFocused("movie-5")

        #expect(page.isDrawn(4 + ahead, in: .movies))
        #expect(!page.isDrawn(5 + ahead, in: .movies))
        // Going back along the row draws no fewer.
        page.posterFocused("movie-1")
        #expect(page.isDrawn(4 + ahead, in: .movies))
        // The other row draws its own.
        #expect(!page.isDrawn(ahead, in: .shows))
    }

    @Test func warmsOnlyTheFocusedPostersCard() async {
        let page = page(movies: movies(3), shows: [MediaItem(id: "harbor", name: "The Harbor", kind: .series)])
        await page.load()

        page.posterFocused("movie-2")
        page.posterFocused("harbor")

        #expect((page.movies + page.shows).filter(\.isWarm).map(\.item.id) == ["harbor"])
    }

    @Test func fetchesPostersAtTheSizeTheyreDrawnAndTheirCardsAtTheScreens() async {
        let page = page(movies: movies(1))
        page.setArtworkSizes(poster: CGSize(width: 260, height: 390), screen: CGSize(width: 1920, height: 1080), logo: CGSize(width: 520, height: 160), scale: 2)

        await page.load()

        #expect(page.movies.first?.posterArtworkSize == CGSize(width: 600, height: 800))
        #expect(page.movies.first?.landscapeArtworkSize == CGSize(width: 3900, height: 2200))
        #expect(page.movies.first?.logoArtworkSize == CGSize(width: 1100, height: 400))
    }
}

/// How many times a person's page asked for what it shows.
@MainActor
final class PersonAsks {
    var details = 0
    var movies = 0
    var shows = 0
}
