import Foundation

// What someone may choose as they request a movie. Checked against Seerr's spec (`seerr-api.yml`) and
// server (`server/routes/service.ts`, `server/entity/MediaRequest.ts`, `server/lib/permissions.ts`) at
// v3.5.2.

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
    public func radarrServers(session: SeerrSession) async throws -> [RadarrServer] {
        let servers = try await value([SeerrAPI.RadarrServer].self, of: request("service/radarr", on: session.server.url), session: session)
        let details = await withTaskGroup(of: (Int, SeerrAPI.RadarrServerDetails?).self) { group in
            for server in servers {
                group.addTask { [self] in
                    let path = "service/radarr/\(server.id)"
                    return (server.id, try? await value(SeerrAPI.RadarrServerDetails.self, of: request(path, on: session.server.url), session: session))
                }
            }
            return await group.reduce(into: [Int: SeerrAPI.RadarrServerDetails]()) { found, answer in found[answer.0] = answer.1 }
        }
        try Task.checkCancellation()
        return servers.map { server in
            let detail = details[server.id]
            return RadarrServer(
                id: server.id,
                name: server.name ?? "Radarr",
                is4K: server.is4k ?? false,
                isDefault: server.isDefault ?? false,
                defaultProfileID: server.activeProfileId,
                defaultRootFolder: server.activeDirectory,
                profiles: (detail?.profiles ?? []).map { .init(id: $0.id, name: $0.name ?? "Profile \($0.id)") },
                rootFolders: (detail?.rootFolders ?? []).map { .init(path: $0.path, freeSpace: $0.freeSpace) }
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
}
