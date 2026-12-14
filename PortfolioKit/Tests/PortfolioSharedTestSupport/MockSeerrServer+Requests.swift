import Foundation
import Synchronization

/// Everyone's requests, as someone who runs Seerr sees them, and approving and declining them, as Seerr's
/// server does (`server/routes/request.ts`, `server/lib/permissions.ts`): only an admin or someone with
/// Manage Requests sees everyone's (others see their own) and decides them, and only pending ones.
extension MockSeerrServer {
    /// A show as TMDb has it.
    public struct Show: Sendable {
        /// Its TMDb ID, numbered apart from movies'.
        public var id: Int
        public var name: String
        /// Its name as it first aired, in its own language, where that isn't `name`.
        public var originalName: String?
        public var overview: String?
        public var posterPath: String?
        public var backdropPath: String?
        /// "2008-01-20".
        public var firstAirDate: String?
        public var genres: [String] = []
        /// Its content rating in the US.
        public var contentRating: String?
        /// Its seasons as TMDb lists them, the specials (0) among them where it has any; what Seerr
        /// knows of it, its seasons and downloads, its people, and the shows like it: see
        /// `MockSeerrServer+Shows.swift`.
        public var seasons: [Season] = []
        /// Seerr's `MediaStatus` for it as a whole, or nil if Seerr has no record of it: 2 PENDING,
        /// 3 PROCESSING, 4 PARTIALLY_AVAILABLE, 5 AVAILABLE, 6 BLOCKLISTED, 7 DELETED; and for its 4K
        /// version.
        public var mediaStatus: Int?
        public var mediaStatus4k: Int?
        /// Seerr's record of each season, by number: its `MediaStatus`, and its 4K version's.
        public var seasonStatuses: [Int: Int] = [:]
        public var seasonStatuses4k: [Int: Int] = [:]
        /// What's downloading for each season, as Sonarr's queue has it.
        public var downloads: [Int: Download] = [:]
        public var cast: [String] = []
        public var creators: [String] = []
        public var networks: [String] = []
        /// TMDb's word for where it is in its run: "Returning Series", "Ended".
        public var status = "Returning Series"
        /// In minutes.
        public var episodeRunTime: Int?
        /// TMDb's community rating, out of 10, and how many people rated it, as a movie's are unless a test
        /// says.
        public var voteAverage = 7.0
        public var voteCount = 100
        /// Whether TMDb marks it anime, by its keyword for that.
        public var isAnime = false
        /// Its videos, as TMDb lists them and Seerr passes them on (`relatedVideos`).
        public var videos: [Video] = []
        /// Rotten Tomatoes' critics' score, out of 100, or nil if Seerr finds none.
        public var criticsScore: Int?
        /// The shows TMDb recommends to someone who watched it, and those it finds similar, by TMDb ID.
        public var recommendations: [Int] = []
        public var similar: [Int] = []
        /// How popular it is on TMDb, which orders what a search finds (`MockSeerrServer+Search`).
        public var popularity = 0.0
        /// Where it is among the shows trending today, from 1, if it's one of them
        /// (`MockSeerrServer+Discover`).
        public var trendingRank: Int?

        public init(id: Int, name: String, posterPath: String? = Movie.poster, backdropPath: String? = nil, firstAirDate: String? = nil) {
            self.id = id
            self.name = name
            self.posterPath = posterPath
            self.backdropPath = backdropPath
            self.firstAirDate = firstAirDate
        }
    }

    /// Seerr's `Permission` bit for someone who may view everyone's requests. The rest, and each
    /// person's (`permissions`), are in `MockSeerrServer+RequestOptions.swift`.
    public static let requestViewPermission = 16_384

    /// TMDb's shows, as Seerr finds them.
    public var shows: [Show] {
        get { showStore.withLock { $0 } }
        set { showStore.withLock { $0 = newValue } }
    }

    /// Adds a request for a movie, as someone asking in Seerr's own app makes one, made `createdAt`.
    ///
    /// - Returns: its ID.
    @discardableResult
    public func addRequest(
        forMovie tmdbID: Int,
        by user: String,
        status: Int = 1,
        is4k: Bool = false,
        serverID: Int? = nil,
        profileID: Int? = nil,
        rootFolder: String? = nil,
        tags: [Int]? = nil,
        at createdAt: Date
    ) -> Int {
        add(MovieRequest(
            id: 0,
            tmdbID: tmdbID,
            requestedBy: user,
            status: status,
            is4k: is4k,
            serverID: serverID,
            profileID: profileID,
            rootFolder: rootFolder,
            tags: tags,
            createdAt: createdAt
        ))
    }

    /// Adds a request for a show's seasons, as someone asking in Seerr's own app makes one.
    ///
    /// - Returns: its ID.
    @discardableResult
    public func addRequest(forShow tmdbID: Int, seasons: [Int], by user: String, status: Int = 1, at createdAt: Date) -> Int {
        add(MovieRequest(id: 0, tmdbID: tmdbID, requestedBy: user, status: status, mediaType: "tv", seasons: seasons, createdAt: createdAt))
    }

    private func add(_ request: MovieRequest) -> Int {
        users.withLock { users in
            if users[request.requestedBy] == nil { users[request.requestedBy] = users.count + 1 }
        }
        return requestStore.withLock { requests in
            let made = MovieRequest(
                id: requests.count + 1,
                tmdbID: request.tmdbID,
                requestedBy: request.requestedBy,
                status: request.status,
                is4k: request.is4k,
                serverID: request.serverID,
                profileID: request.profileID,
                rootFolder: request.rootFolder,
                languageProfileID: request.languageProfileID,
                tags: request.tags,
                mediaType: request.mediaType,
                seasons: request.seasons,
                createdAt: request.createdAt,
                modifiedBy: request.modifiedBy
            )
            requests.append(made)
            return made.id
        }
    }

    /// Whether `user` sees everyone's requests: an admin, someone who manages requests, or someone who
    /// may view them.
    func canViewRequests(_ user: String) -> Bool {
        let permissions = permissionStore.withLock { $0[user] } ?? Self.requestPermission
        return permissions & (Self.adminPermission | Self.manageRequestsPermission | Self.requestViewPermission) != 0
    }

    private func canManageRequests(_ user: String) -> Bool {
        let permissions = permissionStore.withLock { $0[user] } ?? Self.requestPermission
        return permissions & (Self.adminPermission | Self.manageRequestsPermission) != 0
    }

    // MARK: Routes

    /// `GET /request`: a page of requests, filtered and sorted as Seerr does.
    func listRequests(_ request: URLRequest, for user: String) -> Response {
        let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        let take = value("take").flatMap(Int.init) ?? 10
        let skip = value("skip").flatMap(Int.init) ?? 0
        let statuses: [Int] = switch value("filter") {
        case "approved", "processing": [2]
        case "pending": [1]
        case "unavailable": [1, 2]
        case "failed": [4]
        case "completed", "available", "deleted": [5]
        default: [1, 2, 3, 4, 5]
        }
        var listed = movieRequests.filter { statuses.contains($0.status) }
        if !canViewRequests(user) { listed = listed.filter { $0.requestedBy == user } }
        let ascending = value("sortDirection") == "asc"
        listed.sort { first, second in
            let byAdded = value("sort") == "added" && first.createdAt != second.createdAt
            let isBefore = byAdded ? first.createdAt < second.createdAt : first.id < second.id
            return ascending ? isBefore : !isBefore
        }
        let page = listed.dropFirst(skip).prefix(take).map(requestJSON)
        let pageInfo: [String: Any] = [
            "pages": Int((Double(listed.count) / Double(take)).rounded(.up)),
            "pageSize": take,
            "results": listed.count,
            "page": skip / take + 1,
        ]
        return Response(status: 200, json: ["pageInfo": pageInfo, "results": page, "serviceErrors": ["radarr": [], "sonarr": []]] as [String: Any])
    }

    /// `POST /request/{id}/{approve|decline}`, which needs Manage Requests.
    func decide(_ id: String, _ decision: String, by user: String) -> Response {
        guard canManageRequests(user) else {
            return Response(status: 403, json: ["status": 403, "error": "You do not have permission to access this endpoint"])
        }
        let status: Int
        switch decision {
        case "approve": status = 2
        case "decline": status = 3
        default: return Response(status: 400, json: ["message": "Status must be approve or decline."])
        }
        let outcome: Result<MovieRequest, MovieRequestFailure> = requestStore.withLock { requests in
            guard let index = requests.firstIndex(where: { String($0.id) == id }) else { return .failure(.notFound) }
            guard requests[index].status == 1 else { return .failure(.notPending) }
            requests[index].status = status
            requests[index].modifiedBy = user
            return .success(requests[index])
        }
        switch outcome {
        case .success(let decided):
            return Response(status: 200, json: requestJSON(decided))
        case .failure(.notFound):
            return Response(status: 404, json: ["message": "Request not found."])
        case .failure(.notPending):
            return Response(status: 409, json: ["message": "Only pending requests can be approved or declined."])
        case .failure(.notAllowed), .failure(.missingSeasons):
            return Response(status: 400, json: ["message": "Unable to decide."])
        }
    }

    /// The bodies of the edits made (`PUT /request/{id}`), in order, as they were sent.
    public var requestEdits: [[String: Any]] {
        requestEditStore.withLock { $0 }.compactMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    /// `PUT /request/{id}`, as Seerr's server takes it: from someone who manages requests, or whoever
    /// asked (for a movie, only with Advanced Requests), only while it's pending (409 after), setting the
    /// server, profile, folder and tags, and a show's language profile, to what's sent, nil where it's
    /// left out, and a show's seasons, which must be there.
    func editRequest(_ id: String, _ request: URLRequest, by user: String) -> Response {
        let data = request.bodyData
        if let data { requestEditStore.withLock { $0.append(data) } }
        guard let body = data.flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) else {
            return Response(status: 500, json: ["message": "Unable to edit."])
        }
        let permissions = permissionStore.withLock { $0[user] } ?? Self.requestPermission
        let outcome: Result<MovieRequest, MovieRequestFailure> = requestStore.withLock { requests in
            guard let index = requests.firstIndex(where: { String($0.id) == id }) else { return .failure(.notFound) }
            let mayEdit = canManageRequests(user)
                || requests[index].requestedBy == user && (requests[index].mediaType == "tv" || permissions & Self.requestAdvancedPermission != 0)
            guard mayEdit else { return .failure(.notAllowed) }
            guard requests[index].status == 1 else { return .failure(.notPending) }
            if requests[index].mediaType == "tv" {
                guard let seasons = body["seasons"] as? [Int], !seasons.isEmpty else { return .failure(.missingSeasons) }
                requests[index].seasons = seasons
                requests[index].languageProfileID = body["languageProfileId"] as? Int
            }
            requests[index].serverID = body["serverId"] as? Int
            requests[index].profileID = body["profileId"] as? Int
            requests[index].rootFolder = body["rootFolder"] as? String
            requests[index].tags = body["tags"] as? [Int]
            return .success(requests[index])
        }
        switch outcome {
        case .success(let edited):
            return Response(status: 200, json: requestJSON(edited))
        case .failure(.notFound):
            return Response(status: 404, json: ["message": "Request not found."])
        case .failure(.notAllowed):
            return Response(status: 403, json: ["message": "You do not have permission to modify this request."])
        case .failure(.notPending):
            return Response(status: 409, json: ["message": "Only pending requests can be modified."])
        case .failure(.missingSeasons):
            return Response(status: 400, json: ["message": "Missing seasons. If you want to cancel a series request, use the DELETE method."])
        }
    }

    private enum MovieRequestFailure: Error {
        case notFound
        case notPending
        case notAllowed
        case missingSeasons
    }
}
