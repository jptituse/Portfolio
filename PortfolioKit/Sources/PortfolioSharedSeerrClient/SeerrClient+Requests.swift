import Foundation
import PortfolioShared

// Requests as someone who runs Seerr sees them: everyone's, which they can approve or decline. Checked
// against Seerr's spec (`seerr-api.yml`) and server (`server/routes/request.ts`,
// `server/lib/permissions.ts`) at v3.5.2.

extension SeerrClient {
    /// Whether whoever's signed in can approve and decline requests, as Seerr has them now
    /// (`GET /auth/me`): an admin, or someone with Manage Requests. Seerr checks the same
    /// (`isAuthenticated(Permission.MANAGE_REQUESTS)`) before approving or declining one, and lists
    /// everyone's requests only to them, or to someone who may view requests; others get their own.
    ///
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`; `CancellationError` if the
    ///   task is cancelled.
    public func canManageRequests(session: SeerrSession) async throws -> Bool {
        try await permissions(of: session).canManageRequests
    }

    /// Everyone's requests with `status`, or all of them for nil, newest first, as Seerr's own Requests
    /// page lists them (`GET /request`, `sort=added`, which is when each was made), a page at a time from
    /// `start`, each with what it asks for (`GET /movie/{id}` or `/tv/{id}`, as Seerr's page asks for each
    /// too): a movie or a show, as cards show them, marked as not on the server, else nil where Seerr
    /// can't say. Only someone who can manage requests (`canManageRequests(session:)`) sees everyone's.
    ///
    /// Seerr has no filter for declined requests, though it lists them among all of them, so those are
    /// found among all of them here, as many pages as it takes. One approved and downloading is
    /// `.downloading`, with how much has arrived, among those approved.
    ///
    /// - Parameters:
    ///   - start: where the page starts: 0, else the `next` of the page before.
    ///   - limit: about how many a page has. Declined ones can come a few more.
    ///   - region: the country whose content ratings they show, as an ISO 3166-1 code, falling back on
    ///     the US's.
    /// - Returns: the page's requests, and where the next page starts, nil after the last.
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`; `CancellationError` if the
    ///   task is cancelled.
    public func requests(
        withStatus status: MediaRequest.Status?,
        startingAt start: Int = 0,
        limit: Int = 20,
        region: String? = Locale.current.region?.identifier,
        session: SeerrSession
    ) async throws -> (requests: [MediaRequest], next: Int?) {
        let listed: [SeerrAPI.Request]
        let next: Int?
        switch status {
        case .notRequested, .partiallyAvailable:
            // A request's own status is never either: they're what's on the server.
            return ([], nil)
        case .declined:
            let declined = try await declinedRequests(startingAt: start, limit: limit, session: session)
            listed = declined.requests
            next = declined.next
        case nil, .requested, .approved, .downloading, .available:
            let page = try await requestPage(filter: SeerrAPI.requestFilter(for: status), skip: start, take: limit, session: session)
            listed = page.results
            let end = start + page.results.count
            next = page.results.isEmpty || end >= (page.pageInfo?.results ?? end) ? nil : end
        }
        let requests = await describe(listed, region: region, session: session)
        try Task.checkCancellation()
        return (requests, next)
    }

    /// Approves a pending request (`POST /request/{id}/approve`), which sends it on to Radarr or Sonarr.
    /// One someone else approved or declined meanwhile stays as it is.
    ///
    /// - Returns: where the request has got to now: approved, else as it is, if it wasn't pending.
    /// - Throws: `SeerrError.notAllowed` for someone who can't manage requests; `.signedOut`,
    ///   `.unreachable` or `.serverError`, which is 404 for one Seerr doesn't have; `CancellationError`
    ///   if the task is cancelled.
    public func approveRequest(_ id: MediaRequest.ID, session: SeerrSession) async throws -> MediaRequest.Status {
        try await decide(id, "approve", session: session)
    }

    /// Declines a pending request (`POST /request/{id}/decline`). Whoever asked can ask again. One someone
    /// else approved or declined meanwhile stays as it is.
    ///
    /// - Returns: where the request has got to now: declined, else as it is, if it wasn't pending.
    /// - Throws: as `approveRequest(_:session:)`.
    public func declineRequest(_ id: MediaRequest.ID, session: SeerrSession) async throws -> MediaRequest.Status {
        try await decide(id, "decline", session: session)
    }

    /// Where a request has got to as Seerr has it now (`GET /request/{id}`): its own status, whatever's on
    /// the server.
    ///
    /// - Throws: `SeerrError.notAllowed` for someone else's, unless they can manage requests;
    ///   `.signedOut`, `.unreachable` or `.serverError`, which is 404 for one Seerr doesn't have;
    ///   `CancellationError` if the task is cancelled.
    public func requestStatus(_ id: MediaRequest.ID, session: SeerrSession) async throws -> MediaRequest.Status {
        let found = try await value(SeerrAPI.Request.self, of: request("request/\(id)", on: session.server.url), session: session)
        return MediaRequest.Status(of: found)
    }

    /// Approves or declines a request. Seerr answers 409 for one that isn't pending any more, so that one
    /// is asked for as it is. It turns away someone who can't manage requests with the same 403 as
    /// nobody signed in, so a turned-away session that Seerr still takes means that.
    private func decide(_ id: MediaRequest.ID, _ decision: String, session: SeerrSession) async throws -> MediaRequest.Status {
        do {
            let decided = try await value(SeerrAPI.Request.self, of: post("request/\(id)/\(decision)", on: session.server.url), session: session)
            return MediaRequest.Status(of: decided)
        } catch SeerrError.alreadyRequested {
            return try await requestStatus(id, session: session)
        } catch SeerrError.signedOut {
            // Throws `.signedOut` itself if Seerr doesn't take the session.
            _ = try await user(of: session)
            throw SeerrError.notAllowed(nil)
        }
    }

    // MARK: Pages

    /// One page of Seerr's requests (`GET /request`), newest first.
    private func requestPage(filter: String, skip: Int, take: Int, session: SeerrSession) async throws -> SeerrAPI.RequestPage {
        let query = [
            URLQueryItem(name: "take", value: String(take)),
            URLQueryItem(name: "skip", value: String(skip)),
            URLQueryItem(name: "filter", value: filter),
            URLQueryItem(name: "sort", value: "added"),
            URLQueryItem(name: "sortDirection", value: "desc"),
        ]
        return try await value(SeerrAPI.RequestPage.self, of: request("request", on: session.server.url, query: query), session: session)
    }

    /// At least `limit` declined requests from `start` among all of them, unless they run out first, and
    /// where among all of them the next page starts.
    private func declinedRequests(startingAt start: Int, limit: Int, session: SeerrSession) async throws -> (requests: [SeerrAPI.Request], next: Int?) {
        var declined: [SeerrAPI.Request] = []
        var skip = start
        while true {
            let page = try await requestPage(filter: SeerrAPI.requestFilter(for: nil), skip: skip, take: Self.declinedScanSize, session: session)
            declined += page.results.filter { $0.status == SeerrAPI.Request.declined }
            skip += page.results.count
            if page.results.isEmpty || skip >= (page.pageInfo?.results ?? skip) { return (declined, nil) }
            if declined.count >= limit { return (declined, skip) }
        }
    }

    /// How many of all the requests each page asks for while finding the declined ones.
    static let declinedScanSize = 100

    /// `requests`, each with what it asks for, asked for once per title, all at once. A title Seerr
    /// can't describe, such as one TMDb no longer has, leaves its request without one.
    private func describe(_ requests: [SeerrAPI.Request], region: String?, session: SeerrSession) async -> [MediaRequest] {
        let titles = Set(requests.compactMap(SeerrAPI.Title.init))
        let found = await withTaskGroup(of: (SeerrAPI.Title, MediaItem?).self) { group in
            for title in titles {
                group.addTask { (title, try? await self.item(title, region: region, session: session)) }
            }
            var found: [SeerrAPI.Title: MediaItem] = [:]
            for await (title, item) in group {
                found[title] = item
            }
            return found
        }
        return requests.map { request in
            MediaRequest(listed: request, item: SeerrAPI.Title(request).flatMap { found[$0] })
        }
    }

    /// A movie or a show, as a card shows it.
    private func item(_ title: SeerrAPI.Title, region: String?, session: SeerrSession) async throws -> MediaItem {
        switch title.kind {
        case .movie:
            let movie = try await value(SeerrAPI.MovieDetails.self, of: request("movie/\(title.tmdbID)", on: session.server.url), session: session)
            return MediaItem(movie, region: region)
        case .show:
            let show = try await value(SeerrAPI.ShowDetails.self, of: request("tv/\(title.tmdbID)", on: session.server.url), session: session)
            return MediaItem(show, region: region)
        }
    }
}

extension SeerrPermissions {
    /// Whether they may approve and decline requests: an admin, which allows everything, or someone with
    /// Manage Requests (`server/lib/permissions.ts`, `hasPermission`).
    public var canManageRequests: Bool {
        hasAny(of: [.manageRequests])
    }
}

extension SeerrAPI {
    /// `GET /request`'s `filter` for requests with `status`: Seerr's names for them. "all" lists every
    /// one, and there's none for declined requests.
    static func requestFilter(for status: MediaRequest.Status?) -> String {
        switch status {
        case .requested: "pending"
        case .approved, .downloading: "approved"
        case .available: "completed"
        case nil, .notRequested, .declined, .partiallyAvailable: "all"
        }
    }

    /// `GET /request`: a page of requests, and how many there are in all (`pageInfo.results`).
    struct RequestPage: Decodable {
        let pageInfo: PageInfo?
        let results: [Request]
    }

    /// `PageInfo`.
    struct PageInfo: Decodable {
        let results: Int?
    }

    /// `SeasonRequest`: a season a request for a show asks for.
    struct SeasonRequest: Decodable {
        let seasonNumber: Int
    }

    /// `TvDetails`, of `GET /tv/{tvId}`, as far as a card shows a show.
    struct ShowDetails: Decodable {
        let id: Int
        let name: String
        let overview: String?
        let posterPath: String?
        let backdropPath: String?
        /// "2008-01-20", or empty.
        let firstAirDate: String?
        let voteAverage: Double?
        let genres: [Named]?
        let contentRatings: ContentRatings?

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
    }

    /// What a request asks for: a movie or a show, by its TMDb ID, which are numbered apart.
    struct Title: Hashable, Sendable {
        enum Kind: Hashable, Sendable {
            case movie
            case show
        }

        let kind: Kind
        let tmdbID: Int

        init?(_ request: Request) {
            guard let tmdbID = request.media?.tmdbId else { return nil }
            self.tmdbID = tmdbID
            kind = request.type == "tv" ? .show : .movie
        }
    }
}

extension MediaRequest.Status {
    /// A request's own status, whatever's on the server, as a request for a show's next season is
    /// pending while its first ones are there: `.downloading`, with how much has arrived, while it's
    /// approved and the version it asks for, 4K or not, is downloading (`MediaInfo.downloadStatus`,
    /// which Seerr fills in as it loads the request's media).
    init(of request: SeerrAPI.Request) {
        let status = Self(request: request.status)
        guard status == .approved, let progress = request.media?.downloadProgress(is4K: request.is4k ?? false) else {
            self = status
            return
        }
        self = .downloading(progress: progress)
    }
}

extension MediaRequest {
    /// A request as Seerr lists it, for what it asks for: its own status, whatever's on the server, as
    /// a request for a show's next season is pending while its first ones are there.
    init(listed request: SeerrAPI.Request, item: MediaItem?) {
        self.init(
            id: String(request.id),
            status: Status(of: request),
            item: item,
            requestedBy: request.requestedBy?.name,
            requestedAt: request.createdAt.flatMap(seerrDate),
            seasons: (request.seasons ?? []).map(\.seasonNumber).sorted(),
            is4K: request.is4k ?? false
        )
    }
}

extension MediaItem {
    /// The identifier a show from Seerr has here: its TMDb ID, kept apart from any server's identifiers
    /// and from movies', which TMDb numbers separately.
    static func seerrShowID(tmdbID: Int) -> String {
        "seerr-tv-\(tmdbID)"
    }

    /// A show as its details describe it, as a card shows it.
    ///
    /// - Parameter region: the country whose content rating it shows, as an ISO 3166-1 code, falling
    ///   back on the US's.
    init(_ show: SeerrAPI.ShowDetails, region: String?) {
        self.init(
            id: Self.seerrShowID(tmdbID: show.id),
            name: show.name,
            kind: .series,
            overview: nonEmpty(show.overview),
            productionYear: year(of: show.firstAirDate),
            officialRating: certification(of: show, in: region),
            communityRating: rating(show.voteAverage),
            genres: (show.genres ?? []).compactMap(\.name),
            images: tmdbImages(poster: show.posterPath, backdrop: show.backdropPath),
            primaryImageAspectRatio: tmdbPosterAspectRatio,
            premiereDate: day(of: show.firstAirDate),
            tmdbID: show.id,
            isOnServer: false
        )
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

/// One of Seerr's times, "2020-09-12T10:00:27.000Z".
private func seerrDate(_ text: String) -> Date? {
    (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text))
}
