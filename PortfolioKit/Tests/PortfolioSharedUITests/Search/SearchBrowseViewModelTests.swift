import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

@MainActor
struct SearchBrowseViewModelTests {
    let client = JellyfinServerClient.mocked
    let movies = MockJellyfinServer.Library(name: "Movies", collectionType: "movies")
    let shows = MockJellyfinServer.Library(name: "Shows", collectionType: "tvshows")

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    /// Two collections, the newer listed first, a drama and a science fiction movie in each, and a
    /// comedy show.
    func makeJellyfin() -> MockJellyfinServer {
        let newer = MockJellyfinServer.Item(name: "Newer", type: "BoxSet")
        let older = MockJellyfinServer.Item(name: "Older", type: "BoxSet")
        var items = [newer, older]
        for (index, collection) in [newer, older].enumerated() {
            var drama = MockJellyfinServer.Item(name: "Drama \(index)", libraryID: movies.id, genres: ["Drama"])
            drama.collectionIDs = [collection.id]
            var scienceFiction = MockJellyfinServer.Item(name: "Science Fiction \(index)", libraryID: movies.id, genres: ["Science Fiction"])
            scienceFiction.collectionIDs = [collection.id]
            items += [drama, scienceFiction]
        }
        items.append(MockJellyfinServer.Item(name: "Sitcom", type: "Series", libraryID: shows.id, genres: ["Comedy"]))
        return MockJellyfinServer(libraries: [movies, shows], items: items)
    }

    @Test func showsTheCollectionsNewestFirstAndTheGenresOfTheMoviesAndShows() async throws {
        let mock = makeJellyfin()
        let browse = SearchBrowseViewModel(client: client, session: try await signIn(to: mock))

        await browse.load()

        #expect(browse.collections.map(\.item.name) == ["Newer", "Older"])
        #expect(browse.genres.map(\.name) == ["Comedy", "Drama", "Science Fiction"])
    }

    @Test func keepsWhatItShowsWhenTheServerCannotAnswer() async throws {
        let mock = makeJellyfin()
        let browse = SearchBrowseViewModel(client: client, session: try await signIn(to: mock))
        await browse.load()
        mock.revokeAllSessions()

        await browse.load()

        #expect(browse.collections.map(\.item.name) == ["Newer", "Older"])
        #expect(browse.genres.map(\.name) == ["Comedy", "Drama", "Science Fiction"])
    }

    @Test func keepsTheCollectionsCardsAsItLoadsAgain() async throws {
        let mock = makeJellyfin()
        let browse = SearchBrowseViewModel(client: client, session: try await signIn(to: mock))
        await browse.load()
        let cards = browse.collections

        await browse.load()

        #expect(browse.collections.map(ObjectIdentifier.init) == cards.map(ObjectIdentifier.init))
    }

    @Test func showsNothingWithoutASession() async {
        let browse = SearchBrowseViewModel(client: client, session: nil)

        await browse.load()

        #expect(browse.collections.isEmpty)
        #expect(browse.genres.isEmpty)
    }

    @Test func opensAGenresMoviesAndShowsAcrossTheLibraries() async throws {
        let mock = makeJellyfin()
        let browse = SearchBrowseViewModel(client: client, session: try await signIn(to: mock))
        await browse.load()
        let drama = try #require(browse.genres.first { $0.name == "Drama" })

        let genre = browse.makeGenreViewModel(for: drama)
        await genre.load()

        #expect(genre.title == "Drama")
        #expect(genre.mainSidebarItems == [.genre(drama)])
        #expect(genre.genres.isEmpty)
        #expect(Set(genre.items.map(\.name)) == ["Drama 0", "Drama 1"])
    }
}
