import Foundation
import PortfolioShared

// Conversions from Seerr's API to PortfolioShared's models. A movie Seerr suggests becomes a
// `MediaItem` like any other, marked as not on the server, so cards and their details show it as they
// show the server's.

extension MediaItem {
    /// The identifier a movie from Seerr has here: its TMDb ID, kept apart from any server's identifiers.
    static func seerrID(tmdbID: Int) -> String {
        "seerr-movie-\(tmdbID)"
    }

    /// A movie in one of Seerr's lists, as a poster shows it, with where asking for it has got to.
    init(_ movie: SeerrAPI.MovieResult) {
        self.init(movie, genreNames: [:])
    }

    /// A movie in one of Seerr's lists, as a poster shows it, with where asking for it has got to and its
    /// genres named from `genreNames`, TMDb's names by TMDb's IDs.
    init(_ movie: SeerrAPI.MovieResult, genreNames: [Int: String]) {
        self.init(
            id: Self.seerrID(tmdbID: movie.id),
            name: movie.title,
            originalTitle: original(movie.originalTitle, of: movie.title),
            kind: .movie,
            overview: nonEmpty(movie.overview),
            productionYear: year(of: movie.releaseDate),
            communityRating: rating(movie.voteAverage),
            communityRatingCount: movie.voteCount,
            genres: (movie.genreIds ?? []).compactMap { genreNames[$0] },
            images: tmdbImages(poster: movie.posterPath, backdrop: movie.backdropPath),
            primaryImageAspectRatio: tmdbPosterAspectRatio,
            premiereDate: day(of: movie.releaseDate),
            tmdbID: movie.id,
            isOnServer: false,
            requestStatus: MediaRequest.Status(movie.mediaInfo)
        )
    }

    /// A movie as its details describe it, as a full-screen card shows it, with where asking for it has
    /// got to.
    ///
    /// - Parameter region: the country whose content rating it shows, as an ISO 3166-1 code, falling
    ///   back on the US's.
    init(_ movie: SeerrAPI.MovieDetails, region: String?) {
        self.init(
            id: Self.seerrID(tmdbID: movie.id),
            name: movie.title,
            originalTitle: original(movie.originalTitle, of: movie.title),
            kind: .movie,
            overview: nonEmpty(movie.overview),
            productionYear: year(of: movie.releaseDate),
            runtime: movie.runtime.flatMap { $0 > 0 ? .seconds($0 * 60) : nil },
            officialRating: certification(of: movie, in: region),
            communityRating: rating(movie.voteAverage),
            genres: (movie.genres ?? []).compactMap(\.name),
            images: tmdbImages(poster: movie.posterPath, backdrop: movie.backdropPath),
            primaryImageAspectRatio: tmdbPosterAspectRatio,
            premiereDate: day(of: movie.releaseDate),
            tmdbID: movie.id,
            isOnServer: false,
            requestStatus: MediaRequest.Status(movie.mediaInfo)
        )
    }
}

extension MediaItemDetails {
    /// What a movie's details say beyond its card: its cast, then the crew a page names, its studios,
    /// release, countries, languages, budget and box office, and the collection it's part of, with
    /// critics' score from `ratings`.
    init(_ movie: SeerrAPI.MovieDetails, ratings: SeerrAPI.Ratings? = nil) {
        let cast = (movie.credits?.cast ?? []).prefix(castLimit).map { person in
            Credit(personID: "tmdb-person-\(person.id)", name: person.name, kind: .actor, role: nonEmpty(person.character), imageTag: person.profilePath)
        }
        let crew = (movie.credits?.crew ?? []).compactMap { person -> Credit? in
            guard let kind = person.job.flatMap(creditKind) else { return nil }
            return Credit(personID: "tmdb-person-\(person.id)", name: person.name, kind: kind, role: person.job, imageTag: person.profilePath)
        }
        self.init(
            credits: Array(cast) + crew,
            studios: (movie.productionCompanies ?? []).compactMap(\.name),
            releaseDate: day(of: movie.releaseDate),
            countries: (movie.productionCountries ?? []).compactMap(\.name),
            tagline: nonEmpty(movie.tagline),
            criticRating: ratings?.criticsScore,
            originalLanguage: nonEmpty(movie.originalLanguage),
            spokenLanguages: (movie.spokenLanguages ?? []).compactMap { nonEmpty($0.code) },
            budget: dollars(movie.budget),
            revenue: dollars(movie.revenue),
            homeReleaseDate: homeRelease(of: movie),
            collection: movie.collection.map(MediaItem.init),
            youTubeTrailerID: SeerrAPI.Video.youTubeTrailerID(in: movie.relatedVideos)
        )
    }
}

extension MediaRequest.Status {
    /// Where asking for a movie has got to, from what Seerr knows of it: its availability, else its
    /// latest request, since a request turned down leaves the movie as unknown to Seerr as one never
    /// asked for. A movie blocklisted in Seerr reads as not requested, and asking for it says why it
    /// can't be.
    ///
    /// Seerr keeps its 4K version apart (`status4k`, and requests marked `is4k`), which counts only while
    /// nothing's been asked for the standard one, or that was turned down: a movie asked for only in 4K
    /// is asked for, rather than one to ask for again.
    ///
    /// A list of movies carries Seerr's record of each without its requests (`Media.getRelatedMedia`),
    /// which the availability covers: Seerr marks a movie PENDING as it's requested, PROCESSING once
    /// that's approved, and UNKNOWN again once it's declined (`MediaRequestSubscriber`), so one turned
    /// down reads as not requested there, which can be asked for again just the same.
    ///
    /// An approved one downloading (`downloadStatus`, which lists and details both carry) is
    /// `.downloading`, with how much has arrived.
    init(_ media: SeerrAPI.MediaInfo?) {
        let standard = Self(media?.status, requests: media?.requests, is4K: false)
        let fourK = Self(media?.status4k, requests: media?.requests, is4K: true)
        let isAsked = { (status: Self) in status != .notRequested && status != .declined }
        self = !isAsked(standard) && isAsked(fourK) ? fourK : standard
        self = downloading(media)
    }

    /// Where asking for one version of a movie has got to: its availability (`status`, or `status4k` for
    /// the 4K one), else its latest request for that version.
    private init(_ status: Int?, requests: [SeerrAPI.Request]?, is4K: Bool) {
        switch status {
        case SeerrAPI.MediaInfo.available:
            self = .available
        case SeerrAPI.MediaInfo.partiallyAvailable:
            self = .partiallyAvailable
        case SeerrAPI.MediaInfo.processing:
            self = .approved
        case SeerrAPI.MediaInfo.pending:
            self = .requested
        case SeerrAPI.MediaInfo.deleted:
            // Removed from the server since, and can be asked for again.
            self = .notRequested
        default:
            let latest = (requests ?? []).filter { ($0.is4k == true) == is4K }.max { $0.id < $1.id }
            self = latest.map { Self(request: $0.status) } ?? .notRequested
        }
    }

    /// `.downloading`, with how much has arrived, if it's approved and something's downloading for it;
    /// else as it is.
    func downloading(_ media: SeerrAPI.MediaInfo?) -> Self {
        guard self == .approved, let progress = media?.downloadProgress else { return self }
        return .downloading(progress: progress)
    }

    /// A request's own status. One that failed to reach Radarr was still approved, for whoever runs
    /// Seerr to send again.
    init(request status: Int) {
        switch status {
        case SeerrAPI.Request.pending: self = .requested
        case SeerrAPI.Request.approved, SeerrAPI.Request.failed: self = .approved
        case SeerrAPI.Request.declined: self = .declined
        case SeerrAPI.Request.completed: self = .available
        default: self = .notRequested
        }
    }
}

extension MediaRequest {
    /// A request, with its media's availability in the version it asks for over its own status, and how
    /// much has arrived while it's downloading.
    init(_ request: SeerrAPI.Request) {
        let status: Status = switch request.is4k == true ? request.media?.status4k : request.media?.status {
        case SeerrAPI.MediaInfo.available: .available
        case SeerrAPI.MediaInfo.partiallyAvailable: .partiallyAvailable
        default: Status(request: request.status).downloading(request.media)
        }
        self.init(id: String(request.id), status: status)
    }
}

/// How many of a movie's or a show's cast its details keep, in billing order: more than a page shows.
let castLimit = 20

/// TMDb's posters are 2:3.
let tmdbPosterAspectRatio = 2.0 / 3

/// The crew a page names, by TMDb's jobs: also how a person's movies are found by what they did on them.
func creditKind(_ job: String) -> Credit.Kind? {
    switch job {
    case "Director": .director
    case "Screenplay", "Writer": .writer
    case "Producer": .producer
    case "Original Music Composer": .composer
    default: nil
    }
}

/// A movie's images by kind, as TMDb paths, for `SeerrImageResolver` to find.
func tmdbImages(poster: String?, backdrop: String?) -> [MediaImageKind: String] {
    var images: [MediaImageKind: String] = [:]
    images[.primary] = nonEmpty(poster)
    images[.backdrop()] = nonEmpty(backdrop)
    return images
}

/// An amount in dollars, as TMDb gives a budget or box office: 0 where it doesn't know.
private func dollars(_ amount: Double?) -> Int? {
    amount.flatMap { $0 > 0 ? Int($0.rounded()) : nil }
}

/// TMDb's vote average, out of 10: none until someone votes.
func rating(_ average: Double?) -> Double? {
    average.flatMap { $0 > 0 ? $0 : nil }
}

/// The content rating it was given in `region`, else in the US: the first given there.
private func certification(of movie: SeerrAPI.MovieDetails, in region: String?) -> String? {
    let regions = movie.releases?.results ?? []
    for country in [region, "US"].compactMap({ $0?.uppercased() }) {
        let given = regions.first { $0.country.uppercased() == country }?.releaseDates?
            .lazy.compactMap { nonEmpty($0.certification) }.first
        if let given { return given }
    }
    return nil
}

/// When a movie first came out on digital or disc, in any country: the earliest of TMDb's Digital and
/// Physical releases (`release_dates`' types 4 and 5).
func homeRelease(of movie: SeerrAPI.MovieDetails) -> Date? {
    (movie.releases?.results ?? [])
        .flatMap { $0.releaseDates ?? [] }
        .filter { $0.type == SeerrAPI.Releases.Release.digital || $0.type == SeerrAPI.Releases.Release.physical }
        .compactMap { moment(of: $0.releaseDate) }
        .min()
}

/// A TMDb release's moment, "2020-07-15T00:00:00.000Z", or its day where it gives only that.
private func moment(of date: String?) -> Date? {
    guard let date else { return nil }
    if let moment = try? Date(date, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return moment }
    if let moment = try? Date(date, strategy: Date.ISO8601FormatStyle()) { return moment }
    return day(of: String(date.prefix(10)))
}

/// The year of a TMDb date, "2008-07-16".
func year(of date: String?) -> Int? {
    date.flatMap { Int($0.prefix(4)) }
}

/// A TMDb date, "2008-07-16", as midnight UTC on that day, as the server's dates are.
func day(of date: String?) -> Date? {
    let parts = (date ?? "").split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
}

func nonEmpty(_ text: String?) -> String? {
    guard let text, !text.isEmpty else { return nil }
    return text
}

/// A title as it was first released (`original`), where TMDb gives one that differs from the title it
/// lists it by (`title`), as `MediaItem.originalTitle` holds it.
func original(_ original: String?, of title: String) -> String? {
    nonEmpty(original).flatMap { $0 == title ? nil : $0 }
}
