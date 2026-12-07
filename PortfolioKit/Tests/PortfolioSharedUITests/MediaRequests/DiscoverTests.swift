import CoreGraphics
import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Discover: Seerr's movies beyond the open profile's server, laid out as a library, against mock Jellyfin
/// and Seerr servers.
@MainActor
struct DiscoverTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()
    let preferences = DevicePreferences(defaults: .forTesting())
    let pipeline = ImagePipeline(configuration: MockJellyfinServer.sessionConfiguration)

    /// A movie on the Jellyfin server, with its TMDb ID, played `daysAgo` if given.
    static func onServer(_ name: String, tmdbID: Int, playedDaysAgo daysAgo: Double? = nil) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name)
        item.tmdbID = tmdbID
        if let daysAgo {
            item.isPlayed = true
            item.playCount = 1
            item.lastPlayed = Date(timeIntervalSinceNow: -daysAgo * 24 * 60 * 60)
        }
        return item
    }

    static func movie(_ id: Int, _ title: String, popularity: Double = 0, trendingRank: Int? = nil, genres: [String] = []) -> MockSeerrServer.Movie {
        var movie = MockSeerrServer.Movie(id: id, title: title)
        movie.popularity = popularity
        movie.trendingRank = trendingRank
        movie.genres = genres
        return movie
    }

    /// The profile, signed in to `seerr` on `jellyfin`.
    func profile(jellyfin: MockJellyfinServer, seerr server: MockSeerrServer) async throws -> CurrentProfileViewModel {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
        try await seerr.signIn(as: session, jellyfin: client)
        return CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: preferences, defaults: .forTesting())
    }

    /// Discover, as the profile's main UI makes it, with images going nowhere.
    func discover(for profile: CurrentProfileViewModel) -> LibraryViewModel {
        LibraryViewModel(
            source: DiscoverSource(requests: profile.movieRequests, serverName: "Living Room"),
            requestUpdates: profile.movieRequests.updates,
            pipeline: pipeline,
            settleDelay: .milliseconds(50),
            firstPageSize: SeerrClient.moviesPerPage,
            pageSize: 2 * SeerrClient.moviesPerPage
        )
    }

    /// Shows `sidebarItem` and waits for its first page.
    func show(_ sidebarItem: LibrarySidebarItem, in discover: LibraryViewModel) async {
        discover.sidebarItemSelected(sidebarItem)
        await waitUntil { discover.shownSidebarItem == sidebarItem && !discover.isLoading }
    }

    /// Waits for `condition`, for far longer than these tests' short delays.
    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func requests(to seerr: MockSeerrServer, at path: String) -> [URLRequest] {
        seerr.requests.filter { $0.url?.path == "/api/v1/" + path }
    }

    // MARK: What it lists

    @Test func namesItsListsWithoutOneOfWhatsComingOutAndStartsOnRecommendedForYou() async throws {
        let jellyfin = MockJellyfinServer()
        let profile = try await profile(jellyfin: jellyfin, seerr: MockSeerrServer(jellyfin: jellyfin))
        let discover = profile.makeDiscoverViewModel()

        #expect(discover.title == "Discover")
        #expect(discover.mainSidebarItems.map(discover.title(of:)) == ["Recommended for You", "Trending", "Popular"])
        #expect(discover.chosenSidebarItem == .discover(.recommended))
        #expect(discover.posterAspectRatio == 2.0 / 3)
        #expect(discover.images is SeerrImageResolver)
    }

    @Test func listsSeerrsMovieGenresUnderGenres() async throws {
        let jellyfin = MockJellyfinServer()
        let server = MockSeerrServer(jellyfin: jellyfin)
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)

        await discover.load()

        #expect(discover.genres.map(\.name) == MockSeerrServer.movieGenres.map(\.name))
        #expect(discover.genres.first == Genre(id: "28", name: "Action"))
        #expect(discover.title(of: .genre(Genre(id: "878", name: "Science Fiction"))) == "Science Fiction")
    }

    // MARK: Recommended for You

    @Test func recommendsMoviesLikeTheOnesWatchedMostRecentlyTakingEachInTurn() async throws {
        // Arrival was watched last, then Dune; Blade Runner is on the server, unwatched.
        let jellyfin = MockJellyfinServer(items: [
            Self.onServer("Dune", tmdbID: 2, playedDaysAgo: 3),
            Self.onServer("Arrival", tmdbID: 1, playedDaysAgo: 1),
            Self.onServer("Blade Runner", tmdbID: 7),
        ])
        var arrival = Self.movie(1, "Arrival")
        arrival.recommendations = [3, 7]
        arrival.similar = [4]
        var dune = Self.movie(2, "Dune")
        dune.recommendations = [5]
        dune.similar = [3]
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            arrival, dune, Self.movie(3, "Contact"), Self.movie(4, "Interstellar"), Self.movie(5, "Dune: Part Two"), Self.movie(7, "Blade Runner"),
        ])
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)

        await discover.load()

        // Arrival's first, then Dune's first, then Arrival's second; Blade Runner's on the server, and
        // Contact is listed once.
        #expect(discover.shownSidebarItem == .discover(.recommended))
        #expect(discover.items.map(\.name) == ["Contact", "Dune: Part Two", "Interstellar"])
        #expect(discover.items.allSatisfy { !$0.isOnServer })
        #expect(discover.card(for: discover.items[0]).requestLabel == "Request Movie")
    }

    @Test func recommendsNothingBeforeTheProfileHasWatchedAMovie() async throws {
        let jellyfin = MockJellyfinServer(items: [Self.onServer("Arrival", tmdbID: 1)])
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [Self.movie(1, "Arrival")])
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)

        await discover.load()

        #expect(discover.items.isEmpty)
        #expect(discover.message == "Nothing here yet.")
        #expect(requests(to: server, at: "movie/1/recommendations").isEmpty)
    }

    // MARK: Seerr's lists

    @Test func listsWhatsTrendingThatIsntOnTheServer() async throws {
        let jellyfin = MockJellyfinServer(items: [Self.onServer("Arrival", tmdbID: 1)])
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.movie(1, "Arrival", trendingRank: 1), Self.movie(3, "Contact", trendingRank: 2), Self.movie(4, "Interstellar"),
        ])
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)

        await show(.discover(.trending), in: discover)

        #expect(discover.items.map(\.name) == ["Contact"])
    }

    @Test func listsTheMostPopular() async throws {
        let jellyfin = MockJellyfinServer(items: [Self.onServer("Arrival", tmdbID: 1)])
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.movie(1, "Arrival", popularity: 9), Self.movie(3, "Contact", popularity: 2), Self.movie(4, "Interstellar", popularity: 5),
        ])
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)

        await show(.discover(.popular), in: discover)

        #expect(discover.items.map(\.name) == ["Interstellar", "Contact"])
    }

    // MARK: Out at home

    /// Seerr's movies, each in Science Fiction and trending, in the same order by `popularity` and
    /// `trendingRank`: Old, out long ago; Streaming, out lately and on digital; In Theaters, out lately
    /// and only in theaters; Coming, still to come; and Undated.
    static func releases() -> [MockSeerrServer.Movie] {
        let lately = MockSeerrServer.Movie.date(daysFromNow: -30)
        func movie(_ id: Int, _ title: String, releaseDate: String?, releases: [MockSeerrServer.Movie.Release] = []) -> MockSeerrServer.Movie {
            var movie = Self.movie(id, title, popularity: Double(10 - id), trendingRank: id, genres: ["Science Fiction"])
            movie.releaseDate = releaseDate
            movie.releases = releases
            return movie
        }
        return [
            movie(1, "Old", releaseDate: "2014-11-07"),
            movie(2, "Streaming", releaseDate: lately, releases: [.digital(on: MockSeerrServer.Movie.date(daysFromNow: -2), in: "AU")]),
            movie(3, "In Theaters", releaseDate: lately),
            movie(4, "Coming", releaseDate: MockSeerrServer.Movie.date(daysFromNow: 40)),
            movie(5, "Undated", releaseDate: nil),
        ]
    }

    @Test func listsOnlyMoviesOutToWatchAtHomeAskingAboutThoseOutLately() async throws {
        let jellyfin = MockJellyfinServer()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: Self.releases())
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)
        await discover.load()
        let scienceFiction = try #require(discover.genres.first { $0.name == "Science Fiction" })

        for list in [LibrarySidebarItem.discover(.trending), .discover(.popular), .genre(scienceFiction)] {
            await show(list, in: discover)
            #expect(discover.items.map(\.name) == ["Old", "Streaming"], "\(discover.title(of: list))")
        }
        // Each once, kept for every list.
        #expect(requests(to: server, at: "movie/2").count == 1)
        #expect(requests(to: server, at: "movie/3").count == 1)
        #expect([1, 4, 5].allSatisfy { requests(to: server, at: "movie/\($0)").isEmpty })
    }

    @Test func recommendsOnlyMoviesOutToWatchAtHome() async throws {
        let jellyfin = MockJellyfinServer(items: [Self.onServer("Arrival", tmdbID: 9, playedDaysAgo: 1)])
        var arrival = Self.movie(9, "Arrival")
        arrival.recommendations = [1, 2, 3, 4, 5]
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [arrival] + Self.releases())
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)

        await discover.load()

        #expect(discover.shownSidebarItem == .discover(.recommended))
        #expect(discover.items.map(\.name) == ["Old", "Streaming"])
    }

    @Test func listsAGenresMostPopularMoviesThatArentOnTheServer() async throws {
        let jellyfin = MockJellyfinServer(items: [Self.onServer("Arrival", tmdbID: 1)])
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.movie(1, "Arrival", popularity: 9, genres: ["Science Fiction"]),
            Self.movie(3, "Contact", popularity: 2, genres: ["Science Fiction", "Drama"]),
            Self.movie(4, "Interstellar", popularity: 5, genres: ["Science Fiction"]),
            Self.movie(6, "Paddington", popularity: 7, genres: ["Family"]),
        ])
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)
        await discover.load()
        let scienceFiction = try #require(discover.genres.first { $0.name == "Science Fiction" })

        await show(.genre(scienceFiction), in: discover)

        #expect(discover.items.map(\.name) == ["Interstellar", "Contact"])
    }

    // MARK: Pages

    /// Seerr's most popular movies, `count` of them, the most popular first: "Movie 60" down to "Movie 01".
    static func popular(_ count: Int) -> [MockSeerrServer.Movie] {
        (1...count).map { movie($0, String(format: "Movie %02d", $0), popularity: Double($0)) }
    }

    @Test func loadsMoreAsTheGridNearsTheEndPastWhatsOnTheServer() async throws {
        // The server has the ten least popular.
        let jellyfin = MockJellyfinServer(items: (1...10).map { Self.onServer("Movie \($0)", tmdbID: $0) })
        let server = MockSeerrServer(jellyfin: jellyfin, movies: Self.popular(60))
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)
        await show(.discover(.popular), in: discover)
        // One of Seerr's pages.
        #expect(discover.items.count == 20)

        discover.itemAppeared(try #require(discover.items.last))
        await waitUntil { discover.items.count > 20 }

        // The next two of Seerr's pages, but for what's on the server.
        #expect(discover.items.map(\.name) == (11...60).reversed().map { String(format: "Movie %02d", $0) })
        let asked = requests(to: server, at: "discover/movies").count
        discover.itemAppeared(try #require(discover.items.last))
        try await Task.sleep(for: .milliseconds(100))
        // That's every page.
        #expect(requests(to: server, at: "discover/movies").count == asked)
    }

    @Test func looksFurtherWhileNothingOnAPageIsOutAtHome() async throws {
        // Seerr's first page is all out lately and only in theaters.
        let lately = MockSeerrServer.Movie.date(daysFromNow: -30)
        let movies = Self.popular(60).map { movie in
            var movie = movie
            if movie.id > 40 { movie.releaseDate = lately }
            return movie
        }
        let jellyfin = MockJellyfinServer()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: movies)
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)

        await show(.discover(.popular), in: discover)

        #expect(discover.items.map(\.name) == (21...40).reversed().map { String(format: "Movie %02d", $0) })
        // The next load starts past the second page.
        discover.itemAppeared(try #require(discover.items.last))
        await waitUntil { discover.items.count > 20 }
        #expect(discover.items.map(\.name) == (1...40).reversed().map { String(format: "Movie %02d", $0) })
    }

    @Test func looksFurtherWhileAPageIsAllOnTheServer() async throws {
        // The server has the twenty most popular: Seerr's whole first page.
        let jellyfin = MockJellyfinServer(items: (41...60).map { Self.onServer("Movie \($0)", tmdbID: $0) })
        let server = MockSeerrServer(jellyfin: jellyfin, movies: Self.popular(60))
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)

        await show(.discover(.popular), in: discover)

        #expect(discover.items.map(\.name) == (21...40).reversed().map { String(format: "Movie %02d", $0) })
        #expect(requests(to: server, at: "discover/movies").compactMap(\.url?.query).filter { !$0.contains("genre") }.count == 2)
    }

    // MARK: Requests

    @Test func labelsEachPosterWithWhereAskingForItHasGotToAsSeerrLastSaid() async throws {
        let jellyfin = MockJellyfinServer()
        // Contact is waiting for approval, asked for since a row of Home's listed it.
        var contact = Self.movie(3, "Contact", trendingRank: 2)
        contact.mediaStatus = 2
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [Self.movie(4, "Interstellar", trendingRank: 1), contact])
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        profile.movieRequests.updates.update(.notRequested, for: "seerr-movie-3")
        let discover = discover(for: profile)

        await show(.discover(.trending), in: discover)

        #expect(discover.items.map(\.name) == ["Interstellar", "Contact"])
        #expect(discover.items.map { discover.card(for: $0).requestLabel } == ["Request Movie", "Requested"])
    }

    @Test func turnsAPosterToRequestedOnceItsRequestedFromItsPage() async throws {
        let jellyfin = MockJellyfinServer()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [Self.movie(3, "Contact", trendingRank: 1)])
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)
        await show(.discover(.trending), in: discover)
        let poster = discover.card(for: try #require(discover.items.first))
        #expect(poster.requestLabel == "Request Movie")

        // Grown to full screen, its card makes its Request.
        let page = profile.makeMovieRequest(for: poster)
        await page.page.load()
        page.request()
        await waitUntil { !page.isRequesting }

        // Without loading the grid again.
        #expect(poster.requestLabel == "Requested")
    }

    // MARK: Adult content

    /// `movies`, those with IDs among `ids` adult content by their overviews.
    static func overviews(adult ids: some Sequence<Int>, of movies: [MockSeerrServer.Movie]) -> [MockSeerrServer.Movie] {
        let ids = Set(ids)
        return movies.map { movie in
            var movie = movie
            if ids.contains(movie.id) { movie.overview = "A stripper falls for a regular." }
            return movie
        }
    }

    @Test func leavesOutAdultContentByNameOrOverviewCountingItAsLeftOutSoAListStillFills() async throws {
        // Seerr's whole first page is adult content, and on its second, one is by its name and one by its
        // overview; one has a keyword only inside a word.
        var movies = Self.overviews(adult: Array(41...60) + [35], of: Self.popular(60))
        let index = try #require(movies.firstIndex { $0.id == 30 })
        movies[index].title = "Sex Education"
        let essex = try #require(movies.firstIndex { $0.id == 29 })
        movies[essex].overview = "Gangsters in Essex."
        let jellyfin = MockJellyfinServer()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: movies)
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)

        await show(.discover(.popular), in: discover)

        #expect(discover.items.map(\.name) == (21...40).reversed().filter { $0 != 35 && $0 != 30 }.map { String(format: "Movie %02d", $0) })
        #expect(discover.items.contains { $0.name == "Movie 29" })
        // The next load starts past the second page.
        discover.itemAppeared(try #require(discover.items.last))
        await waitUntil { discover.items.count > 18 }
        #expect(discover.items.map(\.name) == (1...40).reversed().filter { $0 != 35 && $0 != 30 }.map { String(format: "Movie %02d", $0) })
    }

    @Test func leavesItOutOfRecommendedForYouAndAGenre() async throws {
        let jellyfin = MockJellyfinServer(items: [Self.onServer("Arrival", tmdbID: 1, playedDaysAgo: 1)])
        var arrival = Self.movie(1, "Arrival", genres: ["Drama"])
        arrival.recommendations = [3, 4]
        let movies = Self.overviews(adult: [3], of: [
            arrival, Self.movie(3, "Contact", popularity: 2, genres: ["Drama"]), Self.movie(4, "Interstellar", popularity: 5, genres: ["Drama"]),
        ])
        let server = MockSeerrServer(jellyfin: jellyfin, movies: movies)
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)

        await discover.load()
        #expect(discover.items.map(\.name) == ["Interstellar"])
        let drama = try #require(discover.genres.first { $0.name == "Drama" })
        await show(.genre(drama), in: discover)
        #expect(discover.items.map(\.name) == ["Interstellar"])
    }

    @Test func showsItAgainOnceTheProfileTurnsItOffAndHidesItAtOnceOnceTheyTurnItOn() async throws {
        let jellyfin = MockJellyfinServer()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: Self.overviews(adult: [2], of: Self.popular(3)))
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        let discover = discover(for: profile)
        await show(.discover(.popular), in: discover)
        #expect(discover.items.map(\.name) == ["Movie 03", "Movie 01"])

        // Shown next, every list starts over.
        profile.preferences?.hidesAdultContent = false
        await discover.load()
        #expect(discover.items.map(\.name) == ["Movie 03", "Movie 02", "Movie 01"])

        // Left out of what's loaded, without asking Seerr again.
        let asked = server.requests.count
        profile.preferences?.hidesAdultContent = true
        #expect(discover.items.map(\.name) == ["Movie 03", "Movie 01"])
        #expect(server.requests.count == asked)
    }

    @Test func saysTheresNothingThereOnceItsAllLeftOut() async throws {
        let jellyfin = MockJellyfinServer()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: Self.overviews(adult: [1, 2], of: Self.popular(2)))
        let profile = try await profile(jellyfin: jellyfin, seerr: server)
        profile.preferences?.hidesAdultContent = false
        let discover = discover(for: profile)
        await show(.discover(.popular), in: discover)
        #expect(discover.message == nil)

        profile.preferences?.hidesAdultContent = true

        #expect(discover.items.isEmpty)
        #expect(discover.message == "Nothing here yet.")
    }

    // MARK: Failing

    @Test func saysWhenSeerrCantBeReached() async throws {
        let jellyfin = MockJellyfinServer(items: [Self.onServer("Arrival", tmdbID: 1)])
        var server: MockSeerrServer? = MockSeerrServer(jellyfin: jellyfin, movies: [Self.movie(3, "Contact", trendingRank: 1)])
        let profile = try await profile(jellyfin: jellyfin, seerr: try #require(server))
        let discover = discover(for: profile)
        // Nothing answers there now.
        server = nil

        await show(.discover(.trending), in: discover)

        #expect(discover.message == "Couldn't reach Seerr. Check that it's still running, and try again.")
    }
}
