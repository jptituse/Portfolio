import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedJellyfinClient

/// An item's own trailer or clip on the server, and trailers of titles beyond it streamed through
/// Portfolio's plugin.
struct JellyfinServerClientTrailersTests {
    let client = JellyfinServerClient.mocked

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    func movie(_ item: MockJellyfinServer.Item) -> MediaItem {
        MediaItem(id: item.id, name: item.name, kind: .movie)
    }

    // MARK: On the server

    @Test func playsAnItemsLocalTrailerAsTheFileItIs() async throws {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        let trailer = MockJellyfinServer.Extra(name: "Trailer", extraType: "Trailer")
        arrival.extras = [.init(name: "Clip", extraType: "Clip"), trailer]
        let mock = MockJellyfinServer(items: [arrival])
        let session = try await signIn(to: mock)

        let source = try #require(try await client.previewSource(for: movie(arrival), session: session))

        #expect(source.url.path == "/Videos/\(trailer.id)/stream")
        #expect(source.url.query()?.contains("static=true") == true)
        #expect(source.url.query()?.contains("mediaSourceId=\(trailer.id)") == true)
        #expect(source.method == .directPlay)
        #expect(source.httpHeaders["Authorization"]?.contains("Token=\(session.accessToken)") == true)
        // The trailer, without asking for its clips.
        #expect(!mock.requests.contains { $0.url?.path.hasSuffix("/SpecialFeatures") == true })
    }

    @Test func showsATrailersSubtitlesInTheLanguageAsked() async throws {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        let trailer = MockJellyfinServer.Extra(name: "Trailer", extraType: "Trailer", subtitleLanguages: ["eng", "spa"])
        arrival.extras = [trailer]
        let mock = MockJellyfinServer(items: [arrival])
        let session = try await signIn(to: mock)

        let source = try #require(try await client.previewSource(for: movie(arrival), session: session, subtitleLanguage: "SPA"))

        #expect(source.subtitleTracks.map(\.language) == ["eng", "spa"])
        let showing = try #require(source.showingSubtitleTrack)
        #expect(showing.language == "spa")
        // A file of its own, which the server sends as SRT.
        guard case .file(let url) = showing.delivery else { Issue.record("Not a file"); return }
        #expect(url.path == "/Videos/\(trailer.id)/\(trailer.id)/Subtitles/2/Stream.srt")
        // In none it has, none show.
        let none = try await client.previewSource(for: movie(arrival), session: session, subtitleLanguage: "jpn")
        #expect(none?.subtitleTracks.count == 2)
        #expect(none?.showingSubtitleTrack == nil)
    }

    @Test func playsAnItemsClipWhereItHasNoTrailer() async throws {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        let clip = MockJellyfinServer.Extra(name: "Clip", extraType: "Clip")
        arrival.extras = [.init(name: "Making Of", extraType: "BehindTheScenes"), clip]
        let mock = MockJellyfinServer(items: [arrival])
        let session = try await signIn(to: mock)

        let source = try await client.previewSource(for: movie(arrival), session: session)

        #expect(source?.url.path == "/Videos/\(clip.id)/stream")
    }

    @Test func playsNothingForAnItemWithNeitherATrailerNorAClip() async throws {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.extras = [.init(name: "Making Of", extraType: "BehindTheScenes")]
        let mock = MockJellyfinServer(items: [arrival])
        let session = try await signIn(to: mock)

        #expect(try await client.previewSource(for: movie(arrival), session: session) == nil)
    }

    // MARK: Portfolio's plugin

    @Test func saysWhetherTheServerStreamsTrailers() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)

        // Without the plugin, the server has no such route.
        #expect(try await !client.streamsTrailers(session: session))
        mock.portfolioPlugin = .init(streamsTrailers: false)
        #expect(try await !client.streamsTrailers(session: session))
        mock.portfolioPlugin = .init()
        #expect(try await client.streamsTrailers(session: session))
    }

    @Test func hasTheServerGetATrailerReadyAndSaysWhetherItPlays() async throws {
        let mock = MockJellyfinServer()
        mock.portfolioPlugin = .init(trailerStates: ["ready": "Ready", "gone": "Unavailable"])
        let session = try await signIn(to: mock)

        #expect(try await client.prepareTrailer("new", session: session))
        #expect(try await client.prepareTrailer("ready", session: session))
        // YouTube won't give it.
        #expect(try await !client.prepareTrailer("gone", session: session))
        #expect(mock.preparedTrailers == ["new", "ready", "gone"])
    }

    @Test(arguments: ["Busy", "Blocked", "Failed"])
    func cantSayOfATrailerTheServerCantStreamForNow(_ state: String) async throws {
        let mock = MockJellyfinServer()
        mock.portfolioPlugin = .init(trailerStates: ["later": state])
        let session = try await signIn(to: mock)

        await #expect(throws: JellyfinError.self) { try await client.prepareTrailer("later", session: session) }
    }

    @Test func cantSayOfATrailerWithoutThePlugin() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)

        await #expect(throws: JellyfinError.self) { try await client.prepareTrailer("any", session: session) }
    }

    @Test func streamsATrailerWithTheSignInInItsAddress() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)

        let source = try #require(client.trailerStreamSource("n9xhJrPXop4", session: session))

        #expect(source.url.path == "/Portfolio/Trailers/n9xhJrPXop4/stream.m3u8")
        #expect(source.url.query() == "ApiKey=\(session.accessToken)")
        #expect(source.httpHeaders.isEmpty)
        #expect(source.subtitleTracks.isEmpty)
    }

    @Test func streamsATrailersCaptionsInTheLanguageAsked() async throws {
        let mock = MockJellyfinServer()
        mock.portfolioPlugin = .init()
        let session = try await signIn(to: mock)

        let source = try #require(client.trailerStreamSource("n9xhJrPXop4", session: session, subtitleLanguage: "spa"))

        let showing = try #require(source.showingSubtitleTrack)
        guard case .file(let url) = showing.delivery else { Issue.record("Not a file"); return }
        #expect(url.path == "/Portfolio/Trailers/n9xhJrPXop4/Subtitles/spa.srt")
        #expect(url.query() == "ApiKey=\(session.accessToken)")
        // Something that isn't a language's code isn't sent.
        #expect(client.trailerStreamSource("n9xhJrPXop4", session: session, subtitleLanguage: "../x")?.subtitleTracks.isEmpty == true)
        // And getting it ready has the server fetch them too.
        _ = try await client.prepareTrailer("n9xhJrPXop4", session: session, subtitleLanguage: "spa")
        let prepare = try #require(mock.requests.last { $0.url?.path.hasSuffix("/Prepare") == true })
        #expect(prepare.url?.query()?.contains("subtitleLanguage=spa") == true)
    }
}
