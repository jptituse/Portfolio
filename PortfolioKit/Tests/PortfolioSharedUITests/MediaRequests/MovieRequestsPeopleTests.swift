import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Movies beyond the server by someone the server's recommendations name, for rows such as "Directed
/// by Denis Villeneuve" and "Starring Amy Adams".
@MainActor
struct MovieRequestsPeopleTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()
    let villeneuve = MockSeerrServer.personID(named: "Denis Villeneuve")

    /// Arrival (TMDb 1) is on the server, directed by Denis Villeneuve, whose TMDb ID it knows, with Amy
    /// Adams, whose it doesn't.
    let jellyfin: MockJellyfinServer = {
        var director = MockJellyfinServer.Person(name: "Denis Villeneuve", type: "Director")
        director.tmdbID = MockSeerrServer.personID(named: "Denis Villeneuve")
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.tmdbID = 1
        arrival.people = [director, .init(name: "Amy Adams", role: "Louise Banks")]
        return MockJellyfinServer(items: [arrival])
    }()

    /// Everything Denis Villeneuve is credited on, as TMDb has it: Arrival, on the server; Dune,
    /// Incendies and Prisoners, which aren't, Prisoners asked for already; Sicario, which Seerr has on its
    /// own server; one blocklisted; one for adults; and a cameo.
    func makeSeerr() -> MockSeerrServer {
        func movie(_ id: Int, _ title: String, popularity: Double, status: Int? = nil) -> MockSeerrServer.Movie {
            var movie = MockSeerrServer.Movie(id: id, title: title)
            movie.director = "Denis Villeneuve"
            movie.popularity = popularity
            movie.mediaStatus = status
            return movie
        }
        var adult = movie(6, "Adult", popularity: 90)
        adult.adult = true
        var cameo = MockSeerrServer.Movie(id: 7, title: "Cameo")
        cameo.cast = ["Denis Villeneuve"]
        return MockSeerrServer(jellyfin: jellyfin, movies: [
            movie(1, "Arrival", popularity: 200),
            movie(2, "Dune", popularity: 140),
            movie(3, "Incendies", popularity: 12),
            movie(4, "Prisoners", popularity: 45, status: 2),
            movie(5, "Sicario", popularity: 60, status: 5),
            movie(8, "Blocklisted", popularity: 100, status: 6),
            adult,
            cameo,
        ])
    }

    /// The open profile's, signed in to `seerr` unless told otherwise.
    func profile(seerr server: MockSeerrServer, signsIn: Bool = true) async throws -> CurrentProfileViewModel {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
        if signsIn { try await seerr.signIn(as: session, jellyfin: client) }
        return CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
    }

    func personAsks(_ name: String) -> Int {
        jellyfin.requests.filter { $0.url?.path == "/Persons/\(name)" }.count
    }

    @Test func suggestsTheMoviesSomeoneDirectedThatArentOnTheServerMostPopularFirst() async throws {
        let server = makeSeerr()
        let profile = try await profile(seerr: server)

        let directed = await profile.movieRequests.suggestions(by: "Denis Villeneuve", as: .director)

        #expect(directed.map(\.name) == ["Dune", "Prisoners", "Incendies"])
        #expect(directed.allSatisfy { !$0.isOnServer })
        #expect(directed.map(\.requestStatus) == [.notRequested, .requested, .notRequested])
        // Their posters say where asking for each has got to.
        let prisoners = MediaItem(id: "seerr-movie-4", name: "Prisoners", kind: .movie, tmdbID: 4, isOnServer: false)
        #expect(MediaCardViewModel(item: prisoners, requestUpdates: profile.movieRequests.updates).requestLabel == "Requested")
        #expect(server.requests.contains { $0.url?.path == "/api/v1/person/\(villeneuve)/combined_credits" })
    }

    @Test func suggestsTheMoviesSomeoneIsInApartFromThoseTheyDirected() async throws {
        let server = makeSeerr()
        let profile = try await profile(seerr: server)

        #expect(await profile.movieRequests.suggestions(by: "Denis Villeneuve", as: .actor).map(\.name) == ["Cameo"])
    }

    @Test func suggestsNoMoreThanItsLimit() async throws {
        let server = makeSeerr()
        let profile = try await profile(seerr: server)

        #expect(await profile.movieRequests.suggestions(by: "Denis Villeneuve", as: .director, limit: 2).map(\.name) == ["Dune", "Prisoners"])
    }

    @Test func asksTheServerWhoSomeoneIsOnceForEveryRowByThem() async throws {
        let server = makeSeerr()
        let profile = try await profile(seerr: server)

        async let first = profile.movieRequests.suggestions(by: "Denis Villeneuve", as: .director)
        async let second = profile.movieRequests.suggestions(by: "Denis Villeneuve", as: .actor)
        _ = await (first, second)
        _ = await profile.movieRequests.suggestions(by: "Denis Villeneuve", as: .director)

        #expect(personAsks("Denis Villeneuve") == 1)
    }

    @Test func suggestsNothingBySomeoneTheServerKnowsNoTMDbIDFor() async throws {
        let server = makeSeerr()
        let profile = try await profile(seerr: server)

        #expect(await profile.movieRequests.suggestions(by: "Amy Adams", as: .actor).isEmpty)
        #expect(await profile.movieRequests.suggestions(by: "No One", as: .actor).isEmpty)
        #expect(!server.requests.contains { $0.url?.path.hasSuffix("/combined_credits") == true })
    }

    @Test func suggestsNothingAndAsksNothingUntilTheProfileSignsIn() async throws {
        let server = makeSeerr()
        let profile = try await profile(seerr: server, signsIn: false)

        #expect(await profile.movieRequests.suggestions(by: "Denis Villeneuve", as: .director).isEmpty)
        #expect(personAsks("Denis Villeneuve") == 0)
    }

    @Test func suggestsNothingWhileTheProfileHasSeerrOff() async throws {
        let server = makeSeerr()
        let profile = try await profile(seerr: server)
        profile.preferences?.usesSeerr = false

        #expect(await profile.movieRequests.suggestions(by: "Denis Villeneuve", as: .director).isEmpty)
        #expect(personAsks("Denis Villeneuve") == 0)
    }

    @Test func signsInAgainWhenSeerrHasLetTheSignInGo() async throws {
        let server = makeSeerr()
        let profile = try await profile(seerr: server)
        server.expireAllSessions()

        let directed = await profile.movieRequests.suggestions(by: "Denis Villeneuve", as: .director)

        #expect(directed.map(\.name) == ["Dune", "Prisoners", "Incendies"])
        #expect(server.activeSessions.count == 1)
    }
}
