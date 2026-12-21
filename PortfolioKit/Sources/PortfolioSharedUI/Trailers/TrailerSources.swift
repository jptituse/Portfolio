import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedPlaybackEngine

/// Where the open profile's trailers play from, for `TrailerPreviews`: movies and shows only.
/// - A title on one of the profile's servers plays its own local trailer, else its clip, such as
///   Portfolio's plugin makes where there's no trailer, from that server, as the profile's account there.
/// - A title beyond them, which Seerr suggested, plays its trailer on YouTube, as Seerr lists it, streamed
///   by Portfolio's plugin through the server the profile's Seerr goes with (its first account's), where
///   that server has it with trailer streams on. Asked to find one, the server starts getting it ready.
@MainActor
final class TrailerSources {
    private let client: JellyfinServerClient
    private let sessionManager: SessionManager
    private let movieRequests: MovieRequests
    private let preferences: ProfilePreferences?
    /// Whether the profile's server streams trailers, as it last said, and when it was asked.
    private var streams: (session: UserSession, asked: ContinuousClock.Instant, answer: Task<Bool?, Never>)?
    /// Each account's subtitle language on its server, as it said.
    private var accountLanguages: [UserSession: Task<String?, Never>] = [:]

    /// How long what the server said of streaming trailers is kept, for an admin who installs Portfolio's
    /// plugin or turns its streams on or off meanwhile: mine.
    static let streamsLifetime = Duration.seconds(600)

    init(client: JellyfinServerClient, sessionManager: SessionManager, movieRequests: MovieRequests, preferences: ProfilePreferences? = nil) {
        self.client = client
        self.sessionManager = sessionManager
        self.movieRequests = movieRequests
        self.preferences = preferences
    }

    /// Where `item`'s trailer plays from, or nil if it has none, or isn't a movie or a show.
    ///
    /// - Throws: if the server or Seerr can't say, so it's asked again next time.
    func source(for item: MediaItem) async throws -> PlaybackSource? {
        guard item.kind == .movie || item.kind == .series, let profile = sessionManager.state.profile else { return nil }
        if item.isOnServer {
            // From the item's own server: asked of another, it isn't there.
            guard let session = profile.session(for: item) else { return nil }
            let language = await subtitleLanguage(session)
            return try await client.previewSource(for: item, session: session, subtitleLanguage: language)
        }
        let session = profile.session
        let language = await subtitleLanguage(session)
        guard movieRequests.isAvailable, await streamsTrailers(session) else { return nil }
        guard let video = try await movieRequests.details(of: item).details.youTubeTrailerID,
              try await client.prepareTrailer(video, session: session, subtitleLanguage: language) else { return nil }
        return client.trailerStreamSource(video, session: session, subtitleLanguage: language)
    }

    /// The language trailers' subtitles show in (the owner's call: they always show): Settings' Subtitle
    /// Language, else that of the account `session` is, on its server, asked once, else English, as a
    /// player shows subtitles in without one.
    private func subtitleLanguage(_ session: UserSession) async -> String {
        if let language = preferences?.subtitleLanguage { return language }
        if let answer = accountLanguages[session] {
            return await answer.value ?? Self.defaultSubtitleLanguage
        }
        let answer = Task { [client] in try? await client.languagePreferences(for: session).subtitle }
        accountLanguages[session] = answer
        return await answer.value ?? Self.defaultSubtitleLanguage
    }

    /// The language trailers' subtitles show in without one of the profile's or the account's.
    static let defaultSubtitleLanguage = "eng"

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
