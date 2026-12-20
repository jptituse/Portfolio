import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

// Shows beyond the server, and asking for their seasons, through the profile's sign-in to Seerr, as for
// movies.

extension MovieRequests {
    /// Shows Seerr suggests for someone who watched `show`, that aren't on the server, as cards show them,
    /// most alike first, marked as not on it, with where asking for each has got to, which `updates` takes
    /// on: TMDb's recommendations for it, then its similar shows. They're matched by TMDb ID against the
    /// shows the profile can see on the server, and Seerr leaves out those it has all of on its own media
    /// server, and those it has blocklisted. Only shows that have started airing are suggested, as only
    /// movies out are, leaving out adult content while the profile hides it, by its words and TMDb's
    /// keywords for it (`withoutAdultContentAsking(about:)`).
    /// None while Seerr isn't available, for a show without a TMDb ID, or if Seerr or the server can't
    /// say. A show's own page lists them as Related.
    func suggestions(likeShow show: MediaItem, limit: Int, now: Date = .now) async -> [MediaItem] {
        guard isAvailable, show.kind == .series, let tmdbID = show.tmdbID else { return [] }
        async let onServer = try? serverShowIDs()
        let suggested = try? await signedIn { [accounts] session in
            try await accounts.client.suggestedShows(like: tmdbID, session: session)
        }
        guard let suggested, let onServer = await onServer else { return [] }
        let offered = Self.leavingOut(Set(onServer.values).union(await otherServersTMDbIDs(of: .series)), from: aired(suggested, now: now), limit: .max)
        return recorded(Array(await withoutAdultContentAsking(about: offered).prefix(limit)))
    }

    /// Of `shows`, Seerr's beyond the server that it would offer (`SeerrAPI.ShowResult.isOffered`), in
    /// their order, those to suggest to the profile `now`: those that have started airing, as only movies
    /// out at home are suggested (`released(_:limit:now:)`). Every list of shows Seerr suggests goes
    /// through it: a show's Related (`suggestions(likeShow:limit:now:)`) and Home's Top 10 Shows
    /// (`topShows(limit:)`). Search doesn't, as it doesn't ask whether movies are out.
    func aired(_ shows: [MediaItem], now: Date = .now) -> [MediaItem] {
        shows.filter { Self.releaseCheck(premiering: $0.premiereDate, now: now) != .notOut }
    }

    /// The show as Seerr describes it, for its full-screen card and its page, with where asking for it and
    /// each of its seasons has got to, which `updates` takes on.
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func show(_ show: MediaItem) async throws -> SeerrShow {
        #if DEBUG
        if usesSampleRequests { return sampleShow(show) }
        #endif
        guard let tmdbID = show.tmdbID else { throw SeerrError.serverError(statusCode: nil) }
        let found = try await signedIn { [accounts] session in try await accounts.client.show(tmdbID, session: session) }
        updates.record([found.item])
        updates.update(found.seasons, for: found.item.id)
        if found.isAnime { animeShows.insert(found.item.id) } else { animeShows.remove(found.item.id) }
        return found
    }

    /// Whether Seerr has said TMDb marks `show` anime, for which Sonarr has defaults of its own.
    func isAnime(_ show: MediaItem) -> Bool {
        animeShows.contains(show.id)
    }

    /// Asks Seerr to add the show's seasons chosen (`options.seasons`) to the server, as the profile, with
    /// what else they chose. Every card of it shows where asking has got to (`updates`), as Seerr says it
    /// now, with each season's: a show some of which is there stays so while more is asked for.
    ///
    /// - Throws: a `SeerrError`: `.alreadyRequested` if every season asked for is asked for or there
    ///   already; `CancellationError` if the task is cancelled.
    func requestShow(_ show: MediaItem, options: MovieRequestOptions) async throws -> MediaRequest {
        #if DEBUG
        if usesSampleRequests { return sampleShowRequest(show, options: options) }
        #endif
        guard let tmdbID = show.tmdbID else { throw SeerrError.serverError(statusCode: nil) }
        let request = try await signedIn { [accounts] session in try await accounts.client.requestShow(tmdbID, options: options, session: session) }
        do {
            try await refreshShowRequestStatus(of: show)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Seerr took it, but couldn't say where it has got to since: its seasons are as the request.
            markRequested(request.seasons, of: show, is4K: request.is4K, status: request.status)
        }
        return request
    }

    /// Asks Seerr where asking for the show and each of its seasons has got to now, which `updates` takes
    /// on, so every card of it follows: for its page to follow a request along.
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func refreshShowRequestStatus(of show: MediaItem) async throws {
        #if DEBUG
        if usesSampleRequests { return }
        #endif
        guard let tmdbID = show.tmdbID else { throw SeerrError.serverError(statusCode: nil) }
        let found = try await signedIn { [accounts] session in try await accounts.client.requestStatus(ofShow: tmdbID, session: session) }
        updates.update(found.status, for: show.id)
        updates.update(found.seasons, for: show.id)
    }

    /// Marks `seasons` of `show` as at `status` in the version asked for, and the show as asked for, if
    /// it wasn't.
    private func markRequested(_ seasons: [Int], of show: MediaItem, is4K: Bool, status: MediaRequest.Status) {
        let known = updates.seasons(for: show) ?? MediaRequest.SeasonStatuses()
        var version = is4K ? known.fourK : known.standard
        for season in seasons { version[season] = status }
        updates.update(is4K ? MediaRequest.SeasonStatuses(standard: known.standard, fourK: version) : MediaRequest.SeasonStatuses(standard: version, fourK: known.fourK), for: show.id)
        switch updates.status(for: show) {
        case nil, .notRequested, .declined: updates.update(status, for: show.id)
        default: break
        }
    }

    // MARK: Request's choices

    /// What the profile may choose as they request a show (`MovieRequestOffer`, for shows): what Seerr
    /// lets them do, how it takes seasons, and, if they may choose a version or where it goes, its Sonarr
    /// servers with what each offers. Asked once per sign-in and kept, shared by whoever asks meanwhile.
    /// Nil while Seerr isn't available, or if it couldn't say what the profile may do, which is asked
    /// again next time: a show's panel then opens on its seasons alone. One without the Sonarr servers,
    /// which Seerr couldn't list, offers its seasons alone too, and is asked again next time.
    func showRequestOffer() async -> MovieRequestOffer? {
        await findingShowRequestOffer()?.value
    }

    private func findingShowRequestOffer() -> Task<MovieRequestOffer?, Never>? {
        #if DEBUG
        if usesSampleRequests { return Task { .sampleShows } }
        #endif
        guard isAvailable, let session = seerrSession else { return nil }
        let signIn = "\(session.user.id)@\(session.server.url.absoluteString)"
        if let known = showRequestOffer, known.signIn == signIn { return known.finding }
        let finding = Task { [weak self] () -> MovieRequestOffer? in
            guard let self else { return nil }
            let (offer, isWhole) = await self.askShowOffer()
            if !isWhole, self.showRequestOffer?.signIn == signIn { self.showRequestOffer = nil }
            return offer
        }
        showRequestOffer = (signIn, finding)
        return finding
    }

    /// What Seerr lets the profile do and how it takes seasons, then, only if they may choose a version or
    /// where it goes, its Sonarr servers; and whether it's all there, to keep.
    private func askShowOffer() async -> (offer: MovieRequestOffer?, isWhole: Bool) {
        async let settings = try? signedIn { [accounts] session in try await accounts.client.requestSettings(session: session) }
        guard let permissions = try? await signedIn({ [accounts] session in try await accounts.client.permissions(of: session) }) else {
            return (nil, false)
        }
        guard let taken = await settings else {
            return (MovieRequestOffer(permissions: permissions, servers: [], isForShows: true), false)
        }
        guard permissions.canRequest4KShows || permissions.canChooseRequestOptions else {
            return (MovieRequestOffer(permissions: permissions, servers: [], isForShows: true, settings: taken), true)
        }
        // Without its servers, Seerr still takes the seasons, on its defaults.
        guard let servers = try? await signedIn({ [accounts] session in try await accounts.client.sonarrServers(session: session) }) else {
            return (MovieRequestOffer(permissions: permissions, servers: [], isForShows: true, settings: taken), false)
        }
        return (MovieRequestOffer(permissions: permissions, servers: servers, isForShows: true, settings: taken), true)
    }

    // MARK: On the server

    /// The TMDb IDs of the shows the profile can see on their server, by each show's identifier there, as
    /// `serverMovieIDs()` has the movies: what the server last said, which stands while it's asked again
    /// once `serverMoviesLifetime` has passed, else what it says now. Waiting for that stops at a cancel,
    /// while it goes on for whoever else waits. One that couldn't be found out is asked again next time.
    func serverShowIDs() async throws -> [MediaItem.ID: Int] {
        guard let finding = findingServerShows() else { throw JellyfinError.unauthorized }
        if let knownServerShows { return knownServerShows }
        return try await finding.valueUnlessCancelled
    }

    /// Asks the server which shows it has, unless that's known, without waiting for the answer. Nothing
    /// while Seerr isn't available.
    func prepareServerShows() {
        guard isAvailable else { return }
        _ = findingServerShows()
    }

    /// Finding out which shows are on the server: as asked within `serverMoviesLifetime`, else asked now.
    /// Nil without a profile open.
    private func findingServerShows() -> Task<[MediaItem.ID: Int], any Error>? {
        let now = ContinuousClock.now
        if let serverShows, now - serverShows.asked < serverMoviesLifetime {
            return serverShows.finding
        }
        guard let session = sessionManager.state.session else { return nil }
        let finding = Task { [weak self, client] in
            do {
                let found = try await client.showTMDbIDs(for: session)
                self?.knownServerShows = found
                return found
            } catch {
                // Asked again next time.
                if self?.serverShows?.asked == now { self?.serverShows = nil }
                throw error
            }
        }
        serverShows = (now, finding)
        return finding
    }

    // MARK: Samples

    #if DEBUG
    /// A sample show as a made-believe Seerr describes it, for UI tests: its seasons and where asking for
    /// each has got to, from `MediaItemDetails.sampleShow`.
    private func sampleShow(_ show: MediaItem) -> SeerrShow {
        if updates.seasons(for: show) == nil { updates.update(.sampleShow, for: show.id) }
        return SeerrShow(item: show, details: .sampleShow, seasons: updates.seasons(for: show) ?? .sampleShow)
    }

    /// A request for seasons of `show`, made believe: every card of it, and its seasons, show they're
    /// asked for.
    private func sampleShowRequest(_ show: MediaItem, options: MovieRequestOptions) -> MediaRequest {
        let seasons = options.seasons ?? []
        markRequested(seasons, of: show, is4K: options.is4K, status: .requested)
        return MediaRequest(id: "sample-\(show.id)", status: .requested, seasons: seasons, is4K: options.is4K)
    }
    #endif
}
