import Foundation

/// A Radarr server Seerr sends movie requests to, as Seerr lists it to anyone signed in
/// (`GET /service/radarr`, then `/service/radarr/{id}`, `server/routes/service.ts`), with what a request
/// may choose on it: its quality profiles and root folders.
///
/// Seerr sends a request to the default server for its version, standard or 4K (`isDefault`, `is4K`), at
/// that server's default profile and folder, unless someone allowed to choose (`SeerrPermissions`'s
/// `canChooseRequestOptions`) chose others.
public struct RadarrServer: Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String
    /// Whether it's for movies' 4K versions.
    public let is4K: Bool
    /// Whether Seerr sends its version's requests to it, unless told another.
    public let isDefault: Bool
    /// The quality profile and root folder Seerr asks it for, unless told others (`activeProfileId`,
    /// `activeDirectory`).
    public let defaultProfileID: Int?
    public let defaultRootFolder: String?
    /// What it offers, as Radarr lists them: none where Seerr couldn't reach it to ask.
    public let profiles: [QualityProfile]
    public let rootFolders: [RootFolder]

    public init(
        id: Int,
        name: String,
        is4K: Bool = false,
        isDefault: Bool = false,
        defaultProfileID: Int? = nil,
        defaultRootFolder: String? = nil,
        profiles: [QualityProfile] = [],
        rootFolders: [RootFolder] = []
    ) {
        self.id = id
        self.name = name
        self.is4K = is4K
        self.isDefault = isDefault
        self.defaultProfileID = defaultProfileID
        self.defaultRootFolder = defaultRootFolder
        self.profiles = profiles
        self.rootFolders = rootFolders
    }

    /// One of Radarr's quality profiles, such as "HD-1080p".
    public struct QualityProfile: Identifiable, Hashable, Sendable {
        public let id: Int
        public let name: String

        public init(id: Int, name: String) {
            self.id = id
            self.name = name
        }
    }

    /// A folder Radarr keeps movies in, with how much room is left there, in bytes, if Radarr says.
    public struct RootFolder: Identifiable, Hashable, Sendable {
        public let path: String
        public let freeSpace: Int64?

        public init(path: String, freeSpace: Int64? = nil) {
            self.path = path
            self.freeSpace = freeSpace
        }

        /// Seerr's requests name a folder by its path.
        public var id: String { path }
    }
}

/// What someone chose as they requested a movie: its version, and for someone Seerr lets choose, the
/// server, quality profile and root folder. Nil leaves one to Seerr, which uses its default: the default
/// server for the version, and that server's default profile and folder, or what Seerr's override rules
/// pick instead.
public struct MovieRequestOptions: Hashable, Sendable {
    public var is4K: Bool
    public var serverID: Int?
    public var profileID: Int?
    public var rootFolder: String?

    public init(is4K: Bool = false, serverID: Int? = nil, profileID: Int? = nil, rootFolder: String? = nil) {
        self.is4K = is4K
        self.serverID = serverID
        self.profileID = profileID
        self.rootFolder = rootFolder
    }
}
