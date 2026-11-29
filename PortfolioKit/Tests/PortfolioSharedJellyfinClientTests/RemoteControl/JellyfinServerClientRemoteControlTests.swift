import Foundation
import JellyfinAPI
import PortfolioShared
import PortfolioSharedTestSupport
import Synchronization
import Testing

@testable import PortfolioSharedJellyfinClient

struct JellyfinServerClientRemoteControlTests {
    let client = JellyfinServerClient.mocked
    let socketURL = URL(string: "wss://living-room.test/socket")!

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    /// Waits until `condition` holds, for up to 5 seconds.
    func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    func message(_ json: String) throws -> JellyfinSocket.Session.Event {
        .message(try JSONDecoder().decode(OutboundWebSocketMessage.self, from: Data(json.utf8)))
    }

    @Test func tellsTheServerItCanBeControlledAndWhatItTakes() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)

        try await client.reportCapabilities(session: session)

        let body = try #require(mock.capabilities.first)
        let capabilities = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(capabilities["SupportsMediaControl"] as? Bool == true)
        #expect(capabilities["PlayableMediaTypes"] as? [String] == ["Video", "Audio"])
        #expect(capabilities["SupportedCommands"] as? [String] == ["DisplayMessage", "SetAudioStreamIndex", "SetSubtitleStreamIndex"])
    }

    @Test func failsToTellAServerThatNoLongerTakesTheSession() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)
        mock.revokeAllSessions()

        await #expect(throws: JellyfinError.unauthorized) {
            try await client.reportCapabilities(session: session)
        }
    }

    @Test func handsOnCommandsAndTellsTheServerWhatItTakesEachTimeTheSocketConnects() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)
        let (events, socket) = AsyncThrowingStream.makeStream(of: JellyfinSocket.Session.Event.self)
        var commands = client.commands(from: events, session: session) {}.makeAsyncIterator()

        socket.yield(.connecting)
        socket.yield(.connected(socketURL))
        socket.yield(try message(#"{"MessageType": "ForceKeepAlive", "Data": 60}"#))
        socket.yield(try message(#"{"MessageType": "Playstate", "Data": {"Command": "Pause"}}"#))
        let pause = await commands.next()
        #expect(pause == .pause)
        await waitUntil { mock.capabilities.count == 1 }
        #expect(mock.capabilities.count == 1)

        // The socket dropped and came back: the server may have let the session go meanwhile.
        socket.yield(.disconnected)
        socket.yield(.connecting)
        socket.yield(.connected(socketURL))
        socket.yield(try message(#"{"MessageType": "Playstate", "Data": {"Command": "Seek", "SeekPositionTicks": 600000000}}"#))
        let seek = await commands.next()
        #expect(seek == .seek(to: .seconds(60)))
        await waitUntil { mock.capabilities.count == 2 }
        #expect(mock.capabilities.count == 2)
    }

    @Test func closesTheSocketOnceTheCommandsArentReadAnyMore() async throws {
        let session = try await signIn(to: MockJellyfinServer())
        let (events, _) = AsyncThrowingStream.makeStream(of: JellyfinSocket.Session.Event.self)
        let closes = Mutex(0)
        let commands = client.commands(from: events, session: session) { closes.withLock { $0 += 1 } }

        let reading = Task {
            for await _ in commands {}
        }
        reading.cancel()
        await reading.value

        await waitUntil { closes.withLock { $0 } == 1 }
        #expect(closes.withLock { $0 } == 1)
    }

    @Test func endsOnceTheServerRefusesTheSocket() async throws {
        let session = try await signIn(to: MockJellyfinServer())
        let (events, socket) = AsyncThrowingStream.makeStream(of: JellyfinSocket.Session.Event.self)
        var commands = client.commands(from: events, session: session) {}.makeAsyncIterator()

        socket.finish(throwing: JellyfinSocket.Session.SocketError.unauthorized(statusCode: 401))

        let next = await commands.next()
        #expect(next == nil)
    }

    @Test func findsItemsInTheOrderAsked() async throws {
        let arrival = MockJellyfinServer.Item(name: "Arrival")
        let dune = MockJellyfinServer.Item(name: "Dune")
        let mock = MockJellyfinServer(items: [arrival, dune])
        let session = try await signIn(to: mock)

        let found = try await client.items([dune.id, "gone", arrival.id], session: session)

        #expect(found.map(\.name) == ["Dune", "Arrival"])
    }
}
