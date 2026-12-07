import PortfolioSharedSeerrClient

/// What the profile may choose as they request a movie or a show through Seerr, as Seerr's own request
/// window offers it: its 4K version, where they may ask for one and Seerr has a 4K Radarr or Sonarr
/// server to send it to, and the server, quality profile and root folder, and a show's language profile,
/// where Seerr takes those from them (`SeerrPermissions`); for a show, how Seerr takes its seasons
/// (`settings`).
public struct MovieRequestOffer: Hashable, Sendable {
    public let permissions: SeerrPermissions
    /// Seerr's Radarr servers, or its Sonarr ones for a show, with what each offers. None needs asking
    /// for someone who can choose nothing.
    public let servers: [ServarrServer]
    /// Whether it's for a show, whose 4K version takes its own permissions and goes to Sonarr.
    public let isForShows: Bool
    /// How Seerr takes a show's seasons: one by one or all together, and its specials or not.
    public let settings: SeerrRequestSettings

    public init(permissions: SeerrPermissions, servers: [ServarrServer], isForShows: Bool = false, settings: SeerrRequestSettings = SeerrRequestSettings()) {
        self.permissions = permissions
        self.servers = servers
        self.isForShows = isForShows
        self.settings = settings
    }

    /// Whether they may ask for its 4K version: they're allowed to, and Seerr has a default 4K server to
    /// send it to, as Seerr's own app offers it (`movie4kEnabled`, `series4kEnabled`). Without one, Seerr
    /// couldn't send it on.
    public var offers4K: Bool {
        (isForShows ? permissions.canRequest4KShows : permissions.canRequest4KMovies) && servers.contains { $0.is4K && $0.isDefault }
    }

    /// Whether they may choose where `is4K`'s version goes: Seerr takes a server, profile and folder from
    /// them, and there's something to choose: more than one server, or a server's profiles or folders.
    public func offersAdvanced(is4K: Bool) -> Bool {
        guard permissions.canChooseRequestOptions, let server = defaultServer(is4K: is4K) else { return false }
        return servers(is4K: is4K).count > 1 || !server.profiles.isEmpty || !server.rootFolders.isEmpty || !server.languageProfiles.isEmpty
    }

    /// Whether Request offers anything to choose, and so opens its panel, rather than asking at once.
    public var offersChoices: Bool {
        offers4K || offersAdvanced(is4K: false)
    }

    /// The servers for `is4K`'s version, in Seerr's order.
    public func servers(is4K: Bool) -> [ServarrServer] {
        servers.filter { $0.is4K == is4K }
    }

    /// The server Seerr sends `is4K`'s version to unless told another: its default, else the first, as
    /// Seerr's own app starts on.
    public func defaultServer(is4K: Bool) -> ServarrServer? {
        let servers = servers(is4K: is4K)
        return servers.first(where: \.isDefault) ?? servers.first
    }
}

#if DEBUG
extension MovieRequestOffer {
    /// An admin's, on a Seerr with two standard servers and a 4K one, for UI tests and previews, with no
    /// Seerr.
    static let sample = MovieRequestOffer(permissions: .admin, servers: [
        ServarrServer(
            id: 0,
            name: "Radarr",
            isDefault: true,
            defaultProfileID: 4,
            defaultRootFolder: "/movies",
            profiles: [.init(id: 1, name: "Any"), .init(id: 4, name: "HD-1080p"), .init(id: 5, name: "Ultra-HD")],
            rootFolders: [.init(path: "/movies", freeSpace: 2_400_000_000_000), .init(path: "/movies-kids", freeSpace: 800_000_000_000)]
        ),
        ServarrServer(
            id: 1,
            name: "Radarr Archive",
            defaultProfileID: 1,
            defaultRootFolder: "/archive",
            profiles: [.init(id: 1, name: "Any")],
            rootFolders: [.init(path: "/archive", freeSpace: 9_100_000_000_000)]
        ),
        ServarrServer(
            id: 2,
            name: "Radarr 4K",
            is4K: true,
            isDefault: true,
            defaultProfileID: 5,
            defaultRootFolder: "/movies-4k",
            profiles: [.init(id: 5, name: "Ultra-HD")],
            rootFolders: [.init(path: "/movies-4k", freeSpace: 5_200_000_000_000)]
        ),
    ])

    /// An admin's, on a Seerr with a standard Sonarr server, an anime-minded one and a 4K one, taking
    /// seasons one by one, specials included, for UI tests and previews, with no Seerr.
    static let sampleShows = MovieRequestOffer(permissions: .admin, servers: [
        ServarrServer(
            id: 0,
            name: "Sonarr",
            isDefault: true,
            defaultProfileID: 4,
            defaultRootFolder: "/tv",
            defaultLanguageProfileID: 1,
            profiles: [.init(id: 1, name: "Any"), .init(id: 4, name: "HD-1080p"), .init(id: 5, name: "Ultra-HD")],
            rootFolders: [.init(path: "/tv", freeSpace: 3_100_000_000_000), .init(path: "/tv-kids", freeSpace: 700_000_000_000)],
            languageProfiles: [.init(id: 1, name: "English"), .init(id: 2, name: "Original")]
        ),
        ServarrServer(
            id: 1,
            name: "Sonarr Anime",
            defaultProfileID: 1,
            defaultRootFolder: "/anime",
            profiles: [.init(id: 1, name: "Any")],
            rootFolders: [.init(path: "/anime", freeSpace: 1_900_000_000_000)]
        ),
        ServarrServer(
            id: 2,
            name: "Sonarr 4K",
            is4K: true,
            isDefault: true,
            defaultProfileID: 5,
            defaultRootFolder: "/tv-4k",
            profiles: [.init(id: 5, name: "Ultra-HD")],
            rootFolders: [.init(path: "/tv-4k", freeSpace: 6_000_000_000_000)]
        ),
    ], isForShows: true, settings: SeerrRequestSettings(partialRequests: true, specialEpisodes: true, shows4K: true))
}
#endif
