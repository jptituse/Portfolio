import Foundation
import Get
import JellyfinAPI
import PortfolioShared

extension JellyfinServerClient {
    /// Whether the user can have the server find subtitles for what it has, and download them beside the
    /// media: the account's subtitle management permission (`Policy.EnableSubtitleManagement`), and a
    /// subtitle provider on the server, such as OpenSubtitles' plugin (`/Libraries/AvailableOptions`'s
    /// `SubtitleFetchers`, which anyone signed in may read).
    ///
    /// Jellyfin lets only that permission through both (`Policies.SubtitleManagement`, a
    /// `UserPermissionRequirement` of `EnableSubtitleManagement`, which `UserPermissionHandler` reads with
    /// `HasPermission` alone): an admin without it is turned away too, so it's read as it is. Read from
    /// Jellyfin 12.4's and 10.10.7's source.
    ///
    /// - Throws: `JellyfinError.unauthorized` if the server no longer accepts the session, `.unreachable`
    ///   or `.serverError`; `CancellationError` if the task is cancelled.
    public func canFindSubtitles(session: UserSession) async throws -> Bool {
        let client = makeClient(url: session.server.url, accessToken: session.accessToken)
        let user = try await perform(.request) { try await client.send(Paths.getCurrentUser).value }
        guard user.policy?.enableSubtitleManagement == true else { return false }
        let options = try await perform(.request) { try await client.send(Paths.getLibraryOptionsInfo()).value }
        return !(options.subtitleFetchers ?? []).isEmpty
    }

    /// The subtitles the server's providers find for `itemID` (an item, or one of its versions, which
    /// Jellyfin keeps as items of their own) in `language`, a three-letter code, as the server's web client
    /// asks (`GET /Items/{id}/RemoteSearch/Subtitles/{language}`): those made for the very file first, by
    /// its hash, then in the server's order. Jellyfin searches only a movie's or an episode's file, and
    /// finds nothing for the rest.
    ///
    /// - Throws: `JellyfinError.serverError` with 403 for someone without the permission
    ///   (`canFindSubtitles(session:)`), and as `canFindSubtitles(session:)`.
    public func findSubtitles(for itemID: String, in language: String, session: UserSession) async throws -> [FoundSubtitle] {
        var request = Paths.searchRemoteSubtitles(itemID: itemID, language: language)
        // As a person's name is: the SDK's client would encode what's in the path again.
        request.url = session.server.url.appending(components: "Items", itemID, "RemoteSearch", "Subtitles", language)
        let found = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken).send(request).value
        }
        let subtitles = found.compactMap(FoundSubtitle.init)
        // Its sort is stable.
        return subtitles.filter(\.matchesFile) + subtitles.filter { !$0.matchesFile }
    }

    /// Has the server download `subtitleID` for `itemID` beside its media, or among its own files for it
    /// where the library says so, then look at the item again (`POST
    /// /Items/{id}/RemoteSearch/Subtitles/{subtitleId}`), so it lists them among its streams once it has.
    ///
    /// Jellyfin answers 204 even if the download failed, which it only logs, so whether it worked shows
    /// only in the streams it lists after (`streams(of:version:session:)`). A file of the same name there
    /// already is kept, the new one numbered.
    ///
    /// - Throws: as `findSubtitles(for:in:session:)`.
    public func downloadSubtitles(_ subtitleID: FoundSubtitle.ID, for itemID: String, session: UserSession) async throws {
        var request = Paths.downloadRemoteSubtitles(itemID: itemID, subtitleID: subtitleID)
        request.url = session.server.url.appending(components: "Items", itemID, "RemoteSearch", "Subtitles", subtitleID)
        try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken).send(request).value
        }
    }

    /// The streams of `item`'s version `versionID`, or its default version, as the server lists them now
    /// (`/Items/{id}`'s `MediaSources`), to find subtitles it has added and follow the rest as it numbers
    /// them anew.
    ///
    /// - Throws: `JellyfinError.cannotPlay` if it has no such version, and as `canFindSubtitles(session:)`.
    public func streams(of item: MediaItem, version versionID: String?, session: UserSession) async throws -> VersionStreams {
        let dto = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.getItem(itemID: item.id, userID: session.user.id)).value
        }
        let versions = dto.mediaSources ?? []
        guard let version = versionID.map({ id in versions.first { $0.id == id } }) ?? versions.first else {
            throw JellyfinError.cannotPlay
        }
        return VersionStreams(streams: (version.mediaStreams ?? []).compactMap(VersionStreams.Stream.init))
    }
}

extension FoundSubtitle {
    /// What a provider found, if it has an identifier to download it by.
    init?(_ info: RemoteSubtitleInfo) {
        guard let id = info.id, !id.isEmpty else { return nil }
        self.init(
            id: id,
            name: info.name.flatMap { $0.isEmpty ? nil : $0 } ?? info.providerName ?? id,
            provider: info.providerName,
            format: info.format,
            language: info.threeLetterISOLanguageName,
            matchesFile: info.isHashMatch ?? false,
            isForced: info.isForced ?? false,
            isHearingImpaired: info.isHearingImpaired ?? false,
            isMachineTranslated: info.isMachineTranslated == true || info.isAiTranslated == true,
            rating: info.communityRating.map(Double.init),
            downloads: info.downloadCount
        )
    }
}

extension VersionStreams.Stream {
    init?(_ stream: MediaStream) {
        guard let index = stream.index else { return nil }
        let kind: Kind = switch stream.type {
        case .video: .video
        case .audio: .audio
        case .subtitle: .subtitle
        default: .other
        }
        self.init(index: index, kind: kind, isExternal: stream.isExternal ?? false, path: stream.path, language: stream.language)
    }
}
