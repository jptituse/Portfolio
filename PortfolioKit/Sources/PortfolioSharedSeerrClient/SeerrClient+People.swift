import Foundation
import PortfolioShared

extension SeerrClient {
    /// The movies TMDb credits the person `personID` on as `kind`, most popular first, each once, as
    /// cards show them, marked as not on the server: those they're in for `.actor` or `.guestStar`, and
    /// for a crew member's kind, those whose job is that kind's, such as "Director" for `.director`.
    /// From everything TMDb credits them on (`GET /person/{id}/combined_credits`), shows left out. Seerr
    /// leaves out adult ones; this leaves out those Seerr has seen on its own media server and blocklisted
    /// ones, as its suggestions do. Seerr doesn't know which are on the media server the person watches.
    ///
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`; `CancellationError` if the
    ///   task is cancelled.
    ///
    /// - Parameter genreNames: TMDb's movie genres' names, by ID, as for
    ///   `suggestedMovies(like:genreNames:session:)`.
    public func movies(creditedTo personID: Int, as kind: Credit.Kind, genreNames: [Int: String] = [:], session: SeerrSession) async throws -> [MediaItem] {
        let credits = try await value(SeerrAPI.CombinedCredits.self, of: request("person/\(personID)/combined_credits", on: session.server.url), session: session)
        let credited: [SeerrAPI.PersonCredit] = switch kind {
        case .actor, .guestStar: credits.cast ?? []
        default: (credits.crew ?? []).filter { $0.job.flatMap(creditKind) == kind }
        }
        var listed: Set<Int> = []
        return credited
            .filter { $0.movie?.isOffered ?? false }
            .sorted { ($0.popularity ?? 0) > ($1.popularity ?? 0) }
            .compactMap { credit in listed.insert(credit.id).inserted ? credit.movie.map { MediaItem($0, genreNames: genreNames) } : nil }
    }
}
