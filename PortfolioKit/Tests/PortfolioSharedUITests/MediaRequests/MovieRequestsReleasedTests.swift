import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Seerr suggests only movies out to watch at home, on digital or disc, not those only in theaters or
/// still to come: by their first release date, and for one out lately, by its details' releases.
@MainActor
struct MovieRequestsReleasedTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()

    /// Arrival (TMDb 1) is on the server, directed by Denis Villeneuve, whose TMDb ID it knows.
    let jellyfin: MockJellyfinServer = {
        var director = MockJellyfinServer.Person(name: "Denis Villeneuve", type: "Director")
        director.tmdbID = MockSeerrServer.personID(named: "Denis Villeneuve")
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.tmdbID = 1
        arrival.people = [director]
        return MockJellyfinServer(items: [arrival])
    }()

    /// What TMDb recommends for Arrival, in this order, one of each: out long ago (Old); out lately and
    /// on digital elsewhere (Streaming), on disc (On Disc), only in theaters (In Theaters), or on digital
    /// only next month (Streaming Soon); one Seerr can't describe (Unknown); one with no date (Undated);
    /// and one still to come (Coming).
    enum Suggested: Int, CaseIterable {
        case old = 2, streaming, onDisc, inTheaters, streamingSoon, unknown, undated, coming

        var title: String {
            switch self {
            case .old: "Old"
            case .streaming: "Streaming"
            case .onDisc: "On Disc"
            case .inTheaters: "In Theaters"
            case .streamingSoon: "Streaming Soon"
            case .unknown: "Unknown"
            case .undated: "Undated"
            case .coming: "Coming"
            }
        }
    }

    func makeSeerr() -> MockSeerrServer {
        let lately = MockSeerrServer.Movie.date(daysFromNow: -60)
        func movie(_ suggested: Suggested) -> MockSeerrServer.Movie {
            var movie = MockSeerrServer.Movie(id: suggested.rawValue, title: suggested.title, releaseDate: lately)
            movie.director = "Denis Villeneuve"
            movie.popularity = Double(100 - suggested.rawValue)
            movie.certification = "PG-13"
            switch suggested {
            case .old:
                movie.releaseDate = "2016-11-11"
            case .streaming:
                movie.releases = [.digital(on: MockSeerrServer.Movie.date(daysFromNow: -10), in: "GB")]
            case .onDisc:
                movie.releases = [.physical(on: MockSeerrServer.Movie.date(daysFromNow: -1))]
            case .inTheaters:
                break
            case .streamingSoon:
                movie.releases = [.digital(on: MockSeerrServer.Movie.date(daysFromNow: 30))]
            case .unknown:
                movie.failsDetails = true
            case .undated:
                movie.releaseDate = nil
            case .coming:
                movie.releaseDate = MockSeerrServer.Movie.date(daysFromNow: 20)
            }
            return movie
        }
        var arrival = MockSeerrServer.Movie(id: 1, title: "Arrival")
        arrival.director = "Denis Villeneuve"
        arrival.recommendations = Suggested.allCases.map(\.rawValue)
        return MockSeerrServer(jellyfin: jellyfin, movies: [arrival] + Suggested.allCases.map(movie))
    }

    /// The open profile, signed in to `server`.
    func profile(on server: MockSeerrServer) async throws -> CurrentProfileViewModel {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
        try await seerr.signIn(as: session, jellyfin: client)
        return CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
    }

    /// Arrival, as the server lists it.
    func arrival() async throws -> MediaItem {
        let session = try #require(sessionManager.state.session)
        return try #require(try await client.recentlyAdded(for: session).first { $0.name == "Arrival" })
    }

    /// How many times `server` was asked for `movie`'s details.
    func detailsAsked(of movie: Suggested, on server: MockSeerrServer) -> Int {
        server.requests.count { $0.url?.path == "/api/v1/movie/\(movie.rawValue)" }
    }

    // MARK: The rule

    @Test func goesByTheFirstReleaseDate() throws {
        let now = try Date("2026-12-06T12:00:00Z", strategy: .iso8601)
        func check(_ date: String?) throws -> MovieRequests.ReleaseCheck {
            MovieRequests.releaseCheck(premiering: try date.map { try Date($0, strategy: .iso8601) }, now: now)
        }

        // None, or one to come: not out, without asking.
        #expect(try check(nil) == .notOut)
        #expect(try check("2026-12-07T00:00:00Z") == .notOut)
        // More than six months ago: out, without asking.
        #expect(try check("2026-06-05T00:00:00Z") == .out)
        #expect(try check("1999-03-31T00:00:00Z") == .out)
        // Since: its details are asked.
        #expect(try check("2026-06-07T00:00:00Z") == .recent)
        #expect(try check("2026-12-06T00:00:00Z") == .recent)
    }

    @Test func goesByADigitalOrDiscReleaseForAMovieOutLately() throws {
        let now = try Date("2026-12-06T12:00:00Z", strategy: .iso8601)
        func isOut(_ date: String?) throws -> Bool {
            MovieRequests.isOutAtHome(MediaItemDetails(homeReleaseDate: try date.map { try Date($0, strategy: .iso8601) }), now: now)
        }

        #expect(try isOut("2026-11-20T00:00:00Z"))
        #expect(try isOut("2026-12-06T00:00:00Z"))
        #expect(try !isOut("2026-12-20T00:00:00Z"))
        #expect(try !isOut(nil))
    }

    // MARK: Suggestions

    @Test func suggestsOnlyMoviesOutAtHomeAskingOnlyAboutThoseOutLately() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)

        let suggested = await profile.movieRequests.suggestions(like: try await arrival())

        #expect(suggested.map(\.name) == ["Old", "Streaming", "On Disc"])
        // Those out lately are asked about once each; the rest by their first release date alone.
        for movie in [Suggested.streaming, .onDisc, .inTheaters, .streamingSoon, .unknown] {
            #expect(detailsAsked(of: movie, on: server) == 1, "\(movie.title)")
        }
        for movie in [Suggested.old, .undated, .coming] {
            #expect(detailsAsked(of: movie, on: server) == 0, "\(movie.title)")
        }
    }

    @Test func asksForTheirReleasesWithoutRottenTomatoesScoresUnlessAPlatterAskedAlready() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        // A platter of Streaming was highlighted already.
        let streaming = MediaItem(id: "seerr-movie-\(Suggested.streaming.rawValue)", name: "Streaming", kind: .movie, tmdbID: Suggested.streaming.rawValue, isOnServer: false)
        _ = try await profile.movieRequests.details(of: streaming)

        let suggested = await profile.movieRequests.suggestions(like: try await arrival())

        #expect(suggested.map(\.name) == ["Old", "Streaming", "On Disc"])
        // Seerr looks scores up on Rotten Tomatoes itself, which deciding what to suggest doesn't need.
        let ratingsAsked = server.requests.filter { $0.url?.path.hasSuffix("/ratings") == true }.compactMap(\.url?.path)
        #expect(ratingsAsked == ["/api/v1/movie/\(Suggested.streaming.rawValue)/ratings"])
        // The platter's details serve for Streaming.
        #expect(detailsAsked(of: .streaming, on: server) == 1)
        #expect(detailsAsked(of: .onDisc, on: server) == 1)
    }

    @Test func keepsWhatItFoundButAsksAgainAboutOneItCouldntFindOut() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        _ = await profile.movieRequests.suggestions(like: try await arrival())
        // Seerr can describe Unknown now: it's on digital.
        let unknown = try #require(server.movies.firstIndex { $0.id == Suggested.unknown.rawValue })
        server.movies[unknown].failsDetails = false
        server.movies[unknown].releases = [.digital(on: MockSeerrServer.Movie.date(daysFromNow: -3))]

        let suggested = await profile.movieRequests.suggestions(like: try await arrival())

        #expect(suggested.map(\.name) == ["Old", "Streaming", "On Disc", "Unknown"])
        #expect(detailsAsked(of: .streaming, on: server) == 1)
        #expect(detailsAsked(of: .inTheaters, on: server) == 1)
        #expect(detailsAsked(of: .unknown, on: server) == 2)
    }

    @Test func asksOnlyAboutAsManyAsItsLimitNeeds() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)

        let suggested = await profile.movieRequests.suggestions(like: try await arrival(), limit: 2)

        #expect(suggested.map(\.name) == ["Old", "Streaming"])
        #expect(detailsAsked(of: .streaming, on: server) == 1)
        #expect(Suggested.allCases.filter { $0.rawValue > Suggested.streaming.rawValue }.allSatisfy { detailsAsked(of: $0, on: server) == 0 })
    }

    @Test func asksAboutTheNextOnesWhileThoseOutLatelyArentOut() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)

        // Of the first four, In Theaters isn't out, so it asks about Streaming Soon, which isn't either,
        // then Unknown, which it can't find out about.
        let suggested = await profile.movieRequests.suggestions(like: try await arrival(), limit: 4)

        #expect(suggested.map(\.name) == ["Old", "Streaming", "On Disc"])
    }

    @Test func leavesOutSomeonesMoviesNotOutAtHome() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)

        let directed = await profile.movieRequests.suggestions(by: "Denis Villeneuve", as: .director)

        // Most popular first; Arrival is on the server.
        #expect(directed.map(\.name) == ["Old", "Streaming", "On Disc"])
    }

    @Test func leavesThemOutOfAMoviesPageRelated() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let old = MediaItem(id: "seerr-movie-2", name: "Old", kind: .movie, tmdbID: Suggested.old.rawValue, isOnServer: false, requestStatus: .notRequested)
        let oldIndex = try #require(server.movies.firstIndex { $0.id == Suggested.old.rawValue })
        server.movies[oldIndex].similar = Suggested.allCases.filter { $0 != .old }.map(\.rawValue)

        let page = profile.makeMovieRequest(forMovie: old)
        await page.page.load()

        #expect(page.page.similar.map(\.item.name) == ["Streaming", "On Disc"])
    }
}
