import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// TMDb's collections of movies through Seerr: a collection and its movies, the collection a movie is part
/// of, and a collection a search lists.
struct SeerrClientCollectionsTests {
    let client = SeerrClient.mocked

    /// Someone signed in to `seerr` with their Jellyfin password.
    func signIn(to seerr: MockSeerrServer) async throws -> SeerrSession {
        let server = try await client.validateServer(at: seerr.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    func movie(_ id: Int, _ title: String, releaseDate: String?, genres: [String] = [], status: Int? = nil) -> MockSeerrServer.Movie {
        var movie = MockSeerrServer.Movie(id: id, title: title, posterPath: "/\(id).jpg", releaseDate: releaseDate)
        movie.genres = genres
        movie.mediaStatus = status
        return movie
    }

    /// The Dark Knight Collection (TMDb 263), its movies listed out of order, with one TMDb has no date for
    /// yet.
    func makeSeerr() -> MockSeerrServer {
        let seerr = MockSeerrServer(jellyfin: MockJellyfinServer(), movies: [
            movie(155, "The Dark Knight", releaseDate: "2008-07-16", genres: ["Drama", "Action"], status: 5),
            movie(272, "Batman Begins", releaseDate: "2005-06-10", genres: ["Action", "Crime"]),
            movie(49026, "The Dark Knight Rises", releaseDate: "2012-07-17", genres: ["Action", "Crime"], status: 2),
            movie(900, "The Dark Knight Returns", releaseDate: nil, genres: ["Action"]),
        ])
        var collection = MockSeerrServer.Collection(id: 263, name: "The Dark Knight Collection", movieIDs: [155, 900, 49026, 272], posterPath: "/collection.jpg", backdropPath: "/collection-backdrop.jpg")
        collection.overview = "Batman's war on crime in Gotham."
        seerr.collections = [collection]
        return seerr
    }

    @Test func readsACollectionAsAPosterShowsIt() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)
        let genres = try await client.movieGenres(session: session)

        let (collection, _) = try await client.collection(263, genres: genres, session: session)

        #expect(collection.id == "seerr-collection-263")
        #expect(collection.name == "The Dark Knight Collection")
        #expect(collection.kind == .boxSet)
        #expect(collection.tmdbID == 263)
        #expect(!collection.isOnServer)
        #expect(collection.overview == "Batman's war on crime in Gotham.")
        #expect(collection.images[.primary] == "/collection.jpg")
        #expect(collection.images[.backdrop()] == "/collection-backdrop.jpg")
        #expect(collection.primaryImageAspectRatio == 2.0 / 3)
        // Its movies' genres, each once, in the order they first come, as Seerr's page names them.
        #expect(collection.genres == ["Action", "Crime", "Drama"])
        // Seerr knows one is there and one is asked for; the rest are still to ask for.
        #expect(collection.requestStatus == .partiallyAvailable)
        #expect(seerr.requests.last?.url?.path == "/api/v1/collection/263")
    }

    @Test func listsItsMoviesInReleaseOrderWithWhereAskingForEachHasGotTo() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        let (_, movies) = try await client.collection(263, session: session)

        // Those without a release date last, though Seerr sorts them first.
        #expect(movies.map(\.name) == ["Batman Begins", "The Dark Knight", "The Dark Knight Rises", "The Dark Knight Returns"])
        #expect(movies.map(\.id) == ["seerr-movie-272", "seerr-movie-155", "seerr-movie-49026", "seerr-movie-900"])
        #expect(movies.allSatisfy { $0.kind == .movie && !$0.isOnServer })
        #expect(movies.map(\.requestStatus) == [.notRequested, .available, .requested, .notRequested])
        #expect(movies.map(\.productionYear) == [2005, 2008, 2012, nil])
    }

    @Test func leavesOutBlocklistedAndAdultMovies() async throws {
        let seerr = makeSeerr()
        seerr.movies[1].mediaStatus = 6
        seerr.movies[3].adult = true
        let session = try await signIn(to: seerr)

        let (_, movies) = try await client.collection(263, session: session)

        #expect(movies.map(\.name) == ["The Dark Knight", "The Dark Knight Rises"])
    }

    @Test func failsForACollectionTMDbDoesntHave() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        await #expect(throws: SeerrError.serverError(statusCode: 500)) {
            try await client.collection(1, session: session)
        }
    }

    @Test func namesTheCollectionAMoviesDetailsSayItsPartOf() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        let inOne = try await client.movie(155, session: session).details.collection
        seerr.collections = []
        let inNone = try await client.movie(155, session: session).details.collection

        let collection = try #require(inOne)
        #expect(collection.id == "seerr-collection-263")
        #expect(collection.name == "The Dark Knight Collection")
        #expect(collection.kind == .boxSet)
        #expect(collection.tmdbID == 263)
        #expect(!collection.isOnServer)
        #expect(collection.images[.primary] == "/collection.jpg")
        // Not known until its movies are.
        #expect(collection.requestStatus == nil)
        #expect(inNone == nil)
    }

    @Test func readsACollectionASearchListsByItsTitle() throws {
        let json = """
            {"id": 263, "mediaType": "collection", "title": "The Dark Knight Collection",
             "originalTitle": "The Dark Knight Collection", "adult": false, "overview": "Batman.",
             "originalLanguage": "en", "posterPath": "/collection.jpg", "backdropPath": null}
            """
        let found = try JSONDecoder().decode(SeerrAPI.CollectionResult.self, from: Data(json.utf8))

        let collection = MediaItem(found)

        #expect(collection.id == "seerr-collection-263")
        #expect(collection.name == "The Dark Knight Collection")
        #expect(collection.kind == .boxSet)
        #expect(collection.overview == "Batman.")
        #expect(collection.images[.primary] == "/collection.jpg")
        #expect(collection.images[.backdrop()] == nil)
        #expect(collection.requestStatus == nil)
    }

    @Test func findsCollectionsAmongTheMoviesASearchFindsInItsOrder() async throws {
        let seerr = makeSeerr()
        // The collection is as popular as its most popular movie, so TMDb lists it right after that.
        for (id, popularity) in [(155, 9.0), (49026, 5), (900, 1)] {
            let index = try #require(seerr.movies.firstIndex { $0.id == id })
            seerr.movies[index].popularity = popularity
        }
        let session = try await signIn(to: seerr)

        let found = try await client.searchTitles(matching: "DARK KNIGHT", session: session).titles

        #expect(found.map(\.title.name) == ["The Dark Knight", "The Dark Knight Collection", "The Dark Knight Rises", "The Dark Knight Returns"])
        #expect(found.map(\.title.kind) == [.movie, .boxSet, .movie, .movie])
        let collection = found[1]
        #expect(collection.title.id == "seerr-collection-263")
        #expect(collection.title.tmdbID == 263)
        #expect(!collection.title.isOnServer)
        #expect(collection.title.images[.primary] == "/collection.jpg")
        #expect(collection.isOffered)
        // A search lists none of its movies.
        #expect(collection.title.requestStatus == nil)
    }
}
