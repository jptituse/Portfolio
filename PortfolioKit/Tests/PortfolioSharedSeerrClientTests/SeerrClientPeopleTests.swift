import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// The movies someone is credited on, as TMDb credits them, through Seerr.
struct SeerrClientPeopleTests {
    let client = SeerrClient.mocked
    let villeneuve = MockSeerrServer.personID(named: "Denis Villeneuve")

    func signIn(to seerr: MockSeerrServer) async throws -> SeerrSession {
        let server = try await client.validateServer(at: seerr.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    /// A movie Denis Villeneuve directed, or is in, as popular as `popularity`.
    func movie(_ id: Int, _ title: String, popularity: Double, directed: Bool = true, starring: Bool = false) -> MockSeerrServer.Movie {
        var movie = MockSeerrServer.Movie(id: id, title: title)
        movie.popularity = popularity
        movie.director = directed ? "Denis Villeneuve" : "Someone Else"
        movie.cast = starring ? ["Denis Villeneuve"] : ["Amy Adams"]
        return movie
    }

    @Test func findsTheMoviesSomeoneDirectedMostPopularFirst() async throws {
        let seerr = MockSeerrServer(jellyfin: MockJellyfinServer(), movies: [
            movie(1, "Incendies", popularity: 12),
            movie(2, "Dune", popularity: 140),
            movie(3, "Arrival", popularity: 45),
            movie(4, "Someone Else's", popularity: 300, directed: false),
        ])
        let session = try await signIn(to: seerr)

        let directed = try await client.movies(creditedTo: villeneuve, as: .director, session: session)

        #expect(directed.map(\.name) == ["Dune", "Arrival", "Incendies"])
        #expect(directed.map(\.tmdbID) == [2, 3, 1])
        #expect(directed.allSatisfy { !$0.isOnServer && $0.kind == .movie })
        let paths = seerr.requests.compactMap(\.url?.path)
        #expect(paths.contains("/api/v1/person/\(villeneuve)/combined_credits"))
    }

    @Test func findsTheMoviesSomeoneIsInApartFromThoseTheyDirected() async throws {
        let seerr = MockSeerrServer(jellyfin: MockJellyfinServer(), movies: [
            movie(1, "Directed", popularity: 50),
            movie(2, "Cameo", popularity: 10, directed: false, starring: true),
        ])
        let session = try await signIn(to: seerr)

        #expect(try await client.movies(creditedTo: villeneuve, as: .actor, session: session).map(\.name) == ["Cameo"])
        #expect(try await client.movies(creditedTo: villeneuve, as: .director, session: session).map(\.name) == ["Directed"])
        // Nothing they wrote.
        #expect(try await client.movies(creditedTo: villeneuve, as: .writer, session: session).isEmpty)
    }

    @Test func listsAMovieTheyDirectedAndAreInOnceForEach() async throws {
        let seerr = MockSeerrServer(jellyfin: MockJellyfinServer(), movies: [movie(1, "Both", popularity: 5, starring: true)])
        let session = try await signIn(to: seerr)

        #expect(try await client.movies(creditedTo: villeneuve, as: .director, session: session).map(\.name) == ["Both"])
        #expect(try await client.movies(creditedTo: villeneuve, as: .actor, session: session).map(\.name) == ["Both"])
    }

    @Test func leavesOutWhatSeerrHasOnItsServerBlocklistedAndAdultMoviesButNotWhatsRequested() async throws {
        var available = movie(1, "On Seerr's Server", popularity: 50)
        available.mediaStatus = 5
        var blocklisted = movie(2, "Blocklisted", popularity: 40)
        blocklisted.mediaStatus = 6
        var adult = movie(3, "Adult", popularity: 30)
        adult.adult = true
        var downloading = movie(4, "Downloading", popularity: 20)
        downloading.mediaStatus = 3
        downloading.downloads = [.init(size: 1_000, sizeLeft: 500)]
        let seerr = MockSeerrServer(jellyfin: MockJellyfinServer(), movies: [available, blocklisted, adult, downloading])
        let session = try await signIn(to: seerr)

        let directed = try await client.movies(creditedTo: villeneuve, as: .director, session: session)

        #expect(directed.map(\.name) == ["Downloading"])
        #expect(directed.map(\.requestStatus) == [.downloading(progress: 0.5)])
    }

    @Test func saysWhenSeerrHasLetTheSessionGo() async throws {
        let seerr = MockSeerrServer(jellyfin: MockJellyfinServer(), movies: [movie(1, "Dune", popularity: 1)])
        let session = try await signIn(to: seerr)
        seerr.expireAllSessions()

        await #expect(throws: SeerrError.signedOut) { try await client.movies(creditedTo: villeneuve, as: .director, session: session) }
    }
}
