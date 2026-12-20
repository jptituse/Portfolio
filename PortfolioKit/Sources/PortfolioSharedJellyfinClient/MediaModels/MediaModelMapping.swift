import Foundation
import JellyfinAPI
import PortfolioShared

// Conversions from jellyfin-sdk-swift DTOs to PortfolioShared media models. Internal on purpose: no
// SDK type crosses this module's public API.

extension Duration {
    /// Jellyfin measures time in ticks of 100 nanoseconds.
    init(ticks: Int) {
        self = .nanoseconds(Int64(ticks) * 100)
    }

    /// The duration in ticks of 100 nanoseconds, rounded down.
    var ticks: Int {
        Int(components.seconds) * 10_000_000 + Int(components.attoseconds / 100_000_000_000)
    }
}

/// An item's own images by kind. Jellyfin lists their tags by image type, and its backdrops' tags
/// apart, in order.
func mediaImages(tags: [String: String]?, backdrops: [String]?) -> [MediaImageKind: String] {
    var images: [MediaImageKind: String] = [:]
    for (kind, type) in [(MediaImageKind.primary, ImageType.primary), (.thumb, .thumb), (.logo, .logo)] {
        images[kind] = tags?[type.rawValue]
    }
    for (index, tag) in (backdrops ?? []).enumerated() {
        images[.backdrop(index: index)] = tag
    }
    return images
}

/// The show's images that Jellyfin says an episode shows: its thumbnail, backdrops and logo. Jellyfin
/// can point an episode at its season's instead, when the season has its own; those are left out.
func seriesImages(of dto: BaseItemDto) -> [MediaImageKind: String] {
    guard let series = dto.seriesID else { return [:] }
    var images: [MediaImageKind: String] = [:]
    if dto.parentThumbItemID == series {
        images[.thumb] = dto.parentThumbImageTag
    }
    if dto.parentLogoItemID == series {
        images[.logo] = dto.parentLogoImageTag
    }
    if dto.parentBackdropItemID == series {
        for (index, tag) in (dto.parentBackdropImageTags ?? []).enumerated() {
            images[.backdrop(index: index)] = tag
        }
    }
    return images
}

extension UserData {
    init(_ dto: UserItemDataDto?) {
        self.init(
            isPlayed: dto?.isPlayed ?? false,
            isFavorite: dto?.isFavorite ?? false,
            playbackPosition: dto?.playbackPositionTicks.map(Duration.init(ticks:)) ?? .zero,
            playCount: dto?.playCount ?? 0,
            lastPlayed: dto?.lastPlayedDate
        )
    }
}

extension MediaItem.Kind {
    init(_ kind: BaseItemKind?) {
        switch kind {
        case .movie: self = .movie
        case .series: self = .series
        case .season: self = .season
        case .episode: self = .episode
        case .boxSet: self = .boxSet
        case .musicVideo: self = .musicVideo
        case .folder, .collectionFolder: self = .folder
        case let other?: self = .other(other.rawValue)
        case nil: self = .other("Unknown")
        }
    }
}

extension MediaItem {
    init?(_ dto: BaseItemDto) {
        self.init(dto, hasNewSeason: false)
    }

    /// - Parameter hasNewSeason: whether it's a show listed among the newest items for a season just
    ///   added to it.
    init?(_ dto: BaseItemDto, hasNewSeason: Bool) {
        guard let id = dto.id else { return nil }
        self.init(
            id: id,
            name: dto.name ?? "",
            kind: Kind(dto.type),
            overview: dto.overview,
            productionYear: dto.productionYear,
            runtime: dto.runTimeTicks.map(Duration.init(ticks:)),
            officialRating: dto.officialRating,
            communityRating: dto.communityRating.map(Double.init),
            genres: dto.genres ?? [],
            images: mediaImages(tags: dto.imageTags, backdrops: dto.backdropImageTags),
            primaryImageAspectRatio: dto.primaryImageAspectRatio,
            userData: UserData(dto.userData),
            episode: dto.type == .episode
                ? EpisodeInfo(
                    seriesName: dto.seriesName,
                    seriesID: dto.seriesID,
                    seasonNumber: dto.parentIndexNumber,
                    episodeNumber: dto.indexNumber,
                    seasonName: dto.seasonName,
                    seriesImages: seriesImages(of: dto)
                )
                : nil,
            dateAdded: dto.dateCreated,
            criticRating: dto.criticRating.map(Double.init),
            premiereDate: dto.premiereDate,
            hasNewSeason: hasNewSeason,
            version: dto.mediaSources?.first.map(MediaVersion.init),
            tmdbID: tmdbProviderID(in: dto.providerIDs),
            imdbID: imdbProviderID(in: dto.providerIDs),
            serverID: dto.serverID
        )
    }
}

/// The Movie Database's ID among an item's provider IDs, which Jellyfin keys by its metadata provider's
/// name, `Tmdb`.
func tmdbProviderID(in providerIDs: [String: String]?) -> Int? {
    providerIDs?.first { $0.key.caseInsensitiveCompare("Tmdb") == .orderedSame }.flatMap { Int($0.value) }
}

/// IMDb's ID among an item's provider IDs, which Jellyfin keys `Imdb`, or nil if it has none that looks
/// like one (`tt` and digits).
func imdbProviderID(in providerIDs: [String: String]?) -> String? {
    guard let value = providerIDs?.first(where: { $0.key.caseInsensitiveCompare("Imdb") == .orderedSame })?.value
        .trimmingCharacters(in: .whitespaces).lowercased(),
        value.hasPrefix("tt"), value.count > 2, value.dropFirst(2).allSatisfy(\.isNumber) else { return nil }
    return value
}

extension Library.Kind {
    init(_ collectionType: CollectionType?) {
        switch collectionType {
        case .movies: self = .movies
        case .tvshows: self = .tvShows
        case .music: self = .music
        case .musicvideos: self = .musicVideos
        case .homevideos: self = .homeVideos
        case .boxsets: self = .collections
        case .playlists: self = .playlists
        case .livetv: self = .liveTV
        case nil: self = .mixed
        case let other?: self = .other(other.rawValue)
        }
    }
}

extension Library {
    init?(_ dto: BaseItemDto) {
        guard let id = dto.id, let name = dto.name else { return nil }
        self.init(
            id: id,
            name: name,
            kind: Kind(dto.collectionType),
            images: mediaImages(tags: dto.imageTags, backdrops: dto.backdropImageTags),
            serverID: dto.serverID
        )
    }
}
