import Foundation
import PortfolioShared

// Conversions from Seerr's shows to PortfolioShared's models. A show beyond the server becomes a
// `MediaItem` of kind `.series` like any other, marked as not on the server, so cards and their details
// show it as they show the server's.

extension MediaItem {
    /// The identifier a show from Seerr has here: its TMDb ID, kept apart from any server's identifiers
    /// and from movies', which TMDb numbers separately.
    static func seerrShowID(tmdbID: Int) -> String {
        "seerr-tv-\(tmdbID)"
    }

    /// A show in one of Seerr's lists, as a poster shows it, with where asking for it has got to.
    init(_ show: SeerrAPI.ShowResult) {
        self.init(show, genreNames: [:])
    }

    /// A show in one of Seerr's lists, as `init(_:)` has it, with its genres named from `genreNames`,
    /// TMDb's names for TV genres by TMDb's IDs.
    init(_ show: SeerrAPI.ShowResult, genreNames: [Int: String]) {
        self.init(
            id: Self.seerrShowID(tmdbID: show.id),
            name: show.name,
            originalTitle: original(show.originalName, of: show.name),
            kind: .series,
            overview: nonEmpty(show.overview),
            productionYear: year(of: show.firstAirDate),
            communityRating: rating(show.voteAverage),
            communityRatingCount: show.voteCount,
            genres: (show.genreIds ?? []).compactMap { genreNames[$0] },
            images: tmdbImages(poster: show.posterPath, backdrop: show.backdropPath),
            primaryImageAspectRatio: tmdbPosterAspectRatio,
            premiereDate: day(of: show.firstAirDate),
            tmdbID: show.id,
            isOnServer: false,
            requestStatus: MediaRequest.Status(show.mediaInfo)
        )
    }

    /// A show as its details describe it, as a full-screen card shows it, with where asking for it has
    /// got to as a whole: some of it there (`.partiallyAvailable`) while the rest can be asked for.
    ///
    /// - Parameter region: the country whose content rating it shows, as an ISO 3166-1 code, falling
    ///   back on the US's.
    init(_ show: SeerrAPI.ShowDetails, region: String?) {
        self.init(
            id: Self.seerrShowID(tmdbID: show.id),
            name: show.name,
            originalTitle: original(show.originalName, of: show.name),
            kind: .series,
            overview: nonEmpty(show.overview),
            productionYear: year(of: show.firstAirDate),
            runtime: (show.episodeRunTime ?? []).first { $0 > 0 }.map { .seconds($0 * 60) },
            officialRating: certification(of: show, in: region),
            communityRating: rating(show.voteAverage),
            genres: (show.genres ?? []).compactMap(\.name),
            images: tmdbImages(poster: show.posterPath, backdrop: show.backdropPath),
            primaryImageAspectRatio: tmdbPosterAspectRatio,
            premiereDate: day(of: show.firstAirDate),
            tmdbID: show.id,
            isOnServer: false,
            requestStatus: MediaRequest.Status(show.mediaInfo)
        )
    }
}

extension MediaItemDetails {
    /// What a show's details say beyond its card: who created it, its cast, then the crew a page names
    /// but its episodes' directors, who aren't the show's, its studios, networks, first air date,
    /// countries, languages, where it is in its run and its seasons, with critics' score from `ratings`.
    init(_ show: SeerrAPI.ShowDetails, ratings: SeerrAPI.Ratings? = nil) {
        let creators = (show.createdBy ?? []).map { person in
            Credit(personID: "tmdb-person-\(person.id)", name: person.name, kind: .creator, role: "Creator", imageTag: person.profilePath)
        }
        let cast = (show.credits?.cast ?? []).prefix(castLimit).map { person in
            Credit(personID: "tmdb-person-\(person.id)", name: person.name, kind: .actor, role: nonEmpty(person.character), imageTag: person.profilePath)
        }
        let crew = (show.credits?.crew ?? []).compactMap { person -> Credit? in
            guard let kind = person.job.flatMap(creditKind), kind != .director else { return nil }
            return Credit(personID: "tmdb-person-\(person.id)", name: person.name, kind: kind, role: person.job, imageTag: person.profilePath)
        }
        self.init(
            credits: creators + Array(cast) + crew,
            studios: (show.productionCompanies ?? []).compactMap(\.name),
            releaseDate: day(of: show.firstAirDate),
            countries: (show.productionCountries ?? []).compactMap(\.name),
            tagline: nonEmpty(show.tagline),
            criticRating: ratings?.criticsScore,
            originalLanguage: nonEmpty(show.originalLanguage),
            spokenLanguages: (show.spokenLanguages ?? []).compactMap { nonEmpty($0.code) },
            seasons: (show.seasons ?? [])
                .map { ShowSeason(number: $0.seasonNumber, name: nonEmpty($0.name), episodeCount: $0.episodeCount ?? 0, airDate: day(of: $0.airDate)) }
                .sorted { $0.number < $1.number },
            networks: (show.networks ?? []).compactMap { nonEmpty($0.name) },
            showStatus: show.status.flatMap(ShowStatus.init(tmdb:)),
            youTubeTrailerID: SeerrAPI.Video.youTubeTrailerID(in: show.relatedVideos)
        )
    }
}

extension ShowStatus {
    /// TMDb's word for where a show is in its run.
    init?(tmdb status: String) {
        switch status {
        case "Returning Series": self = .returning
        case "Ended": self = .ended
        case "Canceled", "Cancelled": self = .canceled
        case "In Production": self = .inProduction
        case "Planned": self = .planned
        case "Pilot": self = .pilot
        default: return nil
        }
    }
}

extension MediaRequest.SeasonStatuses {
    /// Where asking for each of a show's seasons has got to, from what Seerr knows of it, in each version,
    /// as the server decides what's left to ask for (`MediaRequest.request`): Seerr's record of each
    /// season (`seasons`, whose status it keeps from the season's request, PENDING then PROCESSING, until
    /// the season's there), else the season in a request for that version that hasn't been declined or
    /// completed. A season downloading has how much has arrived.
    init(_ media: SeerrAPI.MediaInfo?) {
        self.init(standard: Self.statuses(media, is4K: false), fourK: Self.statuses(media, is4K: true))
    }

    private static func statuses(_ media: SeerrAPI.MediaInfo?, is4K: Bool) -> [Int: MediaRequest.Status] {
        var statuses: [Int: MediaRequest.Status] = [:]
        let active = (media?.requests ?? []).filter {
            ($0.is4k == true) == is4K && $0.status != SeerrAPI.Request.declined && $0.status != SeerrAPI.Request.completed
        }
        for request in active.sorted(by: { $0.id < $1.id }) {
            for season in request.seasons ?? [] {
                statuses[season.seasonNumber] = MediaRequest.Status(request: season.status ?? request.status)
            }
        }
        for season in media?.seasons ?? [] {
            let status: MediaRequest.Status? = switch is4K ? season.status4k : season.status {
            case SeerrAPI.MediaInfo.pending: .requested
            case SeerrAPI.MediaInfo.processing: .approved
            case SeerrAPI.MediaInfo.partiallyAvailable: .partiallyAvailable
            case SeerrAPI.MediaInfo.available: .available
            default: nil
            }
            if let status { statuses[season.seasonNumber] = status }
        }
        for (season, status) in statuses where status == .approved {
            if let progress = media?.downloadProgress(season: season, is4K: is4K) { statuses[season] = .downloading(progress: progress) }
        }
        return statuses
    }
}

/// The content rating a show was given in `region`, else in the US.
private func certification(of show: SeerrAPI.ShowDetails, in region: String?) -> String? {
    let ratings = show.contentRatings?.results ?? []
    for country in [region, "US"].compactMap({ $0?.uppercased() }) {
        if let given = ratings.first(where: { $0.country.uppercased() == country }).flatMap({ nonEmpty($0.rating) }) { return given }
    }
    return nil
}
