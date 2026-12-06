import Foundation
import JellyfinAPI
import PortfolioShared

extension JellyfinServerClient {
    /// The server's recommendations of movies for the user, from what they've watched and like, in its
    /// order: up to `categoryLimit` of them, each of up to `itemLimit` movies.
    ///
    /// Jellyfin makes them from the movies the user played most recently and those they like, taking
    /// them in turn (two like movies played recently, two like movies they like, then one by a director
    /// and one with an actor from those played recently) until it has `categoryLimit`, and lists them in
    /// that order of kind. Only movies are kept: a server that includes external content in suggestions
    /// can add trailers and TV programs. A recommendation left with none, or listed twice, is left out.
    ///
    /// - Throws: `JellyfinError.unauthorized` if the server no longer accepts the session,
    ///   `.unreachable` or `.serverError`; `CancellationError` if the task is cancelled.
    public func movieRecommendations(for session: UserSession, categoryLimit: Int, itemLimit: Int) async throws -> [Recommendation] {
        let parameters = Paths.GetMovieRecommendationsParameters(
            userID: session.user.id,
            fields: Self.cardFields,
            categoryLimit: categoryLimit,
            itemLimit: itemLimit
        )
        let result = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.getMovieRecommendations(parameters: parameters)).value
        }
        var listed: Set<Recommendation.ID> = []
        return result.compactMap(Recommendation.init).filter { listed.insert($0.id).inserted }
    }

    /// The movies the user has watched, the most recently played first, up to `limit`: which, and when
    /// and how many times each was played, without their artwork or anything a taste weighs. It's
    /// little to ask for, to tell whether that's changed.
    ///
    /// - Throws: as `movieRecommendations(for:categoryLimit:itemLimit:)`.
    public func watchedMovies(for session: UserSession, limit: Int) async throws -> [MediaItem] {
        var parameters = watchedMovieParameters(for: session, limit: limit)
        parameters.enableImages = false
        let result = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.getItems(parameters: parameters)).value
        }
        return (result.items ?? []).compactMap(MediaItem.init)
    }

    /// As `watchedMovies(for:limit:)`, each with what a taste weighs of it (`Taste`): its genres, who's in
    /// it and made it, its studios, and its file, for its audio's language.
    ///
    /// - Throws: as `movieRecommendations(for:categoryLimit:itemLimit:)`.
    public func watchedMoviesWithDetails(for session: UserSession, limit: Int) async throws -> [(item: MediaItem, details: MediaItemDetails)] {
        var parameters = watchedMovieParameters(for: session, limit: limit)
        parameters.fields = Self.tasteFields
        parameters.enableImages = false
        return try await moviesWithDetails(parameters, session: session)
    }

    /// Movies the user hasn't watched, crediting any of `people` (by their identifiers), the best rated
    /// first, up to `limit`, each as its card shows it, with what a taste weighs of it. None without
    /// anyone to look for.
    ///
    /// - Throws: as `movieRecommendations(for:categoryLimit:itemLimit:)`.
    public func unwatchedMovies(for session: UserSession, featuring people: [String], limit: Int) async throws -> [(item: MediaItem, details: MediaItemDetails)] {
        guard !people.isEmpty else { return [] }
        var parameters = unwatchedMovieParameters(for: session, limit: limit)
        parameters.personIDs = people
        return try await moviesWithDetails(parameters, session: session)
    }

    /// Movies the user hasn't watched in any of `genres` (by name), the best rated first, up to `limit`,
    /// each as its card shows it, with what a taste weighs of it. None without a genre to look in.
    ///
    /// - Throws: as `movieRecommendations(for:categoryLimit:itemLimit:)`.
    public func unwatchedMovies(for session: UserSession, inGenres genres: [String], limit: Int) async throws -> [(item: MediaItem, details: MediaItemDetails)] {
        guard !genres.isEmpty else { return [] }
        var parameters = unwatchedMovieParameters(for: session, limit: limit)
        parameters.genres = genres
        return try await moviesWithDetails(parameters, session: session)
    }

    /// The movies `parameters` ask for, each with its details.
    private func moviesWithDetails(_ parameters: Paths.GetItemsParameters, session: UserSession) async throws -> [(item: MediaItem, details: MediaItemDetails)] {
        let result = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.getItems(parameters: parameters)).value
        }
        return (result.items ?? []).compactMap { dto in
            MediaItem(dto).map { (item: $0, details: MediaItemDetails(dto)) }
        }
    }

    /// The user's watched movies, the most recently played first.
    private func watchedMovieParameters(for session: UserSession, limit: Int) -> Paths.GetItemsParameters {
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.user.id
        parameters.includeItemTypes = [.movie]
        parameters.isRecursive = true
        parameters.isPlayed = true
        parameters.sortBy = [.datePlayed, .sortName]
        parameters.sortOrder = [.descending, .ascending]
        parameters.limit = limit
        parameters.enableUserData = true
        return parameters
    }

    /// The user's unwatched movies, the best rated first, as cards show them, with what a taste weighs.
    private func unwatchedMovieParameters(for session: UserSession, limit: Int) -> Paths.GetItemsParameters {
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.user.id
        parameters.includeItemTypes = [.movie]
        parameters.isRecursive = true
        parameters.isPlayed = false
        parameters.sortBy = [.communityRating, .sortName]
        parameters.sortOrder = [.descending, .ascending]
        parameters.limit = limit
        parameters.fields = Self.cardFields + Self.tasteFields.filter { !Self.cardFields.contains($0) }
        parameters.enableImages = true
        parameters.imageTypeLimit = 1
        parameters.enableImageTypes = Self.cardImageTypes
        parameters.enableUserData = true
        return parameters
    }

    /// The fields a taste weighs (`Taste`): genres, people, studios, and the file, for its audio's
    /// language.
    static let tasteFields: [ItemFields] = [.genres, .people, .studios, .mediaSources]
}

extension Recommendation {
    /// A recommendation as Jellyfin makes it: its kind, the movie or person it's from, and its items, of
    /// which only movies are kept. Nil without a movie or person to say it's from, or any movies.
    init?(_ dto: RecommendationDto) {
        guard let name = dto.baselineItemName, !name.isEmpty, let type = dto.recommendationType else { return nil }
        let reason: Reason = switch type {
        case .similarToRecentlyPlayed: .watched(movieID: dto.categoryID, name: name)
        case .similarToLikedItem: .liked(movieID: dto.categoryID, name: name)
        case .hasDirectorFromRecentlyPlayed, .hasLikedDirector: .directedBy(name: name)
        case .hasActorFromRecentlyPlayed, .hasLikedActor: .starring(name: name)
        }
        let movies = (dto.items ?? []).compactMap(MediaItem.init).filter { $0.kind == .movie }
        guard !movies.isEmpty else { return nil }
        self.init(reason: reason, items: movies)
    }
}
