import Foundation

/// A Radarr or Sonarr server Seerr sends requests to, movies to Radarr and shows to Sonarr, as Seerr lists
/// it to anyone signed in (`GET /service/radarr` and `/service/sonarr`, then `/service/{kind}/{id}`,
/// `server/routes/service.ts`), with what a request may choose on it: its quality profiles and root
/// folders, and a Sonarr's language profiles, which only Sonarr 3 and older have.
///
/// Seerr sends a request to the default server for its version, standard or 4K (`isDefault`, `is4K`), at
/// that server's default profile and folder (a Sonarr's anime ones, for a show TMDb marks anime), unless
/// someone allowed to choose (`SeerrPermissions`'s `canChooseRequestOptions`) chose others.
public struct ServarrServer: Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String
    /// Whether it's for the 4K versions.
    public let is4K: Bool
    /// Whether Seerr sends its version's requests to it, unless told another.
    public let isDefault: Bool
    /// The quality profile, root folder and language profile Seerr asks it for, unless told others
    /// (`activeProfileId`, `activeDirectory`, `activeLanguageProfileId`).
    public let defaultProfileID: Int?
    public let defaultRootFolder: String?
    public let defaultLanguageProfileID: Int?
    /// A Sonarr's for anime, which Seerr asks it for a show TMDb marks anime: nil where it has none, and
    /// the others apply (`activeAnimeProfileId`, `activeAnimeDirectory`, `activeAnimeLanguageProfileId`).
    public let defaultAnimeProfileID: Int?
    public let defaultAnimeRootFolder: String?
    public let defaultAnimeLanguageProfileID: Int?
    /// What it offers, as Radarr or Sonarr lists them: none where Seerr couldn't reach it to ask, and no
    /// language profiles from a Radarr, or a Sonarr 4 or later.
    public let profiles: [QualityProfile]
    public let rootFolders: [RootFolder]
    public let languageProfiles: [LanguageProfile]

    public init(
        id: Int,
        name: String,
        is4K: Bool = false,
        isDefault: Bool = false,
        defaultProfileID: Int? = nil,
        defaultRootFolder: String? = nil,
        defaultLanguageProfileID: Int? = nil,
        defaultAnimeProfileID: Int? = nil,
        defaultAnimeRootFolder: String? = nil,
        defaultAnimeLanguageProfileID: Int? = nil,
        profiles: [QualityProfile] = [],
        rootFolders: [RootFolder] = [],
        languageProfiles: [LanguageProfile] = []
    ) {
        self.id = id
        self.name = name
        self.is4K = is4K
        self.isDefault = isDefault
        self.defaultProfileID = defaultProfileID
        self.defaultRootFolder = defaultRootFolder
        self.defaultLanguageProfileID = defaultLanguageProfileID
        self.defaultAnimeProfileID = defaultAnimeProfileID
        self.defaultAnimeRootFolder = defaultAnimeRootFolder
        self.defaultAnimeLanguageProfileID = defaultAnimeLanguageProfileID
        self.profiles = profiles
        self.rootFolders = rootFolders
        self.languageProfiles = languageProfiles
    }

    /// The quality profile Seerr asks it for unless told another: for anime, its anime one where it has
    /// one, as Seerr's own request window starts on.
    public func defaultProfileID(isAnime: Bool) -> Int? {
        isAnime ? defaultAnimeProfileID ?? defaultProfileID : defaultProfileID
    }

    /// The root folder Seerr asks it for unless told another, as `defaultProfileID(isAnime:)`.
    public func defaultRootFolder(isAnime: Bool) -> String? {
        isAnime ? defaultAnimeRootFolder.flatMap { $0.isEmpty ? nil : $0 } ?? defaultRootFolder : defaultRootFolder
    }

    /// The language profile Seerr asks it for unless told another, as `defaultProfileID(isAnime:)`.
    public func defaultLanguageProfileID(isAnime: Bool) -> Int? {
        isAnime ? defaultAnimeLanguageProfileID ?? defaultLanguageProfileID : defaultLanguageProfileID
    }

    /// One of its quality profiles, such as "HD-1080p".
    public struct QualityProfile: Identifiable, Hashable, Sendable {
        public let id: Int
        public let name: String

        public init(id: Int, name: String) {
            self.id = id
            self.name = name
        }
    }

    /// A folder it keeps movies or shows in, with how much room is left there, in bytes, if it says.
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

    /// One of a Sonarr's language profiles, such as "English": Sonarr 3 and older choose a show's audio
    /// language by them.
    public struct LanguageProfile: Identifiable, Hashable, Sendable {
        public let id: Int
        public let name: String

        public init(id: Int, name: String) {
            self.id = id
            self.name = name
        }
    }
}

/// What someone chose as they requested a movie or a show: its version, a show's seasons, and for
/// someone Seerr lets choose, the server, quality profile and root folder, and for a show, the language
/// profile. Nil leaves one to Seerr, which uses its default: every season but the specials, the default
/// server for the version, and that server's default profile, folder and language profile, or what
/// Seerr's override rules pick instead.
public struct MovieRequestOptions: Hashable, Sendable {
    public var is4K: Bool
    /// A show's seasons, by number: 0 for its specials.
    public var seasons: [Int]?
    public var serverID: Int?
    public var profileID: Int?
    public var rootFolder: String?
    /// A show's, for a Sonarr 3 or older.
    public var languageProfileID: Int?

    public init(
        is4K: Bool = false,
        seasons: [Int]? = nil,
        serverID: Int? = nil,
        profileID: Int? = nil,
        rootFolder: String? = nil,
        languageProfileID: Int? = nil
    ) {
        self.is4K = is4K
        self.seasons = seasons
        self.serverID = serverID
        self.profileID = profileID
        self.rootFolder = rootFolder
        self.languageProfileID = languageProfileID
    }
}
