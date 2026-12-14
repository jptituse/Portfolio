import PortfolioShared
@testable import PortfolioUniversal
import Testing

@MainActor
struct SearchScopesTests {
    private let drama = Genre(id: "18", name: "Drama")
    private let comedy = Genre(id: "35", name: "Comedy")

    @Test func putsTheKindsInTheRowThenTheGenresInTheMenuThenNotInLibrary() {
        let scopes = SearchScopes(
            filters: [.topResults, .movies, .people, .genre(drama), .genre(comedy), .beyondServer],
            chosen: .topResults
        )

        #expect(scopes.scopes == [.topResults, .movies, .people])
        #expect(scopes.genres == [drama, comedy])
        #expect(scopes.lastScopes == [.beyondServer])
    }

    @Test func titlesTheMenuByTheGenreChosen() {
        let scopes = SearchScopes(filters: [.topResults, .genre(drama), .genre(comedy)], chosen: .genre(comedy))

        #expect(scopes.chosenGenre == comedy)
        #expect(scopes.genresTitle == "Comedy")
    }

    @Test func titlesTheMenuGenresWhileAKindIsChosen() {
        let scopes = SearchScopes(filters: [.topResults, .movies, .genre(drama)], chosen: .movies)

        #expect(scopes.chosenGenre == nil)
        #expect(scopes.genresTitle == "Genres")
    }

    @Test func hasNoGenresWhenNothingFoundIsInOne() {
        let scopes = SearchScopes(filters: [.topResults, .shows], chosen: .topResults)

        #expect(scopes.genres.isEmpty)
        #expect(scopes.scopes == [.topResults, .shows])
    }
}
