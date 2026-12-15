import Foundation
import Get
import JellyfinAPI
import PortfolioShared

extension JellyfinServerClient {
    /// What plays as `item`'s preview on `session`'s server, or nil if it has none: its first local
    /// trailer, else its first clip (`ExtraType.Clip`, as Portfolio's plugin makes where there's no
    /// trailer), each sent as the file it is, with the server's sign-in header, and its subtitles in files
    /// beside it, such as the captions Portfolio's plugin fetches with a trailer (`Trailer.spa.srt`), those
    /// in `subtitleLanguage` showing.
    ///
    /// - Throws: `JellyfinError.unauthorized` if the server no longer accepts the session,
    ///   `.unreachable` or `.serverError`; `CancellationError` if the task is cancelled.
    public func previewSource(for item: MediaItem, session: UserSession, subtitleLanguage: String? = nil) async throws -> PlaybackSource? {
        let trailers = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.getLocalTrailers(itemID: item.id, userID: session.user.id)).value
        }
        if let trailer = trailers.first, let source = previewSource(playing: trailer, session: session, subtitleLanguage: subtitleLanguage) {
            return source
        }
        let extras = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.getSpecialFeatures(itemID: item.id, userID: session.user.id)).value
        }
        return extras.first { $0.extraType == .clip }.flatMap { previewSource(playing: $0, session: session, subtitleLanguage: subtitleLanguage) }
    }

    /// `extra`, a trailer or clip, as the file it is: its first version, which is the extra itself for a
    /// single file, with its text subtitles in files of their own, which the server sends as SRT, those in
    /// `subtitleLanguage` showing, unless forced ones are all it has in it.
    private func previewSource(playing extra: BaseItemDto, session: UserSession, subtitleLanguage: String?) -> PlaybackSource? {
        let sourceID = extra.mediaSources?.first?.id ?? extra.id
        guard let id = extra.id, let sourceID,
              let url = Self.streamURL(for: id, sourceID: sourceID, playSessionID: nil, on: session.server) else {
            return nil
        }
        let subtitles = (extra.mediaSources?.first?.mediaStreams ?? []).compactMap { stream -> MediaTrack? in
            guard stream.type == .subtitle, stream.isExternal == true, stream.isTextSubtitleStream != false,
                  let index = stream.index,
                  let file = Self.url(for: "/Videos/\(id)/\(sourceID)/Subtitles/\(index)/Stream.srt", on: session.server) else {
                return nil
            }
            return MediaTrack(
                id: index,
                title: stream.displayTitle ?? stream.language ?? "Track \(index + 1)",
                language: stream.language,
                isDefault: stream.isDefault ?? false,
                isForced: stream.isForced ?? false,
                delivery: .file(file)
            )
        }
        let showing = subtitleLanguage.flatMap { language in
            subtitles.first { $0.language?.caseInsensitiveCompare(language) == .orderedSame && !$0.isForced }
        }
        return PlaybackSource(
            url: url,
            // The same server, so the subtitles go with the sign-in too.
            httpHeaders: ["Authorization": identity.authorizationHeader(accessToken: session.accessToken)],
            versionID: extra.mediaSources?.first?.id,
            method: .directPlay,
            subtitleTracks: subtitles,
            subtitleTrack: showing?.id,
            version: extra.mediaSources?.first.map(MediaVersion.init)
        )
    }

    // MARK: Portfolio's plugin

    /// The `Authorization` header that signs a request in to `session`'s server as its user, as the SDK
    /// sends it, for what reaches the server outside this client: Seerr through Portfolio's plugin.
    public func authorization(for session: UserSession) -> String {
        identity.authorizationHeader(accessToken: session.accessToken)
    }

    /// Whether `session`'s server streams trailers of titles it doesn't have through Portfolio's plugin:
    /// it has the plugin, and its admin has trailer streams on (`GET /Portfolio/Info`). A server without
    /// the plugin answers 404.
    ///
    /// - Throws: as `previewSource(for:session:)`, but not for a server without the plugin.
    public func streamsTrailers(session: UserSession) async throws -> Bool {
        try await portfolioFeatures(session: session).contains("TrailerStreams")
    }

    /// What Portfolio's plugin on `session`'s server offers, by name (`GET /Portfolio/Info`):
    /// `TrailerStreams` while its admin has trailer streams on, `Seerr` and `TitleChecks` while its admin
    /// has set up a Seerr. None without the plugin, as a server without it answers 404.
    ///
    /// - Throws: as `previewSource(for:session:)`, but not for a server without the plugin.
    public func portfolioFeatures(session: UserSession) async throws -> Set<String> {
        let request = Request<PluginInfo>(path: "/Portfolio/Info")
        do {
            let info = try await perform(.request) {
                try await makeClient(url: session.server.url, accessToken: session.accessToken).send(request).value
            }
            return Set(info.features ?? [])
        } catch JellyfinError.serverError(statusCode: 404) {
            return []
        }
    }

    /// Has the server start streaming the trailer on YouTube with the ID `videoID` through Portfolio's
    /// plugin, so it's ready by the time it plays (`POST /Portfolio/Trailers/{id}/Prepare`): it looks the
    /// trailer up on YouTube and starts writing it as HLS, or does nothing if it has it already.
    ///
    /// - Parameter subtitleLanguage: the language to have the server fetch its captions in too, as
    ///   `trailerStreamSource(_:session:subtitleLanguage:)` plays them, else none.
    /// - Returns: whether it plays: it's ready, or getting ready. Not if YouTube won't give it, which the
    ///   plugin won't ask again for a day.
    /// - Throws: as `previewSource(for:session:)`. A server without the plugin, or with trailer streams
    ///   off, answers 404, `.serverError`. One that can't stream it for now (it's streaming as many as it
    ///   may, YouTube turned it away lately, or this one failed a moment ago) is `.serverError` too, so
    ///   it's asked again later.
    @discardableResult
    public func prepareTrailer(_ videoID: String, session: UserSession, subtitleLanguage: String? = nil) async throws -> Bool {
        let request = Request<TrailerStatus>(
            path: "/Portfolio/Trailers/\(videoID)/Prepare",
            method: .post,
            query: Self.captionLanguage(subtitleLanguage).map { language -> [(String, String?)] in [("subtitleLanguage", language)] }
        )
        let status = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken).send(request).value
        }
        func isState(_ state: String) -> Bool { status.state?.caseInsensitiveCompare(state) == .orderedSame }
        if isState("Ready") || isState("Preparing") { return true }
        if isState("Unavailable") { return false }
        throw JellyfinError.serverError(statusCode: nil)
    }

    /// The trailer on YouTube with the ID `videoID`, streamed through Portfolio's plugin as HLS. Its
    /// playlist names each of its files with its own query, so the sign-in goes in it (`ApiKey`), as on
    /// Jellyfin's own HLS playlists. Asked for, the playlist waits up to 30 s for the trailer to be ready.
    /// With `subtitleLanguage`, its captions in it show, as SRT the plugin fetches from YouTube
    /// (`/Portfolio/Trailers/{id}/Subtitles/{language}.srt`), which shows nothing where YouTube has none.
    public func trailerStreamSource(_ videoID: String, session: UserSession, subtitleLanguage: String? = nil) -> PlaybackSource? {
        func pluginURL(_ path: String) -> URL? {
            guard var components = URLComponents(url: session.server.url.appending(path: path), resolvingAgainstBaseURL: false) else { return nil }
            components.queryItems = [URLQueryItem(name: "ApiKey", value: session.accessToken)]
            return components.url
        }
        guard let url = pluginURL("Portfolio/Trailers/\(videoID)/stream.m3u8") else { return nil }
        guard let language = Self.captionLanguage(subtitleLanguage),
              let captions = pluginURL("Portfolio/Trailers/\(videoID)/Subtitles/\(language).srt") else {
            return PlaybackSource(url: url, method: .transcode)
        }
        let track = MediaTrack(id: 0, title: language, language: language, delivery: .file(captions))
        return PlaybackSource(url: url, method: .transcode, subtitleTracks: [track], subtitleTrack: track.id)
    }

    /// `language`, as the plugin takes it, a language's code (`spa`, `pt-br`), else nil.
    private static func captionLanguage(_ language: String?) -> String? {
        guard let language = language?.lowercased(),
              language.wholeMatch(of: /[a-z]{2,3}(-[a-z0-9]{2,8})?/) != nil else { return nil }
        return language
    }

    /// `PortfolioInfo`, of `GET /Portfolio/Info`.
    private struct PluginInfo: Decodable {
        let version: String?
        /// What it offers: `TrailerStreams` while the admin has trailer streams on, `Seerr` and
        /// `TitleChecks` while the admin has set up a Seerr.
        let features: [String]?

        enum CodingKeys: String, CodingKey {
            case version = "Version"
            case features = "Features"
        }
    }

    /// `TrailerStreamStatus`, of `POST /Portfolio/Trailers/{id}/Prepare`.
    private struct TrailerStatus: Decodable {
        /// "Preparing", "Ready", "Busy", "Blocked", "Unavailable" or "Failed".
        let state: String?

        enum CodingKeys: String, CodingKey {
            case state = "State"
        }
    }
}
