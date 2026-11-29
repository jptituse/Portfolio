import Foundation
import JellyfinAPI
import PortfolioShared

extension JellyfinServerClient: RemoteCommandSource {
    /// What the server's dashboard and other apps ask of this one, through the server's WebSocket
    /// (`/socket`), for `session`'s user.
    ///
    /// The SDK's `JellyfinSocket` keeps the socket open: it sends the keepalives the server needs within
    /// its 60-second timeout, drops a connection that stops answering them, reconnects with a growing
    /// pause (2 to 32 seconds) for as long as it's read, decodes the server's messages, and ends only if
    /// the server refuses the session. Before each connection, and after one drops, it posts the
    /// capabilities it's given to `/Sessions/Capabilities`, which replace the session's, so it's given
    /// the same ones posted here: its own would turn the controls off. Each time the socket connects,
    /// they're posted in full as well (`reportCapabilities(session:)`): the server can let a session go,
    /// and its capabilities with it, once its socket closes, and without them its dashboard offers no
    /// controls.
    public func commands(for session: UserSession) -> AsyncStream<RemoteCommand> {
        let socket = makeClient(url: session.server.url, accessToken: session.accessToken)
            .socket(supportsMediaControl: true, supportedCommands: Self.remoteCommands, playableMediaTypes: Self.playableMediaTypes)
            .connect()
        return commands(from: socket.events, session: session) { socket.disconnect() }
    }

    /// The commands among a socket's `events`, posting the app's capabilities each time it connects.
    /// Reading stops, and `close` closes the socket, once whoever reads the commands stops; the commands
    /// end once the events do.
    func commands(
        from events: AsyncThrowingStream<JellyfinSocket.Session.Event, any Error>,
        session: UserSession,
        close: @escaping @Sendable () -> Void
    ) -> AsyncStream<RemoteCommand> {
        AsyncStream { continuation in
            let reading = Task { [self] in
                do {
                    for try await event in events {
                        switch event {
                        case .connected:
                            // Not awaited, so commands don't wait for the server's answer.
                            Task { try? await reportCapabilities(session: session) }
                        case .message(let message):
                            if let command = RemoteCommand(message) { continuation.yield(command) }
                        case .connecting, .disconnected:
                            break
                        }
                    }
                } catch {
                    Self.log.error("The server's socket closed for good: \(String(describing: error), privacy: .public)")
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                reading.cancel()
                close()
            }
        }
    }

    /// Tells the server this app's session can be controlled (`POST /Sessions/Capabilities/Full`): that it
    /// plays video and audio, and takes the commands in `remoteCommands` as well as the server's playback
    /// commands (pause, seek, stop and the like) and Play. The server's dashboard then shows controls for
    /// it, and other apps can play on it, while its socket is open.
    ///
    /// - Throws: `JellyfinError.unauthorized` if the server no longer accepts the session,
    ///   `.unreachable` or `.serverError`; `CancellationError` if the task is cancelled.
    public func reportCapabilities(session: UserSession) async throws {
        let capabilities = ClientCapabilitiesDto(
            isSupportsMediaControl: true,
            isSupportsPersistentIdentifier: true,
            playableMediaTypes: Self.playableMediaTypes,
            supportedCommands: Self.remoteCommands
        )
        _ = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.postFullCapabilities(capabilities))
        }
    }

    /// The items `ids`, in that order, for `session`'s user: those the server has and lets them see.
    ///
    /// - Throws: as `reportCapabilities(session:)`.
    public func items(_ ids: [MediaItem.ID], session: UserSession) async throws -> [MediaItem] {
        guard !ids.isEmpty else { return [] }
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.user.id
        parameters.ids = ids
        parameters.fields = Self.cardFields
        parameters.enableImages = true
        parameters.imageTypeLimit = 1
        parameters.enableImageTypes = Self.cardImageTypes
        parameters.enableUserData = true
        let result = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.getItems(parameters: parameters)).value
        }
        let found = Dictionary((result.items ?? []).compactMap(MediaItem.init).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { found[$0] }
    }

    /// The general commands this app takes, beyond playback commands and Play, which every session that
    /// can be controlled takes: showing a message, and choosing the audio track and subtitles.
    static let remoteCommands: [GeneralCommandType] = [.displayMessage, .setAudioStreamIndex, .setSubtitleStreamIndex]
    /// What this app plays, so other apps offer to play it here.
    static let playableMediaTypes: [MediaType] = [.video, .audio]
}
