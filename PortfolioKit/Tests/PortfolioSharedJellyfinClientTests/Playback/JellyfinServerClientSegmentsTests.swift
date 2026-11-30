import Foundation
import JellyfinAPI
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedJellyfinClient

struct JellyfinServerClientSegmentsTests {
    let client = JellyfinServerClient.mocked

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    /// An episode with Intro Skipper's segments, listed out of order as a server can.
    func episode() -> MockJellyfinServer.Item {
        var episode = MockJellyfinServer.Item(name: "Good News About Hell", type: "Episode")
        episode.segments = [
            .init(type: "Intro", start: 62.5, end: 92),
            .init(type: "Recap", start: 0, end: 41.25),
            .init(type: "Outro", start: 3_010, end: 3_300),
            .init(type: "Preview", start: 3_300, end: 3_330),
            .init(type: "Commercial", start: 1_500, end: 1_620),
            .init(type: "Unknown", start: 2_000, end: 2_010),
        ]
        return episode
    }

    @Test func findsTheSegmentsTheServerMarkedInTheOrderTheyPlay() async throws {
        let episode = episode()
        let mock = MockJellyfinServer(items: [episode])
        let session = try await signIn(to: mock)

        let segments = try await client.segments(of: MediaItem(id: episode.id, name: episode.name, kind: .episode), session: session)

        #expect(segments == [
            MediaSegment(kind: .recap, start: .zero, end: .seconds(41.25)),
            MediaSegment(kind: .intro, start: .seconds(62.5), end: .seconds(92)),
            MediaSegment(kind: .commercial, start: .seconds(1_500), end: .seconds(1_620)),
            // Jellyfin's Outro.
            MediaSegment(kind: .credits, start: .seconds(3_010), end: .seconds(3_300)),
            MediaSegment(kind: .preview, start: .seconds(3_300), end: .seconds(3_330)),
        ])
    }

    @Test func asksOnlyForTheKindsItKnows() async throws {
        let episode = episode()
        let mock = MockJellyfinServer(items: [episode])
        let session = try await signIn(to: mock)

        _ = try await client.segments(of: MediaItem(id: episode.id, name: episode.name, kind: .episode), session: session)

        let request = try #require(mock.requests.last { $0.url?.path == "/MediaSegments/\(episode.id)" })
        let query = URLComponents(url: try #require(request.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(Set(query.filter { $0.name == "includeSegmentTypes" }.compactMap(\.value)) == ["Intro", "Recap", "Preview", "Commercial", "Outro"])
    }

    @Test func findsNoneWhereTheServerMarkedNone() async throws {
        let mock = MockJellyfinServer(items: [MockJellyfinServer.Item(name: "Arrival")])
        let session = try await signIn(to: mock)

        let segments = try await client.segments(of: MediaItem(id: mock.items[0].id, name: "Arrival", kind: .movie), session: session)

        #expect(segments.isEmpty)
    }

    @Test func needsTheUserSignedIn() async throws {
        let episode = episode()
        let mock = MockJellyfinServer(items: [episode])
        let session = try await signIn(to: mock)
        mock.revokeAllSessions()

        await #expect(throws: JellyfinError.unauthorized) {
            try await client.segments(of: MediaItem(id: episode.id, name: episode.name, kind: .episode), session: session)
        }
    }

    @Test func leavesOutSegmentsWithoutAKnownKindOrAnEndAfterTheirStart() {
        #expect(MediaSegment(MediaSegmentDto(endTicks: 100, startTicks: 0, type: .unknown)) == nil)
        #expect(MediaSegment(MediaSegmentDto(endTicks: 100, startTicks: 100, type: .intro)) == nil)
        #expect(MediaSegment(MediaSegmentDto(endTicks: nil, startTicks: 0, type: .intro)) == nil)
        #expect(MediaSegment(MediaSegmentDto(endTicks: 20_000_000, startTicks: 10_000_000, type: .outro))
            == MediaSegment(kind: .credits, start: .seconds(1), end: .seconds(2)))
    }
}
