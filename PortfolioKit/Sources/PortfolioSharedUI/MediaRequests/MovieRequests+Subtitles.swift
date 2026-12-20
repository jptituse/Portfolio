import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// Where a report of a title's subtitles goes in Seerr: its record (Seerr's own number for it, not the
/// TMDb ID), and for an episode, its season and number in its show's.
public struct SubtitleReportTarget: Hashable, Sendable {
    public let mediaID: Int
    public let season: Int?
    public let episode: Int?
}

extension MovieRequests {
    /// Whether Seerr lets the profile report a title's subtitles, for someone who can't have the server
    /// find them: with Seerr available, and Create Issues or Manage Issues there (`SeerrPermissions`).
    /// Asked once per sign-in and kept; one Seerr couldn't say is asked again next time.
    func canReportSubtitles() async -> Bool {
        guard isAvailable, let session = seerrSession else { return false }
        let signIn = "\(session.user.id)@\(session.server.url.absoluteString)"
        if let known = subtitleReporting, known.signIn == signIn { return await known.finding.value }
        let finding = Task { [weak self] () -> Bool in
            guard let self else { return false }
            guard let permissions = try? await signedIn({ [accounts] session in try await accounts.client.permissions(of: session) }) else {
                if subtitleReporting?.signIn == signIn { subtitleReporting = nil }
                return false
            }
            return permissions.canReportIssues
        }
        subtitleReporting = (signIn, finding)
        return await finding.value
    }

    /// Whether a report of `item`'s subtitles could name it in Seerr, without asking: a movie with a TMDb
    /// ID, or an episode of a show (whose TMDb ID is the server's, `serverShowIDs()`).
    nonisolated static func mightReportSubtitles(of item: MediaItem) -> Bool {
        guard item.isOnServer else { return false }
        switch item.kind {
        case .movie: return item.tmdbID != nil
        case .episode: return item.episode?.seriesID != nil && item.episode?.seasonNumber != nil && item.episode?.episodeNumber != nil
        default: return false
        }
    }

    /// Where a report of `item`'s subtitles goes in Seerr: its record of the movie, or of the episode's
    /// show, found by TMDb ID (`GET /movie/{id}`, `/tv/{id}`), with the episode's season and number. Nil
    /// where it can't be named, or Seerr has no record of it, which it keeps only for what's been asked
    /// for and what its scan of its media server has found there.
    ///
    /// - Throws: `SeerrError.notConnected` while Seerr isn't available, and as Seerr's client and the
    ///   server's do.
    func subtitleReportTarget(for item: MediaItem) async throws -> SubtitleReportTarget? {
        guard isAvailable else { throw SeerrError.notConnected }
        guard Self.mightReportSubtitles(of: item) else { return nil }
        if item.kind == .episode, let episode = item.episode, let show = episode.seriesID {
            guard let tmdbID = try await serverShowIDs()[show],
                  let mediaID = try await signedIn({ [accounts] session in try await accounts.client.mediaID(ofShow: tmdbID, session: session) }) else {
                return nil
            }
            return SubtitleReportTarget(mediaID: mediaID, season: episode.seasonNumber, episode: episode.episodeNumber)
        }
        guard let tmdbID = item.tmdbID,
              let mediaID = try await signedIn({ [accounts] session in try await accounts.client.mediaID(ofMovie: tmdbID, session: session) }) else {
            return nil
        }
        return SubtitleReportTarget(mediaID: mediaID, season: nil, episode: nil)
    }

    /// Reports `target`'s subtitles in `language` to Seerr as missing or wrong, as an issue whoever runs it
    /// is told of.
    ///
    /// - Throws: `SeerrError.notAllowed` for someone Seerr doesn't let, and as Seerr's client does.
    func reportSubtitles(of target: SubtitleReportTarget, in language: String) async throws {
        let message = Self.subtitleReportMessage(language: language)
        try await signedIn { [accounts] session in
            try await accounts.client.reportSubtitles(of: target.mediaID, season: target.season, episode: target.episode, message: message, session: session)
        }
    }

    /// What a report says: the language, by name, missing or wrong (mine).
    nonisolated static func subtitleReportMessage(language: String) -> String {
        String(localized: "The \(language) subtitles are missing or wrong. Reported from Portfolio.")
    }
}
