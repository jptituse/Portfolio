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

    /// Movies the user hasn't watched in `genre` (by its identifier), the best rated first, up to
    /// `limit`, as cards show them. For Home's row of a genre the profile watches movies in most.
    ///
    /// - Throws: as `movieRecommendations(for:categoryLimit:itemLimit:)`.
    public func unwatchedMovies(in genre: Genre, for session: UserSession, limit: Int) async throws -> [MediaItem] {
        try await bestRated(.movie, in: genre, for: session, limit: limit)
    }

    /// Shows the user hasn't watched all of in `genre` (by its identifier), the best rated first, up to
    /// `limit`, as cards show them. For Home's row of a genre the profile watches shows in most. Jellyfin
    /// takes a show as unwatched while it has an episode the user hasn't watched, when shows are all
    /// that's asked for.
    ///
    /// - Throws: as `movieRecommendations(for:categoryLimit:itemLimit:)`.
    public func unwatchedShows(in genre: Genre, for session: UserSession, limit: Int) async throws -> [MediaItem] {
        try await bestRated(.series, in: genre, for: session, limit: limit)
    }

    /// Movies the user hasn't watched that `personID` is credited on as `kind`, directing (`.director`) or
    /// acting (anything else), the best rated first, up to `limit`, as cards show them. For Home's rows of
    /// the people the profile watches most. The server is asked for the person's credits of that type
    /// (`PersonTypes`, as Jellyfin's API describes it; unchecked against a server).
    ///
    /// - Throws: as `movieRecommendations(for:categoryLimit:itemLimit:)`.
    public func unwatchedMovies(crediting personID: String, as kind: Credit.Kind, for session: UserSession, limit: Int) async throws -> [MediaItem] {
        try await bestRated(.movie, for: session, limit: limit) { parameters in
            parameters.personIDs = [personID]
            parameters.personTypes = [kind == .director ? "Director" : "Actor"]
        }
    }

    /// The items of `kind` the user hasn't watched in `genre`, the best rated first, as cards show them.
    private func bestRated(_ kind: BaseItemKind, in genre: Genre, for session: UserSession, limit: Int) async throws -> [MediaItem] {
        try await bestRated(kind, for: session, limit: limit) { $0.genreIDs = [genre.id] }
    }

    /// The best-rated items of `kind` the user hasn't watched, up to `limit`, as cards show them, of
    /// those `filter` asks for.
    private func bestRated(
        _ kind: BaseItemKind,
        for session: UserSession,
        limit: Int,
        filter: (inout Paths.GetItemsParameters) -> Void
    ) async throws -> [MediaItem] {
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.user.id
        parameters.includeItemTypes = [kind]
        parameters.isRecursive = true
        parameters.isPlayed = false
        filter(&parameters)
        parameters.sortBy = [.communityRating, .sortName]
        parameters.sortOrder = [.descending, .ascending]
        parameters.limit = limit
        parameters.fields = Self.cardFields
        parameters.enableImages = true
        parameters.imageTypeLimit = 1
        parameters.enableImageTypes = Self.cardImageTypes
        parameters.enableUserData = true
        let result = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.getItems(parameters: parameters)).value
        }
        return (result.items ?? []).compactMap(MediaItem.init)
    }

    /// The episodes the user has watched, the most recently played first, up to `limit`: the show each is
    /// of (`EpisodeInfo.seriesID`) and when it was played, without their artwork. For what shows they
    /// watch (`ShowTaste`).
    ///
    /// - Throws: as `movieRecommendations(for:categoryLimit:itemLimit:)`.
    public func watchedEpisodes(for session: UserSession, limit: Int) async throws -> [MediaItem] {
        var parameters = Paths.GetItemsParameters()
        parameters.userID = session.user.id
        parameters.includeItemTypes = [.episode]
        parameters.isRecursive = true
        parameters.isPlayed = true
        parameters.sortBy = [.datePlayed, .sortName]
        parameters.sortOrder = [.descending, .ascending]
        parameters.limit = limit
        parameters.enableImages = false
        parameters.enableUserData = true
        parameters.enableTotalRecordCount = false
        let result = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.getItems(parameters: parameters)).value
        }
        return (result.items ?? []).compactMap(MediaItem.init)
    }

    /// The genres of the items with `ids` the user can see, by each item's identifier, with the server's
    /// identifiers for them (`GenreItems`), which find more items in them: a show's, say, which a server
    /// can name apart from a movie's. Asked `showsAskedTogether` at a time.
    ///
    /// - Throws: as `movieRecommendations(for:categoryLimit:itemLimit:)`.
    public func genres(of ids: [MediaItem.ID], for session: UserSession) async throws -> [MediaItem.ID: [Genre]] {
        var found: [MediaItem.ID: [Genre]] = [:]
        for start in stride(from: 0, to: ids.count, by: Self.showsAskedTogether) {
            var parameters = Paths.GetItemsParameters()
            parameters.userID = session.user.id
            parameters.ids = Array(ids[start..<min(ids.count, start + Self.showsAskedTogether)])
            parameters.fields = [.genres]
            parameters.enableImages = false
            parameters.enableUserData = false
            parameters.enableTotalRecordCount = false
            let result = try await perform(.request) {
                try await makeClient(url: session.server.url, accessToken: session.accessToken)
                    .send(Paths.getItems(parameters: parameters)).value
            }
            for item in result.items ?? [] {
                guard let id = item.id else { continue }
                found[id] = (item.genreItems ?? []).compactMap { pair in
                    guard let genreID = pair.id, let name = pair.name, !name.isEmpty else { return nil }
                    return Genre(id: genreID, name: name)
                }
            }
        }
        return found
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
