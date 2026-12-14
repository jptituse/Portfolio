import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedPlaybackEngine

/// Where the open profile's trailers play from, for `TrailerPreviews`: movies and shows only.
/// - A title on the server plays its own local trailer, else its clip, such as Portfolio's plugin makes
///   where there's no trailer.
/// - A title beyond it, which Seerr suggested, plays its trailer on YouTube, as Seerr lists it, streamed
///   through the server by Portfolio's plugin, where the server has it with trailer streams on. Asked to
///   find one, the server starts getting it ready.
@MainActor
final class TrailerSources {
    private let client: JellyfinServerClient
    private let sessionManager: SessionManager
    private let movieRequests: MovieRequests
    /// Whether the profile's server streams trailers, as it last said, and when it was asked.
    private var streams: (session: UserSession, asked: ContinuousClock.Instant, answer: Task<Bool?, Never>)?

    /// How long what the server said of streaming trailers is kept, for an admin who installs Portfolio's
    /// plugin or turns its streams on or off meanwhile: mine.
    static let streamsLifetime = Duration.seconds(600)

    init(client: JellyfinServerClient, sessionManager: SessionManager, movieRequests: MovieRequests) {
        self.client = client
        self.sessionManager = sessionManager
        self.movieRequests = movieRequests
    }

    /// Where `item`'s trailer plays from, or nil if it has none, or isn't a movie or a show.
    ///
    /// - Throws: if the server or Seerr can't say, so it's asked again next time.
    func source(for item: MediaItem) async throws -> PlaybackSource? {
        guard item.kind == .movie || item.kind == .series, let session = sessionManager.state.session else { return nil }
        if item.isOnServer {
            return try await client.previewSource(for: item, session: session)
        }
        guard movieRequests.isAvailable, await streamsTrailers(session) else { return nil }
        guard let video = try await movieRequests.details(of: item).details.youTubeTrailerID,
              try await client.prepareTrailer(video, session: session) else { return nil }
        return client.trailerStreamSource(video, session: session)
    }

    private func streamsTrailers(_ session: UserSession) async -> Bool {
        if let streams, streams.session == session, streams.asked.duration(to: .now) < Self.streamsLifetime {
            return await streams.answer.value ?? false
        }
        let answer = Task { [client] in try? await client.streamsTrailers(session: session) }
        streams = (session, .now, answer)
        guard let streamsTrailers = await answer.value else {
            // A server that couldn't say is asked again next time.
            if streams?.session == session { streams = nil }
            return false
        }
        return streamsTrailers
    }
}
