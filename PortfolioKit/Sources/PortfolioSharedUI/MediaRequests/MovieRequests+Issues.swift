import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// Where a report of a title's audio or subtitles goes in Seerr: its record (Seerr's own number for it,
/// not the TMDb ID), and for an episode, its season and number in its show's.
public struct TrackReportTarget: Hashable, Sendable {
    public let mediaID: Int
    public let season: Int?
    public let episode: Int?
}

extension MovieRequests {
    /// Whether Seerr lets the profile report a title's audio or subtitles missing or wrong: with Seerr
    /// available, and Create Issues or Manage Issues there (`SeerrPermissions`). Asked once per sign-in
    /// and kept; one Seerr couldn't say is asked again next time.
    func canReportIssues() async -> Bool {
        guard isAvailable, let session = seerrSession else { return false }
        let signIn = "\(session.user.id)@\(session.server.url.absoluteString)"
        if let known = issueReporting, known.signIn == signIn { return await known.finding.value }
        let finding = Task { [weak self] () -> Bool in
            guard let self else { return false }
            guard let permissions = try? await signedIn({ [accounts] session in try await accounts.client.permissions(of: session) }) else {
                if issueReporting?.signIn == signIn { issueReporting = nil }
                return false
            }
            return permissions.canReportIssues
        }
        issueReporting = (signIn, finding)
        return await finding.value
    }

    /// Whether a report of `item`'s audio or subtitles could name it in Seerr, without asking: a movie
    /// with a TMDb ID, or an episode of a show (whose TMDb ID is the server's, `serverShowIDs()`).
    nonisolated static func mightReport(_ item: MediaItem) -> Bool {
        guard item.isOnServer else { return false }
        switch item.kind {
        case .movie: return item.tmdbID != nil
        case .episode: return item.episode?.seriesID != nil && item.episode?.seasonNumber != nil && item.episode?.episodeNumber != nil
        default: return false
        }
    }

    /// Where a report of `item`'s audio or subtitles goes in Seerr: its record of the movie, or of the
    /// episode's show, found by TMDb ID (`GET /movie/{id}`, `/tv/{id}`), with the episode's season and
    /// number. Nil where it can't be named, or Seerr has no record of it, which it keeps only for what's
    /// been asked for and what its scan of its media server has found there.
    ///
    /// - Throws: `SeerrError.notConnected` while Seerr isn't available, and as Seerr's client and the
    ///   server's do.
    func reportTarget(for item: MediaItem) async throws -> TrackReportTarget? {
        guard isAvailable else { throw SeerrError.notConnected }
        guard Self.mightReport(item) else { return nil }
        if item.kind == .episode, let episode = item.episode, let show = episode.seriesID {
            guard let tmdbID = try await serverShowIDs()[show],
                  let mediaID = try await signedIn({ [accounts] session in try await accounts.client.mediaID(ofShow: tmdbID, session: session) }) else {
                return nil
            }
            return TrackReportTarget(mediaID: mediaID, season: episode.seasonNumber, episode: episode.episodeNumber)
        }
        guard let tmdbID = item.tmdbID,
              let mediaID = try await signedIn({ [accounts] session in try await accounts.client.mediaID(ofMovie: tmdbID, session: session) }) else {
            return nil
        }
        return TrackReportTarget(mediaID: mediaID, season: nil, episode: nil)
    }

    /// Reports `target`'s audio or subtitles in `language`, by name, to Seerr as missing or wrong, as an
    /// issue whoever runs it is told of.
    ///
    /// - Returns: Seerr's number for the issue.
    /// - Throws: `SeerrError.notAllowed` for someone Seerr doesn't let, and as Seerr's client does.
    func report(_ kind: TrackReport.Kind, of target: TrackReportTarget, in language: String) async throws -> Int {
        let message = Self.reportMessage(kind, language: language)
        return try await signedIn { [accounts] session in
            try await accounts.client.reportIssue(kind, of: target.mediaID, season: target.season, episode: target.episode, message: message, session: session)
        }
    }

    /// Where the issue `id` the profile reported has got to, as Seerr says; nil once Seerr no longer has
    /// it.
    ///
    /// - Throws: `SeerrError.notConnected` while Seerr isn't available, and as Seerr's client does.
    func issue(_ id: Int) async throws -> ReportedIssue? {
        guard isAvailable else { throw SeerrError.notConnected }
        return try await signedIn { [accounts] session in try await accounts.client.issue(id, session: session) }
    }

    /// What a report says: the language, by name, its audio or subtitles missing or wrong (mine).
    nonisolated static func reportMessage(_ kind: TrackReport.Kind, language: String) -> String {
        switch kind {
        case .audio: String(localized: "The \(language) audio is missing or wrong. Reported from Portfolio.")
        case .subtitles: String(localized: "The \(language) subtitles are missing or wrong. Reported from Portfolio.")
        }
    }
}
