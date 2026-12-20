import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedJellyfinClient

/// Having the server find subtitles for a film and download them beside it (#75), as Jellyfin's
/// `SubtitleController` does: only for an account with subtitle management, with a provider.
struct JellyfinServerClientSubtitlesTests {
    let client = JellyfinServerClient.mocked
    let film = MockJellyfinServer.Item(name: "Arrival")

    func server(managesSubtitles: Bool = true, providers: [String] = ["Open Subtitles"]) -> MockJellyfinServer {
        var alex = MockJellyfinServer.Account(name: "alex", password: "hunter2")
        alex.managesSubtitles = managesSubtitles
        let mock = MockJellyfinServer(accounts: [alex], items: [film])
        mock.subtitleProviders = providers
        mock.remoteSubtitles = [film.id: [
            .init(id: "os-1", name: "Arrival.2016.1080p.BluRay", language: "eng", downloadCount: 12_000, communityRating: 8.5),
            .init(id: "os-2", name: "Arrival.2016.WEB", language: "eng", isHashMatch: true, isHearingImpaired: true),
            .init(id: "os-3", name: "Arrival.2016.fre", language: "fre"),
        ]]
        return mock
    }

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    var item: MediaItem { MediaItem(id: film.id, name: film.name, kind: .movie) }

    @Test func canFindSubtitlesWithThePermissionAndAProvider() async throws {
        let allowed = server()
        #expect(try await client.canFindSubtitles(session: try await signIn(to: allowed)))
        let notAllowed = server(managesSubtitles: false)
        #expect(try await !client.canFindSubtitles(session: try await signIn(to: notAllowed)))
        let noProvider = server(providers: [])
        #expect(try await !client.canFindSubtitles(session: try await signIn(to: noProvider)))
    }

    @Test func findsSubtitlesInALanguageThoseMatchingTheFileFirst() async throws {
        let mock = server()
        let session = try await signIn(to: mock)

        let found = try await client.findSubtitles(for: film.id, in: "eng", session: session)

        #expect(found.map(\.id) == ["os-2", "os-1"])
        let matching = try #require(found.first)
        #expect(matching.matchesFile)
        #expect(matching.isHearingImpaired)
        #expect(matching.provider == "Open Subtitles")
        #expect(matching.format == "srt")
        #expect(matching.language == "eng")
        let other = try #require(found.last)
        #expect(other.rating == 8.5)
        #expect(other.downloads == 12_000)
    }

    @Test func isTurnedAwayWithoutThePermission() async throws {
        let mock = server(managesSubtitles: false)
        let session = try await signIn(to: mock)

        await #expect(throws: JellyfinError.self) {
            _ = try await client.findSubtitles(for: film.id, in: "eng", session: session)
        }
    }

    @Test func downloadsSubtitlesWhichTheServerListsBesideTheMediaFirst() async throws {
        let mock = server()
        let session = try await signIn(to: mock)
        let before = try await client.streams(of: item, version: nil, session: session)

        try await client.downloadSubtitles("os-1", for: film.id, session: session)
        let after = try await client.streams(of: item, version: nil, session: session)

        #expect(mock.downloadedSubtitles.map(\.subtitle) == ["os-1"])
        let added = after.subtitleFilesAdded(since: before)
        #expect(added.map(\.path) == ["/media/Film/Film.eng.srt"])
        #expect(added.map(\.language) == ["eng"])
        // Listed after the other files beside the media, so the media's own streams moved along: its
        // audio, 3 before, is 4 now, and the file beside it, 0, is where it was.
        #expect(added.map(\.index) == [2])
        #expect(after.index(of: 3, in: before) == 4)
        #expect(after.index(of: 0, in: before) == 0)
    }

    @Test func aSecondDownloadInTheSameLanguageGetsANameOfItsOwn() async throws {
        let mock = server()
        let session = try await signIn(to: mock)

        try await client.downloadSubtitles("os-1", for: film.id, session: session)
        let before = try await client.streams(of: item, version: nil, session: session)
        try await client.downloadSubtitles("os-1", for: film.id, session: session)
        let after = try await client.streams(of: item, version: nil, session: session)

        #expect(after.subtitleFilesAdded(since: before).map(\.path) == ["/media/Film/Film.eng.0.srt"])
    }
}
