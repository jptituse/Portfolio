import CoreGraphics
import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Search finding collections of movies beyond the server through Seerr, among its movies and shows,
/// against a mock Jellyfin server and a mock Seerr set up with it.
@MainActor
struct SearchViewModelCollectionsTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()

    /// The Dark Knight (TMDb 155) and Batman Begins (TMDb 272) are on the server, and so are both Dune
    /// films (TMDb 1 and 2), with the server's own collection of them, "Dune Collection".
    func makeJellyfin() -> MockJellyfinServer {
        var duneCollection = MockJellyfinServer.Item(name: "Dune Collection", type: "BoxSet", imageTags: ["Primary": "dune-collection"])
        duneCollection.tmdbID = 999
        return MockJellyfinServer(items: [
            Self.onServer("The Dark Knight", tmdbID: 155),
            Self.onServer("Batman Begins", tmdbID: 272),
            Self.onServer("Dune", tmdbID: 1),
            Self.onServer("Dune: Part Two", tmdbID: 2),
            duneCollection,
        ])
    }

    static func onServer(_ name: String, tmdbID: Int) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, imageTags: ["Primary": "poster-\(tmdbID)"], genres: ["Action"])
        item.tmdbID = tmdbID
        return item
    }

    /// TMDb has the movies on the server, The Dark Knight Rises (TMDb 49026), and The Matrix's three, none
    /// on the server, the most popular first, and three collections: The Dark Knight's, two of whose three
    /// movies are on the server, The Matrix's, none of whose are, and Dune's, all of whose are.
    func makeSeerr(jellyfin: MockJellyfinServer) -> MockSeerrServer {
        let seerr = MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.tmdb(155, "The Dark Knight", popularity: 9, genres: ["Drama", "Action"]),
            Self.tmdb(272, "Batman Begins", popularity: 6, genres: ["Action", "Crime"]),
            Self.tmdb(49026, "The Dark Knight Rises", popularity: 5, genres: ["Action", "Crime"]),
            Self.tmdb(603, "The Matrix", popularity: 8, genres: ["Action", "Science Fiction"]),
            Self.tmdb(604, "The Matrix Reloaded", popularity: 4, genres: ["Action", "Science Fiction"]),
            Self.tmdb(605, "The Matrix Revolutions", popularity: 3, genres: ["Action", "Science Fiction"]),
            Self.tmdb(1, "Dune", popularity: 7, genres: ["Science Fiction"]),
            Self.tmdb(2, "Dune: Part Two", popularity: 9, genres: ["Science Fiction"]),
        ])
        seerr.collections = [
            MockSeerrServer.Collection(id: 263, name: "The Dark Knight Collection", movieIDs: [155, 272, 49026], posterPath: "/263.jpg"),
            MockSeerrServer.Collection(id: 2344, name: "The Matrix Collection", movieIDs: [603, 604, 605], posterPath: "/2344.jpg"),
            MockSeerrServer.Collection(id: 999, name: "Dune Collection", movieIDs: [1, 2], posterPath: "/999.jpg"),
        ]
        return seerr
    }

    static func tmdb(_ id: Int, _ title: String, popularity: Double, genres: [String]) -> MockSeerrServer.Movie {
        var movie = MockSeerrServer.Movie(id: id, title: title, posterPath: "/\(id).jpg", releaseDate: "2008-07-16")
        movie.popularity = popularity
        movie.genres = genres
        return movie
    }

    /// The open profile, connected to `seerrServer` and signed in to it, and its Search.
    func search(jellyfin: MockJellyfinServer, seerr seerrServer: MockSeerrServer) async throws -> (profile: CurrentProfileViewModel, search: SearchViewModel) {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: seerrServer.url), to: info.id)
        try await seerr.signIn(as: session, jellyfin: client)
        let profile = CurrentProfileViewModel(
            client: client,
            sessionManager: sessionManager,
            seerr: seerr,
            devicePreferences: DevicePreferences(defaults: .forTesting()),
            defaults: .forTesting()
        )
        let search = SearchViewModel(
            client: client,
            session: session,
            requests: profile.movieRequests.searching,
            typingPause: .milliseconds(50),
            settleDelay: .milliseconds(50)
        )
        return (profile, search)
    }

    /// Waits for `condition`, for up to `limit`: by default far longer than these tests' short delays.
    func waitUntil(atMost limit: Duration = .seconds(3), _ condition: () -> Bool) async {
        let end = ContinuousClock.now + limit
        while !condition(), ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Types `text` and waits until the server's answer shows and Seerr's has come.
    func type(_ text: String, into search: SearchViewModel) async {
        search.text = text
        await waitUntil { search.resultsTerm == text }
        await waitUntil { search.beyondServerTerm == text }
    }

    var action: Genre { Genre(id: MockJellyfinServer.genreID("Action"), name: "Action") }

    @Test func findsACollectionBeyondTheServerInTheRowWhereSeerrListsIt() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("matrix", into: search)

        // As well matched as its movies, after them: TMDb rates its movies, not it.
        #expect(search.titlesBeyondServer.map(\.name) == ["The Matrix", "The Matrix Reloaded", "The Matrix Revolutions", "The Matrix Collection"])
        let collection = try #require(search.titlesBeyondServer.first { $0.kind == .boxSet })
        #expect(collection.id == "seerr-collection-2344")
        #expect(!collection.isOnServer)
        // As Seerr describes it: its movies' genres, and none of them asked for.
        #expect(collection.genres == ["Action", "Science Fiction"])
        let card = search.card(for: collection)
        #expect(card.requestStatus == .notRequested)
        #expect(card.requestIndicator == .requestable)
        #expect(card.requestLabel == "Request Collection")
        #expect(server.requests.contains { $0.url?.path == "/api/v1/collection/2344" })
        // Seerr's own collections are theirs, in their row and filter: Collections is the server's.
        #expect(search.filters.contains(.beyondServer))
        #expect(!search.filters.contains(.collections))
        #expect(search.message == nil)
    }

    @Test func leavesOutACollectionWhoseMoviesAreAllOnTheServer() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune", into: search)

        // Seerr found both films and the collection; all are the profile's.
        #expect(search.titlesBeyondServer.isEmpty)
        // The server's own collection shows where its search found it.
        #expect(search.items.map(\.name).contains("Dune Collection"))
        #expect(search.items.first { $0.name == "Dune Collection" }?.isOnServer == true)
        #expect(search.filters.contains(.collections))
        #expect(!search.filters.contains(.beyondServer))
    }

    @Test func showsACollectionSomeOfWhoseMoviesAreOnTheServerToAskForTheRest() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (profile, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dark knight", into: search)

        // The Dark Knight is on the server, so it's in the grid; the collection, unrated, after the movie.
        #expect(search.items.map(\.name) == ["The Dark Knight"])
        #expect(search.titlesBeyondServer.map(\.name) == ["The Dark Knight Rises", "The Dark Knight Collection"])
        let collection = try #require(search.titlesBeyondServer.first { $0.kind == .boxSet })
        let card = search.card(for: collection)
        #expect(card.requestStatus == .partiallyAvailable)
        #expect(card.requestIndicator == .requestable)
        #expect(card.requestLabel == "Request Movies")
        // Its movies on the server are the server's own, kept for its page and its status.
        let movies = try #require(profile.movieRequests.updates.movies(ofCollection: collection.id))
        #expect(Set(movies.map(\.name)) == ["The Dark Knight", "Batman Begins", "The Dark Knight Rises"])
        #expect(movies.filter(\.isOnServer).map(\.name).sorted() == ["Batman Begins", "The Dark Knight"])

        // Asking for the movie left moves the collection on with it.
        let rest = try #require(movies.first { !$0.isOnServer })
        profile.movieRequests.updates.update(.requested, for: rest.id)
        #expect(card.requestStatus == .requested)
        #expect(card.requestIndicator == .requested)
    }

    @Test func showsADescribedCollectionInAGenresRowByItsMoviesGenres() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        search.loadGenres()
        await waitUntil { !search.genres.isEmpty }

        await type("matrix", into: search)
        search.filterSelected(.genre(action))
        await waitUntil { search.resultsFilter == .genre(action) }

        #expect(search.titlesBeyondServer.map(\.name).contains("The Matrix Collection"))
    }

    // MARK: Adult content

    /// Makes the movies with TMDb IDs `ids` adult content by their overviews.
    func makeAdultContent(_ ids: [Int], on server: MockSeerrServer) throws {
        for id in ids {
            let index = try #require(server.movies.firstIndex { $0.id == id })
            server.movies[index].overview = "A tale of seduction."
        }
    }

    @Test func leavesOutACollectionEveryMovieOfWhichIsAdultContentAndShowsItAgainOnceTurnedOff() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        try makeAdultContent([603, 604, 605], on: server)
        let (profile, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("matrix", into: search)

        #expect(search.titlesBeyondServer.isEmpty)
        #expect(!search.filters.contains(.beyondServer))
        // Its movies are left out of its own list too.
        #expect(try await profile.movieRequests.collection(MediaItem(id: "seerr-collection-2344", name: "The Matrix Collection", kind: .boxSet, tmdbID: 2344, isOnServer: false)).movies.isEmpty)

        profile.preferences?.hidesAdultContent = false

        #expect(search.titlesBeyondServer.map(\.name) == ["The Matrix", "The Matrix Reloaded", "The Matrix Revolutions", "The Matrix Collection"])
    }

    @Test func leavesOutACollectionWhoseOnlyMoviesBeyondTheServerAreAdultContent() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        // The Dark Knight Rises, the one not on the server.
        try makeAdultContent([49026], on: server)
        let (profile, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dark knight", into: search)

        // Nothing of it is left to ask for: the server's own movie still shows.
        #expect(search.items.map(\.name) == ["The Dark Knight"])
        #expect(search.titlesBeyondServer.isEmpty)

        profile.preferences?.hidesAdultContent = false

        #expect(search.titlesBeyondServer.map(\.name) == ["The Dark Knight Rises", "The Dark Knight Collection"])
    }

    @Test func leavesOutACollectionThatsAdultContentByItsName() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        server.collections[1].name = "The Matrix Erotica Collection"
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("matrix", into: search)

        #expect(search.titlesBeyondServer.map(\.name) == ["The Matrix", "The Matrix Reloaded", "The Matrix Revolutions"])
    }
}
