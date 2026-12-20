import Foundation
import PortfolioShared

// Shows beyond the server, and asking for their seasons. Checked against Seerr's spec (`seerr-api.yml`)
// and server (`server/routes/tv.ts`, `server/models/Tv.ts`, `server/models/Search.ts`,
// `server/entity/MediaRequest.ts`, `server/routes/request.ts`, `server/lib/settings/index.ts`) at v3.5.2,
// and against its own request window for shows (`src/components/RequestModal/TvRequestModal.tsx`).

extension SeerrClient {
    /// Shows Seerr suggests for someone who watched the show `tmdbID`, from TMDb: its recommendations
    /// (`/tv/{id}/recommendations`), then its similar shows (`/tv/{id}/similar`), each once, as cards show
    /// them, marked as not on the server, with where asking for each has got to. Seerr leaves out those it
    /// has all of on its own media server, and those it has blocklisted. If one of the two lists fails,
    /// the other's are suggested.
    ///
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`, if both fail;
    ///   `CancellationError` if the task is cancelled.
    public func suggestedShows(like tmdbID: Int, session: SeerrSession) async throws -> [MediaItem] {
        async let recommended = showsResult("tv/\(tmdbID)/recommendations", session: session)
        async let similar = showsResult("tv/\(tmdbID)/similar", session: session)
        let lists = await [recommended, similar]
        if case .failure(let error) = lists[0], case .failure = lists[1] {
            throw error
        }
        var listed: Set<Int> = []
        return lists.flatMap { (try? $0.get()) ?? [] }
            .filter { show in show.isOffered && listed.insert(show.id).inserted }
            .map(MediaItem.init)
    }

    /// The first page of one of Seerr's lists of shows, or why it couldn't be had.
    private func showsResult(_ path: String, session: SeerrSession) async -> Result<[SeerrAPI.ShowResult], any Error> {
        do {
            let request = request(path, on: session.server.url, query: [URLQueryItem(name: "page", value: "1")])
            return .success(try await value(SeerrAPI.ShowPage.self, of: request, session: session).results)
        } catch {
            return .failure(error)
        }
    }

    /// The show `tmdbID` as Seerr describes it, for whoever's signed in: as a full-screen card shows it,
    /// with where asking for it has got to (`MediaItem.requestStatus`), what its page shows beyond that,
    /// its seasons among it (`/tv/{id}`), with Rotten Tomatoes' critics' score where Seerr finds one
    /// (`/tv/{id}/ratings`, asked alongside), and where asking for each season has got to, in each
    /// version.
    ///
    /// - Parameter region: the country whose content rating it shows, as an ISO 3166-1 code, falling
    ///   back on the US's.
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`; `CancellationError` if the
    ///   task is cancelled.
    public func show(
        _ tmdbID: Int,
        region: String? = Locale.current.region?.identifier,
        session: SeerrSession
    ) async throws -> SeerrShow {
        async let ratings = try? await value(SeerrAPI.Ratings.self, of: request("tv/\(tmdbID)/ratings", on: session.server.url), session: session)
        let show = try await value(SeerrAPI.ShowDetails.self, of: request("tv/\(tmdbID)", on: session.server.url), session: session)
        return SeerrShow(
            item: MediaItem(show, region: region),
            details: MediaItemDetails(show, ratings: await ratings),
            seasons: MediaRequest.SeasonStatuses(show.mediaInfo),
            isAnime: show.isAnime
        )
    }

    /// Where asking for the show `tmdbID` has got to, for whoever's signed in, as its details say
    /// (`/tv/{id}`), as a whole and season by season, with how much has arrived while it downloads: for
    /// following a request along.
    ///
    /// - Throws: as `show(_:region:session:)`.
    public func requestStatus(ofShow tmdbID: Int, session: SeerrSession) async throws -> (status: MediaRequest.Status, seasons: MediaRequest.SeasonStatuses) {
        // Only what Seerr knows of it, as for a movie.
        let show = try await value(SeerrAPI.MovieRecord.self, of: request("tv/\(tmdbID)", on: session.server.url), session: session)
        return (MediaRequest.Status(show.mediaInfo), MediaRequest.SeasonStatuses(show.mediaInfo))
    }

    /// Asks Seerr to add the seasons of the show `tmdbID` that were chosen (`options.seasons`), or every
    /// season but its specials without, to its media server, as whoever's signed in, with the rest of what
    /// they chose (`options`), as for a movie, and the language profile. Seerr leaves out seasons already
    /// asked for or there in that version, and approves it at once for someone allowed to approve their
    /// own requests.
    ///
    /// - Returns: the request, at its own status, with the seasons Seerr took: not the show's as a whole,
    ///   which stays partly there while more of its seasons are asked for.
    /// - Throws: `SeerrError.alreadyRequested` if every season asked for is asked for or there already
    ///   (Seerr answers 202 then, with nothing made); `.notAllowed` with Seerr's reason, such as an account
    ///   that can't request shows, or their 4K versions, has used up its requests for now, or a show
    ///   that's blocklisted; `.signedOut`, `.unreachable` or `.serverError`; `CancellationError` if the
    ///   task is cancelled.
    public func requestShow(_ tmdbID: Int, options: MovieRequestOptions? = nil, session: SeerrSession) async throws -> MediaRequest {
        let body = try JSONSerialization.data(withJSONObject: Self.showRequestBody(tmdbID, options: options))
        let (data, response) = try await send(post("request", on: session.server.url, body: body), on: session.server.url, session: session)
        // `NoSeasonsAvailableError`: nothing left to ask for, so nothing was made.
        if response.statusCode == 202 { throw SeerrError.alreadyRequested }
        guard (200..<300).contains(response.statusCode) else { throw Self.failure(status: response.statusCode, data: data) }
        guard let request = try? JSONDecoder().decode(SeerrAPI.Request.self, from: data) else {
            throw SeerrError.serverError(statusCode: response.statusCode)
        }
        return MediaRequest(listed: request, item: nil)
    }

    /// TMDb's TV genres, as Seerr lists them (`GET /genres/tv`), which name a show's: apart from movies',
    /// some of them the same.
    ///
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`; `CancellationError` if the
    ///   task is cancelled.
    public func showGenres(session: SeerrSession) async throws -> [Genre] {
        let genres = try await value([SeerrAPI.Genre].self, of: request("genres/tv", on: session.server.url), session: session)
        return genres.compactMap { genre in
            guard let name = genre.name, !name.isEmpty else { return nil }
            return Genre(id: String(genre.id), name: name)
        }
    }

    /// How Seerr is set up to take requests (`GET /settings/public`, which needs no sign-in).
    ///
    /// - Throws: `SeerrError.unreachable` or `.serverError`; `CancellationError` if the task is cancelled.
    public func requestSettings(session: SeerrSession) async throws -> SeerrRequestSettings {
        let settings = try await value(SeerrAPI.PublicSettings.self, of: request("settings/public", on: session.server.url), session: session)
        return SeerrRequestSettings(
            partialRequests: settings.partialRequestsEnabled ?? true,
            specialEpisodes: settings.enableSpecialEpisodes ?? false,
            movies4K: settings.movie4kEnabled ?? false,
            shows4K: settings.series4kEnabled ?? false
        )
    }
}

/// A show beyond the server as Seerr describes it (`SeerrClient.show(_:region:session:)`).
public struct SeerrShow: Sendable {
    /// As a full-screen card shows it, with where asking for it has got to as a whole.
    public let item: MediaItem
    /// What its page shows beyond that, its seasons among it.
    public let details: MediaItemDetails
    /// Where asking for each of its seasons has got to, in each version.
    public let seasons: MediaRequest.SeasonStatuses
    /// Whether TMDb marks it anime, for which Sonarr has defaults of its own.
    public let isAnime: Bool

    public init(item: MediaItem, details: MediaItemDetails, seasons: MediaRequest.SeasonStatuses, isAnime: Bool = false) {
        self.item = item
        self.details = details
        self.seasons = seasons
        self.isAnime = isAnime
    }
}

/// How Seerr is set up to take requests, as anyone may read it (`GET /settings/public`).
public struct SeerrRequestSettings: Hashable, Sendable {
    /// Whether a show's seasons can be asked for one by one (Settings › General's Allow Partial Series
    /// Requests, on unless turned off): off, a request asks for every season not asked for yet.
    public let partialRequests: Bool
    /// Whether specials can be asked for (Allow Special Episodes, off unless turned on): off, Seerr
    /// leaves out season 0 from every request.
    public let specialEpisodes: Bool
    /// Whether there's a default 4K Radarr or Sonarr server to send a 4K request to.
    public let movies4K: Bool
    public let shows4K: Bool

    public init(partialRequests: Bool = true, specialEpisodes: Bool = false, movies4K: Bool = false, shows4K: Bool = false) {
        self.partialRequests = partialRequests
        self.specialEpisodes = specialEpisodes
        self.movies4K = movies4K
        self.shows4K = shows4K
    }
}

extension SeerrAPI {
    /// A page of one of Seerr's lists of shows: `GET /tv/{tvId}/recommendations` or `/similar`, or
    /// `/discover/trending` with `mediaType=tv`, which also say which page it is and how many results
    /// there are.
    struct ShowPage: Decodable {
        let totalPages: Int?
        /// Its shows. A result that isn't one is left out: an older Seerr's trending, which takes no
        /// `mediaType` before 3.2, lists movies and people (`MovieResult`, `PersonResult`) among them.
        let results: [ShowResult]

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            totalPages = try? container.decodeIfPresent(Int.self, forKey: .totalPages)
            results = try container.decode([Listed].self, forKey: .results).compactMap(\.show)
        }

        private enum CodingKeys: String, CodingKey {
            case totalPages, results
        }

        /// One of a list's results, if it's a show that reads as one: Seerr marks each show "tv"
        /// (`mapTvResult`), whatever TMDb says.
        private struct Listed: Decodable {
            let show: ShowResult?

            init(from decoder: any Decoder) throws {
                let mediaType = try? decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(String.self, forKey: .mediaType)
                show = mediaType == nil || mediaType == "tv" ? try? ShowResult(from: decoder) : nil
            }

            private enum CodingKeys: String, CodingKey {
                case mediaType
            }
        }
    }

    /// `TvResult`: a show as TMDb lists it, with what Seerr knows of it (`mediaInfo`) if anything.
    struct ShowResult: Decodable {
        let id: Int
        let name: String
        /// As it was first aired, in its own language.
        let originalName: String?
        let overview: String?
        let posterPath: String?
        let backdropPath: String?
        /// "2008-01-20", or empty.
        let firstAirDate: String?
        /// Out of 10.
        let voteAverage: Double?
        /// How many people rated it on TMDb.
        let voteCount: Int?
        /// TMDb's IDs of its genres, which `GET /genres/tv` names.
        let genreIds: [Int]?
        let mediaInfo: MediaInfo?

        /// Whether it's one to offer someone to ask for: Seerr hasn't seen all of it on its own media
        /// server, and hasn't blocklisted it, and it has a poster (the owner's call: a title without one is
        /// seldom more than an odd release, and its card would show only a placeholder). One with some
        /// seasons there is, for the rest.
        var isOffered: Bool {
            ![MediaInfo.available, MediaInfo.blocklisted].contains(mediaInfo?.status) && nonEmpty(posterPath) != nil
        }
    }

    /// `TvDetails`, of `GET /tv/{tvId}`, as far as a card and a page show a show.
    struct ShowDetails: Decodable {
        let id: Int
        let name: String
        /// As it was first aired, in its own language.
        let originalName: String?
        let overview: String?
        let posterPath: String?
        let backdropPath: String?
        /// "2008-01-20", or empty.
        let firstAirDate: String?
        let voteAverage: Double?
        let genres: [Named]?
        let contentRatings: ContentRatings?
        /// In minutes, as TMDb gives episodes' usual lengths; often empty.
        let episodeRunTime: [Int]?
        let networks: [Named]?
        /// TMDb's: "Returning Series", "Ended", "Canceled", "In Production", "Planned" or "Pilot".
        let status: String?
        let tagline: String?
        let seasons: [Season]?
        let createdBy: [Creator]?
        /// Its cast from TMDb's aggregate credits, everyone who's been in it, each by the part they've
        /// played most; its crew from the latest season's.
        let credits: Credits?
        let keywords: [Keyword]?
        let productionCompanies: [Named]?
        let productionCountries: [Country]?
        let originalLanguage: String?
        let spokenLanguages: [SpokenLanguage]?
        let relatedVideos: [Video]?
        let mediaInfo: MediaInfo?

        /// TMDb's content ratings, by country.
        struct ContentRatings: Decodable {
            let results: [Rating]?
        }

        struct Rating: Decodable {
            let country: String
            let rating: String?

            enum CodingKeys: String, CodingKey {
                case country = "iso_3166_1"
                case rating
            }
        }

        /// One of its seasons, as TMDb lists them: season 0 is its specials.
        struct Season: Decodable {
            let seasonNumber: Int
            let name: String?
            let episodeCount: Int?
            /// "2008-01-20", or null.
            let airDate: String?
        }

        struct Creator: Decodable {
            let id: Int
            let name: String
            let profilePath: String?
        }

        struct Keyword: Decodable {
            let id: Int
        }

        /// Whether TMDb marks it anime, by its keyword for that, as Seerr reads it (`ANIME_KEYWORD_ID`).
        var isAnime: Bool {
            (keywords ?? []).contains { $0.id == Self.animeKeyword }
        }

        static let animeKeyword = 210_024
    }

    /// `GET /settings/public`, as far as requests go, and where Seerr says it's reached
    /// (`applicationUrl`, its settings' Application URL, empty unless set; `server/lib/settings/index.ts`
    /// at v3.5.2).
    struct PublicSettings: Decodable {
        let applicationUrl: String?
        let partialRequestsEnabled: Bool?
        let enableSpecialEpisodes: Bool?
        let movie4kEnabled: Bool?
        let series4kEnabled: Bool?
    }
}
