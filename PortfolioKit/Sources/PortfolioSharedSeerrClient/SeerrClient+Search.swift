import Foundation
import PortfolioShared

extension SeerrClient {
    /// How many pages of what a search finds are asked for, all at once: as many as Seerr's own web app
    /// shows before it's scrolled (`initialSize` in `useDiscover.ts`), each of TMDb's 20.
    public static let searchPages = 3

    /// The movies whose titles match `term`, the best matches first, as Seerr finds them (`GET /search`,
    /// TMDb's multi search, without adult titles): its first `searchPages` pages, asked all at once,
    /// joined in order, each movie once. Seerr lists them as TMDb does, so a page can repeat a movie an
    /// earlier one had.
    ///
    /// Each is as a poster shows it, marked as not on the server, with its genres named from `genres`
    /// (TMDb's movie genres, as `movieGenres(session:)` lists them), so they can be filtered by name, and
    /// with whether it's one to offer someone to ask for: not on Seerr's own media server, not
    /// blocklisted, and not adult. Each is kept whatever Seerr has of it, so one on the server can be
    /// found there. What TMDb finds besides, shows, people and collections, is left out, so there can be
    /// fewer than the pages hold, or none. Seerr reads a few forms of `term` as asking for something else,
    /// such as "tmdb:603" for the title with that TMDb ID, which it answers the same on every page.
    ///
    /// Without `genres`, Seerr's are asked for alongside the pages and given back, to be kept for the next
    /// search; nil if Seerr couldn't say.
    ///
    /// The term goes as Seerr's own web app sends it (`encodeURIExtraParams` in `useDiscover.ts`): with
    /// all but letters, digits and `-_.~'` percent-encoded, so a "+" isn't read as a space.
    ///
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`, if any page can't be had;
    ///   `CancellationError` if the task is cancelled.
    public func searchMovies(
        matching term: String,
        genres known: [Genre]? = nil,
        session: SeerrSession
    ) async throws -> (movies: [(movie: MediaItem, isOffered: Bool)], genres: [Genre]?) {
        async let asked = known == nil ? (try? await movieGenres(session: session)) : nil
        // As they came, read once they're all here.
        let answers = try await withThrowingTaskGroup(of: (page: Int, answer: (data: Data, status: Int)).self) { group in
            for page in 1...Self.searchPages {
                group.addTask { (page, try await answer(to: searchRequest(for: term, page: page, on: session), session: session)) }
            }
            return try await group.reduce(into: [Int: (data: Data, status: Int)]()) { $0[$1.page] = $1.answer }
        }
        let pages = try (1...Self.searchPages).compactMap { page in
            try answers[page].map { try Self.decoded(SeerrAPI.MoviePage.self, from: $0) }
        }
        let genres: [Genre]?
        if let known { genres = known } else { genres = await asked }
        let names = (genres ?? []).reduce(into: [Int: String]()) { names, genre in
            if let id = Int(genre.id) { names[id] = genre.name }
        }
        var listed: Set<Int> = []
        let movies = pages.flatMap(\.results)
            .filter { listed.insert($0.id).inserted }
            .map { (movie: MediaItem($0, genreNames: names), isOffered: $0.isOffered) }
        return (movies, known == nil ? genres : nil)
    }

    /// `GET /search` for `term`'s `page`, its query encoded as Seerr's web app encodes it.
    private func searchRequest(for term: String, page: Int, on session: SeerrSession) -> URLRequest {
        var request = request("search", on: session.server.url)
        if let url = request.url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.percentEncodedQueryItems = [
                URLQueryItem(name: "query", value: term.addingPercentEncoding(withAllowedCharacters: Self.queryValueCharacters)),
                URLQueryItem(name: "page", value: String(page)),
            ]
            request.url = components.url
        }
        return request
    }

    /// What's left as it is in a value of a search's query, as `encodeURIComponent` leaves it, but for
    /// "!*()", which Seerr's web app encodes too.
    private static let queryValueCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~'")
}
