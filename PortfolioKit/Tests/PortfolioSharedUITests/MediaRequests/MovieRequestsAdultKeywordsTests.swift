import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// TMDb's keywords for each title beyond the server, asked with the key the app ships with while the
/// profile hides adult content, leave out what they tag as erotica or porn, whatever its words say:
/// among suggestions, shows, Search's titles and a collection's movies; each title asked once, nothing
/// asked without a key or with the setting off, and one TMDb couldn't say of left out until it can; and a
/// title rated well by many trusted whatever its keywords or its words say.
@MainActor
struct MovieRequestsAdultKeywordsTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)

    /// Arrival (TMDb 1) is on the server.
    let jellyfin: MockJellyfinServer = {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.tmdbID = 1
        return MockJellyfinServer(items: [arrival])
    }()
    /// Dark, as Seerr suggests it.
    let dark = MediaItem(id: "seerr-tv-1", name: "Dark", kind: .series, tmdbID: 1, isOnServer: false)

    /// TMDb's keywords: Night Games (2) and Night Shift (12, a show) are tagged as erotica, and
    /// Night Train (3) is about an affair, which doesn't count; the rest have none.
    let tmdb = MockTMDbServer(
        movieKeywords: [2: ["japan", "erotic movie"], 3: ["train", "extramarital affair"], 5: ["pinku eiga"], 6: ["torture porn"]],
        showKeywords: [12: ["softcore"]]
    )

    /// What Seerr suggests for Arrival and Dark, and finds for "night", none of it giving itself away
    /// by its words.
    func makeSeerr() -> MockSeerrServer {
        var arrival = MockSeerrServer.Movie(id: 1, title: "Arrival")
        arrival.recommendations = [2, 3, 4]
        let movies = [
            arrival,
            MockSeerrServer.Movie(id: 2, title: "Night Games"),
            MockSeerrServer.Movie(id: 3, title: "Night Train"),
            MockSeerrServer.Movie(id: 4, title: "Contact"),
            MockSeerrServer.Movie(id: 5, title: "Summer Games"),
            MockSeerrServer.Movie(id: 6, title: "Hostel Night"),
        ]
        let server = MockSeerrServer(jellyfin: jellyfin, movies: movies)
        var dark = MockSeerrServer.Show(id: 1, name: "Dark", firstAirDate: "2017-12-01")
        dark.recommendations = [11, 12]
        server.shows = [
            dark,
            MockSeerrServer.Show(id: 11, name: "Mr. Robot", firstAirDate: "2015-06-24"),
            MockSeerrServer.Show(id: 12, name: "Night Shift", firstAirDate: "2019-04-01"),
        ]
        server.collections = [MockSeerrServer.Collection(id: 100, name: "Games Collection", movieIDs: [2, 5])]
        return server
    }

    /// The app shipping `key`, the one TMDb takes unless a test says; nil for a build without one.
    func accounts(withKey key: String? = MockTMDbServer.sampleAPIKey) -> SeerrAccounts {
        SeerrAccounts.mocked(tmdb: .mocked(tmdb), tmdbKey: key.flatMap(TMDbKey.init))
    }

    /// The open profile, signed in to `server`.
    func profile(on server: MockSeerrServer, accounts seerr: SeerrAccounts) async throws -> CurrentProfileViewModel {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
        try await seerr.signIn(as: session, jellyfin: client)
        return CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
    }

    /// The server's item named `name`.
    func onServer(_ name: String) async throws -> MediaItem {
        let session = try #require(sessionManager.state.session)
        return try #require(try await client.recentlyAdded(for: session, limit: 50).first { $0.name == name })
    }

    /// How many times TMDb was asked for the keywords of the movie, or show, with TMDb ID `id`.
    func keywordsAsked(ofMovie id: Int) -> Int {
        tmdb.keywordRequests.count { $0.url?.path == "/3/movie/\(id)/keywords" }
    }

    func keywordsAsked(ofShow id: Int) -> Int {
        tmdb.keywordRequests.count { $0.url?.path == "/3/tv/\(id)/keywords" }
    }

    // MARK: Suggestions

    @Test func leavesOutSuggestionsTMDbTagsAsEroticaAskingOnceEach() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server, accounts: accounts())
        let arrival = try await onServer("Arrival")

        let suggested = await profile.movieRequests.suggestions(like: arrival)

        #expect(suggested.map(\.name) == ["Night Train", "Contact"])
        #expect([2, 3, 4].allSatisfy { keywordsAsked(ofMovie: $0) == 1 })
        // Known now: asked for again, TMDb isn't.
        let again = await profile.movieRequests.suggestions(like: arrival)
        #expect(again.map(\.name) == ["Night Train", "Contact"])
        #expect(tmdb.keywordRequests.count == 3)
        // Never the server's own.
        #expect(keywordsAsked(ofMovie: 1) == 0)
    }

    @Test func asksNothingWithTheSettingOff() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server, accounts: accounts())
        profile.preferences?.hidesAdultContent = false

        let suggested = await profile.movieRequests.suggestions(like: try await onServer("Arrival"))

        #expect(suggested.map(\.name) == ["Night Games", "Night Train", "Contact"])
        #expect(tmdb.keywordRequests.isEmpty)
    }

    @Test func asksNothingWithoutAKey() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server, accounts: accounts(withKey: nil))

        let suggested = await profile.movieRequests.suggestions(like: try await onServer("Arrival"))

        // Its words alone decide.
        #expect(suggested.map(\.name) == ["Night Games", "Night Train", "Contact"])
        #expect(tmdb.requests.isEmpty)
    }

    @Test func leavesOutOneTMDbCouldntSayOfUntilItCan() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server, accounts: accounts())
        tmdb.answer("/3/movie/4/keywords", with: 500)
        let arrival = try await onServer("Arrival")

        let suggested = await profile.movieRequests.suggestions(like: arrival)

        #expect(suggested.map(\.name) == ["Night Train"])
        // Asked again next time, and kept once TMDb says.
        let again = await profile.movieRequests.suggestions(like: arrival)
        #expect(again.map(\.name) == ["Night Train", "Contact"])
        #expect(keywordsAsked(ofMovie: 4) == 2)
        #expect(keywordsAsked(ofMovie: 2) == 1)
    }

    @Test func waitsAsLongAsTMDbAsksWhenItsAskedTooOften() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server, accounts: accounts())
        tmdb.answer("/3/movie/2/keywords", with: 429, retryAfter: 0)

        let suggested = await profile.movieRequests.suggestions(like: try await onServer("Arrival"))

        #expect(suggested.map(\.name) == ["Night Train", "Contact"])
        #expect(keywordsAsked(ofMovie: 2) == 2)
    }

    @Test func stopsUsingAKeyTMDbTurnsDown() async throws {
        let server = makeSeerr()
        let seerr = accounts(withKey: "ffffffffffffffffffffffffffffffff")
        let profile = try await profile(on: server, accounts: seerr)
        let arrival = try await onServer("Arrival")

        let suggested = await profile.movieRequests.suggestions(like: arrival)

        // Its words alone decide, as without a key.
        #expect(suggested.map(\.name) == ["Night Games", "Night Train", "Contact"])
        #expect(seerr.tmdbCredential == nil)
        let asked = tmdb.requests.count
        _ = await profile.movieRequests.suggestions(like: arrival)
        #expect(tmdb.requests.count == asked)
    }

    // MARK: Titles rated well by many

    @Test func trustsATitleRatedWellByManyWhateverItsKeywordsOrWordsSay() async throws {
        var arrival = MockSeerrServer.Movie(id: 1, title: "Arrival")
        arrival.recommendations = [2, 7, 8, 9]
        // Tagged as erotica on TMDb, but rated well by thousands.
        var nightGames = MockSeerrServer.Movie(id: 2, title: "Night Games")
        nightGames.voteAverage = 7.2
        nightGames.voteCount = 2000
        // Moonfin's "affair": rated well by many, by few, and poorly by many.
        var crown = MockSeerrServer.Movie(id: 7, title: "The Thomas Crown Affair")
        crown.voteAverage = 6.8
        crown.voteCount = 1500
        let summer = MockSeerrServer.Movie(id: 8, title: "A Summer Affair")
        var nightAffair = MockSeerrServer.Movie(id: 9, title: "The Night Affair")
        nightAffair.voteAverage = 5.5
        nightAffair.voteCount = 3000
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [arrival, nightGames, crown, summer, nightAffair])
        let profile = try await profile(on: server, accounts: accounts())

        let suggested = await profile.movieRequests.suggestions(like: try await onServer("Arrival"))

        #expect(suggested.map(\.name) == ["Night Games", "The Thomas Crown Affair"])
        // Its keywords would decide nothing.
        #expect(keywordsAsked(ofMovie: 2) == 0)
        #expect(keywordsAsked(ofMovie: 7) == 0)
    }

    // MARK: Shows, Search and collections

    @Test func leavesOutShowsTMDbTagsAsErotica() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server, accounts: accounts())

        let suggested = await profile.movieRequests.suggestions(likeShow: dark, limit: 20)

        #expect(suggested.map(\.name) == ["Mr. Robot"])
        #expect(keywordsAsked(ofShow: 11) == 1)
        #expect(keywordsAsked(ofShow: 12) == 1)
        // A show's keywords are its own, apart from a movie's with the same ID.
        #expect(keywordsAsked(ofMovie: 12) == 0)
    }

    @Test func leavesOutWhatSearchFindsAsItsShown() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server, accounts: accounts())

        let found = try await profile.movieRequests.titles(matching: "night")

        // TMDb's answers are in before Search shows them.
        #expect(Set(found.beyondServer.map(\.name)) == ["Night Games", "Night Train", "Night Shift", "Hostel Night"])
        let shown = profile.movieRequests.withoutAdultContent(found.beyondServer)
        // Torture porn is horror.
        #expect(Set(shown.map(\.name)) == ["Night Train", "Hostel Night"])
        // Turned off, they show at once.
        profile.preferences?.hidesAdultContent = false
        #expect(profile.movieRequests.withoutAdultContent(found.beyondServer).count == 4)
    }

    @Test func leavesOutACollectionEveryMovieOfWhichTMDbTagsAsErotica() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server, accounts: accounts())
        let games = MediaItem(id: "seerr-collection-100", name: "Games Collection", kind: .boxSet, tmdbID: 100, isOnServer: false)

        let (_, movies) = try await profile.movieRequests.collection(games)

        #expect(movies.isEmpty)
        #expect(profile.movieRequests.withoutAdultContent([games]).isEmpty)
        #expect(keywordsAsked(ofMovie: 2) == 1)
        #expect(keywordsAsked(ofMovie: 5) == 1)
    }
}
