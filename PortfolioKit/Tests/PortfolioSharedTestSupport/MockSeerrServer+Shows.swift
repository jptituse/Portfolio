import Foundation
import Synchronization

/// Shows, and asking for their seasons, as Seerr's server has them (`server/routes/tv.ts`,
/// `server/models/Tv.ts`, `server/entity/MediaRequest.ts`, `server/routes/service.ts`,
/// `server/lib/settings/index.ts`): a show's details with its seasons and what Seerr knows of it, the
/// shows like it, its Sonarr servers, how Seerr takes seasons (`GET /settings/public`), and requests for
/// seasons, leaving out those asked for already or there in the version, and answering 202 with nothing
/// made where that leaves none.
extension MockSeerrServer {
    /// One of a show's seasons, as TMDb lists it.
    public struct Season: Sendable {
        public var number: Int
        public var episodeCount: Int
        /// "2008-01-20".
        public var airDate: String?

        public init(number: Int, episodeCount: Int, airDate: String? = nil) {
            self.number = number
            self.episodeCount = episodeCount
            self.airDate = airDate
        }
    }

    /// A Sonarr server Seerr sends show requests to, with Sonarr's quality profiles, root folders and
    /// language profiles (which Sonarr 4 doesn't have), and its defaults for anime.
    public struct SonarrServer: Sendable {
        public var id: Int
        public var name: String
        public var is4k = false
        public var isDefault = false
        public var activeProfileId: Int?
        public var activeDirectory: String?
        public var activeLanguageProfileId: Int?
        public var activeAnimeProfileId: Int?
        public var activeAnimeDirectory: String?
        public var activeAnimeLanguageProfileId: Int?
        public var profiles: [(id: Int, name: String)] = []
        public var rootFolders: [(path: String, freeSpace: Int)] = []
        /// Nil for a Sonarr 4, which has none.
        public var languageProfiles: [(id: Int, name: String)]?

        public init(id: Int, name: String, is4k: Bool = false, isDefault: Bool = false, activeProfileId: Int? = nil, activeDirectory: String? = nil) {
            self.id = id
            self.name = name
            self.is4k = is4k
            self.isDefault = isDefault
            self.activeProfileId = activeProfileId
            self.activeDirectory = activeDirectory
        }
    }

    /// Seerr's `Permission` bits for someone who may request shows, and their 4K versions, apart from
    /// movies.
    public static let requestTVPermission = 524_288
    public static let request4KTVPermission = 4096

    /// Seerr's Sonarr servers, in its order: none unless a test says.
    public var sonarrServers: [SonarrServer] {
        get { sonarrStore.withLock { $0 } }
        set { sonarrStore.withLock { $0 = newValue } }
    }

    /// Whether a show's seasons can be asked for one by one (Allow Partial Series Requests, on unless a
    /// test says), and whether its specials can be asked for (Allow Special Episodes, off unless a test
    /// says).
    public var partialRequestsEnabled: Bool {
        get { seasonSettingsStore.withLock { $0.partialRequests } }
        set { seasonSettingsStore.withLock { $0.partialRequests = newValue } }
    }

    public var enableSpecialEpisodes: Bool {
        get { seasonSettingsStore.withLock { $0.specialEpisodes } }
        set { seasonSettingsStore.withLock { $0.specialEpisodes = newValue } }
    }

    /// Its settings' Application URL, where it says it's reached: none unless a test says, as Seerr has
    /// none until its admin sets one.
    public var applicationURL: String? {
        get { applicationURLStore.withLock { $0 } }
        set { applicationURLStore.withLock { $0 = newValue } }
    }

    // MARK: Routes

    /// `GET /settings/public`, as far as requests go.
    func publicSettingsJSON() -> [String: Any] {
        [
            "initialized": true,
            "applicationTitle": "Seerr",
            "applicationUrl": applicationURL ?? "",
            "partialRequestsEnabled": partialRequestsEnabled,
            "enableSpecialEpisodes": enableSpecialEpisodes,
            "movie4kEnabled": radarrServers.contains { $0.is4k && $0.isDefault },
            "series4kEnabled": sonarrServers.contains { $0.is4k && $0.isDefault },
        ]
    }

    /// `GET /tv/{id}`: a show's details, with Seerr's record of it, its seasons and requests among it.
    func showDetails(_ id: String) -> Response {
        guard let show = shows.first(where: { String($0.id) == id }) else {
            return Response(status: 500, json: ["message": "Unable to retrieve series."])
        }
        var json = showListJSON(show)
        json["lastAirDate"] = show.firstAirDate ?? ""
        json["genres"] = show.genres.map { ["id": Self.showGenreID($0) ?? 0, "name": $0] }
        json["contentRatings"] = ["results": show.contentRating.map { [["iso_3166_1": "US", "rating": $0]] } ?? []]
        json["episodeRunTime"] = show.episodeRunTime.map { [$0] } ?? []
        json["networks"] = show.networks.enumerated().map { ["id": $0 + 1, "name": $1, "logoPath": NSNull()] as [String: Any] }
        json["status"] = show.status
        json["tagline"] = ""
        json["numberOfSeasons"] = show.seasons.filter { $0.number > 0 }.count
        json["numberOfEpisodes"] = show.seasons.map(\.episodeCount).reduce(0, +)
        json["seasons"] = show.seasons.map { season in
            [
                "id": show.id * 100 + season.number,
                "seasonNumber": season.number,
                "episodeCount": season.episodeCount,
                "name": season.number == 0 ? "Specials" : "Season \(season.number)",
                "overview": "",
                "airDate": season.airDate ?? NSNull(),
                "posterPath": NSNull(),
            ] as [String: Any]
        }
        json["createdBy"] = show.creators.map { ["id": Self.personID(named: $0), "name": $0, "gender": 0, "profilePath": NSNull()] as [String: Any] }
        json["credits"] = [
            "cast": show.cast.enumerated().map {
                ["id": Self.personID(named: $1), "name": $1, "character": "Role \($0 + 1)", "order": $0, "profilePath": "/person\($0).jpg"] as [String: Any]
            },
            "crew": [] as [Any],
        ]
        json["keywords"] = show.isAnime ? [["id": 210_024, "name": "anime"]] : [] as [Any]
        json["relatedVideos"] = show.videos.map(\.json)
        json["productionCompanies"] = [["id": 1, "name": "Studio"]]
        json["productionCountries"] = [["iso_3166_1": "US", "name": "United States of America"]]
        json["originalLanguage"] = "en"
        json["spokenLanguages"] = [["iso_639_1": "en", "name": "English", "englishName": "English"]]
        json["externalIds"] = ["tvdbId": show.id + 70_000]
        let requests = movieRequests.filter { $0.mediaType == "tv" && $0.tmdbID == show.id }
        json["mediaInfo"] = hasRecord(show) || !requests.isEmpty ? showMediaInfoJSON(show, requests: requests) : nil
        return Response(status: 200, json: json)
    }

    /// `GET /tv/{id}/recommendations` or `/similar`.
    func relatedShows(_ id: String, _ list: String) -> Response {
        guard let show = shows.first(where: { String($0.id) == id }) else {
            return Response(status: 500, json: ["message": "Unable to retrieve series recommendations."])
        }
        let ids = list == "recommendations" ? show.recommendations : show.similar
        let results = ids.compactMap { id in shows.first { $0.id == id } }.map(showListJSON)
        return Response(status: 200, json: ["page": 1, "totalPages": 1, "totalResults": results.count, "results": results] as [String: Any])
    }

    /// `GET /tv/{id}/ratings`: Rotten Tomatoes' scores, 404 where Seerr finds none.
    func showRatings(_ id: String) -> Response {
        guard let show = shows.first(where: { String($0.id) == id }), let score = show.criticsScore else {
            return Response(status: 404, json: ["message": "Rotten Tomatoes ratings not found."])
        }
        return Response(status: 200, json: [
            "title": show.name,
            "url": "http://www.rottentomatoes.com/tv/\(show.id)",
            "criticsScore": score,
            "criticsRating": score >= 60 ? "Fresh" : "Rotten",
        ] as [String: Any])
    }

    /// `GET /service/sonarr`: every server, without what Seerr keeps secret.
    func listSonarrServers() -> Response {
        guard !failsToListServers else { return Response(status: 500, json: ["message": "Something went wrong."]) }
        return Response(status: 200, json: sonarrServers.map(sonarrJSON))
    }

    /// `GET /service/sonarr/{id}`: the server, with its profiles, folders and language profiles.
    func sonarrServerDetails(_ id: String) -> Response {
        guard let server = sonarrServers.first(where: { String($0.id) == id }) else {
            return Response(status: 404, json: ["message": "Sonarr server with provided ID does not exist."])
        }
        return Response(status: 200, json: [
            "server": sonarrJSON(server),
            "profiles": server.profiles.map { ["id": $0.id, "name": $0.name] as [String: Any] },
            "rootFolders": server.rootFolders.enumerated().map { index, folder in
                ["id": index + 1, "freeSpace": folder.freeSpace, "path": folder.path, "totalSpace": folder.freeSpace * 2] as [String: Any]
            },
            "languageProfiles": server.languageProfiles.map { $0.map { ["id": $0.id, "name": $0.name] as [String: Any] } } ?? NSNull(),
            "tags": [] as [Any],
        ] as [String: Any])
    }

    /// `POST /request` for a show, as Seerr takes it: 4K only with its permission; "all" as every season
    /// but the specials with episodes; the specials only where Seerr takes them; leaving out seasons in
    /// requests for the version that weren't declined or completed, and those Seerr has a record of in it;
    /// 202 with nothing made where none are left; the server, profile, folder and language profile only
    /// from someone it takes them from.
    func makeShowRequest(_ body: [String: Any], by user: String) -> Response {
        guard let tmdbID = body["mediaId"] as? Int, let index = shows.firstIndex(where: { $0.id == tmdbID }) else {
            return Response(status: 500, json: ["message": "Unable to request."])
        }
        let show = shows[index]
        let is4k = body["is4k"] as? Bool ?? false
        let may = is4k
            ? Self.adminPermission | Self.request4KPermission | Self.request4KTVPermission
            : Self.adminPermission | Self.requestPermission | Self.requestTVPermission
        guard (permissionStore.withLock { $0[user] } ?? Self.requestPermission) & may != 0 else {
            return Response(status: 403, json: ["message": "You do not have permission to make \(is4k ? "4K " : "")series requests."])
        }
        var asked: [Int] = if body["seasons"] as? String == "all" {
            show.seasons.filter { $0.number != 0 && $0.episodeCount > 0 }.map(\.number)
        } else {
            body["seasons"] as? [Int] ?? []
        }
        if !enableSpecialEpisodes { asked = asked.filter { $0 > 0 } }
        let taken = Set(movieRequests.filter { $0.mediaType == "tv" && $0.tmdbID == tmdbID && $0.is4k == is4k && ![3, 5].contains($0.status) }.flatMap(\.seasons))
            .union((is4k ? show.seasonStatuses4k : show.seasonStatuses).filter { ![1, 7].contains($0.value) }.keys)
        let seasons = asked.filter { !taken.contains($0) }
        guard !seasons.isEmpty else {
            return Response(status: 202, json: ["message": "No seasons available to request"])
        }
        let options = showRequestOptions(in: body, is4k: is4k, by: user)
        let made = requestStore.withLock { requests in
            var made = MovieRequest(id: requests.count + 1, tmdbID: tmdbID, requestedBy: user, status: autoApproves ? 2 : 1, is4k: is4k)
            made.mediaType = "tv"
            made.seasons = seasons
            made.serverID = options.serverID
            made.profileID = options.profileID
            made.rootFolder = options.rootFolder
            made.languageProfileID = options.languageProfileID
            requests.append(made)
            return made
        }
        showStore.withLock { shows in
            let status = autoApproves ? 3 : 2
            if is4k {
                if [nil, 1, 7].contains(shows[index].mediaStatus4k) { shows[index].mediaStatus4k = status }
                if autoApproves { for season in seasons { shows[index].seasonStatuses4k[season] = 3 } }
            } else {
                if [nil, 1, 7].contains(shows[index].mediaStatus) { shows[index].mediaStatus = status }
                if autoApproves { for season in seasons { shows[index].seasonStatuses[season] = 3 } }
            }
        }
        return Response(status: 201, json: requestJSON(made))
    }

    // MARK: JSON

    /// `TvResult`, as Seerr lists a show, in a list or what a search finds, with Seerr's record of it,
    /// without its seasons or requests, as a list carries it.
    func showListJSON(_ show: Show) -> [String: Any] {
        var json: [String: Any] = [
            "id": show.id,
            "mediaType": "tv",
            "name": show.name,
            "originalName": show.originalName ?? show.name,
            "genreIds": show.genres.compactMap { Self.showGenreID($0) },
            "popularity": show.popularity,
            "voteAverage": show.voteAverage,
            "voteCount": show.voteCount,
            "posterPath": show.posterPath ?? NSNull(),
            "backdropPath": show.backdropPath ?? NSNull(),
            "originCountry": ["US"],
        ]
        json["overview"] = show.overview ?? ""
        json["firstAirDate"] = show.firstAirDate ?? ""
        if hasRecord(show) {
            json["mediaInfo"] = [
                "id": Self.recordID(ofShow: show.id),
                "tmdbId": show.id,
                "mediaType": "tv",
                "status": show.mediaStatus ?? 1,
                "status4k": show.mediaStatus4k ?? 1,
            ] as [String: Any]
        }
        return json
    }

    /// `MediaInfo` of a show: Seerr's record of it and each of its seasons, what's downloading for each,
    /// as Seerr fills it in, and its requests where they're given, as on its details.
    func showMediaInfoJSON(_ show: Show, requests: [MovieRequest]? = nil) -> [String: Any] {
        let numbers = Set(show.seasonStatuses.keys).union(show.seasonStatuses4k.keys).sorted()
        var json: [String: Any] = [
            "id": Self.recordID(ofShow: show.id),
            "tmdbId": show.id,
            "mediaType": "tv",
            "status": show.mediaStatus ?? 1,
            "status4k": show.mediaStatus4k ?? 1,
            "seasons": numbers.map { number in
                ["id": show.id * 100 + number, "seasonNumber": number, "status": show.seasonStatuses[number] ?? 1, "status4k": show.seasonStatuses4k[number] ?? 1]
            },
            "downloadStatus": show.downloads.sorted { $0.key < $1.key }.map { season, download in
                [
                    "mediaType": "tv",
                    "externalId": show.id + 70_000,
                    "size": download.size,
                    "sizeLeft": download.sizeLeft,
                    "status": "downloading",
                    "title": "\(show.name).S\(season)E01.mkv",
                    "downloadId": "download-\(show.id)-\(season)",
                    "episode": ["seasonNumber": season, "episodeNumber": 1, "absoluteEpisodeNumber": 1, "id": season],
                ] as [String: Any]
            },
            "downloadStatus4k": [] as [Any],
        ]
        json["requests"] = requests.map { requests in
            requests.map { request in
                [
                    "id": request.id,
                    "status": request.status,
                    "is4k": request.is4k,
                    "type": "tv",
                    "seasons": request.seasons.map { ["id": $0, "seasonNumber": $0, "status": request.status] },
                ] as [String: Any]
            }
        }
        return json
    }

    private func hasRecord(_ show: Show) -> Bool {
        show.mediaStatus != nil || show.mediaStatus4k != nil || !show.seasonStatuses.isEmpty || !show.seasonStatuses4k.isEmpty
    }

    private func sonarrJSON(_ server: SonarrServer) -> [String: Any] {
        [
            "id": server.id,
            "name": server.name,
            "is4k": server.is4k,
            "isDefault": server.isDefault,
            "activeDirectory": server.activeDirectory ?? "",
            "activeProfileId": server.activeProfileId ?? 0,
            "activeLanguageProfileId": server.activeLanguageProfileId ?? NSNull(),
            "activeAnimeProfileId": server.activeAnimeProfileId ?? NSNull(),
            "activeAnimeDirectory": server.activeAnimeDirectory ?? NSNull(),
            "activeAnimeLanguageProfileId": server.activeAnimeLanguageProfileId ?? NSNull(),
            "activeTags": [] as [Any],
        ]
    }

    /// The server, profile, folder and language profile a show request's `body` asks for, as Seerr takes
    /// them: only from an admin, or someone with Advanced Requests or Manage Requests, and a server only
    /// if it's for the version asked for, else none of them.
    private func showRequestOptions(in body: [String: Any], is4k: Bool, by user: String) -> (serverID: Int?, profileID: Int?, rootFolder: String?, languageProfileID: Int?) {
        let advanced = Self.adminPermission | Self.manageRequestsPermission | Self.requestAdvancedPermission
        guard (permissionStore.withLock { $0[user] } ?? Self.requestPermission) & advanced != 0 else { return (nil, nil, nil, nil) }
        let serverID = body["serverId"] as? Int
        if let serverID, !sonarrServers.contains(where: { $0.id == serverID && $0.is4k == is4k }) { return (nil, nil, nil, nil) }
        return (serverID, body["profileId"] as? Int, body["rootFolder"] as? String, body["languageProfileId"] as? Int)
    }
}
