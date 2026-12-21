import Foundation

/// What the client reads of Seerr's API (`/api/v1`), as its OpenAPI spec (`seerr-api.yml` in the
/// seerr-team/seerr repository) and its server describe it. Internal on purpose: no Seerr type crosses
/// this module's public API. Everything but an identifier is optional, as Seerr leaves out what it
/// doesn't know, and TMDb's paths and dates can be null.
enum SeerrAPI {
    /// `GET /status`, which needs no sign-in.
    struct Status: Decodable {
        let version: String
    }

    /// `User`. Seerr names someone `displayName`, worked out as it loads them, which a user it has just
    /// made doesn't have yet: their Seerr username, else their Jellyfin or Plex one.
    struct User: Decodable {
        let id: Int
        let displayName: String?
        let username: String?
        let jellyfinUsername: String?
        /// The Jellyfin account they are on Seerr's Jellyfin server, which a sign-in with Jellyfin
        /// answers with (`User.filter()` keeps it, though the spec leaves it out). Seerr's own accounts
        /// signing in by email answer without it: `/auth/local` reads only their identifier and email.
        let jellyfinUserId: String?
        let plexUsername: String?
        /// What they may do, as bits of Seerr's `Permission` (`server/lib/permissions.ts`).
        let permissions: Int?

        var name: String? {
            [displayName, username, jellyfinUsername, plexUsername].lazy.compactMap { $0 }.first { !$0.isEmpty }
        }
    }

    /// `POST /auth/jellyfin/quickconnect/initiate`: the code to authorize on Jellyfin, and the secret to
    /// sign in with once it is.
    struct QuickConnect: Decodable {
        let code: String
        let secret: String
    }

    /// A page of `GET /movie/{movieId}/recommendations` or `/similar`.
    struct MovieResults: Decodable {
        let results: [MovieResult]
    }

    /// `MovieResult`: a movie as TMDb lists it, with what Seerr knows of it (`mediaInfo`) if anything.
    struct MovieResult: Decodable {
        let id: Int
        let title: String
        /// As it was first released, in its own language.
        let originalTitle: String?
        let overview: String?
        let posterPath: String?
        let backdropPath: String?
        /// "2008-07-16", or empty.
        let releaseDate: String?
        /// Out of 10.
        let voteAverage: Double?
        /// How many people rated it on TMDb.
        let voteCount: Int?
        /// TMDb's IDs of its genres, which `GET /genres/movie` names.
        let genreIds: [Int]?
        let adult: Bool?
        let mediaInfo: MediaInfo?
    }

    /// `MovieDetails`, of `GET /movie/{movieId}`.
    struct MovieDetails: Decodable {
        let id: Int
        let title: String
        /// As it was first released, in its own language.
        let originalTitle: String?
        let overview: String?
        let posterPath: String?
        let backdropPath: String?
        let releaseDate: String?
        /// In minutes.
        let runtime: Int?
        let voteAverage: Double?
        let genres: [Named]?
        let tagline: String?
        let releases: Releases?
        let credits: Credits?
        let productionCompanies: [Named]?
        let productionCountries: [Country]?
        /// ISO 639-1, "en".
        let originalLanguage: String?
        let spokenLanguages: [SpokenLanguage]?
        /// In US dollars, 0 where TMDb doesn't know. Numbers, which the spec doesn't say are whole.
        let budget: Double?
        let revenue: Double?
        /// The collection it's part of, if TMDb puts it in one (`SeerrClient+Collections.swift`).
        let collection: CollectionSummary?
        let relatedVideos: [Video]?
        let mediaInfo: MediaInfo?
    }

    /// `RelatedVideo`: one of TMDb's videos of a movie or show, which Seerr passes on from TMDb's
    /// `videos` (`mapVideos` in `server/models/common.ts`).
    struct Video: Decodable {
        /// The video's ID on its site: on YouTube, what follows `watch?v=`.
        let key: String?
        /// "Trailer", "Teaser", "Clip", "Featurette", "Opening Credits", "Behind the Scenes" or "Bloopers".
        let type: String?
        /// "YouTube", or another site TMDb lists, such as "Vimeo".
        let site: String?

        /// The YouTube video ID of the trailer among `videos`, in TMDb's order, else of a teaser.
        static func youTubeTrailerID(in videos: [Video]?) -> String? {
            let onYouTube = (videos ?? []).filter { $0.site == "YouTube" && $0.key?.isEmpty == false }
            return (onYouTube.first { $0.type == "Trailer" } ?? onYouTube.first { $0.type == "Teaser" })?.key
        }
    }

    /// Of `MovieDetails`, only what Seerr knows of the movie: where asking for it has got to.
    struct MovieRecord: Decodable {
        let mediaInfo: MediaInfo?
    }

    struct Named: Decodable {
        let name: String?
    }

    /// `SpokenLanguage`.
    struct SpokenLanguage: Decodable {
        let code: String?

        enum CodingKeys: String, CodingKey {
            case code = "iso_639_1"
        }
    }

    /// `GET /movie/{movieId}/ratings`: Rotten Tomatoes' scores, which Seerr finds by the movie's title
    /// and year, answering 404 where it finds none.
    struct Ratings: Decodable {
        /// Out of 100.
        let criticsScore: Double?
    }

    struct Country: Decodable {
        let name: String?
    }

    /// TMDb's release dates, by country, each with the rating it was given there: TMDb's
    /// `release_dates`, which Seerr's `/movie/{id}` asks TMDb for and passes on as `releases`
    /// (`server/models/Movie.ts`).
    struct Releases: Decodable {
        let results: [Region]?

        struct Region: Decodable {
            let country: String
            let releaseDates: [Release]?

            enum CodingKeys: String, CodingKey {
                case country = "iso_3166_1"
                case releaseDates = "release_dates"
            }
        }

        struct Release: Decodable {
            let certification: String?
            /// TMDb's kind of release: 1 Premiere, 2 Theatrical (limited), 3 Theatrical, 4 Digital,
            /// 5 Physical, 6 TV.
            let type: Int?
            /// "2020-07-15T00:00:00.000Z".
            let releaseDate: String?

            static let digital = 4
            static let physical = 5

            enum CodingKeys: String, CodingKey {
                case certification, type
                case releaseDate = "release_date"
            }
        }
    }

    struct Credits: Decodable {
        let cast: [Cast]?
        let crew: [Crew]?
    }

    struct Cast: Decodable {
        let id: Int
        let name: String
        let character: String?
        let profilePath: String?
    }

    struct Crew: Decodable {
        let id: Int
        let name: String
        let job: String?
        let profilePath: String?
    }

    /// `MediaInfo`: Seerr's own record of a movie or a show, once anyone has asked for it or Seerr has
    /// seen it on its media server.
    struct MediaInfo: Decodable {
        /// `MediaStatus`. The spec lists 1 to 6, ending with DELETED; Seerr's server
        /// (`server/constants/media.ts`) has 1 UNKNOWN, 2 PENDING, 3 PROCESSING,
        /// 4 PARTIALLY_AVAILABLE, 5 AVAILABLE, 6 BLOCKLISTED and 7 DELETED.
        let status: Int?
        /// The same for its 4K version, which Seerr keeps apart: a request for it marks it PENDING here,
        /// leaving `status` as it was (`MediaRequest.request`).
        let status4k: Int?
        /// Its requests, where Seerr sends them: on a movie's details, not in a list of movies.
        let requests: [Request]?
        /// What's downloading for it, as Radarr's queue has it, for the version asked for and for the 4K
        /// one. The spec leaves them out; Seerr's server fills them in as it loads its record of the movie
        /// (`Media.getDownloadingItem`, `@AfterLoad`, from `downloadTracker`, which reads Radarr's queue
        /// about once a minute), so they come in lists of movies as well as a movie's details. Empty while
        /// nothing's downloading.
        let downloadStatus: [Download]?
        let downloadStatus4k: [Download]?
        /// Seerr's own number for its record, which an issue names (`POST /issue`'s `mediaId`): not the
        /// TMDb ID, which a request names.
        let id: Int?
        /// Its TMDb ID, which a request's media carries.
        let tmdbId: Int?
        /// A show's seasons Seerr has a record of, each with its own status and 4K status: in a show's
        /// details (`Media.seasons`, loaded with it), not in a list. The spec leaves them out.
        let seasons: [Season]?

        static let pending = 2
        static let processing = 3
        static let partiallyAvailable = 4
        static let available = 5
        static let blocklisted = 6
        static let deleted = 7

        /// How much of what's downloading for it has arrived, from 0 to 1: over everything downloading
        /// for the version asked for, else for the 4K one, if only that's downloading. 0 while Radarr
        /// doesn't know the sizes yet; nil while nothing's downloading.
        var downloadProgress: Double? {
            Self.progress(of: (downloadStatus ?? []).isEmpty ? downloadStatus4k : downloadStatus)
        }

        /// How much of what's downloading for one version has arrived, from 0 to 1: the 4K one's for a
        /// request for 4K, else the other's. 0 while Radarr doesn't know the sizes yet; nil while nothing's
        /// downloading for it.
        func downloadProgress(is4K: Bool) -> Double? {
            Self.progress(of: is4K ? downloadStatus4k : downloadStatus)
        }

        /// How much of what's downloading for one season of a show, in one version, has arrived, as
        /// `downloadProgress(is4K:)`: nil while nothing's downloading for it.
        func downloadProgress(season: Int, is4K: Bool) -> Double? {
            Self.progress(of: (is4K ? downloadStatus4k : downloadStatus)?.filter { $0.episode?.seasonNumber == season })
        }

        private static func progress(of downloads: [Download]?) -> Double? {
            guard let downloads, !downloads.isEmpty else { return nil }
            let sizes = downloads.map { max($0.size ?? 0, 0) }
            let left = zip(downloads, sizes).map { download, size in min(max(download.sizeLeft ?? size, 0), size) }
            let total = sizes.reduce(0, +)
            guard total > 0 else { return 0 }
            return (total - left.reduce(0, +)) / total
        }
    }

    /// `DownloadingItem` (`server/lib/downloadtracker.ts`): one download in Radarr's or Sonarr's queue.
    struct Download: Decodable {
        /// In bytes: all of it, and what's still to arrive.
        let size: Double?
        let sizeLeft: Double?
        /// For a show, the episode it is, which says its season.
        let episode: Episode?

        struct Episode: Decodable {
            let seasonNumber: Int?
        }
    }

    /// `Season` (`server/entity/Season.ts`): Seerr's record of one of a show's seasons, with its
    /// `MediaStatus` and that of its 4K version.
    struct Season: Decodable {
        let seasonNumber: Int
        let status: Int?
        let status4k: Int?
    }

    /// `MediaRequest`.
    struct Request: Decodable {
        let id: Int
        /// `MediaRequestStatus`: 1 PENDING, 2 APPROVED, 3 DECLINED, 4 FAILED, 5 COMPLETED.
        let status: Int
        let is4k: Bool?
        let media: MediaInfo?
        /// "movie" or "tv". The spec leaves it out; Seerr's server sends it (`MediaRequest.type`).
        let type: String?
        /// When it was made, as ISO 8601 with milliseconds: "2020-09-12T10:00:27.000Z".
        let createdAt: String?
        let requestedBy: User?
        /// Who last approved or declined it, if anyone has.
        let modifiedBy: User?
        /// For a show, the seasons asked for. The spec leaves it out; Seerr's server sends it.
        let seasons: [SeasonRequest]?
        /// Where it's sent once approved, as asked: the Radarr or Sonarr server, its quality profile,
        /// root folder and, for a show, language profile. Nil where the request didn't name them, so
        /// Seerr uses the server's defaults as it sends it on.
        let serverId: Int?
        let profileId: Int?
        let rootFolder: String?
        let languageProfileId: Int?
        /// The Radarr or Sonarr tags it carries, which Seerr sends on with it.
        let tags: [Int]?

        static let pending = 1
        static let approved = 2
        static let declined = 3
        static let failed = 4
        static let completed = 5
    }

    /// `GET /person/{personId}/combined_credits`: everything TMDb credits someone on, as Seerr sends it
    /// (`server/routes/person.ts`): what they're in, then what they worked on, leaving out adult titles
    /// and "Thanks".
    struct CombinedCredits: Decodable {
        let cast: [PersonCredit]?
        let crew: [PersonCredit]?
    }

    /// `CreditCast` or `CreditCrew`: a movie or show TMDb credits someone on, as Seerr maps it
    /// (`mapCastCredits`, `mapCrewCredits` in `server/models/Person.ts`), with what Seerr knows of it
    /// (`Media.getRelatedMedia`). A show has a `name` and no `title`.
    struct PersonCredit: Decodable {
        let id: Int
        /// "movie" or "tv", as TMDb says.
        let mediaType: String?
        let title: String?
        /// A movie's title in its own language.
        let originalTitle: String?
        let overview: String?
        let posterPath: String?
        let backdropPath: String?
        let releaseDate: String?
        let voteAverage: Double?
        let voteCount: Int?
        /// TMDb's IDs of its genres, which `GET /genres/movie` names.
        let genreIds: [Int]?
        /// TMDb's measure of how much people are looking at it lately.
        let popularity: Double?
        let adult: Bool?
        /// A crew member's job on it, such as "Director". The cast's have none.
        let job: String?
        let mediaInfo: MediaInfo?

        /// It as Seerr's lists have a movie, if it's a movie.
        var movie: MovieResult? {
            guard mediaType == "movie", let title else { return nil }
            return MovieResult(
                id: id,
                title: title,
                originalTitle: originalTitle,
                overview: overview,
                posterPath: posterPath,
                backdropPath: backdropPath,
                releaseDate: releaseDate,
                voteAverage: voteAverage,
                voteCount: voteCount,
                genreIds: genreIds,
                adult: adult,
                mediaInfo: mediaInfo
            )
        }
    }

    /// `GET /service/radarr`'s and `/service/sonarr`'s `ServiceCommonServer`, and the `server` of
    /// `/service/{kind}/{id}`: a Radarr or Sonarr server Seerr sends requests to, without what Seerr keeps
    /// secret, such as its API key. The spec calls it `RadarrSettings` or `SonarrSettings`; the server
    /// sends only these, a Sonarr's with its language and anime defaults.
    struct ServarrServer: Decodable {
        let id: Int
        let name: String?
        let is4k: Bool?
        let isDefault: Bool?
        let activeProfileId: Int?
        let activeDirectory: String?
        let activeLanguageProfileId: Int?
        let activeAnimeProfileId: Int?
        let activeAnimeDirectory: String?
        let activeAnimeLanguageProfileId: Int?
    }

    /// `GET /service/{radarr|sonarr}/{id}`'s `ServiceCommonServerWithDetails`: the server, with its quality
    /// profiles and root folders, as Radarr or Sonarr lists them, and a Sonarr's language profiles, null
    /// from Sonarr 4 on, which has none. The spec leaves out `rootFolders`; the server sends them.
    struct ServarrServerDetails: Decodable {
        let server: ServarrServer
        let profiles: [Profile]?
        let rootFolders: [RootFolder]?
        let languageProfiles: [Profile]?

        struct Profile: Decodable {
            let id: Int
            let name: String?
        }

        struct RootFolder: Decodable {
            let path: String
            let freeSpace: Int64?
        }
    }

    /// `PUT /request/{requestId}`'s body, as Seerr's own request window sends it (`updateRequest` in
    /// `MovieRequestModal.tsx` and `TvRequestModal.tsx`, at v3.5.2): Seerr sets the server, profile,
    /// folder, tags and, for a show, language profile to what's sent (`server/routes/request.ts`), and a
    /// show's seasons must be there. What's nil is left out.
    struct RequestEdit: Encodable {
        let mediaType: String
        let serverId: Int?
        let profileId: Int?
        let rootFolder: String?
        let languageProfileId: Int?
        let tags: [Int]?
        let seasons: [Int]?
    }

    /// What Seerr sends with a failure: `message` from its error handler, or `error` from the check that
    /// turns away a request with nobody signed in (`isAuthenticated`), which answers 403 too.
    struct Failure: Decodable {
        let message: String?
        let error: String?
    }

    /// An issue someone reported (`server/entity/Issue.ts` at v3.5.2), as `POST /issue` and
    /// `GET /issue/{id}` answer with it: what the client reads of it.
    struct Issue: Decodable {
        let id: Int
        /// `IssueStatus`: 1 open, 2 resolved.
        let status: Int?
        let createdBy: User?
        /// Its comments, oldest first, the first what its reporter wrote.
        let comments: [Comment]?

        struct Comment: Decodable {
            let id: Int
            let message: String?
            let user: User?
        }

        /// `IssueStatus.RESOLVED`.
        static let resolved = 2
    }

    /// What `GET /issue/{id}` says with 500 of an issue Seerr doesn't have, as `getOneOrFail` fails.
    static let issueNotFound = "Issue not found."
}
