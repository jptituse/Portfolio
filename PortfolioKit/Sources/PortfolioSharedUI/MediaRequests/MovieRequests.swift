import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// Movies beyond the open profile's server that Seerr suggests, and asking for them: through their
/// server, as their own Seerr account, where Portfolio's plugin reaches a Seerr for them
/// (`findSeerrThroughServer(waitingAtMost:)`), which wins (the owner's call: "Server's plugin wins"),
/// else through the profile's own sign-in to the Seerr connected for their server (`SeerrAccounts`),
/// while Seerr is on for them (`ProfilePreferences.usesSeerr`). Without either, it suggests nothing.
///
/// Seerr keeps a sign-in for 30 days. One it has let go of is signed in again as the account it is
/// (`SeerrSession.account`), through Quick Connect, once, while that Jellyfin account is signed in on this
/// device; otherwise, or if that's turned down too, it's forgotten, and Settings offers to sign in. One
/// through the server is asked of the server again.
@MainActor
public final class MovieRequests {
    /// Where the movies it suggests have their images: TMDb's image server.
    public let images: any MediaImageResolver = SeerrImageResolver()
    /// Where asking for each movie it has suggested or shown has got to, as Seerr last said: in a list
    /// of suggestions, on the movie's page, or as a request was made. Cards of them show it.
    public let updates = MediaRequestUpdates()

    let accounts: SeerrAccounts
    let client: JellyfinServerClient
    let sessionManager: SessionManager
    let preferences: ProfilePreferences?
    /// The TMDb IDs of the movies the profile can see on their server, by each movie's identifier there,
    /// asked at most every `serverMoviesLifetime` and shared by whoever asks meanwhile.
    private var serverMovies: (asked: ContinuousClock.Instant, finding: Task<[MediaItem.ID: Int], any Error>)?
    /// What the server last said it has, which stands while it's asked again.
    private var knownServerMovies: [MediaItem.ID: Int]?
    /// How long what's on the server is taken as known: a movie added since is suggested meanwhile.
    var serverMoviesLifetime = Duration.seconds(300)
    /// Signing in to Seerr again, once it has let the profile's sign-in go, shared by whoever finds that
    /// out meanwhile, such as each of Home's rows at once. It isn't the caller's, so a row cut short
    /// doesn't cut it short: the next ask has the new sign-in.
    private var renewing: Task<SeerrSession, any Error>?
    /// Asking the profile's server whether it reaches Seerr for them through Portfolio's plugin, as of
    /// when, shared by whoever asks meanwhile (`findSeerrThroughServer(waitingAtMost:)`).
    private var throughServerCheck: (asked: ContinuousClock.Instant, finding: Task<Void, Never>)?
    /// How long what the server said of reaching Seerr stands before it's asked again, mine: an admin
    /// setting Seerr up, or giving someone an account, shows within it.
    var throughServerLifetime = Duration.seconds(600)
    /// The TMDb IDs of people the server knows, by the name it knows each by, for movies by them: asked
    /// once each, as they don't change, and shared by whoever asks meanwhile.
    private var personTMDbIDs: [String: Task<Int?, any Error>] = [:]
    /// Each movie as Seerr described it for a platter of it, by its identifier (`details(of:)`): asked
    /// once each, and shared by whoever asks meanwhile.
    private var movieDetails: [MediaItem.ID: Task<(item: MediaItem, details: MediaItemDetails), any Error>] = [:]
    /// When each movie came out to watch at home, by its identifier, as asked for that alone
    /// (`homeReleaseDate(of:)`): asked once each, and shared by whoever asks meanwhile.
    private var homeReleaseDates: [MediaItem.ID: Task<Date?, any Error>] = [:]
    /// What the profile may choose as they request a movie, asked of Seerr as whoever they're signed in
    /// as, once, and shared by whoever asks meanwhile (`MovieRequests+RequestOptions.swift`).
    var requestOffer: (signIn: String, finding: Task<MovieRequestOffer?, Never>)?
    /// The same for a show (`MovieRequests+Shows.swift`).
    var showRequestOffer: (signIn: String, finding: Task<MovieRequestOffer?, Never>)?
    /// Whether Seerr lets the profile report a title's audio or subtitles, asked once per sign-in
    /// (`MovieRequests+Issues.swift`).
    var issueReporting: (signIn: String, finding: Task<Bool, Never>)?
    /// The TMDb IDs of the shows the profile can see on their server, by each show's identifier there,
    /// asked at most every `serverMoviesLifetime`, as the movies are (`MovieRequests+Shows.swift`).
    var serverShows: (asked: ContinuousClock.Instant, finding: Task<[MediaItem.ID: Int], any Error>)?
    /// The TMDb IDs of the movies, and of the shows, on the open profile's other servers
    /// (`otherServersTMDbIDs(of:)`), by kind.
    var otherServersTitles: [MediaItem.Kind: (asked: ContinuousClock.Instant, finding: Task<Set<Int>, Never>)] = [:]
    /// What the server last said of its shows, which stands while it's asked again.
    var knownServerShows: [MediaItem.ID: Int]?
    /// The shows beyond the server Seerr has said TMDb marks anime, for which Sonarr has defaults of its
    /// own.
    var animeShows: Set<MediaItem.ID> = []
    #if DEBUG
    /// Whether it makes believe a Seerr offers choices and takes requests, for UI tests.
    var usesSampleRequests = false
    #endif
    /// TMDb's movie genres, as Seerr names them, which name the genres of the movies Search finds
    /// (`MovieRequests+Search.swift`), once Seerr has said.
    var searchGenres: [Genre]?
    /// TMDb's TV genres, which name the shows', the same way.
    var searchShowGenres: [Genre]?
    /// Seerr's movie genres and TV genres on their way (`genreNames(of:)`), by kind, and how many wait for
    /// them: shared by whoever asks meanwhile, as Home's rows ask at once, and let go of once nobody waits.
    var genreAsks: [MediaItem.Kind: (task: Task<[Genre], any Error>, waiting: Int)] = [:]
    /// Whether each title's name, overview and original title, as `AdultContent` matches them
    /// (`AdultContent.text(name:originalTitle:overview:)`), has one of its keywords, by that text: so each
    /// title is read once, however often a list of it is drawn (`MovieRequests+AdultContent.swift`).
    var adultContent: [String: Bool] = [:]
    /// The collections beyond the server whose every movie Seerr lists, none on the server, is adult
    /// content, as last described: left out along with their movies.
    var adultCollections: Set<MediaItem.ID> = []
    /// What TMDb's keywords for each title beyond the server say of it, by its identifier, as asked while
    /// the profile hides adult content (`checkKeywords(of:)`), for the profile's session.
    var keywordChecks: [MediaItem.ID: KeywordCheck] = [:]
    /// The titles whose keywords are being asked for, shared by whoever asks meanwhile.
    var keywordLookups: [MediaItem.ID: Task<KeywordCheck?, any Error>] = [:]
    /// Lets only `keywordLookupWidth` of them go to TMDb at once, the rest waiting their turn.
    let keywordScheduler = DownloadScheduler(limit: MovieRequests.keywordLookupWidth)
    /// Asking whether the profile's server checks titles beyond it through Portfolio's plugin, as of when
    /// (`checksTitlesOnServer()`), shared by whoever asks meanwhile.
    var titleChecksOffer: (asked: ContinuousClock.Instant, finding: Task<Bool, Never>)?
    /// What the server last said of checking titles, which stands while it's asked again, and whether it
    /// has said yet.
    var serverChecksTitles = false
    var serverHasSaidOfTitleChecks = false
    /// How long what the server said of checking titles stands before it's asked again, or how long it
    /// isn't asked after it couldn't say, mine: an admin setting a Seerr up on it shows within it.
    var titleChecksLifetime = Duration.seconds(600)
    /// When each movie came out to watch at home, by its identifier, as the server said
    /// (`checkOnServer(_:)`): long ago for one it said is out, nil for one it said isn't and knows no
    /// date for, for the profile's session, as `homeReleaseDate(of:)` keeps Seerr's.
    var serverHomeReleases: [MediaItem.ID: Date?] = [:]
    /// The titles the server is being asked about, shared by whoever asks meanwhile.
    var serverCheckLookups: [MediaItem.ID: Task<Void, any Error>] = [:]

    init(accounts: SeerrAccounts, client: JellyfinServerClient, sessionManager: SessionManager, preferences: ProfilePreferences?) {
        self.accounts = accounts
        self.client = client
        self.sessionManager = sessionManager
        self.preferences = preferences
        // Seerr's answers have no logos: cards of its movies ask TMDb, with the device's key.
        updates.logoSource = MediaRequestUpdates.LogoSource(
            isAvailable: { [weak self] in self?.findsLogos ?? false },
            find: { [weak self] title in await self?.logo(of: title) }
        )
    }

    /// Whether Seerr suggests and requests movies for the profile: connected for their server, signed
    /// in, and on.
    public var isAvailable: Bool {
        seerrSession != nil && (preferences?.usesSeerr ?? true)
    }

    /// The profile's sign-in to Seerr: their own Seerr account as their server reaches it through
    /// Portfolio's plugin, with their sign-in to the server as it is now, which wins (the owner's call:
    /// "Server's plugin wins"), else their own.
    var seerrSession: SeerrSession? {
        guard let profile else { return nil }
        if let account = accounts.seerrThroughServer(for: profile)?.account, let session = sessionManager.state.session {
            return .throughServer(account, at: session.server.url, authorization: client.authorization(for: session), jellyfinUserID: session.user.id)
        }
        return accounts.session(for: profile)
    }

    /// Asks the profile's server whether it reaches Seerr for them through Portfolio's plugin, and as
    /// which of Seerr's accounts, which `accounts` keeps, so Seerr becomes available through it: at most
    /// every `throughServerLifetime`, what it last said standing meanwhile. Waits at most `limit` for the
    /// answer, and only while the server hasn't said yet this launch: the first ask, as the profile opens.
    /// What it last said stands while the server can't be reached. It's asked even while they have a
    /// sign-in of their own, since the server's wins.
    public func findSeerrThroughServer(waitingAtMost limit: Duration) async {
        guard let profile, let finding = checkingThroughServer(for: profile), accounts.seerrThroughServer(for: profile) == nil else { return }
        let (answered, answering) = AsyncStream.makeStream(of: Void.self)
        let waiting = Task {
            await finding.value
            answering.finish()
        }
        let timeout = Task {
            try? await Task.sleep(for: limit)
            answering.finish()
        }
        for await _ in answered {}
        waiting.cancel()
        timeout.cancel()
    }

    /// Asking the server whether it reaches Seerr for the profile: as asked within
    /// `throughServerLifetime`, else asked now.
    private func checkingThroughServer(for profile: ProfileID) -> Task<Void, Never>? {
        let now = ContinuousClock.now
        if let throughServerCheck, now - throughServerCheck.asked < throughServerLifetime {
            return throughServerCheck.finding
        }
        guard let session = sessionManager.state.session else { return nil }
        let finding = Task { [weak self, accounts, client] in
            do {
                let answer = try await accounts.client.seerr(throughServerAt: session.server.url, authorization: client.authorization(for: session))
                accounts.setSeerrThroughServer(answer, for: profile)
            } catch {
                // Asked again next time.
                if self?.throughServerCheck?.asked == now { self?.throughServerCheck = nil }
            }
        }
        throughServerCheck = (now, finding)
        return finding
    }

    var profile: ProfileID? {
        sessionManager.state.session.map { ProfileID(serverID: $0.server.id, userID: $0.user.id) }
    }

    /// Movies Seerr suggests for someone who watched `movie`, that aren't on the server, as cards show
    /// them, most alike first, marked as not on it (`MediaItem.isOnServer`), with where asking for each
    /// has got to (`MediaItem.requestStatus`, which `updates` takes on). They're matched by TMDb ID
    /// against the movies the profile can see on the server (`MediaItem.tmdbID`), and Seerr leaves out
    /// those it has seen on its own media server. Only those out to watch at home are suggested
    /// (`released(_:limit:now:)`), leaving out adult content while the profile hides it
    /// (`withoutAdultContent(_:)`). None while Seerr isn't available, for a movie without a TMDb ID, or if
    /// Seerr or the server can't say. A movie's own page lists them as Related.
    public func suggestions(like movie: MediaItem, limit: Int = 20) async -> [MediaItem] {
        if movie.kind == .series { return await suggestions(likeShow: movie, limit: limit) }
        guard isAvailable, movie.kind == .movie, let tmdbID = movie.tmdbID else { return [] }
        async let onServer = try? serverMovieIDs()
        let genreNames = await genreNames(of: .movie)
        let suggested = try? await signedIn { [accounts] session in
            try await accounts.client.suggestedMovies(like: tmdbID, genreNames: genreNames, session: session)
        }
        guard let suggested, let onServer = await onServer else { return [] }
        let owned = Set(onServer.values).union(await otherServersTMDbIDs(of: .movie))
        return recorded(await released(Self.leavingOut(owned, from: suggested, limit: .max), limit: limit))
    }

    /// As `suggestions(like:limit:)`, for the movie on the server with the identifier `movieID`, such as
    /// the one a row of the server's recommendations is from. Its TMDb ID is found among the movies the
    /// profile can see there, which suggestions are matched against anyway, so finding it asks nothing
    /// more of the server.
    public func suggestions(likeMovie movieID: MediaItem.ID, limit: Int = 20) async -> [MediaItem] {
        guard isAvailable, let onServer = try? await serverMovieIDs(), let tmdbID = onServer[movieID] else { return [] }
        let genreNames = await genreNames(of: .movie)
        let suggested = try? await signedIn { [accounts] session in
            try await accounts.client.suggestedMovies(like: tmdbID, genreNames: genreNames, session: session)
        }
        let owned = Set(onServer.values).union(await otherServersTMDbIDs(of: .movie))
        return recorded(await released(Self.leavingOut(owned, from: suggested ?? [], limit: .max), limit: limit))
    }

    /// Movies beyond the server by the person the server knows as `name`, as `kind`: those they directed
    /// for `.director`, or are in for `.actor`, say. For a row of the server's recommendations of movies
    /// by someone (`Recommendation.Reason.directedBy`, `.starring`), which names them. As cards show them,
    /// most popular first, marked as not on the server (`MediaItem.isOnServer`), with where asking for
    /// each has got to (`MediaItem.requestStatus`, which `updates` takes on).
    ///
    /// Their TMDb ID is the server's for them (`JellyfinServerClient.personTMDbID(named:session:)`),
    /// asked once per name and kept, and their movies are TMDb's credits for them, through Seerr
    /// (`SeerrClient.movies(creditedTo:as:session:)`), leaving out those on the server, by TMDb ID, those
    /// Seerr has on its own media server, has blocklisted or marks adult, adult content while the profile
    /// hides it (`withoutAdultContent(_:)`), and those not out to watch at home (`released(_:limit:now:)`).
    /// None while Seerr isn't available, for someone the server knows no TMDb ID for, or if Seerr or the
    /// server can't say.
    public func suggestions(by name: String, as kind: Credit.Kind, limit: Int = 20) async -> [MediaItem] {
        guard isAvailable else { return [] }
        async let onServer = try? serverMovieIDs()
        guard let personID = try? await personTMDbID(named: name) else { return [] }
        let genreNames = await genreNames(of: .movie)
        let credited = try? await signedIn { [accounts] session in
            try await accounts.client.movies(creditedTo: personID, as: kind, genreNames: genreNames, session: session)
        }
        guard let credited, let onServer = await onServer else { return [] }
        let owned = Set(onServer.values).union(await otherServersTMDbIDs(of: .movie))
        return recorded(await released(Self.leavingOut(owned, from: credited, limit: .max), limit: limit))
    }

    /// The TMDb ID of the person the server knows as `name`: as found before, else asked now, shared by
    /// whoever asks meanwhile. Nil for someone it knows none for. One that couldn't be found out is asked
    /// again next time.
    private func personTMDbID(named name: String) async throws -> Int? {
        let finding: Task<Int?, any Error>
        if let found = personTMDbIDs[name] {
            finding = found
        } else {
            guard let session = sessionManager.state.session else { throw JellyfinError.unauthorized }
            finding = Task { [client] in try await client.personTMDbID(named: name, session: session) }
            personTMDbIDs[name] = finding
        }
        do {
            return try await finding.value
        } catch {
            if personTMDbIDs[name] == finding { personTMDbIDs[name] = nil }
            throw error
        }
    }

    /// `movies`, from one of Seerr's lists, once `updates` has where asking for each has got to.
    func recorded(_ movies: [MediaItem]) -> [MediaItem] {
        updates.record(movies)
        return movies
    }

    /// Asks the server which movies it has, unless that's known, without waiting for the answer: so
    /// suggestions asked for soon after, such as once Home has the server's recommendations, find it
    /// there. Nothing while Seerr isn't available.
    public func prepareSuggestions() {
        guard isAvailable else { return }
        _ = findingServerMovies()
    }

    /// Finds each item's images where they are: an item on the server with `server`, and a movie Seerr
    /// suggested (`MediaItem.isOnServer` false) with `images`, on TMDb's image server. For rows that mix
    /// them, such as Home's recommendations, so each card draws its own.
    public func images(alongside server: any MediaImageResolver) -> any MediaImageResolver {
        MixedImageResolver(server: server, suggestions: images)
    }

    /// Of `suggested`, up to `limit` of those whose TMDb IDs aren't among `onServer`.
    static func leavingOut(_ onServer: Set<Int>, from suggested: [MediaItem], limit: Int) -> [MediaItem] {
        Array(suggested.filter { $0.tmdbID.map { !onServer.contains($0) } ?? false }.prefix(limit))
    }

    /// The movie as Seerr describes it, for its full-screen card and its page, with where asking for it
    /// has got to, which `updates` takes on.
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func movie(_ movie: MediaItem) async throws -> (item: MediaItem, details: MediaItemDetails) {
        #if DEBUG
        if usesSampleRequests, let sample = sampleCollectionMovie(movie) { return sample }
        #endif
        guard let tmdbID = movie.tmdbID else { throw SeerrError.serverError(statusCode: nil) }
        let found = try await signedIn { [accounts] session in try await accounts.client.movie(tmdbID, session: session) }
        updates.record([found.item])
        return found
    }

    /// The movie as Seerr describes it, for a platter of it in a row to show its runtime, genres and
    /// rating as an item's on the server does: as found before, else asked now (`movie(_:)`), shared by
    /// whoever asks meanwhile, and kept, as browsing a row back and forth highlights a platter again and
    /// again. Its page asks afresh each time it shows. One that couldn't be found out is asked again next
    /// time.
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func details(of movie: MediaItem) async throws -> (item: MediaItem, details: MediaItemDetails) {
        guard isAvailable else { throw SeerrError.notConnected }
        let finding: Task<(item: MediaItem, details: MediaItemDetails), any Error>
        if let found = movieDetails[movie.id] {
            finding = found
        } else if movie.kind == .series {
            // A show, as its platter shows it.
            finding = Task {
                let show = try await self.show(movie)
                return (show.item, show.details)
            }
            movieDetails[movie.id] = finding
        } else if movie.kind == .boxSet {
            // A collection, with its movies' genres, which its card shows.
            finding = Task {
                let collection = try await self.collection(movie)
                return (collection.item, MediaItemDetails())
            }
            movieDetails[movie.id] = finding
        } else {
            finding = Task { try await self.movie(movie) }
            movieDetails[movie.id] = finding
        }
        do {
            return try await finding.value
        } catch {
            if movieDetails[movie.id] == finding { movieDetails[movie.id] = nil }
            throw error
        }
    }

    /// When the movie first came out to watch at home (`MediaItemDetails.homeReleaseDate`), for deciding
    /// whether to suggest it (`released(_:limit:now:)`): as its platter found it, where it has asked
    /// (`details(of:)`), else asked for that alone (`SeerrClient.homeReleaseDate(ofMovie:session:)`),
    /// without the Rotten Tomatoes score a platter waits for, which Seerr looks up on Rotten Tomatoes as
    /// it's asked and which held up each round of Home's lookups. Kept, and shared by whoever asks
    /// meanwhile; one that couldn't be found out is asked again next time.
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func homeReleaseDate(of movie: MediaItem) async throws -> Date? {
        guard isAvailable else { throw SeerrError.notConnected }
        if let described = movieDetails[movie.id] { return try await described.value.details.homeReleaseDate }
        let finding: Task<Date?, any Error>
        if let found = homeReleaseDates[movie.id] {
            finding = found
        } else {
            guard let tmdbID = movie.tmdbID else { throw SeerrError.serverError(statusCode: nil) }
            finding = Task { [accounts] in
                try await self.signedIn { session in try await accounts.client.homeReleaseDate(ofMovie: tmdbID, session: session) }
            }
            homeReleaseDates[movie.id] = finding
        }
        do {
            return try await finding.value
        } catch {
            if homeReleaseDates[movie.id] == finding { homeReleaseDates[movie.id] = nil }
            throw error
        }
    }

    /// Asks Seerr to add the movie to the server, as the profile, with what they chose (`options`), if
    /// Request offered choices (`requestOffer()`). Every card of it shows it's asked for (`updates`).
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func request(_ movie: MediaItem, options: MovieRequestOptions? = nil) async throws -> MediaRequest {
        #if DEBUG
        if usesSampleRequests { return try sampleRequest(movie, options: options) }
        #endif
        guard let tmdbID = movie.tmdbID else { throw SeerrError.serverError(statusCode: nil) }
        let request = try await signedIn { [accounts] session in try await accounts.client.requestMovie(tmdbID, options: options, session: session) }
        updates.update(request.status, for: movie.id)
        return request
    }

    /// Asks Seerr where asking for the movie has got to now, with how much has arrived while it
    /// downloads, which `updates` takes on, so every card of it follows: for its page to follow a request
    /// along as it's approved and downloads.
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func refreshRequestStatus(of movie: MediaItem) async throws {
        if movie.kind == .series { return try await refreshShowRequestStatus(of: movie) }
        if movie.kind == .boxSet { return try await refreshCollectionRequestStatus(of: movie) }
        guard let tmdbID = movie.tmdbID else { throw SeerrError.serverError(statusCode: nil) }
        let status = try await signedIn { [accounts] session in try await accounts.client.requestStatus(ofMovie: tmdbID, session: session) }
        updates.update(status, for: movie.id)
    }

    /// Runs `operation` with the profile's sign-in to Seerr, signing in again once, through Quick Connect
    /// as the same account, if Seerr has let it go. One that can't be renewed is forgotten, unless Seerr
    /// or Jellyfin couldn't be reached.
    func signedIn<Value: Sendable>(_ operation: (SeerrSession) async throws -> Value) async throws -> Value {
        guard let profile, let session = seerrSession else { throw SeerrError.notConnected }
        do {
            return try await operation(session)
        } catch SeerrError.signedOut {
            return try await operation(try await renewed(session, for: profile))
        }
    }

    /// A sign-in in place of `expired`, which Seerr has let go of: one made meanwhile, else one made
    /// now as the account it was, shared by whoever else asks while it's made. Waiting for it stops at a
    /// cancel, while it goes on for the others. One that's Seerr's own account, or a Jellyfin account
    /// no longer signed in here, needs a password, so it's forgotten.
    private func renewed(_ expired: SeerrSession, for profile: ProfileID) async throws -> SeerrSession {
        if let current = seerrSession, current != expired { return current }
        if let renewing { return try await renewing.valueUnlessCancelled }
        if expired.isThroughServer { return try await renewedThroughServer(for: profile) }
        guard let account = renewingAccount(of: expired, for: profile) else {
            accounts.forget(profile)
            throw SeerrError.signedOut
        }
        let renewal = Task { [weak self, accounts, client] in
            // Shared until it's made, whoever stops waiting for it.
            defer { self?.renewing = nil }
            do {
                return try await accounts.signIn(profile, as: account, jellyfin: client)
            } catch is CancellationError {
                throw CancellationError()
            } catch SeerrError.unreachable, JellyfinError.unreachable {
                throw SeerrError.unreachable
            } catch {
                accounts.forget(profile)
                throw SeerrError.signedOut
            }
        }
        renewing = renewal
        return try await renewal.valueUnlessCancelled
    }

    /// The server's word again, once Seerr has turned a request through it away, as when the server's
    /// sign-in has changed, or Seerr's account for the profile has gone: shared by whoever else asks while
    /// it's asked.
    private func renewedThroughServer(for profile: ProfileID) async throws -> SeerrSession {
        let renewal = Task { [weak self, accounts, client, sessionManager] () throws -> SeerrSession in
            defer { self?.renewing = nil }
            guard let session = sessionManager.state.session else { throw SeerrError.signedOut }
            let answer = try await accounts.client.seerr(throughServerAt: session.server.url, authorization: client.authorization(for: session))
            accounts.setSeerrThroughServer(answer, for: profile)
            // The server's word, else, once it reaches no Seerr for them, a sign-in of their own.
            guard let renewed = self?.seerrSession else { throw SeerrError.signedOut }
            return renewed
        }
        renewing = renewal
        return try await renewal.valueUnlessCancelled
    }

    /// The Jellyfin account a sign-in is, as signed in on this device, to sign in again as through Quick
    /// Connect: none for Seerr's own account, or one signed out here.
    private func renewingAccount(of session: SeerrSession, for profile: ProfileID) -> UserSession? {
        guard let server = sessionManager.servers.first(where: { $0.id == profile.serverID }),
            let user = session.account.user(on: server) else {
            return nil
        }
        return server.session(for: user.id)
    }

    /// The TMDb IDs of the movies the profile can see on their server, by each movie's identifier there:
    /// what the server last said, which stands while it's asked again once `serverMoviesLifetime` has
    /// passed, else what it says now. Waiting for that stops at a cancel, while it goes on for whoever else
    /// waits. One that couldn't be found out is asked again next time.
    func serverMovieIDs() async throws -> [MediaItem.ID: Int] {
        guard let finding = findingServerMovies() else { throw JellyfinError.unauthorized }
        if let knownServerMovies { return knownServerMovies }
        return try await finding.valueUnlessCancelled
    }

    /// Finding out which movies are on the server: as asked within `serverMoviesLifetime`, else asked
    /// now. Nil without a profile open.
    private func findingServerMovies() -> Task<[MediaItem.ID: Int], any Error>? {
        let now = ContinuousClock.now
        if let serverMovies, now - serverMovies.asked < serverMoviesLifetime {
            return serverMovies.finding
        }
        guard let session = sessionManager.state.session else { return nil }
        let finding = Task { [weak self, client] in
            do {
                let found = try await client.movieTMDbIDs(for: session)
                self?.knownServerMovies = found
                return found
            } catch {
                // Asked again next time.
                if self?.serverMovies?.asked == now { self?.serverMovies = nil }
                throw error
            }
        }
        serverMovies = (now, finding)
        return finding
    }
}

/// Finds the images of items on the server with the server's resolver, and of movies Seerr suggested
/// or found with TMDb's. People's pictures are the server's: only a suggestion's own page, which draws
/// with TMDb's resolver alone, shows Seerr's people.
struct MixedImageResolver: MediaImageResolver {
    let server: any MediaImageResolver
    let suggestions: any MediaImageResolver

    func url(for item: MediaItem, _ kind: MediaImageKind, pixelSize: CGSize) -> URL? {
        (item.isOnServer ? server : suggestions).url(for: item, kind, pixelSize: pixelSize)
    }

    func url(for person: Person, pixelSize: CGSize) -> URL? {
        server.url(for: person, pixelSize: pixelSize)
    }
}

// MARK: Logos

extension MovieRequests {
    /// Whether TMDb can be asked for logos: there's a key to ask with, which TMDb hasn't turned down.
    fileprivate var findsLogos: Bool {
        accounts.tmdbCredential != nil
    }

    /// TMDb's logo for `title`, which Seerr's answers leave out, through the key to use
    /// (`SeerrAccounts.tmdbCredential`): in the language Portfolio shows in, else English, else one in
    /// no language (`TMDbClient.logo(of:language:key:)`). Its path, nil wrapped if TMDb has none, or nil
    /// without a key, or if TMDb couldn't say. A key TMDb turns down isn't used again.
    fileprivate func logo(of title: TMDbTitle) async -> String?? {
        guard let key = accounts.tmdbCredential else { return nil }
        do {
            return .some(try await accounts.tmdb.logo(of: title, language: Self.logoLanguage, key: key))
        } catch TMDbError.invalidKey {
            accounts.tmdbKeyWasTurnedDown(key)
            return nil
        } catch {
            return nil
        }
    }

    /// The language Portfolio shows in, as an ISO 639-1 code, which logos are looked for in first.
    static var logoLanguage: String? {
        Locale.current.language.languageCode?.identifier
    }
}
