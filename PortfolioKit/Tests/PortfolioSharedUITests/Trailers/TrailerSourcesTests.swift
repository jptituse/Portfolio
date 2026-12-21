import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Where the open profile's trailers play from: the server's own, or YouTube's through Portfolio's plugin
/// for Seerr's titles, against mock Jellyfin and Seerr servers.
@MainActor
struct TrailerSourcesTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()

    let dune = MediaItem(id: "seerr-movie-2", name: "Dune", kind: .movie, tmdbID: 2, isOnServer: false)

    /// Trailers for the profile signed in on `jellyfin`, and to `seerr` if given, with its subtitles in
    /// `subtitleLanguage` if Settings has one.
    func sources(jellyfin: MockJellyfinServer, seerr server: MockSeerrServer? = nil, subtitleLanguage: String? = nil) async throws -> TrailerSources {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        if let server {
            try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
            try await seerr.signIn(as: session, jellyfin: client)
        }
        let profile = CurrentProfileViewModel(
            client: client,
            sessionManager: sessionManager,
            seerr: seerr,
            devicePreferences: DevicePreferences(defaults: .forTesting()),
            defaults: .forTesting()
        )
        profile.preferences?.subtitleLanguage = subtitleLanguage
        return TrailerSources(client: client, sessionManager: sessionManager, movieRequests: profile.movieRequests, preferences: profile.preferences)
    }

    /// Arrival, with a trailer captioned in English, Spanish and Japanese.
    func captionedArrival() -> MockJellyfinServer.Item {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.extras = [.init(name: "Trailer", extraType: "Trailer", subtitleLanguages: ["eng", "spa", "jpn"])]
        return arrival
    }

    /// A Seerr whose Dune has a trailer on YouTube.
    func seerrWithDune(on jellyfin: MockJellyfinServer) -> MockSeerrServer {
        var dune = MockSeerrServer.Movie(id: 2, title: "Dune")
        dune.videos = [.init(key: "n9xhJrPXop4")]
        return MockSeerrServer(jellyfin: jellyfin, movies: [dune])
    }

    @Test func playsATitleOnTheServersOwnTrailer() async throws {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        let trailer = MockJellyfinServer.Extra(name: "Trailer", extraType: "Trailer")
        arrival.extras = [trailer]
        let jellyfin = MockJellyfinServer(items: [arrival])
        let sources = try await sources(jellyfin: jellyfin)

        let source = try await sources.source(for: MediaItem(id: arrival.id, name: "Arrival", kind: .movie))

        #expect(source?.url.path == "/Videos/\(trailer.id)/stream")
    }

    @Test func showsATrailersSubtitlesInSettingsLanguage() async throws {
        let arrival = captionedArrival()
        let jellyfin = MockJellyfinServer(items: [arrival])
        var account = MockJellyfinServer.Account(name: "alex", password: "hunter2")
        account.subtitleLanguage = "jpn"
        let accountsJellyfin = MockJellyfinServer(accounts: [account], items: [arrival])

        let setting = try await sources(jellyfin: jellyfin, subtitleLanguage: "spa")
        let source = try await setting.source(for: MediaItem(id: arrival.id, name: "Arrival", kind: .movie))
        #expect(source?.showingSubtitleTrack?.language == "spa")

        // Without one, the account's on its server.
        let accounts = try await sources(jellyfin: accountsJellyfin)
        let accountsSource = try await accounts.source(for: MediaItem(id: arrival.id, name: "Arrival", kind: .movie))
        #expect(accountsSource?.showingSubtitleTrack?.language == "jpn")
    }

    @Test func showsATrailersSubtitlesInEnglishWithoutALanguage() async throws {
        let arrival = captionedArrival()
        let jellyfin = MockJellyfinServer(items: [arrival])
        let sources = try await sources(jellyfin: jellyfin)

        let source = try await sources.source(for: MediaItem(id: arrival.id, name: "Arrival", kind: .movie))

        #expect(source?.showingSubtitleTrack?.language == "eng")
    }

    @Test func playsATitleOnAnotherOfTheProfilesServersFromThatServer() async throws {
        let home = MockJellyfinServer(name: "Home")
        var account = MockJellyfinServer.Account(name: "alex", password: "hunter2")
        account.subtitleLanguage = "jpn"
        let office = MockJellyfinServer(name: "Office", accounts: [account], items: [captionedArrival()])
        let sources = try await sources(jellyfin: home)
        // The profile's account on the Office server joins it.
        let officeInfo = try await client.validateServer(at: office.url)
        let officeSession = try await client.signIn(to: officeInfo, username: "alex", password: "hunter2")
        try sessionManager.add(officeSession, joining: try #require(sessionManager.state.profile?.id))
        let arrival = MediaItem(id: office.items[0].id, name: "Arrival", kind: .movie, serverID: officeInfo.id)

        let source = try await sources.source(for: arrival)

        let url = try #require(source?.url)
        #expect(url.host() == office.url.host() && url.port == office.url.port)
        #expect(url.path == "/Videos/\(office.items[0].extras[0].id)/stream")
        // In that account's language on its server.
        #expect(source?.showingSubtitleTrack?.language == "jpn")
        #expect(!home.requests.contains { $0.url?.path.contains("/LocalTrailers") == true })
    }

    @Test func playsNothingForATitleOnAServerTheProfileHasNoAccountOn() async throws {
        let home = MockJellyfinServer(name: "Home", items: [captionedArrival()])
        let office = MockJellyfinServer(name: "Office")
        let sources = try await sources(jellyfin: home)
        let officeSession = try await client.signIn(to: try await client.validateServer(at: office.url), username: "alex", password: "hunter2")
        try sessionManager.add(officeSession, joining: try #require(sessionManager.state.profile?.id))
        // With one account, whatever doesn't say which server it's from is its; with two, a third's isn't.
        let elsewhere = MediaItem(id: home.items[0].id, name: "Arrival", kind: .movie, serverID: "another-server")

        #expect(try await sources.source(for: elsewhere) == nil)
        #expect(!home.requests.contains { $0.url?.path.contains("/LocalTrailers") == true })
        #expect(!office.requests.contains { $0.url?.path.contains("/LocalTrailers") == true })
    }

    @Test func playsNothingButMoviesAndShows() async throws {
        var episode = MockJellyfinServer.Item(name: "Pilot", type: "Episode")
        episode.extras = [.init(name: "Trailer", extraType: "Trailer")]
        let jellyfin = MockJellyfinServer(items: [episode])
        let sources = try await sources(jellyfin: jellyfin)

        #expect(try await sources.source(for: MediaItem(id: episode.id, name: "Pilot", kind: .episode)) == nil)
        #expect(!jellyfin.requests.contains { $0.url?.path.hasSuffix("/LocalTrailers") == true })
    }

    @Test func streamsASeerrTitlesTrailerThroughThePlugin() async throws {
        let jellyfin = MockJellyfinServer()
        jellyfin.portfolioPlugin = .init()
        let seerr = seerrWithDune(on: jellyfin)
        let sources = try await sources(jellyfin: jellyfin, seerr: seerr)

        let source = try await sources.source(for: dune)

        #expect(source?.url.path == "/Portfolio/Trailers/n9xhJrPXop4/stream.m3u8")
        // The server got it ready as it was found, its captions in the profile's language too.
        #expect(jellyfin.preparedTrailers == ["n9xhJrPXop4"])
        #expect(jellyfin.requests.contains { $0.url?.query()?.contains("subtitleLanguage=eng") == true })
        #expect(source?.showingSubtitleTrack?.language == "eng")
    }

    @Test func playsNoSeerrTitlesTrailerWithoutThePluginsStreams() async throws {
        let jellyfin = MockJellyfinServer()
        let seerr = seerrWithDune(on: jellyfin)
        let sources = try await sources(jellyfin: jellyfin, seerr: seerr)

        #expect(try await sources.source(for: dune) == nil)
        jellyfin.portfolioPlugin = .init(streamsTrailers: false)
        #expect(try await sources.source(for: dune) == nil)

        // Asking Seerr nothing of it, nor the server to get anything ready.
        #expect(!seerr.requests.contains { $0.url?.path == "/api/v1/movie/2" })
        #expect(jellyfin.preparedTrailers.isEmpty)
        // What the server said is kept.
        #expect(jellyfin.requests.count { $0.url?.path == "/Portfolio/Info" } == 1)
    }

    @Test func playsNoSeerrTitlesTrailerWithoutSeerr() async throws {
        let jellyfin = MockJellyfinServer()
        jellyfin.portfolioPlugin = .init()
        let sources = try await sources(jellyfin: jellyfin)

        #expect(try await sources.source(for: dune) == nil)
        #expect(!jellyfin.requests.contains { $0.url?.path == "/Portfolio/Info" })
    }

    @Test func playsNothingForASeerrTitleWithoutATrailerOnYouTube() async throws {
        let jellyfin = MockJellyfinServer()
        jellyfin.portfolioPlugin = .init()
        let seerr = MockSeerrServer(jellyfin: jellyfin, movies: [MockSeerrServer.Movie(id: 2, title: "Dune")])
        let sources = try await sources(jellyfin: jellyfin, seerr: seerr)

        #expect(try await sources.source(for: dune) == nil)
        #expect(jellyfin.preparedTrailers.isEmpty)
    }

    @Test func playsNothingForASeerrTitleYouTubeWontGive() async throws {
        let jellyfin = MockJellyfinServer()
        jellyfin.portfolioPlugin = .init(trailerStates: ["n9xhJrPXop4": "Unavailable"])
        let seerr = seerrWithDune(on: jellyfin)
        let sources = try await sources(jellyfin: jellyfin, seerr: seerr)

        #expect(try await sources.source(for: dune) == nil)
    }

    @Test func cantSayOfASeerrTitleTheServerCantStreamForNow() async throws {
        let jellyfin = MockJellyfinServer()
        jellyfin.portfolioPlugin = .init(trailerStates: ["n9xhJrPXop4": "Busy"])
        let seerr = seerrWithDune(on: jellyfin)
        let sources = try await sources(jellyfin: jellyfin, seerr: seerr)

        // So it's asked again next time.
        await #expect(throws: (any Error).self) { try await sources.source(for: dune) }
    }
}
