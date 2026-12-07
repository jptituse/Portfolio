import Observation
import PortfolioShared
import PortfolioSharedSeerrClient

/// Where requests for movies and shows beyond the server have got to, as the request service last said,
/// from whichever ask: a list of its suggestions, a movie's or a show's own page, or a request made here,
/// and for a show, each of its seasons. Cards show it over what their movie was loaded with, so
/// requesting a movie from its card turns every poster of it to "Requested" at once, wherever it is,
/// without loading their rows again, which would rebuild them around what's open.
///
/// It also keeps the logos TMDb has for them (`logo(for:)`), which the request service's answers leave
/// out, so each is asked once for the profile's session, whichever card asks.
@MainActor
@Observable
public final class MediaRequestUpdates {
    private var statuses: [MediaItem.ID: MediaRequest.Status] = [:]
    /// Where asking for each season of a show beyond the server has got to, by the show, from its page
    /// and requests made here: a list of shows doesn't say.
    private var seasonStatuses: [MediaItem.ID: MediaRequest.SeasonStatuses] = [:]
    /// The movies of each collection beyond the server whose movies are known, by the collection's
    /// identifier, whose statuses sum to the collection's (`record(collection:movies:)`).
    private var collectionMovies: [MediaItem.ID: [MediaItem]] = [:]

    /// TMDb's logo for each title asked about: its path, or nil for one TMDb has none for.
    @ObservationIgnored private var logos: [TMDbTitle: String?] = [:]
    /// Asking TMDb for a title's logo, shared by whoever asks meanwhile.
    @ObservationIgnored private var findingLogos: [TMDbTitle: Task<String??, Never>] = [:]
    /// Where logos come from: TMDb, through the device's key (`MovieRequests`). Without it, none are
    /// asked for.
    @ObservationIgnored var logoSource: LogoSource?

    public init() {}

    /// Asks for logos.
    struct LogoSource {
        /// Whether logos can be asked for now: there's a key, and TMDb hasn't turned it down.
        var isAvailable: @MainActor () -> Bool
        /// A title's logo: its path, nil wrapped if it has none, or nil if it couldn't be asked.
        var find: @MainActor (TMDbTitle) async -> String??
    }

    /// Where asking for `item` has got to: as the service last said, else as it was loaded with. Nil
    /// for an item on the server, or where nothing's known.
    public func status(for item: MediaItem) -> MediaRequest.Status? {
        guard !item.isOnServer else { return nil }
        if let movies = collectionMovies[item.id] { return collectionStatus(of: movies) }
        return statuses[item.id] ?? item.requestStatus
    }

    /// Records where asking for an item has got to, as the service has just said.
    public func update(_ status: MediaRequest.Status, for item: MediaItem.ID) {
        if statuses[item] != status { statuses[item] = status }
    }

    /// Where asking for each of `show`'s seasons has got to, as the service last said: nil until its page
    /// has asked, or for a show on the server.
    public func seasons(for show: MediaItem) -> MediaRequest.SeasonStatuses? {
        guard !show.isOnServer else { return nil }
        return seasonStatuses[show.id]
    }

    /// Records where asking for each of a show's seasons has got to, as the service has just said.
    public func update(_ seasons: MediaRequest.SeasonStatuses, for show: MediaItem.ID) {
        if seasonStatuses[show] != seasons { seasonStatuses[show] = seasons }
    }

    /// Records where asking for each of `items` has got to, as a list the service just sent says: all at
    /// once, so the cards showing them are drawn again once, and only if anything changed.
    func record(_ items: [MediaItem]) {
        var updated = statuses
        for item in items where !item.isOnServer {
            if let status = item.requestStatus { updated[item.id] = status }
        }
        if updated != statuses { statuses = updated }
    }

    // MARK: Collections

    /// Records the movies of the collection `collection`, beyond the server: its own movies on the server
    /// (`MediaItem.isOnServer`), and the rest, the request service's, with where asking for each has got
    /// to, which `record(_:)` takes on. From then on, where asking for the collection has got to sums
    /// theirs as it is (`MediaRequest.Status(summing:)`), so a movie of it requested anywhere moves every
    /// poster of the collection along too.
    func record(collection: MediaItem.ID, movies: [MediaItem]) {
        record(movies)
        if collectionMovies[collection] != movies { collectionMovies[collection] = movies }
    }

    /// The movies of the collection `collection` beyond the server, as last recorded, in its order: nil
    /// until they're known.
    func movies(ofCollection collection: MediaItem.ID) -> [MediaItem]? {
        collectionMovies[collection]
    }

    /// Where asking for a collection has got to: its movies', those on the server counting as there.
    private func collectionStatus(of movies: [MediaItem]) -> MediaRequest.Status {
        MediaRequest.Status(summing: movies.map { $0.isOnServer ? .available : statuses[$0.id] ?? $0.requestStatus ?? .notRequested })
    }

    // MARK: Logos

    /// The logo already known for `item`, beyond the server: its path, or nil wrapped for one TMDb has
    /// none for. Nil if it isn't known.
    func knownLogo(for item: MediaItem) -> String?? {
        guard !item.isOnServer, let title = TMDbTitle(item) else { return nil }
        return logos[title]
    }

    /// Whether `item`'s logo can be asked for: it's beyond the server, with a TMDb ID, and there's a key.
    func canFindLogo(for item: MediaItem) -> Bool {
        !item.isOnServer && TMDbTitle(item) != nil && logoSource?.isAvailable() == true
    }

    /// `item`'s logo, beyond the server: as known, else asked of TMDb, once however many ask meanwhile,
    /// and kept, even when it has none. Nil if it has none, or it can't be asked: then nothing is asked.
    func logo(for item: MediaItem) async -> String? {
        guard !item.isOnServer, let title = TMDbTitle(item) else { return nil }
        if let known = logos[title] { return known }
        if let finding = findingLogos[title] { return await finding.value ?? nil }
        guard let logoSource, logoSource.isAvailable() else { return nil }
        let finding = Task { await logoSource.find(title) }
        findingLogos[title] = finding
        let found = await finding.value
        findingLogos[title] = nil
        // Only what TMDb said is kept: one it couldn't say for is asked again the next time.
        if let found { logos[title] = found }
        return found ?? nil
    }
}
