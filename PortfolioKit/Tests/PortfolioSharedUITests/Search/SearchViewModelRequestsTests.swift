import CoreGraphics
import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Search finding titles beyond the server through Seerr, alongside the server's results and apart from
/// them, against a mock Jellyfin server and a mock Seerr set up with it.
@MainActor
struct SearchViewModelRequestsTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()

    /// Dune (TMDb 1) and Arrival (TMDb 10) are on the server, Dune in Science Fiction and Arrival in
    /// Drama, so both are genres there.
    func makeJellyfin() -> MockJellyfinServer {
        MockJellyfinServer(items: [
            Self.onServer("Dune", tmdbID: 1, genres: ["Science Fiction"]),
            Self.onServer("Arrival", tmdbID: 10, genres: ["Drama"]),
        ])
    }

    static func onServer(_ name: String, tmdbID: Int, genres: [String] = []) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, imageTags: ["Primary": "poster-\(tmdbID)"], genres: genres)
        item.tmdbID = tmdbID
        return item
    }

    /// TMDb has Dune (on the server), Dune: Part Two, a science fiction film, and Dune (1984), a drama,
    /// the more popular first.
    func makeSeerr(jellyfin: MockJellyfinServer) -> MockSeerrServer {
        MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.tmdb(1, "Dune", popularity: 5, genres: ["Science Fiction"]),
            Self.tmdb(2, "Dune: Part Two", popularity: 9, genres: ["Science Fiction"]),
            Self.tmdb(3, "Dune (1984)", popularity: 2, genres: ["Drama"]),
            Self.tmdb(4, "Contact", popularity: 7, genres: ["Drama"]),
        ])
    }

    static func tmdb(_ id: Int, _ title: String, popularity: Double, genres: [String]) -> MockSeerrServer.Movie {
        var movie = MockSeerrServer.Movie(id: id, title: title, posterPath: "/\(id).jpg")
        movie.popularity = popularity
        movie.genres = genres
        return movie
    }

    /// The open profile, connected to `seerrServer` and signed in to it unless told otherwise, and its
    /// Search, which gives Seerr `timeout` to answer.
    func search(
        jellyfin: MockJellyfinServer,
        seerr seerrServer: MockSeerrServer,
        signsIn: Bool = true,
        timeout: Duration = SearchViewModel.requestsTimeout
    ) async throws -> (profile: CurrentProfileViewModel, search: SearchViewModel) {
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
        let search = SearchViewModel(
            client: client,
            session: session,
            requests: profile.movieRequests.searching,
            requestsTimeout: timeout,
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
    func type(_ text: String, into search: SearchViewModel, seerr server: MockSeerrServer) async {
        search.text = text
        await waitUntil { search.resultsTerm == text }
        await waitUntil { search.beyondServerTerm == text }
    }

    /// How many pages of searches Seerr was asked for: three a search.
    func searches(to server: MockSeerrServer) -> Int {
        server.requests.count { $0.url?.path == "/api/v1/search" }
    }

    /// The server asked which movies, or shows, it has, by TMDb ID: a search asks for both at once.
    static let serverMoviesQuery = "hasTmdbId=true"

    var scienceFiction: Genre { Genre(id: MockJellyfinServer.genreID("Science Fiction"), name: "Science Fiction") }
    var drama: Genre { Genre(id: MockJellyfinServer.genreID("Drama"), name: "Drama") }

    // MARK: What shows

    @Test func findsTitlesBeyondTheServerInARowOfTheirOwnInTopResults() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune", into: search, seerr: server)

        #expect(search.items.map(\.name) == ["Dune"])
        // Seerr's Dune is on the server, so it's left out.
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two", "Dune (1984)"])
        #expect(search.titlesBeyondServer.allSatisfy { !$0.isOnServer })
        #expect(search.title(of: .beyondServer) == "Not in Library")
        #expect(!search.holdsRowForTitlesBeyondServer)
        #expect(search.message == nil)
    }

    @Test func findsThemWhetherOrNotTheyreOutToWatchAtHome() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        // Dune: Part Two is still to come, and Dune (1984) came out lately and is only in theaters.
        for (id, daysFromNow) in [(2, 90), (3, -20)] {
            let index = try #require(server.movies.firstIndex { $0.id == id })
            server.movies[index].releaseDate = MockSeerrServer.Movie.date(daysFromNow: daysFromNow)
        }
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune", into: search, seerr: server)

        // Unlike Seerr's suggestions, with nothing asked of them.
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two", "Dune (1984)"])
        #expect(!server.requests.contains { $0.url?.path == "/api/v1/movie/3" })
    }

    @Test func listsTheirFilterLastOnlyWhenSeerrFindsAny() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        search.loadGenres()
        await waitUntil { search.genres.count == 2 }

        await type("dune", into: search, seerr: server)
        #expect(search.filters == [.topResults, .movies, .genre(drama), .genre(scienceFiction), .beyondServer], "It goes last, after the kinds and the genres")

        await type("arrival", into: search, seerr: server)
        #expect(!search.filters.contains(.beyondServer), "Seerr found nothing beyond the server")
    }

    @Test func theirOwnFilterIsAGridOfThemWithoutAskingAgain() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        await type("dune", into: search, seerr: server)
        let asked = searches(to: server)

        search.filterSelected(.beyondServer)
        await waitUntil { search.resultsFilter == .beyondServer }

        #expect(search.items.map(\.name) == ["Dune: Part Two", "Dune (1984)"])
        #expect(search.titlesBeyondServer.isEmpty, "In their own filter, they're the grid, not a row")
        #expect(search.episodes.isEmpty && search.people.isEmpty)
        #expect(search.gridShape == .poster)
        #expect(searches(to: server) == asked, "What Seerr found should be kept for the text")
    }

    @Test func typingInTheirFilterSearchesSeerr() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        await type("dune", into: search, seerr: server)
        search.filterSelected(.beyondServer)
        await waitUntil { search.resultsFilter == .beyondServer }

        await type("contact", into: search, seerr: server)

        #expect(search.resultsFilter == .beyondServer)
        #expect(search.items.map(\.name) == ["Contact"])
    }

    @Test func aGenreHasThoseInItByNameInARowAfterItsGrid() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        search.loadGenres()
        await waitUntil { search.genres.count == 2 }
        await type("dune", into: search, seerr: server)

        // Drama has nothing on the server for "dune", but has Dune (1984) beyond it.
        #expect(search.filters.suffix(3) == [.genre(drama), .genre(scienceFiction), .beyondServer])

        search.filterSelected(.genre(scienceFiction))
        await waitUntil { search.resultsFilter == .genre(scienceFiction) }
        #expect(search.items.map(\.name) == ["Dune"])
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two"])

        search.filterSelected(.genre(drama))
        await waitUntil { search.resultsFilter == .genre(drama) }
        #expect(search.items.isEmpty)
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune (1984)"])
        #expect(search.message == nil)
    }

    @Test func otherFiltersShowNoneOfThem() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        await type("dune", into: search, seerr: server)

        search.filterSelected(.movies)
        await waitUntil { search.resultsFilter == .movies }

        #expect(search.items.map(\.name) == ["Dune"])
        #expect(search.titlesBeyondServer.isEmpty)
    }

    @Test func leavesOutOneTheServerFoundToo() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        await type("dune", into: search, seerr: server)
        // Dune: Part Two is added to the server before what's on it is asked again: Seerr's isn't matched
        // against it yet.
        jellyfin.items.append(Self.onServer("Dune: Part Two", tmdbID: 2, genres: ["Science Fiction"]))

        await type("dune:", into: search, seerr: server)

        #expect(search.items.map(\.name) == ["Dune: Part Two"])
        #expect(search.titlesBeyondServer.isEmpty)
    }

    // MARK: Titles on the server (the owner's call)

    /// Seven Pounds (11), which the server's search finds, and Se7en (807), which TMDb also knows as Seven
    /// and the server's search misses, are both on the server; Seerr has Se7en on its own media server too.
    /// Seven Samurai (12) isn't on the server.
    func addSevens(to jellyfin: MockJellyfinServer, _ server: MockSeerrServer) {
        jellyfin.items += [
            Self.onServer("Seven Pounds", tmdbID: 11, genres: ["Drama"]),
            Self.onServer("Se7en", tmdbID: 807, genres: ["Crime"]),
        ]
        var se7en = Self.tmdb(807, "Se7en", popularity: 8, genres: ["Crime"])
        se7en.alternativeTitles = ["Seven"]
        se7en.mediaStatus = 5
        server.movies += [
            se7en,
            Self.tmdb(11, "Seven Pounds", popularity: 6, genres: ["Drama"]),
            Self.tmdb(12, "Seven Samurai", popularity: 4, genres: ["Drama"]),
        ]
    }

    @Test func showsATitleTheServerFoundOnlyWhereTheServerPutIt() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        // Seerr has Dune on its own media server, as it has the profile's.
        server.movies[0].mediaStatus = 5
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune", into: search, seerr: server)

        #expect(search.items.map(\.name) == ["Dune"], "Seerr's Dune shouldn't be added again")
        #expect(!search.titlesBeyondServer.contains { $0.name == "Dune" })
    }

    @Test func addsATitleOnTheServerItsSearchMissedToItsGridAfterItsOwn() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        addSevens(to: jellyfin, server)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        search.loadGenres()
        await waitUntil { search.genres.count == 3 }

        await type("seven", into: search, seerr: server)

        // As the server's item, after what the server's search found, and not in Seerr's row.
        #expect(search.items.map(\.name) == ["Seven Pounds", "Se7en"])
        let se7en = try #require(search.items.last)
        #expect(se7en.isOnServer)
        #expect(se7en.id == jellyfin.items.first { $0.name == "Se7en" }?.id)
        #expect(search.card(for: se7en).requestLabel == nil)
        #expect(search.titlesBeyondServer.map(\.name) == ["Seven Samurai"])
        #expect(search.filters.contains(.movies))
        let crime = Genre(id: MockJellyfinServer.genreID("Crime"), name: "Crime")
        #expect(search.filters.contains(.genre(crime)))

        search.filterSelected(.movies)
        await waitUntil { search.resultsFilter == .movies }
        #expect(search.items.map(\.name) == ["Seven Pounds", "Se7en"])

        search.filterSelected(.genre(crime))
        await waitUntil { search.resultsFilter == .genre(crime) }
        #expect(search.items.map(\.name) == ["Se7en"])
        #expect(search.message == nil)

        search.filterSelected(.beyondServer)
        await waitUntil { search.resultsFilter == .beyondServer }
        #expect(search.items.map(\.name) == ["Seven Samurai"])
    }

    @Test func suggestsTheirNamesAfterTheServers() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune", into: search, seerr: server)

        #expect(search.suggestions == ["Dune", "Dune: Part Two", "Dune (1984)"])
    }

    @Test func drawsTheirArtworkFromTMDb() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        search.setArtworkSizes(
            poster: CGSize(width: 260, height: 390),
            still: CGSize(width: 420, height: 236),
            screen: CGSize(width: 1920, height: 1080),
            logo: CGSize(width: 400, height: 150),
            scale: 2
        )
        await type("dune", into: search, seerr: server)

        let beyond = search.card(for: try #require(search.titlesBeyondServer.first))
        let onServer = search.card(for: try #require(search.items.first))

        #expect(beyond.posterArtworkURL?.host() == "image.tmdb.org")
        #expect(onServer.posterArtworkURL?.host() == jellyfin.url.host())
        #expect(beyond.requestLabel == "Request Movie")
        #expect(onServer.requestLabel == nil)
        #expect(search.foundItem(withID: beyond.item.id) == beyond.item)
    }

    @Test func labelsEachWithWhereAskingForItHasGotToAsSeerrLastSaid() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        // Dune: Part Two is waiting for approval, asked for since a row of Home's listed it.
        server.movies[1].mediaStatus = 2
        let (profile, search) = try await search(jellyfin: jellyfin, seerr: server)
        profile.movieRequests.updates.update(.notRequested, for: "seerr-movie-2")

        await type("dune", into: search, seerr: server)

        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two", "Dune (1984)"])
        #expect(search.titlesBeyondServer.map { search.card(for: $0).requestLabel } == ["Requested", "Request Movie"])
    }

    @Test func turnsAPosterToRequestedOnceItsRequestedFromItsPage() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (profile, search) = try await search(jellyfin: jellyfin, seerr: server)
        await type("dune", into: search, seerr: server)
        let poster = search.card(for: try #require(search.titlesBeyondServer.first))
        #expect(poster.requestLabel == "Request Movie")

        // Grown to full screen, its card makes its Request.
        let page = profile.makeMovieRequest(for: poster)
        await page.page.load()
        page.request()
        await waitUntil { !page.isRequesting }

        // Without searching again.
        #expect(poster.requestLabel == "Requested")
    }

    @Test func clearingTheTextClearsThemAtOnce() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        await type("dune", into: search, seerr: server)

        search.text = ""

        #expect(search.titlesBeyondServer.isEmpty)
        #expect(!search.filters.contains(.beyondServer))
    }

    // MARK: Never waiting on Seerr

    @Test func showsTheServersResultsWithoutWaitingForSeerr() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server, timeout: .seconds(10))
        server.responseDelay = .seconds(8)

        search.text = "dune"
        await waitUntil { search.resultsTerm == "dune" }

        #expect(search.items.map(\.name) == ["Dune"], "The server's results should show while Seerr is slow")
        #expect(search.titlesBeyondServer.isEmpty)
        #expect(search.holdsRowForTitlesBeyondServer, "Seerr's row should hold its place meanwhile")
        #expect(search.message == nil)
        // Clearing the text cuts Seerr's search short.
        search.text = ""
        #expect(!search.holdsRowForTitlesBeyondServer)
    }

    @Test func foldsInWhatASlowSeerrFindsOnceItComes() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        server.responseDelay = .seconds(2.5)
        let started = ContinuousClock.now

        search.text = "dune"
        await waitUntil { search.resultsTerm == "dune" }
        #expect(ContinuousClock.now - started < .seconds(2))
        #expect(search.holdsRowForTitlesBeyondServer)

        await waitUntil(atMost: .seconds(6)) { search.beyondServerTerm == "dune" }

        #expect(ContinuousClock.now - started > .seconds(2), "It should come in after Home's 2 seconds")
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two", "Dune (1984)"])
        #expect(!search.holdsRowForTitlesBeyondServer)
        #expect(search.items.map(\.name) == ["Dune"])
    }

    @Test func holdsTheRowsPlaceWhereTheServerFoundNothing() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        server.responseDelay = .milliseconds(500)

        search.text = "contact"
        await waitUntil { search.resultsTerm == "contact" }
        #expect(search.items.isEmpty)
        #expect(search.holdsRowForTitlesBeyondServer)
        #expect(search.message == nil, "It shouldn't say nothing matches before Seerr has answered")

        await waitUntil { search.beyondServerTerm == "contact" }
        #expect(search.titlesBeyondServer.map(\.name) == ["Contact"])
        #expect(!search.holdsRowForTitlesBeyondServer)
        #expect(search.message == nil)
    }

    @Test func saysNothingMatchesOnlyOnceBothHaveAnswered() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        server.responseDelay = .milliseconds(500)

        search.text = "zzz"
        await waitUntil { search.resultsTerm == "zzz" }
        #expect(search.message == nil)
        #expect(search.holdsRowForTitlesBeyondServer)

        await waitUntil { search.beyondServerTerm == "zzz" }
        #expect(search.message == "Nothing matches “zzz”.")
        #expect(!search.holdsRowForTitlesBeyondServer, "A row with nothing in it should go")
        #expect(search.filters == [.topResults])
    }

    @Test func holdsAGridsPlaceWhereOnlySeerrsCouldShow() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        server.responseDelay = .milliseconds(500)

        // Their own filter, whose grid they are.
        search.filterSelected(.beyondServer)
        search.text = "contact"
        await waitUntil { search.resultsTerm == "contact" }
        #expect(search.holdsGridForRequestService)
        #expect(!search.holdsRowForTitlesBeyondServer)
        #expect(search.message == nil)
        await waitUntil { search.beyondServerTerm == "contact" }
        #expect(search.items.map(\.name) == ["Contact"])
        #expect(!search.holdsGridForRequestService)

        // Movies, where those on the server Seerr finds would join the server's.
        search.filterSelected(.movies)
        search.text = "interstellar"
        await waitUntil { search.resultsTerm == "interstellar" }
        #expect(search.holdsGridForRequestService)
        #expect(search.message == nil)
        await waitUntil { search.beyondServerTerm == "interstellar" }
        #expect(!search.holdsGridForRequestService)
        #expect(search.message == "Nothing matches “interstellar”.")
    }

    @Test func keepsTheLastRowUntilWhatSeerrFindsForTheNextTextReplacesIt() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        await type("dune", into: search, seerr: server)
        server.responseDelay = .milliseconds(500)

        search.text = "contact"
        await waitUntil { search.resultsTerm == "contact" }

        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two", "Dune (1984)"], "The row shouldn't blink out")
        #expect(!search.holdsRowForTitlesBeyondServer)
        await waitUntil { search.beyondServerTerm == "contact" }
        #expect(search.titlesBeyondServer.map(\.name) == ["Contact"])
    }

    @Test func keepsFindingThroughAFilterChosenMeanwhile() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        server.responseDelay = .milliseconds(500)

        search.text = "dune"
        await waitUntil { search.resultsTerm == "dune" }
        search.filterSelected(.movies)
        await waitUntil { search.resultsFilter == .movies }
        search.filterSelected(.topResults)
        await waitUntil { search.beyondServerTerm == "dune" }

        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two", "Dune (1984)"])
        #expect(searches(to: server) == SeerrClient.searchPages, "Seerr should be asked once for the text")
    }

    @Test func givesUpOnSeerrOnceItsTakenTooLong() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        // Long enough for the server to answer first, however busy the tests keep it.
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server, timeout: .seconds(1.5))
        server.responseDelay = .seconds(10)
        let started = ContinuousClock.now

        search.text = "contact"
        await waitUntil { search.resultsTerm == "contact" }
        #expect(ContinuousClock.now - started < .seconds(1.5), "The server's answer shouldn't wait for Seerr")
        #expect(search.message == nil)

        await waitUntil { !search.holdsRowForTitlesBeyondServer }

        #expect(ContinuousClock.now - started < .seconds(4))
        #expect(search.message == "Nothing matches “contact”.")
        #expect(search.filters == [.topResults])
    }

    @Test func asksSeerrAgainOnceItsQuickAgain() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server, timeout: .milliseconds(300))
        server.responseDelay = .seconds(10)
        search.text = "dune"
        await waitUntil { search.resultsTerm == "dune" }
        try await Task.sleep(for: .milliseconds(400))
        #expect(search.titlesBeyondServer.isEmpty)
        #expect(!search.holdsRowForTitlesBeyondServer)

        server.responseDelay = .zero
        search.filterSelected(.movies)
        await waitUntil { search.resultsFilter == .movies }
        await waitUntil { search.beyondServerTerm == "dune" }
        search.filterSelected(.topResults)

        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two", "Dune (1984)"])
    }

    @Test func aNewerSearchCutsSeerrsShort() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server, timeout: .seconds(10))
        server.responseDelay = .seconds(1)
        search.text = "dune"
        await waitUntil { search.resultsTerm == "dune" }

        server.responseDelay = .zero
        await type("contact", into: search, seerr: server)
        try await Task.sleep(for: .seconds(1.2))

        #expect(search.beyondServerTerm == "contact", "Dune's answer, cut short, shouldn't come in after")
        #expect(search.titlesBeyondServer.map(\.name) == ["Contact"])
    }

    @Test func waitsForWhatsOnTheServerBeforeShowingSeerrsRow() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        jellyfin.hold("/Items", query: Self.serverMoviesQuery)

        search.text = "dune"
        await waitUntil { search.resultsTerm == "dune" }
        await waitUntil { jellyfin.heldRequests(for: "/Items", query: Self.serverMoviesQuery) == 2 }
        try await Task.sleep(for: .milliseconds(200))

        // The server's own search doesn't wait for it; Seerr's row does, as it can't tell what's beyond
        // the server until then.
        #expect(search.items.map(\.name) == ["Dune"])
        #expect(search.holdsRowForTitlesBeyondServer)
        #expect(search.beyondServerTerm == nil)

        jellyfin.release("/Items", query: Self.serverMoviesQuery)
        await waitUntil { search.beyondServerTerm == "dune" }
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two", "Dune (1984)"])
    }

    @Test func usesWhatTheServerLastSaidItHasWhileItsAskedAgain() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (profile, search) = try await search(jellyfin: jellyfin, seerr: server)
        await type("dune", into: search, seerr: server)
        // What's on the server is due to be asked again, and the server is slow to say.
        profile.movieRequests.serverMoviesLifetime = .seconds(1)
        try await Task.sleep(for: .seconds(1.1))
        jellyfin.hold("/Items", query: Self.serverMoviesQuery)

        await type("contact", into: search, seerr: server)

        #expect(search.titlesBeyondServer.map(\.name) == ["Contact"])
        #expect(jellyfin.heldRequests(for: "/Items", query: Self.serverMoviesQuery) == 2, "Its movies and shows should be asked again meanwhile")
        jellyfin.release("/Items", query: Self.serverMoviesQuery)
    }

    // MARK: Adult content

    /// The Thomas Crown Affair (TMDb 20) is on the server, and its search finds it; so is Unfaithful (23),
    /// whose overview has an affair in it, which its search misses, as only TMDb knows it as A Dangerous
    /// Affair. Beyond it, An Affair to Remember (21) is adult content by its name, and Love Affairs (24)
    /// isn't, its keyword only part of a word. All dramas.
    func makeAffairs() -> (jellyfin: MockJellyfinServer, seerr: MockSeerrServer) {
        let jellyfin = MockJellyfinServer(items: [
            Self.onServer("The Thomas Crown Affair", tmdbID: 20, genres: ["Drama"]),
            Self.onServer("Unfaithful", tmdbID: 23, genres: ["Drama"]),
        ])
        var unfaithful = Self.tmdb(23, "Unfaithful", popularity: 7, genres: ["Drama"])
        unfaithful.alternativeTitles = ["A Dangerous Affair"]
        unfaithful.overview = "A suburban wife's affair turns dangerous."
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.tmdb(20, "The Thomas Crown Affair", popularity: 9, genres: ["Drama"]),
            unfaithful,
            Self.tmdb(21, "An Affair to Remember", popularity: 8, genres: ["Drama"]),
            Self.tmdb(24, "Love Affairs", popularity: 6, genres: ["Drama"]),
        ])
        return (jellyfin, server)
    }

    @Test func leavesOutAdultContentBeyondTheServerButNeverWhatsOnIt() async throws {
        let (jellyfin, server) = makeAffairs()
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        search.loadGenres()
        await waitUntil { search.genres.count == 1 }

        await type("affair", into: search, seerr: server)

        // Unfaithful joins the server's grid as the server's, whatever its overview says.
        #expect(search.items.map(\.name) == ["The Thomas Crown Affair", "Unfaithful"])
        #expect(search.items.allSatisfy { $0.isOnServer })
        #expect(search.titlesBeyondServer.map(\.name) == ["Love Affairs"])
        #expect(search.suggestions == ["The Thomas Crown Affair", "Unfaithful", "Love Affairs"])

        search.filterSelected(.genre(drama))
        await waitUntil { search.resultsFilter == .genre(drama) }
        #expect(search.titlesBeyondServer.map(\.name) == ["Love Affairs"])

        search.filterSelected(.beyondServer)
        await waitUntil { search.resultsFilter == .beyondServer }
        #expect(search.items.map(\.name) == ["Love Affairs"])
    }

    @Test func leavesOutTheirFilterAndSaysNothingMatchesWhenItsAllAdultContent() async throws {
        let (jellyfin, server) = makeAffairs()
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("remember", into: search, seerr: server)

        #expect(search.titlesBeyondServer.isEmpty)
        #expect(!search.holdsRowForTitlesBeyondServer)
        #expect(search.filters == [.topResults])
        #expect(search.message == "Nothing matches “remember”.")
    }

    @Test func showsItAtOnceOnceTheProfileTurnsItOffAndHidesItAgainAtOnce() async throws {
        let (jellyfin, server) = makeAffairs()
        let (profile, search) = try await search(jellyfin: jellyfin, seerr: server)
        await type("affair", into: search, seerr: server)
        let asked = server.requests.count

        profile.preferences?.hidesAdultContent = false
        #expect(search.titlesBeyondServer.map(\.name) == ["An Affair to Remember", "Love Affairs"])

        profile.preferences?.hidesAdultContent = true
        #expect(search.titlesBeyondServer.map(\.name) == ["Love Affairs"])
        // Without asking Seerr again.
        #expect(server.requests.count == asked)
    }

    @Test func leavesOutJapaneseErotica() async throws {
        // As TMDb lists them among what it finds for "asobi": Roman Porno, a pink film and a third that
        // only its overview gives away, which TMDb doesn't mark adult; and beside them an anime and a
        // horror film that aren't. The two whose English names don't have "asobi" are found here by
        // their Japanese titles' romanizations.
        let jellyfin = makeJellyfin()
        var guide = Self.tmdb(30, "Hong Kong porno guide: Onna asobi no passport", popularity: 8, genres: [])
        guide.originalTitle = "香港ポルノガイド　女遊びのパスポート"
        guide.overview = "Nikkatsu Roman Porno"
        var pinkFilm = Self.tmdb(31, "Joshi Gakusei: Shojo Asobi", popularity: 7, genres: [])
        pinkFilm.originalTitle = "女子学生　処女遊び"
        pinkFilm.overview = "Early pink film directed by Sôjirô Motoki."
        var campus = Self.tmdb(32, "Pleasure Campus: Secret Games", popularity: 6, genres: [])
        campus.alternativeTitles = ["Kairaku Gakuen: Kinjirareta Asobi"]
        campus.originalTitle = "快楽学園　禁じられた遊び"
        campus.overview = "A high school girl has a very very bad day. She is disciplined for disrupting class and sent to clean lab equipment. Feeling horny she uses a phallic looking test tube to pleasure herself."
        var forbiddenPlay = Self.tmdb(33, "The Forbidden Play", popularity: 9, genres: ["Horror"])
        forbiddenPlay.alternativeTitles = ["Kinjirareta Asobi"]
        forbiddenPlay.originalTitle = "禁じられた遊び"
        forbiddenPlay.overview = "A boy, after tragically losing his mother in an accident, performs a resurrection spell in the hope of reviving her."
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [guide, pinkFilm, campus, forbiddenPlay])
        var asobiAsobase = MockSeerrServer.Show(id: 40, name: "Asobi Asobase - workshop of fun -")
        asobiAsobase.originalName = "あそびあそばせ"
        asobiAsobase.overview = "During recess, Olivia, a foreign transfer student who doesn't know English, plays a game of \"look-the-other-way\" with Hanako Honda, a loud-mouthed airhead."
        asobiAsobase.popularity = 10
        server.shows = [asobiAsobase]
        let (profile, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("asobi", into: search, seerr: server)

        #expect(search.titlesBeyondServer.map(\.name) == ["Asobi Asobase - workshop of fun -", "The Forbidden Play"])

        profile.preferences?.hidesAdultContent = false
        #expect(search.titlesBeyondServer.count == 5)
    }

    // MARK: Without Seerr

    @Test func asksNothingOfSeerrWhileItsOffForTheProfile() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (profile, search) = try await search(jellyfin: jellyfin, seerr: server)
        profile.preferences?.usesSeerr = false
        let asked = server.requests.count

        search.text = "dune"
        await waitUntil { search.resultsTerm == "dune" }
        try await Task.sleep(for: .milliseconds(100))

        #expect(server.requests.count == asked)
        #expect(search.items.map(\.name) == ["Dune"])
        #expect(search.titlesBeyondServer.isEmpty)
        #expect(!search.filters.contains(.beyondServer))
        // Nor the server what's on it, which only Seerr's movies need.
        #expect(!jellyfin.requests.contains { $0.url?.query?.contains("hasTmdbId=true") == true })
    }

    @Test func asksNothingOfSeerrUntilTheProfileSignsIn() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server, signsIn: false)
        let asked = server.requests.count

        search.text = "dune"
        await waitUntil { search.resultsTerm == "dune" }
        try await Task.sleep(for: .milliseconds(100))

        #expect(server.requests.count == asked)
        #expect(search.titlesBeyondServer.isEmpty)
    }

    @Test func hidesWhatItFoundOnceSeerrIsTurnedOff() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (profile, search) = try await search(jellyfin: jellyfin, seerr: server)
        await type("dune", into: search, seerr: server)

        profile.preferences?.usesSeerr = false

        #expect(search.titlesBeyondServer.isEmpty)
        #expect(!search.filters.contains(.beyondServer))
    }

    @Test func signsInToSeerrAgainIfItHasLetTheSignInGo() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        server.expireAllSessions()

        await type("dune", into: search, seerr: server)

        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two", "Dune (1984)"])
        #expect(server.activeSessions.count == 1)
    }
}
