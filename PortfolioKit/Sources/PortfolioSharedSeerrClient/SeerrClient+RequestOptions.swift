import Foundation

// What someone may choose as they request a movie or a show. Checked against Seerr's spec
// (`seerr-api.yml`) and server (`server/routes/service.ts`, `server/entity/MediaRequest.ts`,
// `server/lib/permissions.ts`) at v3.5.2.

extension SeerrClient {
    /// What whoever's signed in may do, as Seerr has them now (`GET /auth/me`'s `permissions`).
    ///
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`; `CancellationError` if the
    ///   task is cancelled.
    public func permissions(of session: SeerrSession) async throws -> SeerrPermissions {
        let user = try await value(SeerrAPI.User.self, of: request("auth/me", on: session.server.url), session: session)
        return SeerrPermissions(rawValue: user.permissions ?? 0)
    }

    /// The Radarr servers Seerr sends movie requests to, in its order, each with its quality profiles and
    /// root folders (`GET /service/radarr`, then `/service/radarr/{id}` for every one at once), which
    /// anyone signed in may ask. A server whose details Seerr couldn't get, as when it can't reach that
    /// Radarr, lists none.
    ///
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError` if Seerr couldn't list them;
    ///   `CancellationError` if the task is cancelled.
    public func radarrServers(session: SeerrSession) async throws -> [ServarrServer] {
        try await servers("radarr", fallbackName: "Radarr", session: session)
    }

    /// The Sonarr servers Seerr sends show requests to, as `radarrServers(session:)` (`GET /service/sonarr`,
    /// then `/service/sonarr/{id}`), each with its language profiles too where it's Sonarr 3 or older, and
    /// its defaults for anime.
    ///
    /// - Throws: as `radarrServers(session:)`.
    public func sonarrServers(session: SeerrSession) async throws -> [ServarrServer] {
        try await servers("sonarr", fallbackName: "Sonarr", session: session)
    }

    private func servers(_ kind: String, fallbackName: String, session: SeerrSession) async throws -> [ServarrServer] {
        let servers = try await value([SeerrAPI.ServarrServer].self, of: request("service/\(kind)", on: session.server.url), session: session)
        let details = await withTaskGroup(of: (Int, SeerrAPI.ServarrServerDetails?).self) { group in
            for server in servers {
                group.addTask { [self] in
                    let path = "service/\(kind)/\(server.id)"
                    return (server.id, try? await value(SeerrAPI.ServarrServerDetails.self, of: request(path, on: session.server.url), session: session))
                }
            }
            return await group.reduce(into: [Int: SeerrAPI.ServarrServerDetails]()) { found, answer in found[answer.0] = answer.1 }
        }
        try Task.checkCancellation()
        return servers.map { server in
            let detail = details[server.id]
            return ServarrServer(
                id: server.id,
                name: server.name ?? fallbackName,
                is4K: server.is4k ?? false,
                isDefault: server.isDefault ?? false,
                defaultProfileID: server.activeProfileId,
                defaultRootFolder: server.activeDirectory,
                defaultLanguageProfileID: server.activeLanguageProfileId,
                defaultAnimeProfileID: server.activeAnimeProfileId,
                defaultAnimeRootFolder: server.activeAnimeDirectory,
                defaultAnimeLanguageProfileID: server.activeAnimeLanguageProfileId,
                profiles: (detail?.profiles ?? []).map { .init(id: $0.id, name: $0.name ?? "Profile \($0.id)") },
                rootFolders: (detail?.rootFolders ?? []).map { .init(path: $0.path, freeSpace: $0.freeSpace) },
                languageProfiles: (detail?.languageProfiles ?? []).map { .init(id: $0.id, name: $0.name ?? "Language \($0.id)") }
            )
        }
    }

    /// `POST /request`'s body for the movie `tmdbID`, with `options`: its version whenever there are
    /// options, so a server chosen is for it (Seerr takes a server only for the version asked for), and
    /// the server, profile and folder chosen. Seerr takes those only from someone it lets choose them.
    static func movieRequestBody(_ tmdbID: Int, options: MovieRequestOptions?) -> [String: Any] {
        var body: [String: Any] = ["mediaType": "movie", "mediaId": tmdbID]
        guard let options else { return body }
        body["is4k"] = options.is4K
        body["serverId"] = options.serverID
        body["profileId"] = options.profileID
        body["rootFolder"] = options.rootFolder
        return body
    }

    /// `POST /request`'s body for the show `tmdbID`, with `options`: the seasons chosen, or every season
    /// (`"all"`, which Seerr takes as every season but the specials) without, and the rest as for a
    /// movie, with the language profile chosen, which Seerr takes only from someone it lets choose the
    /// rest.
    static func showRequestBody(_ tmdbID: Int, options: MovieRequestOptions?) -> [String: Any] {
        var body: [String: Any] = ["mediaType": "tv", "mediaId": tmdbID]
        body["seasons"] = options?.seasons.map { $0.sorted() as Any } ?? "all"
        guard let options else { return body }
        body["is4k"] = options.is4K
        body["serverId"] = options.serverID
        body["profileId"] = options.profileID
        body["rootFolder"] = options.rootFolder
        body["languageProfileId"] = options.languageProfileID
        return body
    }
}
