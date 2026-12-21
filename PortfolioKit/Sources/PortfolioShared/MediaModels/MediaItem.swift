import Foundation

/// A browsable or playable item: a movie, a series, an episode and so on.
public struct MediaItem: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case movie
        case series
        case season
        case episode
        case boxSet
        case musicVideo
        case folder
        /// Any other item type, kept as the server's raw value.
        case other(String)
    }

    public let id: String
    public let name: String
    /// Its title as it was first released, in the language it was made in, where its source gives one
    /// that differs from `name`: TMDb's Japanese title for a film it names in English, such as
    /// あそびあそばせ for "Asobi Asobase - workshop of fun -".
    public let originalTitle: String?
    public let kind: Kind
    public let overview: String?
    public let productionYear: Int?
    public let runtime: Duration?
    /// Content rating, such as `PG-13`.
    public let officialRating: String?
    /// Audience score on a 0–10 scale.
    public let communityRating: Double?
    /// How many people's ratings `communityRating` is the average of, where its source says: TMDb's count
    /// of votes, for a title from Seerr. Few, and the score says little, as a short film rated 10 by two
    /// people.
    public let communityRatingCount: Int?
    public let genres: [String]
    /// The item's own images by kind, each the server's reference to it. They're opaque to the UI: the
    /// server integration that produced the item resolves them into URLs (`MediaImageResolver`). A
    /// reference changes whenever its image does, so it doubles as a cache key. An episode shows its
    /// show's images where it has none of its own (`image(_:)`).
    public let images: [MediaImageKind: String]
    /// The shape of the item's primary image, width over height, if the server knows it: a movie
    /// poster is about 0.67, an episode's still about 1.78.
    public let primaryImageAspectRatio: Double?
    public let userData: UserData
    /// Where it sits in its show, if it's an episode.
    public let episode: EpisodeInfo?
    /// When it was added to its library, if known.
    public let dateAdded: Date?
    /// Critics' score out of 100, such as Rotten Tomatoes', if known.
    public let criticRating: Double?
    /// The day it came out, or an episode aired, if known: midnight UTC on that day.
    public let premiereDate: Date?
    /// Whether it's a show listed among the newest items for a season just added to it.
    public let hasNewSeason: Bool
    /// Its first version's file, where the list it came in says, as a show's list of episodes does.
    public let version: MediaVersion?
    /// The Movie Database's ID for it, if the server knows it: how a request service such as Seerr,
    /// which knows movies by it, finds it.
    public let tmdbID: Int?
    /// IMDb's ID for it, such as `tt1375666`, if the server knows it: with `tmdbID`, how the same title on
    /// two of a profile's servers is told apart from another (`TitleMerge`).
    public let imdbID: String?
    /// The server it's on (`MediaServer.ID`, the server's own identifier), as the server said, or nil for
    /// one beyond it, or one the server didn't say of. A profile can have accounts on several servers,
    /// so this is where its images, details and playback are asked.
    public let serverID: String?
    /// Whether it's on the server. One that isn't was suggested from beyond it by a request service such
    /// as Seerr, which can be asked to add it (`MediaRequest`): its `id` and `images` are the service's,
    /// so only the service's `MediaImageResolver` finds its images.
    public let isOnServer: Bool
    /// Where asking the request service to add it has got to, for one beyond the server, as the service
    /// said when it was listed: no one has asked, it's asked for, approved, and so on. Nil for an item on
    /// the server, or where the service didn't say.
    public let requestStatus: MediaRequest.Status?

    public init(
        id: String,
        name: String,
        originalTitle: String? = nil,
        kind: Kind,
        overview: String? = nil,
        productionYear: Int? = nil,
        runtime: Duration? = nil,
        officialRating: String? = nil,
        communityRating: Double? = nil,
        communityRatingCount: Int? = nil,
        genres: [String] = [],
        images: [MediaImageKind: String] = [:],
        primaryImageAspectRatio: Double? = nil,
        userData: UserData = UserData(),
        episode: EpisodeInfo? = nil,
        dateAdded: Date? = nil,
        criticRating: Double? = nil,
        premiereDate: Date? = nil,
        hasNewSeason: Bool = false,
        version: MediaVersion? = nil,
        tmdbID: Int? = nil,
        imdbID: String? = nil,
        serverID: String? = nil,
        isOnServer: Bool = true,
        requestStatus: MediaRequest.Status? = nil
    ) {
        self.id = id
        self.name = name
        self.originalTitle = originalTitle
        self.kind = kind
        self.overview = overview
        self.productionYear = productionYear
        self.runtime = runtime
        self.officialRating = officialRating
        self.communityRating = communityRating
        self.communityRatingCount = communityRatingCount
        self.genres = genres
        self.images = images
        self.primaryImageAspectRatio = primaryImageAspectRatio
        self.userData = userData
        self.episode = episode
        self.dateAdded = dateAdded
        self.criticRating = criticRating
        self.premiereDate = premiereDate
        self.hasNewSeason = hasNewSeason
        self.version = version
        self.tmdbID = tmdbID
        self.imdbID = imdbID
        self.serverID = serverID
        self.isOnServer = isOnServer
        self.requestStatus = requestStatus
    }
}

extension MediaItem {
    /// The item's `kind` image, and the item it belongs to: its own, or for an episode without one, its
    /// show's. An episode with backdrops of its own shows only those.
    public func image(_ kind: MediaImageKind) -> (ownerID: ID, tag: String)? {
        if let tag = images[kind] { return (id, tag) }
        guard let episode, let seriesID = episode.seriesID else { return nil }
        if case .backdrop = kind, images[.backdrop()] != nil { return nil }
        return episode.seriesImages[kind].map { (seriesID, $0) }
    }

    /// Whether the item shows a `kind` image, its own or its show's.
    public func hasImage(_ kind: MediaImageKind) -> Bool {
        image(kind) != nil
    }

    /// The item with `tag` as its `kind` image, such as a logo found apart from the rest of it.
    public func with(_ kind: MediaImageKind, image tag: String) -> MediaItem {
        var images = images
        images[kind] = tag
        return with(id: id, images: images)
    }

    /// The same item known by `id`, such as a request's card, which keeps its own identity as the
    /// request service describes what it asks for.
    public func identified(as id: ID) -> MediaItem {
        with(id: id, images: images)
    }

    private func with(id: ID, images: [MediaImageKind: String]) -> MediaItem {
        MediaItem(
            id: id,
            name: name,
            originalTitle: originalTitle,
            kind: self.kind,
            overview: overview,
            productionYear: productionYear,
            runtime: runtime,
            officialRating: officialRating,
            communityRating: communityRating,
            communityRatingCount: communityRatingCount,
            genres: genres,
            images: images,
            primaryImageAspectRatio: primaryImageAspectRatio,
            userData: userData,
            episode: episode,
            dateAdded: dateAdded,
            criticRating: criticRating,
            premiereDate: premiereDate,
            hasNewSeason: hasNewSeason,
            version: version,
            tmdbID: tmdbID,
            imdbID: imdbID,
            serverID: serverID,
            isOnServer: isOnServer,
            requestStatus: requestStatus
        )
    }
}

extension MediaItem {
    /// An item as told apart from every other a profile sees: Jellyfin makes an item's identifier from
    /// its file's path, so two servers with their media at the same paths, such as two installs of the
    /// same container, give different items the same `id`.
    public struct Key: Hashable, Sendable, Codable {
        public let serverID: String?
        public let id: MediaItem.ID

        public init(serverID: String?, id: MediaItem.ID) {
            self.serverID = serverID
            self.id = id
        }
    }

    public var key: Key { Key(serverID: serverID, id: id) }
}
