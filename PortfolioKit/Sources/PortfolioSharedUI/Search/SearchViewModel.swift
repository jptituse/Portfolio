import CoreGraphics
import Foundation
import Observation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// Search: what the profile's server has whose title, or for people whose name, matches what's typed,
/// in the chosen filter (`SearchFilter`), updating as it's typed. Top Results is a grid of movies, shows,
/// music videos and collections together, with the episodes and people found in rows below it; a kind's
/// filter is a grid of that kind; a genre's, a grid of what's in it. The genres are the server's. Only
/// the filters with anything in them show, as Top Results finds them for the text (`availability`), so
/// searching another filter asks Top Results too, once per text.
///
/// While the request service (Seerr) is available to the profile, it finds titles beyond the server for
/// the text too (`requests`), movies, shows and collections of movies mixed, which can be requested: a
/// row of them right after Top Results' grid, before its episodes and people, a row of those
/// in a genre, by name, after the genre's grid, and a filter of their own, whose grid they are. It's asked once per text, alongside the server but apart from it, so
/// the server's answer never waits for it and choosing another filter doesn't cut it short; what it finds
/// shows once it has answered, while the text is still what it was asked for, and it's given up on after
/// `requestsTimeout`. Meanwhile its row, or its filter's grid, holds its place with placeholders, so what
/// it finds moves nothing as it comes, and Search says nothing matches only once both have answered with
/// nothing. What it found for the last text stays until what it finds for the next replaces it, as the
/// server's results do. Titles on the server it finds never join its row (the owner's call: "Don't show
/// available ones if they already got matched by the top results"): those the server's own search missed,
/// such as one TMDb knows by another title, join the server's grid after its own, as the server's items,
/// in Top Results and a genre's filter, and the movies in Movies and the shows in TV Shows. A collection
/// the profile has all of on the server never joins it either, and the server's own collection shows
/// where its search found it; one it has some of is in the row, for the rest. Collections beyond the
/// server stay in their row and filter, as movies and shows beyond it do, so Collections lists the
/// server's own. While the profile hides adult content, what the service found that is, is left out as
/// it's shown (`MovieRequestSearch.shown`), so turning that on or off shows at once. The service gives
/// them the best matches first, then the best rated, by ratings weighed by how many gave them
/// (`SearchRanking`), and only those that make Search's cut, in every filter, whatever else is found
/// (the owner's call): rated by enough people, and then rated well enough, what's typed, or not out long
/// (`SearchRanking.makesTheCut(_:for:now:)`).
///
/// Each change to the text waits a moment for the next key (`typingPause`), then asks the server for
/// the chosen filter, a newer search cancelling one on its way. What was found stays until the next
/// answer arrives, so nothing blanks while typing; clearing the text clears it at once. A filter is
/// chosen once focus rests on it (`settleDelay`), or at once when it's selected, and searched at once;
/// what each filter found for the text is kept, so going back to one shows it at once. The searches are
/// the view model's own, not a view's task's.
@MainActor
@Observable
public final class SearchViewModel {
    /// What's typed in the search field. Changing it searches once typing pauses.
    public var text = "" {
        didSet { if text != oldValue { textChanged() } }
    }
    /// The filter chosen: the one showing, or about to once its search is answered.
    public private(set) var chosenFilter = SearchFilter.topResults
    /// The server's genres, each a filter after the kinds'.
    public private(set) var genres: [Genre] = []
    /// What the server found for the last search it answered.
    public private(set) var results = SearchResults()
    /// What Top Results found for the text showing, which says which filters have anything in them.
    private(set) var availability: SearchResults?
    /// The titles beyond the server the request service found for `beyondServerTerm`, the best first.
    private(set) var foundBeyondServer: [MediaItem] = []
    /// The titles on the server the request service found for `beyondServerTerm`, as the server has them.
    private(set) var foundOnServer: [MediaItem] = []
    /// What `foundBeyondServer` and `foundOnServer` were found for: nil until the service has answered, or
    /// once it couldn't.
    private(set) var beyondServerTerm: String?
    /// The request service finding what it has for a term, on its own, apart from the server's search.
    private var findingBeyondServer: (term: String, task: Task<Void, Never>)?
    /// What `results` were found for, or nil before any search, or once the text is cleared.
    public private(set) var resultsTerm: String?
    /// The filter `results` were found in.
    public private(set) var resultsFilter = SearchFilter.topResults
    /// Why the last search failed, if it did.
    public private(set) var failure: String?
    /// Where the items' artwork and people's pictures come from: the profile's server, and the request
    /// service's for the titles beyond it.
    public let images: (any MediaImageResolver)?

    @ObservationIgnored private let client: JellyfinServerClient
    @ObservationIgnored private let session: UserSession?
    @ObservationIgnored private let userDataUpdates: UserDataUpdates?
    /// The request service, which finds titles beyond the server. Without it, Search is the server's
    /// alone.
    @ObservationIgnored private let requests: MovieRequestSearch?
    /// Read for `showsRanking`, which follows it, since it's observable.
    @ObservationIgnored private let devicePreferences: DevicePreferences?

    /// Whether each title beyond the server shows how Search ranked it (`rankingDetails(of:)`): Settings'
    /// Developer › Search Ranking.
    public var showsRanking: Bool {
        devicePreferences?.showsSearchRanking ?? false
    }

    /// How Search ranked `title`, beyond the server, against what it was searched for, and why it makes
    /// the cut, for Developer's Search Ranking.
    public func rankingDetails(of title: MediaItem) -> String {
        SearchRankingDetails.label(for: title, term: resultsTerm ?? text)
    }
    @ObservationIgnored private let requestsTimeout: Duration
    @ObservationIgnored private let typingPause: Duration
    @ObservationIgnored private let settleDelay: Duration
    @ObservationIgnored private let limit: Int
    @ObservationIgnored private let rowLimit: Int
    /// The search waiting for typing to pause, or on its way to the server or the request service, with
    /// what it's for.
    @ObservationIgnored private var searching: (term: String, filter: SearchFilter, task: Task<Void, Never>)?
    /// Focus resting on a filter, before it's chosen.
    @ObservationIgnored private var settling: Task<Void, Never>?
    @ObservationIgnored private var genresLoad: Task<Void, Never>?
    /// What each filter found on the server for `foundTerm`.
    @ObservationIgnored private var found: [SearchFilter: SearchResults] = [:]
    @ObservationIgnored private var foundTerm: String?
    @ObservationIgnored private var cards: [MediaItem.ID: MediaCardViewModel] = [:]
    /// The sizes artwork is fetched at, in pixels: a poster, a still, the screen and a logo.
    @ObservationIgnored private var artworkSizes: (poster: CGSize, still: CGSize, screen: CGSize, logo: CGSize)?

    /// - Parameters:
    ///   - requests: the request service, for the open profile, which finds titles beyond the server.
    ///     Without it, Search is the server's alone.
    ///   - requestsTimeout: how long Search gives the request service to answer before giving up on it.
    ///   - devicePreferences: this device's settings, for Developer's Search Ranking.
    init(
        client: JellyfinServerClient,
        session: UserSession?,
        userDataUpdates: UserDataUpdates? = nil,
        requests: MovieRequestSearch? = nil,
        devicePreferences: DevicePreferences? = nil,
        requestsTimeout: Duration = SearchViewModel.requestsTimeout,
        typingPause: Duration = .milliseconds(300),
        settleDelay: Duration = .milliseconds(100),
        limit: Int = 60,
        rowLimit: Int = 24
    ) {
        self.client = client
        self.session = session
        self.userDataUpdates = userDataUpdates
        self.requests = requests
        self.devicePreferences = devicePreferences
        self.requestsTimeout = requestsTimeout
        self.typingPause = typingPause
        self.settleDelay = settleDelay
        self.limit = limit
        self.rowLimit = rowLimit
        images = session.map { session in
            let server = JellyfinImageResolver(server: session.server)
            return requests.map { MixedImageResolver(server: server, suggestions: $0.images) } ?? server
        }
    }

    /// How long Search gives the request service to answer before it gives up on it: Seerr asks TMDb in
    /// turn, and may be far away. Nothing waits on it meanwhile.
    static let requestsTimeout = Duration.seconds(15)

    // MARK: What it shows

    /// The filters with anything in them for the text showing, in order: Top Results, each kind that
    /// found anything, on the server or through the request service, then the genres of what was found,
    /// on the server or beyond it, among the titles beyond it only those that show (`shownBeyondServer`),
    /// and last the titles beyond the server if any show (the owner's call). The filter chosen stays, so
    /// it's never hidden while it shows, found anything or not.
    public var filters: [SearchFilter] {
        let beyondServer = shownBeyondServer
        let alsoOnServer = shownAlsoOnServer
        let kinds = SearchFilter.kinds.filter { kind in
            kind == .topResults || kind == chosenFilter || availability?.kinds.contains(kind) == true
                || (kind == .movies && alsoOnServer.contains { $0.kind == .movie })
                || (kind == .shows && alsoOnServer.contains { $0.kind == .series })
        }
        // Each title's genres, folded once, rather than every genre against every title's.
        let foundGenres = Set((beyondServer + alsoOnServer).flatMap(\.genres).map(Self.folded))
        let found = genres.filter { genre in
            .genre(genre) == chosenFilter || availability?.genres.contains(genre.name) == true
                || foundGenres.contains(Self.folded(genre.name))
        }
        let listsBeyondServer = chosenFilter == .beyondServer || availability?.kinds.contains(.beyondServer) == true
            || !beyondServer.isEmpty
        return kinds + found.map(SearchFilter.genre) + (listsBeyondServer ? [.beyondServer] : [])
    }

    public func title(of filter: SearchFilter) -> String {
        switch filter {
        case .topResults: String(localized: "Top Results")
        case .movies: String(localized: "Movies")
        case .shows: String(localized: "TV Shows")
        case .musicVideos: String(localized: "Music Videos")
        case .collections: String(localized: "Collections")
        case .episodes: String(localized: "Episodes")
        case .people: String(localized: "People")
        // The owner's to rename; the row of them is titled the same.
        case .beyondServer: String(localized: "Not in Library")
        case .genre(let genre): genre.name
        }
    }

    /// Whether the filters show: once something's typed.
    public var showsFilters: Bool {
        !Self.term(text).isEmpty
    }

    /// The grid: the items found, then in Top Results, Movies, TV Shows and a genre's filter, the titles
    /// on the server the request service found that the server's own search missed (its movies in Movies,
    /// its shows in TV Shows); the titles beyond the server in their own filter; or none in People's
    /// filter, which is all people.
    public var items: [MediaItem] {
        switch resultsFilter {
        case .beyondServer: shownBeyondServer
        case .topResults: results.items + shownAlsoOnServer
        case .movies: results.items + shownAlsoOnServer.filter { $0.kind == .movie }
        case .shows: results.items + shownAlsoOnServer.filter { $0.kind == .series }
        case .genre(let genre): results.items + shownAlsoOnServer.filter { Self.title($0, isIn: genre) }
        default: results.items
        }
    }
    /// The episodes found, in a row below Top Results' grid.
    public var episodes: [MediaItem] { results.episodes }
    /// The people found: a row below Top Results' grid, or the grid in People's filter.
    public var people: [Person] { results.people }

    /// The titles beyond the server the request service found, which can be requested, in a row right
    /// after the grid (`shownBeyondServer`): in Top Results, and those in the genre in a genre's filter.
    /// None in another filter; in their own, they're the grid (`items`).
    public var titlesBeyondServer: [MediaItem] {
        switch resultsFilter {
        case .topResults: shownBeyondServer
        case .genre(let genre): shownBeyondServer.filter { Self.title($0, isIn: genre) }
        default: []
        }
    }

    /// Whether the row of titles beyond the server holds its place with placeholders, in Top Results or a
    /// genre's filter, while the request service is on its way for the text showing with none of them to
    /// show yet: so what it finds moves nothing below as it comes. If it finds nothing, the row goes.
    public var holdsRowForTitlesBeyondServer: Bool {
        guard awaitsRequestService else { return false }
        switch resultsFilter {
        case .topResults, .genre: return titlesBeyondServer.isEmpty
        default: return false
        }
    }

    /// Whether the grid holds its place with placeholders while the request service is on its way for the
    /// text showing, with nothing in it yet: in their own filter, and in Movies and TV Shows, where the
    /// server found nothing, as the movies and shows on the server the service finds join it.
    public var holdsGridForRequestService: Bool {
        awaitsRequestService && items.isEmpty && [.beyondServer, .movies, .shows].contains(resultsFilter)
    }

    /// Whether what the request service found shows: once the server has answered for some text, while the
    /// service is available to the profile. It stays, for the text it was found for, until what it finds
    /// for the next replaces it, as the server's results do.
    private var showsRequestServiceFindings: Bool {
        resultsTerm != nil && beyondServerTerm != nil && requests?.isAvailable() == true
    }

    /// What the server found for the text showing: in Top Results and in the filter showing.
    private var foundOnServerBySearch: [MediaItem] {
        (availability?.items ?? []) + results.items
    }

    /// What the request service found beyond the server that shows, in every filter: only what makes
    /// Search's cut, as the service finds it (`SearchRanking.makesTheCut(_:for:now:)`), leaving out any the
    /// server found as well: one added to the server since the service last asked what's there. Matched by
    /// TMDb ID, a movie's against movies' and a show's against shows', since TMDb numbers them apart. What
    /// the service leaves out as it's shown, such as adult content while the profile hides it, is left out
    /// as it is now.
    private var shownBeyondServer: [MediaItem] {
        guard showsRequestServiceFindings, let requests else { return [] }
        let onServer = Set(foundOnServerBySearch.compactMap(TMDbTitle.init))
        return requests.shown(foundBeyondServer.filter { TMDbTitle($0).map { !onServer.contains($0) } ?? true })
    }

    /// The titles on the server the request service found that the server's own search didn't, such as
    /// one TMDb knows by another title: Se7en, for "seven". One the server found shows only where it put
    /// it.
    private var shownAlsoOnServer: [MediaItem] {
        guard showsRequestServiceFindings else { return [] }
        let found = Set(foundOnServerBySearch.map(\.id))
        return foundOnServer.filter { !found.contains($0.id) }
    }

    /// Whether the request service is still on its way for the text showing, in a filter where what it
    /// finds shows: Top Results, a genre's, their own, and Movies and TV Shows, where the movies and shows
    /// on the server it found join the server's.
    private var awaitsRequestService: Bool {
        guard let resultsTerm, findingBeyondServer?.term == resultsTerm, requests?.isAvailable() == true else { return false }
        switch resultsFilter {
        case .topResults, .genre, .beyondServer, .movies, .shows: return true
        default: return false
        }
    }

    /// Whether a title the request service found is in `genre`: whether one of its genres has the genre's
    /// name, whatever the case or accents, since the server's genres and TMDb's are named apart.
    private static func title(_ title: MediaItem, isIn genre: Genre) -> Bool {
        let name = folded(genre.name)
        return title.genres.contains { folded($0) == name }
    }

    /// A genre's name, whatever its case or accents.
    private static func folded(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Why nothing shows, once a search has been answered: it failed, or found nothing, on the server and,
    /// where what it finds shows, through the request service.
    public var message: String? {
        if let failure { return failure }
        guard let resultsTerm, results.isEmpty, items.isEmpty, titlesBeyondServer.isEmpty, !awaitsRequestService else { return nil }
        return String(localized: "Nothing matches “\(resultsTerm)”.")
    }

    /// Names of what was found to finish what's typed with, the best first: the items', the titles'
    /// beyond the server, then the people's.
    public var suggestions: [String] {
        var seen: Set<String> = []
        let names = items.map(\.name) + titlesBeyondServer.map(\.name) + results.people.map(\.name)
        return Array(names.filter { seen.insert($0.lowercased()).inserted }.prefix(Self.suggestionCount))
    }

    /// What was found with the identifier `id`, of what shows: in the grid, among the episodes or among
    /// the titles beyond the server.
    public func foundItem(withID id: MediaItem.ID) -> MediaItem? {
        (items + episodes + titlesBeyondServer).first { $0.id == id }
    }

    /// The shape an item's poster is drawn in.
    public enum PosterShape: Sendable {
        /// A movie poster's, 2:3.
        case poster
        /// A video's still, 16:9.
        case still
    }

    /// The shape of the grid's posters: stills for episodes and music videos on their own, posters for
    /// anything else, so music videos among other titles keep the grid even.
    public var gridShape: PosterShape {
        switch resultsFilter {
        case .episodes, .musicVideos: .still
        default: .poster
        }
    }

    /// The shape `item`'s poster is drawn in, in the grid or a row.
    public func shape(of item: MediaItem) -> PosterShape {
        item.kind == .episode ? .still : gridShape
    }

    // MARK: Searching

    /// Loads the server's genres for the filters, once; again if that failed.
    public func loadGenres() {
        guard genresLoad == nil, let session else { return }
        genresLoad = Task {
            if let found = try? await client.searchGenres(for: session) {
                if found != genres { genres = found }
            } else {
                genresLoad = nil
            }
        }
    }

    /// Focus moved to a filter: it's chosen once focus rests there.
    public func filterFocused(_ filter: SearchFilter) {
        settling?.cancel()
        settling = Task { [settleDelay] in
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled else { return }
            choose(filter)
        }
    }

    /// A filter was selected: it's chosen at once.
    public func filterSelected(_ filter: SearchFilter) {
        settling?.cancel()
        choose(filter)
    }

    private func choose(_ filter: SearchFilter) {
        guard filter != chosenFilter else { return }
        chosenFilter = filter
        let term = Self.term(text)
        guard !term.isEmpty else { return }
        searching?.task.cancel()
        searching = nil
        if let known = knownResults(in: filter, for: term) {
            show(known, for: term, in: filter)
            failure = nil
            // Asked again for the text if it couldn't say before.
            findBeyondServer(term)
        } else {
            searching = (term, filter, Task { await search(for: term, in: filter) })
        }
    }

    /// What `filter` is known to have found on the server for `term`, if it is. The server has none of
    /// the titles beyond it, whose own filter shows the request service's once it has answered.
    private func knownResults(in filter: SearchFilter, for term: String) -> SearchResults? {
        guard foundTerm == term else { return nil }
        return filter == .beyondServer ? SearchResults() : found[filter]
    }

    private func textChanged() {
        let term = Self.term(text)
        guard !term.isEmpty else {
            searching?.task.cancel()
            searching = nil
            findingBeyondServer?.task.cancel()
            findingBeyondServer = nil
            results = SearchResults()
            resultsTerm = nil
            failure = nil
            availability = nil
            found = [:]
            foundTerm = nil
            foundBeyondServer = []
            foundOnServer = []
            beyondServerTerm = nil
            return
        }
        // What a search needs of the request service besides, found while typing pauses.
        requests?.prepare()
        // Only a space added or taken away from what's on its way, which carries on.
        if let searching, searching.term == term, searching.filter == chosenFilter { return }
        searching?.task.cancel()
        searching = nil
        // Back to what's showing, or only a space added or taken away. The request service is asked for
        // it again only if what it found for it was let go meanwhile.
        if term == resultsTerm, resultsFilter == chosenFilter, failure == nil {
            findBeyondServer(term)
            return
        }
        let filter = chosenFilter
        searching = (term, filter, Task { [typingPause] in
            try? await Task.sleep(for: typingPause)
            guard !Task.isCancelled else { return }
            await search(for: term, in: filter)
        })
    }

    /// Searches what's showing again, as Search shows again: things may have been added, watched or
    /// requested since. What shows stays until the answers come, and changes only where they differ; if
    /// the server can't answer, it stays as it was. Other filters are asked again as they're chosen.
    public func refresh() {
        let term = Self.term(text)
        guard !term.isEmpty, searching == nil, resultsTerm == term, resultsFilter == chosenFilter, failure == nil else { return }
        let filter = chosenFilter
        found = [:]
        findBeyondServer(term, again: true)
        searching = (term, filter, Task { await search(for: term, in: filter, keepingWhatShowsOnFailure: true) })
    }

    /// Searches `filter` for `term`, and Top Results too, unless it's known, for which filters have
    /// anything in them, showing the server's answer as it comes; and has the request service find what
    /// it has for the text alongside, apart from it (`findBeyondServer(_:)`). Searching again what shows
    /// (`keepingWhatShowsOnFailure`), a failure leaves it as it was.
    private func search(for term: String, in filter: SearchFilter, keepingWhatShowsOnFailure: Bool = false) async {
        guard let session else { return }
        findBeyondServer(term)
        let asksTopResults = filter != .topResults && (foundTerm != term || found[.topResults] == nil)
        let answer: Result<SearchResults, any Error>
        do {
            async let top = topResults(for: term, if: asksTopResults, session: session)
            let found = try await client.search(term, in: filter, for: session, limit: limit, rowLimit: rowLimit)
            let topAnswer = try await top
            guard !Task.isCancelled else { return }
            remember(found, in: filter, topResults: topAnswer, for: term)
            answer = .success(found)
        } catch {
            // A newer search took over.
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            guard !keepingWhatShowsOnFailure else {
                searching = nil
                return
            }
            answer = .failure(error)
        }
        show(answer, for: term, in: filter, session: session)
        searching = nil
    }

    /// Has the request service find what it has for `term`, if it's available to the profile, unless it
    /// has answered for it or is on its way, cutting short what it's finding for another text. It's the
    /// view model's own, apart from the server's search, so the server's answer never waits for it and a
    /// filter chosen meanwhile doesn't cut it short. What it finds shows once it has answered, while the
    /// text is still `term`; if it can't say within `requestsTimeout`, it's given up on, nothing it found
    /// before shows any more, and it's asked again for the text next time.
    private func findBeyondServer(_ term: String, again: Bool = false) {
        if let findingBeyondServer, findingBeyondServer.term != term {
            findingBeyondServer.task.cancel()
            self.findingBeyondServer = nil
        }
        guard findingBeyondServer == nil, again || beyondServerTerm != term, let requests, requests.isAvailable() else { return }
        findingBeyondServer = (term, Task { [requestsTimeout] in
            let found = await Self.find(term, with: requests, givingUpAfter: requestsTimeout)
            // A newer one took over.
            guard !Task.isCancelled else { return }
            findingBeyondServer = nil
            guard Self.term(text) == term else { return }
            if let found {
                if foundBeyondServer != found.beyondServer { foundBeyondServer = found.beyondServer }
                if foundOnServer != found.onServer { foundOnServer = found.onServer }
                beyondServerTerm = term
            } else {
                foundBeyondServer = []
                foundOnServer = []
                beyondServerTerm = nil
            }
            keepCardsShowing()
        })
    }

    /// What `requests` finds for `term`, or nil if it can't say, or hasn't within `timeout`, when it's
    /// given up on.
    private static func find(_ term: String, with requests: MovieRequestSearch, givingUpAfter timeout: Duration) async -> MovieRequestSearch.Found? {
        await withTaskGroup(of: MovieRequestSearch.Found?.self) { group in
            group.addTask { try? await requests.find(term) }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }

    private func topResults(for term: String, if asked: Bool, session: UserSession) async throws -> SearchResults? {
        guard asked else { return nil }
        return try await client.search(term, in: .topResults, for: session, limit: limit, rowLimit: rowLimit)
    }

    /// Keeps what the server found for `term`: `answer` in `filter`, and `topAnswer` in Top Results, if
    /// asked. The titles beyond the server are the request service's, kept on their own.
    private func remember(_ answer: SearchResults, in filter: SearchFilter, topResults topAnswer: SearchResults?, for term: String) {
        if foundTerm != term {
            found = [:]
            foundTerm = term
        }
        if filter != .beyondServer { found[filter] = answer }
        if let topAnswer { found[.topResults] = topAnswer }
    }

    /// Shows what the server answered for `term` in `filter`, or why it couldn't.
    private func show(_ answer: Result<SearchResults, any Error>, for term: String, in filter: SearchFilter, session: UserSession) {
        switch answer {
        case .success(let found):
            show(found, for: term, in: filter)
            failure = nil
        case .failure(let error):
            show(SearchResults(), for: term, in: filter)
            availability = nil
            failure = LoadingFailure.message(for: error, server: session.server.name, activity: "searching")
        }
    }

    /// Shows `answer`, with which filters have anything in them for `term`, keeping the cards of items
    /// still among it, so a poster that stays doesn't load again.
    private func show(_ answer: SearchResults, for term: String, in filter: SearchFilter) {
        let known = foundTerm == term ? found[.topResults] : nil
        if availability != known { availability = known }
        if results != answer { results = answer }
        resultsTerm = term
        if resultsFilter != filter { resultsFilter = filter }
        keepCardsShowing()
        // A music video's poster is a still on its own and a poster among other titles.
        cards.values.forEach(setArtworkSizes)
    }

    /// Lets go of the cards of items that no longer show.
    private func keepCardsShowing() {
        let showing = Set((items + episodes + titlesBeyondServer).map(\.id))
        cards = cards.filter { showing.contains($0.key) }
    }

    /// What's searched for: `text` without spaces around it.
    private static func term(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// How many names are suggested.
    static let suggestionCount = 6

    // MARK: Cards

    /// Sets the sizes artwork is fetched at: a poster and a still as the grid and rows draw them, the
    /// screen (where a full-screen card's artwork goes) and a logo, in points, at `scale`.
    public func setArtworkSizes(poster: CGSize, still: CGSize, screen: CGSize, logo: CGSize, scale: CGFloat) {
        artworkSizes = (
            RemoteImageViewModel.requestSize(for: poster, scale: scale),
            RemoteImageViewModel.requestSize(for: still, scale: scale),
            RemoteImageViewModel.requestSize(for: screen, scale: scale),
            RemoteImageViewModel.requestSize(for: logo, scale: scale)
        )
        cards.values.forEach(setArtworkSizes)
    }

    /// An item's poster, which grows into its full-screen card, a title beyond the server's with Request,
    /// its label saying where asking for it has got to as the request service last said
    /// (`MovieRequestSearch.updates`).
    public func card(for item: MediaItem) -> MediaCardViewModel {
        if let card = cards[item.id] { return card }
        let card = MediaCardViewModel(item: item, images: images, userDataUpdates: userDataUpdates, requestUpdates: requests?.updates)
        setArtworkSizes(of: card)
        cards[item.id] = card
        return card
    }

    /// What an episode is, under its still, since the still shows its show's logo: "Severance · S1, E5".
    /// Nil for anything else.
    public func caption(of item: MediaItem) -> String? {
        guard let episode = item.episode else { return nil }
        let parts = [episode.seriesName, episode.longLabel].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Where `person`'s picture is, covering `pixelSize`, or nil without one.
    public func pictureURL(of person: Person, pixelSize: CGSize) -> URL? {
        images?.url(for: person, pixelSize: pixelSize)
    }

    /// A poster got focus: its card loads its landscape art and draws it, unseen, under its poster, so
    /// it's there to cross-fade into as the card grows to full screen. Only the focused card's is kept,
    /// so one screen-sized image is in memory.
    public func posterFocused(_ item: MediaItem) {
        let focused = card(for: item)
        for card in cards.values where card.isWarm && card !== focused {
            card.isWarm = false
        }
        if !focused.isWarm { focused.isWarm = true }
    }

    private func setArtworkSizes(of card: MediaCardViewModel) {
        guard let artworkSizes else { return }
        let poster = shape(of: card.item) == .still ? artworkSizes.still : artworkSizes.poster
        // Only what changed, so a card isn't drawn again for nothing.
        if card.posterArtworkSize != poster { card.posterArtworkSize = poster }
        if card.landscapeArtworkSize != artworkSizes.screen { card.landscapeArtworkSize = artworkSizes.screen }
        if card.logoArtworkSize != artworkSizes.logo { card.logoArtworkSize = artworkSizes.logo }
    }
}
