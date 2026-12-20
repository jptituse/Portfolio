import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Home's rows of the server's recommendations, going on with movies beyond the server that Seerr
/// suggests (like the movie the profile watched or likes, or by the person who directed or stars in
/// them), against a mock Jellyfin server and a mock Seerr set up with it.
@MainActor
struct HomeViewModelSuggestionsTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()
    let movies = MockJellyfinServer.Library(name: "Movies", collectionType: "movies")
    /// Arrival's director and star, whom the server knows TMDb IDs for.
    let director = HomeViewModelSuggestionsTests.person("Denis Villeneuve", type: "Director")
    let star = HomeViewModelSuggestionsTests.person("Amy Adams", type: "Actor")

    nonisolated static func person(_ name: String, type: String) -> MockJellyfinServer.Person {
        var person = MockJellyfinServer.Person(name: name, type: type)
        person.tmdbID = MockSeerrServer.personID(named: name)
        return person
    }

    /// Arrival (TMDb 1) is watched, and the server finds Dune (2) and `likeArrival` more ("Like Arrival
    /// 1"…) like it; Heat (5) is liked, and the server finds Ronin (6) and `likeHeat` more like it;
    /// Prisoners and 5 more share Arrival's director, and 4 more its star. By default, each row of
    /// movies like one has the 6 movies a row needs from the server alone, as does the director's; the
    /// star's needs Seerr's.
    func makeJellyfin(likeArrival: Int = 5, likeHeat: Int = 5) -> MockJellyfinServer {
        let dune = movie("Dune", tmdbID: 2)
        let ronin = movie("Ronin", tmdbID: 6)
        let moreLikeArrival = names("Like Arrival", likeArrival).map { movie($0, tmdbID: nil) }
        let moreLikeHeat = names("Like Heat", likeHeat).map { movie($0, tmdbID: nil) }
        var arrival = movie("Arrival", tmdbID: 1)
        arrival.isPlayed = true
        arrival.playCount = 1
        arrival.lastPlayed = Date(timeIntervalSince1970: 1_780_000_000)
        arrival.people = [director, star]
        arrival.similar = [dune.id] + moreLikeArrival.map(\.id)
        var heat = movie("Heat", tmdbID: 5)
        heat.isFavorite = true
        heat.similar = [ronin.id] + moreLikeHeat.map(\.id)
        let directed = (["Prisoners"] + names("Directed by Denis Villeneuve", 5)).map { name in
            var movie = movie(name, tmdbID: name == "Prisoners" ? 7 : nil)
            movie.people = [director]
            return movie
        }
        let starring = names("Starring Amy Adams", 4).map { name in
            var movie = movie(name, tmdbID: nil)
            movie.people = [star]
            return movie
        }
        return MockJellyfinServer(
            libraries: [movies],
            items: [arrival, dune, heat, ronin] + directed + starring + moreLikeArrival + moreLikeHeat
        )
    }

    func movie(_ name: String, tmdbID: Int?) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, libraryID: movies.id)
        item.tmdbID = tmdbID
        return item
    }

    /// "`name` 1", "`name` 2" and on, `count` of them.
    func names(_ name: String, _ count: Int) -> [String] {
        (0..<count).map { "\(name) \($0 + 1)" }
    }

    /// The server's movies like Arrival, and like Heat, in a row of either, as `makeJellyfin()` has them,
    /// and its movies directed by Arrival's director, and starring its star.
    var likeArrival: [String] { ["Dune"] + names("Like Arrival", 5) }
    var likeHeat: [String] { ["Ronin"] + names("Like Heat", 5) }
    var directed: [String] { ["Prisoners"] + names("Directed by Denis Villeneuve", 5) }
    var starring: [String] { names("Starring Amy Adams", 4) }

    /// TMDb recommends Dune (on the server), Contact and Interstellar for Arrival, and finds Sicario like
    /// it; it recommends The Insider and Collateral for Heat. `extra` more movies are recommended for
    /// Arrival after those. Beyond the server, Denis Villeneuve directed Incendies and Enemy, Incendies
    /// the more popular, as well as Arrival and Prisoners, which are on it; Amy Adams is in Enchanted and
    /// Doubt, as well as Arrival.
    func makeSeerr(jellyfin: MockJellyfinServer, extra: Int = 0) -> MockSeerrServer {
        func movie(_ id: Int, _ title: String, popularity: Double, director: String? = nil, cast: [String] = []) -> MockSeerrServer.Movie {
            var movie = MockSeerrServer.Movie(id: id, title: title)
            movie.popularity = popularity
            movie.director = director
            movie.cast = cast
            return movie
        }
        let extras = (0..<extra).map { MockSeerrServer.Movie(id: 100 + $0, title: "Extra \($0 + 1)") }
        var arrival = movie(1, "Arrival", popularity: 90, director: "Denis Villeneuve", cast: ["Amy Adams"])
        arrival.recommendations = [2, 3, 4] + extras.map(\.id)
        arrival.similar = [8]
        var heat = MockSeerrServer.Movie(id: 5, title: "Heat")
        heat.recommendations = [9, 10]
        return MockSeerrServer(jellyfin: jellyfin, movies: [
            arrival, heat,
            .init(id: 2, title: "Dune"), .init(id: 3, title: "Contact"), .init(id: 4, title: "Interstellar"),
            .init(id: 8, title: "Sicario"), .init(id: 9, title: "The Insider"), .init(id: 10, title: "Collateral"),
            movie(7, "Prisoners", popularity: 80, director: "Denis Villeneuve"),
            movie(11, "Incendies", popularity: 30, director: "Denis Villeneuve"),
            movie(12, "Enemy", popularity: 20, director: "Denis Villeneuve"),
            movie(13, "Enchanted", popularity: 25, cast: ["Amy Adams"]),
            movie(14, "Doubt", popularity: 15, cast: ["Amy Adams"]),
        ] + extras)
    }

    /// The open profile, connected to `seerrServer` and signed in to it unless told otherwise, and its
    /// Home, which waits `timeout` for Seerr.
    func home(
        jellyfin: MockJellyfinServer,
        seerr seerrServer: MockSeerrServer,
        signsIn: Bool = true,
        timeout: Duration = HomeViewModel.suggestionsTimeout
    ) async throws -> (profile: CurrentProfileViewModel, home: HomeViewModel) {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: seerrServer.url), to: info.id)
        if signsIn { try await seerr.signIn(as: session, jellyfin: client) }
        let profile = CurrentProfileViewModel(
            client: client,
            sessionManager: sessionManager,
            seerr: seerr,
            devicePreferences: DevicePreferences(defaults: .forTesting()),
            defaults: .forTesting()
        )
        let home = HomeViewModel(
            client: client,
            session: session,
            preferences: profile.preferences,
            movieRequests: profile.movieRequests,
            suggestionsTimeout: timeout
        )
        return (profile, home)
    }

    func row(_ title: String, in home: HomeViewModel) -> RelatedMediaGroup? {
        home.groups.first { $0.title == title }
    }

    /// Requests that ask Seerr for suggestions.
    func suggestionRequests(to server: MockSeerrServer) -> Int {
        server.requests.count { request in
            let path = request.url?.path ?? ""
            return path.hasSuffix("/recommendations") || path.hasSuffix("/similar")
        }
    }

    @Test func addsSeerrsSuggestionsAfterTheServersMoviesLikeOneWatchedOrLiked() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()
        await home.goDownToTheLastRow()

        // Dune is on the server already, so Seerr's is left out.
        let watched = try #require(row("Because You Watched Arrival", in: home))
        #expect(watched.items.map(\.name) == likeArrival + ["Contact", "Interstellar", "Sicario"])
        #expect(watched.items.map(\.isOnServer) == Array(repeating: true, count: 6) + [false, false, false])
        let liked = try #require(row("Because You Liked Heat", in: home))
        #expect(liked.items.map(\.name) == likeHeat + ["The Insider", "Collateral"])
    }

    @Test func addsSeerrsMoviesByThePersonToADirectorsOrAnActorsRow() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()
        await home.goDownToTheLastRow()

        // Arrival and Prisoners are on the server, so Seerr's are left out; the rest, most popular first.
        let directorsRow = try #require(row("Directed by Denis Villeneuve", in: home))
        #expect(directorsRow.items.map(\.name) == directed + ["Incendies", "Enemy"])
        #expect(directorsRow.items.map(\.isOnServer) == Array(repeating: true, count: 6) + [false, false])
        // Four of the server's and Seerr's two make the star's row.
        let starsRow = try #require(row("Starring Amy Adams", in: home))
        #expect(starsRow.items.map(\.name) == starring + ["Enchanted", "Doubt"])
        #expect(starsRow.items.map(\.isOnServer) == [true, true, true, true, false, false])
    }

    @Test func leavesOutSeerrsSuggestionsNotOutToWatchAtHome() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        // Contact came out lately and is only in theaters; Interstellar is still to come; Incendies has no
        // date; Enchanted came out lately and is on digital already.
        func set(_ id: Int, _ change: (inout MockSeerrServer.Movie) -> Void) throws {
            let index = try #require(server.movies.firstIndex { $0.id == id })
            change(&server.movies[index])
        }
        try set(3) { $0.releaseDate = MockSeerrServer.Movie.date(daysFromNow: -40) }
        try set(4) { $0.releaseDate = MockSeerrServer.Movie.date(daysFromNow: 30) }
        try set(11) { $0.releaseDate = nil }
        try set(13) { movie in
            movie.releaseDate = MockSeerrServer.Movie.date(daysFromNow: -40)
            movie.releases = [.digital(on: MockSeerrServer.Movie.date(daysFromNow: -5))]
        }
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()
        await home.goDownToTheLastRow()

        #expect(row("Because You Watched Arrival", in: home)?.items.map(\.name) == likeArrival + ["Sicario"])
        #expect(row("Directed by Denis Villeneuve", in: home)?.items.map(\.name) == directed + ["Enemy"])
        #expect(row("Starring Amy Adams", in: home)?.items.map(\.name) == starring + ["Enchanted", "Doubt"])
    }

    @Test func keepsSixOfSeerrsSuggestionsAndFillsTheRestOfFifteenWithTheServers() async throws {
        let jellyfin = makeJellyfin(likeArrival: 15)
        let server = makeSeerr(jellyfin: jellyfin, extra: 12)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()
        await home.goDownToTheLastRow()

        // 16 of the server's and 14 of Seerr's: nine of the server's, then six of Seerr's.
        let watched = try #require(row("Because You Watched Arrival", in: home))
        #expect(watched.items.count { !$0.isOnServer } == HomeViewModel.suggestedMovieCount)
        #expect(watched.items.map(\.name) == ["Dune"] + names("Like Arrival", 8) + ["Contact", "Interstellar"] + names("Extra", 4))
        #expect(watched.items.count == HomeViewModel.recommendedMovieCount)
    }

    @Test func fillsARowWithMoreOfSeerrsSuggestionsWhereTheServerHasFewer() async throws {
        let jellyfin = makeJellyfin(likeArrival: 3)
        let server = makeSeerr(jellyfin: jellyfin, extra: 12)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()
        await home.goDownToTheLastRow()

        // The server's four, then eleven of Seerr's.
        let watched = try #require(row("Because You Watched Arrival", in: home))
        #expect(watched.items.map(\.name) == ["Dune"] + names("Like Arrival", 3) + ["Contact", "Interstellar"] + names("Extra", 9))
        #expect(watched.items.count == HomeViewModel.recommendedMovieCount)
    }

    @Test func showsUpToFifteenOfTheServersWithoutSeerr() async throws {
        let jellyfin = makeJellyfin(likeArrival: 20)
        let server = makeSeerr(jellyfin: jellyfin, extra: 12)
        let (profile, home) = try await home(jellyfin: jellyfin, seerr: server)
        profile.preferences?.usesSeerr = false

        await home.load()

        let watched = try #require(row("Because You Watched Arrival", in: home))
        #expect(watched.items.map(\.name) == ["Dune"] + names("Like Arrival", 14))
    }

    @Test func fillsARowFromTheServersAndSeerrsSuggestionsInTurn() {
        let server = (1...20).map { MediaItem(id: "m\($0)", name: "Movie \($0)", kind: .movie) }
        let seerr = (1...20).map { MediaItem(id: "seerr-movie-\($0)", name: "Suggestion \($0)", kind: .movie, tmdbID: $0, isOnServer: false) }
        let reason = Recommendation.Reason.watched(movieID: "arrival", name: "Arrival")
        func row(server count: Int, seerr suggested: Int) -> (server: Int, seerr: Int)? {
            let row = HomeViewModel.recommendationRow(
                Recommendation(reason: reason, items: Array(server.prefix(count))),
                adding: Array(seerr.prefix(suggested))
            )
            return row.map { ($0.items.count { $0.isOnServer }, $0.items.count { !$0.isOnServer }) }
        }

        // Seerr's six, and the server's fill the rest.
        #expect(row(server: 20, seerr: 20)! == (9, 6))
        // Fewer of Seerr's leave the server's more.
        #expect(row(server: 20, seerr: 2)! == (13, 2))
        // Fewer of the server's leave Seerr's more.
        #expect(row(server: 4, seerr: 20)! == (4, 11))
        // Short of 15 on both, all of each.
        #expect(row(server: 5, seerr: 3)! == (5, 3))
        #expect(row(server: 20, seerr: 0)! == (15, 0))
        #expect(row(server: 3, seerr: 2) == nil)
    }

    @Test func countsSeerrsSuggestionsTowardTheMoviesARowNeeds() async throws {
        // Four of the server's like Heat and Seerr's two make a row; two of the server's like Arrival and
        // Seerr's three don't.
        let jellyfin = makeJellyfin(likeArrival: 1, likeHeat: 3)
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        let liked = try #require(row("Because You Liked Heat", in: home))
        #expect(liked.items.map(\.name) == ["Ronin"] + names("Like Heat", 3) + ["The Insider", "Collateral"])
        #expect(liked.items.map(\.isOnServer) == [true, true, true, true, false, false])
        #expect(row("Because You Watched Arrival", in: home) == nil)
    }

    @Test func leavesOutARowThatNeedsSeerrsSuggestionsWhenSeerrIsSlow() async throws {
        let jellyfin = makeJellyfin(likeHeat: 3)
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server, timeout: .milliseconds(300))
        server.responseDelay = .seconds(10)

        await home.load()

        // Four of the server's alone aren't enough.
        #expect(row("Because You Liked Heat", in: home) == nil)
        #expect(row("Because You Watched Arrival", in: home)?.items.map(\.name) == likeArrival)
    }

    @Test func leavesOutASuggestionAlreadyInTheRow() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)
        await home.load()
        // Contact is added to the server, and the server finds it like Arrival too, before what's on the
        // server is asked again: Seerr's Contact isn't matched against it yet.
        let contact = movie("Contact", tmdbID: 3)
        jellyfin.items.append(contact)
        let arrival = try #require(jellyfin.items.firstIndex { $0.name == "Arrival" })
        jellyfin.items[arrival].similar.append(contact.id)

        await home.load()

        let watched = try #require(row("Because You Watched Arrival", in: home))
        #expect(watched.items.map(\.name) == likeArrival + ["Contact", "Interstellar", "Sicario"])
        #expect(watched.items.map(\.isOnServer) == Array(repeating: true, count: 7) + [false, false])
    }

    @Test func leavesOutSuggestionsAlreadyInARowByIdentifierOrTMDbID() {
        let dune = MediaItem(id: "dune", name: "Dune", kind: .movie, tmdbID: 2)
        let suggested = [
            MediaItem(id: "seerr-movie-2", name: "Dune", kind: .movie, tmdbID: 2, isOnServer: false),
            MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false),
            MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false),
        ]

        #expect(HomeViewModel.suggestions(suggested, besides: [dune]).map(\.id) == ["seerr-movie-3"])
    }

    @Test func doesWithoutSeerrsSuggestionsWhenItsSlow() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server, timeout: .milliseconds(300))
        server.responseDelay = .seconds(10)
        let started = ContinuousClock.now

        await home.load()

        #expect(ContinuousClock.now - started < .seconds(5))
        let watched = try #require(row("Because You Watched Arrival", in: home))
        #expect(watched.items.map(\.name) == likeArrival)
        // Everything else is there, but the star's row, which needs Seerr's movies.
        #expect(row("Because You Liked Heat", in: home)?.items.map(\.name) == likeHeat)
        #expect(row("Directed by Denis Villeneuve", in: home)?.items.map(\.name) == directed)
        #expect(row("Starring Amy Adams", in: home) == nil)
        // Latest Movies, which has every movie there, waits for rows sharing none, and comes in as focus
        // goes down.
        for _ in 0..<4 {
            guard let last = home.groups.last else { break }
            await home.focusEntered(row: last.id)
        }
        #expect(row("Latest Movies", in: home) != nil)
    }

    @Test func addsSeerrsSuggestionsAgainOnceItsQuickAgain() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server, timeout: .milliseconds(300))
        server.responseDelay = .seconds(10)
        await home.load()

        server.responseDelay = .zero
        await home.load()
        await home.goDownToTheLastRow()

        #expect(row("Because You Watched Arrival", in: home)?.items.map(\.name) == likeArrival + ["Contact", "Interstellar", "Sicario"])
    }

    @Test func asksNothingOfSeerrWhileItsOffForTheProfile() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (profile, home) = try await home(jellyfin: jellyfin, seerr: server)
        profile.preferences?.usesSeerr = false
        let asked = server.requests.count

        await home.load()

        #expect(server.requests.count == asked)
        #expect(row("Because You Watched Arrival", in: home)?.items.map(\.name) == likeArrival)
        // Nor the server what's on it, which only Seerr's suggestions need.
        #expect(!jellyfin.requests.contains { $0.url?.query?.contains("hasTmdbId=true") == true })
    }

    @Test func asksNothingOfSeerrUntilTheProfileSignsIn() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server, signsIn: false)
        let asked = server.requests.count

        await home.load()

        #expect(server.requests.count == asked)
        #expect(row("Because You Watched Arrival", in: home)?.items.map(\.name) == likeArrival)
        #expect(row("Directed by Denis Villeneuve", in: home)?.items.map(\.name) == directed)
        // Nor the server who people are on TMDb.
        #expect(!jellyfin.requests.contains { $0.url?.path.hasPrefix("/Persons/") == true })
    }

    @Test func asksWhatsOnTheServerOnceAndNothingMoreToFindEachRowsMovie() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        // The movies the rows are like are found among the movies on the server, by their identifiers,
        // not asked for by them. (The Top 10 Shows asks which shows are there, apart.)
        #expect(jellyfin.requests.count { request in
            let query = request.url?.query ?? ""
            return request.url?.path == "/Items" && query.contains("hasTmdbId=true") && query.contains("includeItemTypes=Movie")
        } == 1)
        #expect(!jellyfin.requests.contains { request in
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
            return query.contains { $0.name == "ids" }
        })
        // Two lists for each of the two rows of movies like one, and one of credits for each person's.
        #expect(suggestionRequests(to: server) == 4)
        #expect(server.requests.count { $0.url?.path.hasSuffix("/combined_credits") == true } == 2)
    }

    @Test func signsInToSeerrAgainOnceForEveryRow() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)
        server.expireAllSessions()

        await home.load()
        await home.goDownToTheLastRow()

        #expect(server.activeSessions.count == 1)
        #expect(row("Because You Watched Arrival", in: home)?.items.count == 9)
        #expect(row("Because You Liked Heat", in: home)?.items.count == 8)
        #expect(row("Directed by Denis Villeneuve", in: home)?.items.count == 8)
        #expect(row("Starring Amy Adams", in: home)?.items.count == 6)
    }

    // MARK: Adult content

    /// Makes Seerr's Contact (like Arrival), Incendies (Denis Villeneuve's) and Doubt (Amy Adams's) adult
    /// content, by their overviews or names, and names one of the server's movies like Arrival as one would
    /// be: "The Thomas Crown Affair".
    func makeAdultContent(jellyfin: MockJellyfinServer, seerr server: MockSeerrServer) throws {
        let likeArrival = try #require(jellyfin.items.firstIndex { $0.name == "Like Arrival 1" })
        jellyfin.items[likeArrival].name = "The Thomas Crown Affair"
        for (id, overview) in [(3, "An astronomer's affair with the stars."), (11, "Twins uncover their mother's past as a prostitute.")] {
            let index = try #require(server.movies.firstIndex { $0.id == id })
            server.movies[index].overview = overview
        }
        let doubt = try #require(server.movies.firstIndex { $0.id == 14 })
        server.movies[doubt].title = "Sex and Doubt"
    }

    @Test func leavesOutSeerrsAdultContentButNeverTheServersOwnMovies() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        try makeAdultContent(jellyfin: jellyfin, seerr: server)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        let watched = try #require(row("Because You Watched Arrival", in: home))
        #expect(watched.items.map(\.name) == ["Dune", "The Thomas Crown Affair"] + names("Like Arrival", 5).dropFirst() + ["Interstellar", "Sicario"])
        #expect(row("Directed by Denis Villeneuve", in: home)?.items.map(\.name) == directed + ["Enemy"])
        // Four of the server's and Enchanted fall short of the six a row needs.
        #expect(row("Starring Amy Adams", in: home) == nil)
    }

    @Test func showsSeerrsAdultContentOnceTheProfileTurnsItOff() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        try makeAdultContent(jellyfin: jellyfin, seerr: server)
        let (profile, home) = try await home(jellyfin: jellyfin, seerr: server)
        await home.load()

        profile.preferences?.hidesAdultContent = false
        await home.load()
        await home.goDownToTheLastRow()

        #expect(row("Because You Watched Arrival", in: home)?.items.map(\.name).suffix(3) == ["Contact", "Interstellar", "Sicario"])
        #expect(row("Directed by Denis Villeneuve", in: home)?.items.map(\.name) == directed + ["Incendies", "Enemy"])
        #expect(row("Starring Amy Adams", in: home)?.items.map(\.name) == starring + ["Enchanted", "Sex and Doubt"])
    }

    @Test func drawsEachCardsArtworkFromWhereItIs() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)
        let images = try #require(home.images)
        let size = CGSize(width: 500, height: 750)

        let onServer = MediaItem(id: "arrival", name: "Arrival", kind: .movie, images: [.primary: "tag"])
        let suggested = MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, images: [.primary: "/contact.jpg"], tmdbID: 3, isOnServer: false)

        #expect(images.url(for: onServer, .primary, pixelSize: size)?.host() == jellyfin.url.host())
        #expect(images.url(for: suggested, .primary, pixelSize: size)?.absoluteString == "https://image.tmdb.org/t/p/w500/contact.jpg")
    }
}
