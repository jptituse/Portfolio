import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedJellyfinClient

/// What Home's rows further down ask the server for: a genre's best-rated movies and shows, the episodes
/// watched and their shows' genres, favorites, and collections.
struct JellyfinServerClientHomeRowsTests {
    let client = JellyfinServerClient.mocked
    let lastNight = Date(timeIntervalSince1970: 1_780_000_000)

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    func query(of request: URLRequest?) throws -> [URLQueryItem] {
        try #require(request?.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems)
    }

    func item(_ name: String, type: String = "Movie", genres: [String] = [], rating: Double? = nil, isPlayed: Bool = false) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, type: type, genres: genres)
        item.communityRating = rating
        item.isPlayed = isPlayed
        return item
    }

    // MARK: Genres

    @Test func listsAGenresUnwatchedMoviesTheBestRatedFirstByItsIdentifier() async throws {
        let mock = MockJellyfinServer(items: [
            item("Moon", genres: ["Science Fiction"], rating: 7.9),
            item("Arrival", genres: ["Science Fiction"], rating: 7.9, isPlayed: true),
            item("Interstellar", genres: ["Science Fiction"], rating: 8.7),
            item("Heat", genres: ["Crime"], rating: 8.3),
            item("Severance", type: "Series", genres: ["Science Fiction"], rating: 8.7),
        ])
        let session = try await signIn(to: mock)
        let sciFi = Genre(id: MockJellyfinServer.genreID("Science Fiction"), name: "Science Fiction")

        let found = try await client.unwatchedMovies(in: sciFi, for: session, limit: 30)

        #expect(found.map(\.name) == ["Interstellar", "Moon"])
        let query = try query(of: mock.requests.last)
        #expect(query.contains(URLQueryItem(name: "genreIds", value: sciFi.id)))
        #expect(!query.contains { $0.name == "genres" })
        #expect(query.contains(URLQueryItem(name: "includeItemTypes", value: "Movie")))
        #expect(query.contains(URLQueryItem(name: "isPlayed", value: "false")))
        #expect(query.contains(URLQueryItem(name: "limit", value: "30")))
        #expect(query.filter { $0.name == "sortBy" }.map(\.value) == ["CommunityRating", "SortName"])
        #expect(query.filter { $0.name == "fields" }.map(\.value) == ["Overview", "Genres", "PrimaryImageAspectRatio", "DateCreated", "ProviderIds"])
    }

    @Test func listsAGenresShowsNotWatchedToTheEndTheBestRatedFirst() async throws {
        let mock = MockJellyfinServer(items: [
            item("Abbott Elementary", type: "Series", genres: ["Comedy"], rating: 8.2),
            item("The Office", type: "Series", genres: ["Comedy"], rating: 9, isPlayed: true),
            item("The Bear", type: "Series", genres: ["Comedy", "Drama"], rating: 8.6),
            item("Airplane!", genres: ["Comedy"], rating: 9),
        ])
        let session = try await signIn(to: mock)
        let comedy = Genre(id: MockJellyfinServer.genreID("Comedy"), name: "Comedy")

        let found = try await client.unwatchedShows(in: comedy, for: session, limit: 30)

        #expect(found.map(\.name) == ["The Bear", "Abbott Elementary"])
        #expect(try query(of: mock.requests.last).contains(URLQueryItem(name: "includeItemTypes", value: "Series")))
    }

    @Test func listsTheEpisodesWatchedTheMostRecentlyPlayedFirstWithTheirShows() async throws {
        func episode(_ name: String, of show: String, daysBefore: Double?) -> MockJellyfinServer.Item {
            var episode = item(name, type: "Episode", isPlayed: daysBefore != nil)
            episode.seriesID = show
            episode.lastPlayed = daysBefore.map { lastNight.addingTimeInterval(-$0 * 24 * 60 * 60) }
            return episode
        }
        let mock = MockJellyfinServer(items: [
            episode("Pilot", of: "severance", daysBefore: 3),
            episode("Unwatched", of: "severance", daysBefore: nil),
            episode("System", of: "the-bear", daysBefore: 1),
            item("Arrival", isPlayed: true),
        ])
        let session = try await signIn(to: mock)

        let episodes = try await client.watchedEpisodes(for: session, limit: 200)

        #expect(episodes.map(\.name) == ["System", "Pilot"])
        #expect(episodes.map(\.episode?.seriesID) == ["the-bear", "severance"])
        #expect(episodes.first?.userData.lastPlayed == lastNight.addingTimeInterval(-24 * 60 * 60))
        let query = try query(of: mock.requests.last)
        #expect(query.contains(URLQueryItem(name: "isPlayed", value: "true")))
        #expect(query.filter { $0.name == "sortBy" }.map(\.value) == ["DatePlayed", "SortName"])
        #expect(query.contains(URLQueryItem(name: "enableImages", value: "false")))
        #expect(!query.contains { $0.name == "fields" })
    }

    @Test func findsEachItemsGenresWithTheirIdentifiers() async throws {
        let severance = item("Severance", type: "Series", genres: ["Sci-Fi & Fantasy", "Drama"])
        let bear = item("The Bear", type: "Series", genres: ["Comedy"])
        let mock = MockJellyfinServer(items: [severance, bear, item("Heat", genres: ["Crime"])])
        let session = try await signIn(to: mock)

        let genres = try await client.genres(of: [severance.id, bear.id], for: session)

        #expect(genres == [
            severance.id: [
                Genre(id: MockJellyfinServer.genreID("Sci-Fi & Fantasy"), name: "Sci-Fi & Fantasy"),
                Genre(id: MockJellyfinServer.genreID("Drama"), name: "Drama"),
            ],
            bear.id: [Genre(id: MockJellyfinServer.genreID("Comedy"), name: "Comedy")],
        ])
        #expect(try query(of: mock.requests.last).filter { $0.name == "fields" }.map(\.value) == ["Genres"])
    }

    // MARK: Favorites and collections

    @Test func listsTheMoviesAndShowsMarkedAsFavoritesTheNewestFirst() async throws {
        var dune = item("Dune")
        dune.isFavorite = true
        var severance = item("Severance", type: "Series")
        severance.isFavorite = true
        var episode = item("Pilot", type: "Episode")
        episode.isFavorite = true
        // The mock lists items most recently added first.
        let mock = MockJellyfinServer(items: [severance, item("Heat"), episode, dune])
        let session = try await signIn(to: mock)

        let favorites = try await client.favorites(for: session, limit: 24)

        #expect(favorites.map(\.name) == ["Severance", "Dune"])
        let query = try query(of: mock.requests.last)
        #expect(query.contains(URLQueryItem(name: "isFavorite", value: "true")))
        #expect(query.filter { $0.name == "includeItemTypes" }.map(\.value) == ["Movie", "Series"])
        #expect(query.filter { $0.name == "sortBy" }.map(\.value) == ["DateCreated", "SortName"])
        #expect(query.filter { $0.name == "sortOrder" }.map(\.value) == ["Descending", "Ascending"])
        #expect(query.contains(URLQueryItem(name: "limit", value: "24")))
    }

    @Test func listsTheCollectionsTheNewestFirstAndEachOnesItemsInReleaseOrder() async throws {
        let dayOne = Date(timeIntervalSince1970: 0)
        func movie(_ name: String, in collection: MockJellyfinServer.Item, yearsAfter years: Double?) -> MockJellyfinServer.Item {
            var movie = item(name)
            movie.collectionIDs = [collection.id]
            movie.premiereDate = years.map { dayOne.addingTimeInterval($0 * 365 * 24 * 60 * 60) }
            return movie
        }
        let batman = item("The Dark Knight Collection", type: "BoxSet")
        let pixar = item("Pixar", type: "BoxSet")
        let mock = MockJellyfinServer(items: [
            batman,
            movie("The Dark Knight Rises", in: batman, yearsAfter: 42),
            movie("Batman Begins", in: batman, yearsAfter: 35),
            movie("The Dark Knight", in: batman, yearsAfter: 38),
            pixar,
            movie("Up", in: pixar, yearsAfter: 39),
        ])
        let session = try await signIn(to: mock)

        let collections = try await client.collections(for: session, limit: 20)
        let movies = try await client.itemsInReleaseOrder(ofCollection: batman.id, for: session, limit: 30)

        #expect(collections.map(\.name) == ["The Dark Knight Collection", "Pixar"])
        #expect(collections.allSatisfy { $0.kind == .boxSet })
        #expect(movies.map(\.name) == ["Batman Begins", "The Dark Knight", "The Dark Knight Rises"])
        let query = try query(of: mock.requests.last)
        #expect(query.contains(URLQueryItem(name: "parentId", value: batman.id)))
        #expect(query.filter { $0.name == "sortBy" }.map(\.value) == ["PremiereDate", "ProductionYear", "SortName"])
    }
}
