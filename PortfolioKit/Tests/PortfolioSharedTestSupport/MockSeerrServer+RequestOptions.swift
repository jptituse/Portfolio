import Foundation
import Synchronization

/// What someone may choose as they request a movie, as Seerr's server has it (`server/routes/service.ts`,
/// `server/entity/MediaRequest.ts`, `server/lib/permissions.ts`): its Radarr servers, listed to anyone
/// signed in, and each person's permissions, which decide whether a request may be for 4K and whether
/// its server, quality profile and root folder are taken or ignored.
extension MockSeerrServer {
    /// A Radarr server Seerr sends movie requests to, with Radarr's quality profiles and root folders.
    public struct RadarrServer: Sendable {
        public var id: Int
        public var name: String
        public var is4k = false
        public var isDefault = false
        public var activeProfileId: Int?
        public var activeDirectory: String?
        public var profiles: [(id: Int, name: String)] = []
        public var rootFolders: [(path: String, freeSpace: Int)] = []
        /// Whether Seerr can reach it to list its profiles and folders, which it answers 500 without.
        public var isReachable = true

        public init(id: Int, name: String, is4k: Bool = false, isDefault: Bool = false, activeProfileId: Int? = nil, activeDirectory: String? = nil) {
            self.id = id
            self.name = name
            self.is4k = is4k
            self.isDefault = isDefault
            self.activeProfileId = activeProfileId
            self.activeDirectory = activeDirectory
        }
    }

    /// Seerr's `Permission` bits: what an admin, someone who manages requests, someone who may only
    /// request, someone who may request 4K (of anything, or movies), and someone who may choose a
    /// request's server, profile and folder have.
    public static let adminPermission = 2
    public static let manageRequestsPermission = 16
    public static let requestPermission = 32
    public static let request4KPermission = 1024
    public static let request4KMoviePermission = 2048
    public static let requestAdvancedPermission = 8192

    /// What each person may do, by Jellyfin username, as Seerr's `Permission` bits: only request
    /// (`requestPermission`) unless a test says.
    public var permissions: [String: Int] {
        get { permissionStore.withLock { $0 } }
        set { permissionStore.withLock { $0 = newValue } }
    }

    /// Seerr's Radarr servers, in its order: none unless a test says.
    public var radarrServers: [RadarrServer] {
        get { radarrStore.withLock { $0 } }
        set { radarrStore.withLock { $0 = newValue } }
    }

    /// Whether listing the Radarr servers fails, as when Seerr can't answer it.
    public var failsToListServers: Bool {
        get { failsToListServersStore.withLock { $0 } }
        set { failsToListServersStore.withLock { $0 = newValue } }
    }

    /// The bodies of the requests made (`POST /request`), in order, as they were sent.
    public var requestBodies: [[String: Any]] {
        requestBodyStore.withLock { $0 }.compactMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    /// `GET /service/radarr`: every server, without what Seerr keeps secret.
    func listRadarrServers() -> Response {
        guard !failsToListServers else { return Response(status: 500, json: ["message": "Something went wrong."]) }
        return Response(status: 200, json: radarrServers.map(serverJSON))
    }

    /// `GET /service/radarr/{id}`: the server, with its profiles and folders, as Radarr lists them.
    func radarrServerDetails(_ id: String) -> Response {
        guard let server = radarrServers.first(where: { String($0.id) == id }) else {
            return Response(status: 404, json: ["message": "Radarr server with provided ID  does not exist."])
        }
        guard server.isReachable else { return Response(status: 500, json: ["message": "Something went wrong."]) }
        return Response(status: 200, json: [
            "server": serverJSON(server),
            "profiles": server.profiles.map { ["id": $0.id, "name": $0.name] as [String: Any] },
            "rootFolders": server.rootFolders.enumerated().map { index, folder in
                ["id": index + 1, "freeSpace": folder.freeSpace, "path": folder.path, "totalSpace": folder.freeSpace * 2] as [String: Any]
            },
            "tags": [] as [Any],
        ] as [String: Any])
    }

    private func serverJSON(_ server: RadarrServer) -> [String: Any] {
        [
            "id": server.id,
            "name": server.name,
            "is4k": server.is4k,
            "isDefault": server.isDefault,
            "activeDirectory": server.activeDirectory ?? "",
            "activeProfileId": server.activeProfileId ?? 0,
            "activeTags": [] as [Any],
        ]
    }

    /// Whether `user` may ask for a movie's 4K version: with Request 4K or Request 4K Movies, or as an
    /// admin.
    func mayRequest4K(_ user: String) -> Bool {
        has(user, anyOf: Self.adminPermission | Self.request4KPermission | Self.request4KMoviePermission)
    }

    /// The server, profile and folder a request's `body` asks for, as Seerr takes them: only from an
    /// admin, or someone with Advanced Requests or Manage Requests, and a server only if it's for the
    /// version asked for, else none of them.
    func requestOptions(in body: [String: Any], is4k: Bool, by user: String) -> (serverID: Int?, profileID: Int?, rootFolder: String?) {
        guard has(user, anyOf: Self.adminPermission | Self.manageRequestsPermission | Self.requestAdvancedPermission) else { return (nil, nil, nil) }
        let serverID = body["serverId"] as? Int
        if let serverID, !radarrServers.contains(where: { $0.id == serverID && $0.is4k == is4k }) { return (nil, nil, nil) }
        return (serverID, body["profileId"] as? Int, body["rootFolder"] as? String)
    }

    private func has(_ user: String, anyOf permissions: Int) -> Bool {
        (permissionStore.withLock { $0[user] } ?? Self.requestPermission) & permissions != 0
    }
}
