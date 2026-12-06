import Foundation
import PortfolioShared

extension SeerrClient {
    /// Movies Seerr suggests for someone who watched the movie `tmdbID`, from TMDb: its recommendations
    /// (`/movie/{id}/recommendations`), then its similar movies (`/movie/{id}/similar`), each once, as
    /// cards show them, marked as not on the server. Seerr doesn't know which are on the media server
    /// the person watches; it leaves out those it has seen there itself, blocklisted ones and adult
    /// ones. If one of the two lists fails, the other's are suggested.
    ///
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`, if both fail;
    ///   `CancellationError` if the task is cancelled.
    public func suggestedMovies(like tmdbID: Int, session: SeerrSession) async throws -> [MediaItem] {
        async let recommended = result { try await movies("movie/\(tmdbID)/recommendations", session: session) }
        async let similar = result { try await movies("movie/\(tmdbID)/similar", session: session) }
        let lists = await [recommended, similar]
        if case .failure(let error) = lists[0], case .failure = lists[1] {
            throw error
        }
        var listed: Set<Int> = []
        return lists.flatMap { (try? $0.get()) ?? [] }
            .filter { movie in
                let status = movie.mediaInfo?.status
                return movie.adult != true
                    && ![SeerrAPI.MediaInfo.available, SeerrAPI.MediaInfo.partiallyAvailable, SeerrAPI.MediaInfo.blocklisted].contains(status)
                    && listed.insert(movie.id).inserted
            }
            .map(MediaItem.init)
    }

    private func result<Value>(_ operation: () async throws -> Value) async -> Result<Value, any Error> {
        do {
            return .success(try await operation())
        } catch {
            return .failure(error)
        }
    }

    /// The first page of one of Seerr's lists of movies.
    private func movies(_ path: String, session: SeerrSession) async throws -> [SeerrAPI.MovieResult] {
        let request = request(path, on: session.server.url, query: [URLQueryItem(name: "page", value: "1")])
        return try await value(SeerrAPI.MovieResults.self, of: request, session: session).results
    }

    /// The movie `tmdbID` as Seerr describes it, for whoever's signed in: as a full-screen card shows it,
    /// with where asking for it has got to (`MediaItem.requestStatus`), and what its page shows beyond
    /// that (`/movie/{id}`), with Rotten Tomatoes' critics' score where Seerr finds one
    /// (`/movie/{id}/ratings`, asked alongside: the page goes without it if Seerr can't say).
    ///
    /// - Parameter region: the country whose content rating it shows, as an ISO 3166-1 code, falling
    ///   back on the US's.
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`; `CancellationError` if the
    ///   task is cancelled.
    public func movie(
        _ tmdbID: Int,
        region: String? = Locale.current.region?.identifier,
        session: SeerrSession
    ) async throws -> (item: MediaItem, details: MediaItemDetails) {
        async let ratings = try? await value(SeerrAPI.Ratings.self, of: request("movie/\(tmdbID)/ratings", on: session.server.url), session: session)
        let movie = try await value(SeerrAPI.MovieDetails.self, of: request("movie/\(tmdbID)", on: session.server.url), session: session)
        return (MediaItem(movie, region: region), MediaItemDetails(movie, ratings: await ratings))
    }

    /// When the movie `tmdbID` first came out to watch at home, for whoever's signed in: its earliest
    /// digital or disc release in any country, as its details list its releases (`/movie/{id}`), nil if
    /// they list none. For deciding whether to suggest it, without its Rotten Tomatoes score, which
    /// `movie(_:region:session:)` waits for and Seerr looks up on Rotten Tomatoes as it's asked.
    ///
    /// - Throws: as `movie(_:region:session:)`.
    public func homeReleaseDate(ofMovie tmdbID: Int, session: SeerrSession) async throws -> Date? {
        homeRelease(of: try await value(SeerrAPI.MovieDetails.self, of: request("movie/\(tmdbID)", on: session.server.url), session: session))
    }

    /// Where asking for the movie `tmdbID` has got to, for whoever's signed in, as its details say
    /// (`/movie/{id}`), with how much has arrived while it downloads: for following a request along
    /// without reading the rest of the movie again.
    ///
    /// - Throws: as `movie(_:region:session:)`.
    public func requestStatus(ofMovie tmdbID: Int, session: SeerrSession) async throws -> MediaRequest.Status {
        let movie = try await value(SeerrAPI.MovieRecord.self, of: request("movie/\(tmdbID)", on: session.server.url), session: session)
        return MediaRequest.Status(movie.mediaInfo)
    }

    /// Asks Seerr to add the movie `tmdbID` to its media server, as whoever's signed in, with what they
    /// chose (`options`): its 4K version, or a server, quality profile and root folder of its own. Without
    /// options, Seerr asks for the standard version, on its defaults. Seerr approves it at once for someone
    /// allowed to approve their own requests.
    ///
    /// - Throws: `SeerrError.alreadyRequested`; `.notAllowed` with Seerr's reason, such as an account
    ///   that can't request movies, or their 4K versions, has used up its requests for now, or a movie
    ///   that's blocklisted; `.signedOut`, `.unreachable` or `.serverError`; `CancellationError` if the
    ///   task is cancelled.
    public func requestMovie(_ tmdbID: Int, options: MovieRequestOptions? = nil, session: SeerrSession) async throws -> MediaRequest {
        let body = try JSONSerialization.data(withJSONObject: Self.movieRequestBody(tmdbID, options: options))
        let request = try await value(SeerrAPI.Request.self, of: post("request", on: session.server.url, body: body), session: session)
        return MediaRequest(request)
    }

    /// A request as Seerr has it now. Someone can see their own requests.
    ///
    /// - Throws: `SeerrError.notAllowed` for someone else's, `.signedOut`, `.unreachable` or
    ///   `.serverError`, which is 404 for one Seerr doesn't have; `CancellationError` if the task is
    ///   cancelled.
    public func request(_ id: MediaRequest.ID, session: SeerrSession) async throws -> MediaRequest {
        let request = try await value(SeerrAPI.Request.self, of: request("request/\(id)", on: session.server.url), session: session)
        return MediaRequest(request)
    }
}
