import Foundation
import Observation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedPlaybackEngine
import PortfolioSharedSeerrClient

/// The open profile, for the main UI to show (on tvOS, at the top of the sidebar). Picking it goes back
/// to the profile picker to switch profiles. It stays signed in, so it opens again from there.
@MainActor
@Observable
public final class CurrentProfileViewModel {
    @ObservationIgnored private let client: JellyfinServerClient
    @ObservationIgnored private let sessionManager: SessionManager
    @ObservationIgnored private let seerr: SeerrAccounts
    @ObservationIgnored private let devicePreferences: DevicePreferences
    // Each kept by item and its server (`MediaItem.key`): Jellyfin makes an item's ID from its file's
    // path, so two of a profile's servers can share IDs.
    /// Where items play from, found ahead of Play, by item.
    @ObservationIgnored private var preparedSources: [MediaItem.Key: PreparedSource] = [:]
    /// Each item's details, asked once a full-screen card or page shows them, kept while the profile is
    /// open. A failed ask is forgotten, so the next asks again.
    @ObservationIgnored private var details: [MediaItem.Key: Task<MediaItemDetails, any Error>] = [:]
    /// Items like each item, asked along with its details, so its page opens with them.
    @ObservationIgnored private var similarItems: [MediaItem.Key: Task<[MediaItem], any Error>] = [:]
    /// Each show's episodes, by show, asked along with a show's or an episode's details.
    @ObservationIgnored private var episodes: [MediaItem.Key: Task<[MediaItem], any Error>] = [:]
    /// The answers so far, so a page opens on them rather than waiting a moment for the asks to end.
    @ObservationIgnored private var knownDetails: [MediaItem.Key: MediaItemDetails] = [:]
    @ObservationIgnored private var knownSimilarItems: [MediaItem.Key: [MediaItem]] = [:]
    @ObservationIgnored private var knownEpisodes: [MediaItem.Key: [MediaItem]] = [:]
    /// Each show's episodes as the server has them, asked ahead of Play on the show, by show.
    @ObservationIgnored private var preparedEpisodes: [MediaItem.Key: PreparedEpisodes] = [:]
    /// The cards of shows whose details were asked for, by show, to show their next episode again
    /// once one has played.
    @ObservationIgnored private var showCards: [MediaItem.Key: NSHashTable<MediaCardViewModel>] = [:]
    /// Where the profile got to in what they've played here, for every card to show.
    public let userDataUpdates = UserDataUpdates()
    /// The profile's own settings.
    public let preferences: ProfilePreferences?
    /// What other apps and the server's dashboard ask of this app while the profile is open, through its
    /// server, once the main UI starts it: it lives exactly as long as the profile is open, as this does.
    /// Next and Previous ask for the show's episodes afresh, so they go by where the user is now.
    public let remoteControl: RemoteControlViewModel
    /// Movies beyond the profile's server that Seerr suggests, for Home's rows to mix in, and asking for
    /// them (`makeMovieRequest(for:)`).
    public let movieRequests: MovieRequests
    /// Trailers playing in cards while browsing: a title's own on the server, else its clip, and one
    /// beyond it, which Seerr suggested, from YouTube through the server's Portfolio plugin. The main UI
    /// gives it the engine to play them in, and holds it while the player is up or the app is away.
    public let trailers: TrailerPreviews
    /// Finding subtitles for what's on the server, from the player and an item's page, or reporting
    /// them through Seerr for someone the server doesn't let find them (#75).
    public let subtitles: SubtitleFinding
    /// The profile's reports of titles' audio and subtitles missing or wrong, followed until they're
    /// marked fixed, when a notice says so where remote control's messages show.
    public let trackReports: TrackReports
    /// Whether the main UI opens onto Settings › Profile & Accounts rather than Home, as the profile
    /// picker's Profile Settings asks: read once, as the main UI first shows (`takeOpensOnSettings()`).
    @ObservationIgnored var opensOnSettings = false

    init(
        client: JellyfinServerClient,
        sessionManager: SessionManager,
        seerr: SeerrAccounts,
        devicePreferences: DevicePreferences,
        defaults: UserDefaults = .standard
    ) {
        self.client = client
        self.sessionManager = sessionManager
        self.seerr = seerr
        self.devicePreferences = devicePreferences
        // Kept by the profile's ID, the account it started from, whichever of its accounts are open.
        let preferences = sessionManager.state.profile.map { ProfilePreferences(profile: $0.id, defaults: defaults) }
        self.preferences = preferences
        movieRequests = MovieRequests(accounts: seerr, client: client, sessionManager: sessionManager, preferences: preferences)
        let trackReports = TrackReports(preferences: preferences, movieRequests: movieRequests)
        self.trackReports = trackReports
        subtitles = SubtitleFinding(client: client, sessionManager: sessionManager, movieRequests: movieRequests, reports: trackReports, preferences: preferences)
        let trailerSources = TrailerSources(client: client, sessionManager: sessionManager, movieRequests: movieRequests, preferences: preferences)
        trailers = TrailerPreviews(
            findSource: { try await trailerSources.source(for: $0) },
            isMuted: { devicePreferences.mutesPreviews },
            setMuted: { devicePreferences.mutesPreviews = $0 }
        )
        remoteControl = RemoteControlViewModel(
            sessionManager: sessionManager,
            source: client,
            items: { [client, sessionManager] ids in
                guard let session = sessionManager.state.session else { throw JellyfinError.unauthorized }
                return try await client.items(ids, session: session)
            },
            episodes: { [client, sessionManager] show in
                guard let session = sessionManager.state.session else { throw JellyfinError.unauthorized }
                return try await client.episodes(ofShow: show, session: session)
            },
            userData: { [userDataUpdates] in userDataUpdates.userData(for: $0) }
        )
        trackReports.onNotice = { [remoteControl] in remoteControl.showNotice(header: $0, text: $1) }
    }

    /// Who's signed in, with the lead account's name and picture, and the servers they're on.
    public var tile: ProfileTile? {
        sessionManager.state.profile.map { profile in
            ProfileTile(
                id: profile.session.user.id,
                name: profile.session.user.name,
                detail: ProfileTile.serverNames(profile.sessions.map(\.server.name)),
                pictureURL: client.pictureURL(for: profile.session.user, on: profile.session.server)
            )
        }
    }

    public func switchProfile() {
        sessionManager.closeProfile()
    }

    /// The profile's Home, loading from their server, its rows of movies like one they watched going on
    /// with Seerr's suggestions while Seerr is available for them, its head from each of their servers.
    public func makeHomeViewModel() -> HomeViewModel {
        HomeViewModel(
            client: client,
            session: sessionManager.state.session,
            otherSessions: Array(sessionManager.state.profile?.sessions.dropFirst() ?? []),
            userDataUpdates: userDataUpdates,
            preferences: preferences,
            movieRequests: movieRequests
        )
    }

    /// Settings, for this device and this profile.
    ///
    /// - Parameter engine: the playback engine's name and version, for About.
    /// Whether the main UI opens onto Settings › Profile & Accounts, once: asked again, it's Home.
    public func takeOpensOnSettings() -> Bool {
        defer { opensOnSettings = false }
        return opensOnSettings
    }

    public func makeSettingsViewModel(engine: (name: String, version: String)) -> SettingsViewModel {
        SettingsViewModel(
            devicePreferences: devicePreferences,
            profilePreferences: preferences,
            sessionManager: sessionManager,
            client: client,
            seerr: seerr,
            engine: engine
        )
    }

    /// The full-screen card of a movie, a show or a collection beyond the profile's server that Seerr
    /// suggested (`movieRequests`), with Request in place of Play, and its page below it, as an item's,
    /// all from Seerr: nothing on it asks the server of it. A collection's page lists its movies, the
    /// server's own where the profile can see them there, with where they got to in them.
    public func makeMovieRequest(for card: MediaCardViewModel) -> MovieRequestViewModel {
        MovieRequestViewModel(card: card, requests: movieRequests, serverName: serverName, userDataUpdates: userDataUpdates)
    }

    /// The name of the profile's server, which what's said of requesting a movie beyond it names.
    public var serverName: String {
        sessionManager.state.session?.server.name ?? String(localized: "the server")
    }

    /// Everyone's requests in Seerr, to approve and decline, for a profile who can manage them there:
    /// listed in the sidebar only then (`MediaRequestsViewModel.isListed`).
    public func makeMediaRequestsViewModel() -> MediaRequestsViewModel {
        MediaRequestsViewModel(service: movieRequests.managing, serverName: sessionManager.state.session?.server.name ?? "the server")
    }

    /// Search, of the profile's server, and of Seerr for movies beyond it while Seerr is available to
    /// them (`movieRequests.isAvailable`).
    public func makeSearchViewModel() -> SearchViewModel {
        makeSearchViewModel(requests: movieRequests.searching)
    }

    func makeSearchViewModel(requests: MovieRequestSearch) -> SearchViewModel {
        SearchViewModel(
            client: client,
            session: sessionManager.state.session,
            userDataUpdates: userDataUpdates,
            requests: requests,
            devicePreferences: devicePreferences
        )
    }

    /// The profile's libraries, loading from their server.
    public func makeLibrariesViewModel() -> LibrariesViewModel {
        LibrariesViewModel(
            client: client,
            session: sessionManager.state.session,
            otherSessions: Array(sessionManager.state.profile?.sessions.dropFirst() ?? []),
            userDataUpdates: userDataUpdates
        )
    }

    /// What Search shows before anything's typed: the profile's collections and genres, from their server.
    public func makeSearchBrowseViewModel() -> SearchBrowseViewModel {
        SearchBrowseViewModel(client: client, session: sessionManager.state.session, userDataUpdates: userDataUpdates)
    }

    /// Discover: movies beyond the profile's server to find and request, from Seerr's lists and genres,
    /// laid out as a library, for the sidebar to list while Seerr is available to the profile
    /// (`movieRequests.isAvailable`). Each list's first page is one of Seerr's, so showing it asks Seerr
    /// for a page of each list and genre. Its posters say where asking for each has got to as Seerr last
    /// said (`movieRequests.updates`), as Home's do.
    public func makeDiscoverViewModel() -> LibraryViewModel {
        LibraryViewModel(
            source: DiscoverSource(requests: movieRequests, serverName: sessionManager.state.session?.server.name ?? "The server"),
            requestUpdates: movieRequests.updates,
            firstPageSize: SeerrClient.moviesPerPage,
            pageSize: 2 * SeerrClient.moviesPerPage
        )
    }

    /// Asks the profile's server for what `card`'s item's page shows beyond the card, once its full-screen
    /// actions are in use, so the card shows its format badges and credits, and its page opens on them.
    /// A movie beyond the server, which Seerr suggested, has none there, and nothing is asked of the
    /// server: its card, a platter highlighted in a row or one growing to full screen, finds its logo on
    /// TMDb, and asks Seerr for its runtime, genres, rating and credits (`MovieRequests.details(of:)`,
    /// kept per movie).
    public func prepareDetails(for card: MediaCardViewModel) {
        guard card.item.isOnServer else {
            card.findLogo()
            Task { [movieRequests] in
                guard let found = try? await movieRequests.details(of: card.item) else { return }
                card.item = found.item
                card.detailInfo.update(with: found.details)
            }
            return
        }
        Task { [weak self] in _ = try? await self?.similarItems(to: card.item) }
        if let show = Self.showKey(of: card.item) {
            // A show's card describes its next episode, which Play plays, saying meanwhile that it's being
            // found, so what describes it can wait for it.
            let findsNextEpisode = card.item.kind == .series
            if findsNextEpisode {
                let cards = showCards[show] ?? .weakObjects()
                cards.add(card)
                showCards[show] = cards
                if card.nextEpisode == nil { card.isFindingNextEpisode = true }
            }
            Task { [weak self] in
                defer { if findsNextEpisode { card.isFindingNextEpisode = false } }
                guard let episodes = try? await self?.episodes(ofShow: show) else { return }
                self?.showNextEpisode(on: card, of: episodes)
            }
        }
        Task { [weak self] in
            guard let found = try? await self?.details(of: card.item) else { return }
            card.detailInfo.update(with: found)
        }
    }

    /// The page of `card`'s item, below its full-screen card, from the profile's server.
    ///
    /// - Parameter listsEpisodes: whether a show's or an episode's page lists the show's episodes: not
    ///   an episode's own, opened from that list, which goes straight on to its cast.
    public func makeDetail(for card: MediaCardViewModel, listsEpisodes: Bool = true) -> MediaDetailViewModel {
        let item = card.item
        let session = session(for: item)
        let show = listsEpisodes ? Self.showKey(of: item) : nil
        var loadEpisodes: (@MainActor () async throws -> [MediaItem])?
        if let show {
            loadEpisodes = { [weak self] in
                guard let self else { throw CancellationError() }
                return try await episodes(ofShow: show)
            }
        }
        let serverImages = self.serverImages
        var loadSimilar: @MainActor () async throws -> [MediaItem] = { [weak self] in
            guard let self else { throw CancellationError() }
            return try await similarItems(to: item)
        }
        // A collection on the server lists what's in it, in the order it came out, as Home's row of it
        // does: made as any item's page, it showed none of it (the owner saw it). What's like it is found
        // from its titles too, with Seerr's beyond the server, since the server finds little like a
        // collection itself.
        var loadCollectionItems: (@MainActor () async throws -> [MediaItem])?
        var images: (any MediaImageResolver)? = serverImages
        var requestUpdates: MediaRequestUpdates?
        let isCollection = item.kind == .boxSet && item.isOnServer
        if isCollection {
            let collected = SharedLoad { [client] in
                guard let session else { throw JellyfinError.unauthorized }
                return try await client.itemsInReleaseOrder(ofCollection: item.id, for: session, limit: Self.collectionItemLimit)
            }
            loadCollectionItems = { try await collected.value }
            loadSimilar = { [weak self] in
                guard let self else { throw CancellationError() }
                return await collectionSuggestions(for: item, items: (try? await collected.value) ?? [])
            }
            images = serverImages.map { movieRequests.images(alongside: $0) }
            requestUpdates = movieRequests.updates
        }
        return MediaDetailViewModel(
            card: card,
            loadDetails: { [weak self] in
                guard let self else { throw CancellationError() }
                return try await details(of: item)
            },
            loadSimilar: loadSimilar,
            loadEpisodes: loadEpisodes,
            loadCollectionItems: loadCollectionItems,
            images: images,
            userDataUpdates: userDataUpdates,
            requestUpdates: requestUpdates,
            details: knownDetails[item.key],
            similar: isCollection ? nil : knownSimilarItems[item.key],
            episodes: show.flatMap { knownEpisodes[$0] }
        )
    }

    /// `person`'s page, from the profile's server: who they are, and every movie and show they're in
    /// there that the profile can see.
    public func makePersonDetail(for person: Person) -> PersonDetailViewModel {
        let session = sessionManager.state.profile?.session(for: person)
        return PersonDetailViewModel(
            person: person,
            loadDetails: { [client] in
                guard let session else { throw JellyfinError.unauthorized }
                return try await client.details(of: person, session: session)
            },
            loadMovies: { [client] in
                guard let session else { throw JellyfinError.unauthorized }
                return try await client.movies(featuring: person, session: session)
            },
            loadShows: { [client] in
                guard let session else { throw JellyfinError.unauthorized }
                return try await client.shows(featuring: person, session: session)
            },
            images: serverImages,
            userDataUpdates: userDataUpdates
        )
    }

    /// How many times the profile has marked something watched or not here: Home loads again as it
    /// changes, so a movie marked watched leaves Continue Watching, and its rows that follow what's
    /// watched are asked again.
    public private(set) var watchedMarks = 0

    /// Marks `item` watched, or not, on the profile's server (#84), and shows it everywhere at once: its
    /// cards and pages read `userDataUpdates`, filled as it's asked, before the server has said, then
    /// with the server's own word. Marking a show marks every episode, and an episode or a show moves
    /// the show's cards on to the episode Play plays now. If the server can't mark it, it goes back to
    /// as it was. Nothing beyond the server is marked.
    public func setWatched(_ isWatched: Bool, _ item: MediaItem) async {
        guard item.isOnServer, let session = session(for: item) else { return }
        let show = Self.showKey(of: item)
        // The item, and a show's episodes known here, as they'll be.
        let marked = [item] + (item.kind == .series ? knownEpisodes[item.key] ?? [] : [])
        let previous = marked.map { ($0.id, userDataUpdates.userData(for: $0)) }
        let asOf = Date.now
        for (id, before) in previous {
            let after = UserData(
                isPlayed: isWatched,
                isFavorite: before.isFavorite,
                playCount: isWatched ? max(1, before.playCount) : 0,
                lastPlayed: isWatched ? asOf : nil
            )
            userDataUpdates.update(after, for: id, asOf: asOf)
        }
        if let show { showNextEpisodes(ofShow: show) }
        do {
            let userData = try await client.setWatched(isWatched, item, session: session)
            userDataUpdates.update(userData, for: item.id, asOf: .now)
        } catch {
            for (id, before) in previous { userDataUpdates.update(before, for: id, asOf: .now) }
            if let show { showNextEpisodes(ofShow: show) }
            return
        }
        // The show's episodes as the server has them now, asked afresh.
        if let show {
            episodes[show] = nil
            if let fresh = try? await episodes(ofShow: show) {
                for episode in fresh { userDataUpdates.update(episode.userData, for: episode.id, asOf: .now) }
            }
            showNextEpisodes(ofShow: show)
        }
        watchedMarks += 1
    }

    /// Describes the next of a show's `episodes` on its `card`, with what's been played here since.
    private func showNextEpisode(on card: MediaCardViewModel, of episodes: [MediaItem]) {
        guard card.item.kind == .series,
              let next = MediaDetailViewModel.startingEpisode(of: card.item, in: episodes, userData: userDataUpdates.userData(for:)) else { return }
        card.show(nextEpisode: next)
    }

    /// Once an episode of `show` has played, its show's cards describe the next one.
    private func showNextEpisodes(ofShow show: MediaItem.Key) {
        guard let episodes = knownEpisodes[show] else { return }
        for card in showCards[show]?.allObjects ?? [] {
            showNextEpisode(on: card, of: episodes)
        }
    }

    /// The show `show`'s episodes from its server, asked once and shared.
    private func episodes(ofShow show: MediaItem.Key) async throws -> [MediaItem] {
        if let asked = episodes[show] {
            return try await asked.value
        }
        guard let session = sessionManager.state.profile?.session(onServerOf: show.serverID) else { throw JellyfinError.unauthorized }
        let asking = Task { [client] in try await client.episodes(ofShow: show.id, session: session) }
        episodes[show] = asking
        do {
            let found = try await asking.value
            knownEpisodes[show] = found
            return found
        } catch {
            if episodes[show] == asking { episodes[show] = nil }
            throw error
        }
    }

    /// The show `item` is or belongs to, on its server, for what's kept of the show.
    private static func showKey(of item: MediaItem) -> MediaItem.Key? {
        MediaDetailViewModel.showID(of: item).map { MediaItem.Key(serverID: item.serverID, id: $0) }
    }

    /// The open profile's session on `item`'s server (`OpenProfile.session(for:)`).
    private func session(for item: MediaItem) -> UserSession? {
        sessionManager.state.profile?.session(for: item)
    }

    /// The open profile's images, each on its item's or person's server.
    private var serverImages: JellyfinImageResolver? {
        sessionManager.state.profile.flatMap { JellyfinImageResolver(servers: $0.sessions.map(\.server)) }
    }

    /// Items like `item` from the profile's server, asked once and shared.
    private func similarItems(to item: MediaItem) async throws -> [MediaItem] {
        if let asked = similarItems[item.key] {
            return try await asked.value
        }
        guard let session = session(for: item) else { throw JellyfinError.unauthorized }
        let asking = Task { [client] in try await client.similarItems(to: item, session: session) }
        similarItems[item.key] = asking
        do {
            let found = try await asking.value
            knownSimilarItems[item.key] = found
            return found
        } catch {
            if similarItems[item.key] == asking { similarItems[item.key] = nil }
            throw error
        }
    }

    /// What a collection on the server's page suggests as Related (the owner's ask: "we also need
    /// suggestions when available in the collection pages"): the server's items like the collection, then
    /// like each of its first `MovieRequests.collectionSuggestionSources` titles, taken in turn, each once,
    /// leaving out the collection and its own titles, up to `collectionServerSuggestionCount`; then, with
    /// Seerr, its movies like them beyond the server, up to `collectionSeerrSuggestionCount`. The server
    /// finds little like a collection itself, which has no genres or people of its own.
    private func collectionSuggestions(for collection: MediaItem, items: [MediaItem]) async -> [MediaItem] {
        async let fromSeerr = movieRequests.suggestions(likeCollectionOf: items, limit: Self.collectionSeerrSuggestionCount)
        let sources = [collection] + items.prefix(MovieRequests.collectionSuggestionSources)
        // Asked together, kept in that order.
        let lists = await withTaskGroup(of: (Int, [MediaItem]).self) { group in
            for (index, source) in sources.enumerated() {
                group.addTask { (index, (try? await self.similarItems(to: source)) ?? []) }
            }
            var lists = Array(repeating: [MediaItem](), count: sources.count)
            for await (index, list) in group { lists[index] = list }
            return lists
        }
        let fromServer = MovieRequests.inTurn(lists, leavingOut: [collection] + items, limit: Self.collectionServerSuggestionCount)
        let beyond = MovieRequests.inTurn([await fromSeerr], leavingOut: [collection] + items + fromServer, limit: Self.collectionSeerrSuggestionCount)
        return fromServer + beyond
    }

    /// How many of the server's titles and of Seerr's a collection's Related suggests at most (mine).
    static let collectionServerSuggestionCount = 16
    static let collectionSeerrSuggestionCount = 8

    /// `item`'s details from the profile's server, asked once and shared.
    private func details(of item: MediaItem) async throws -> MediaItemDetails {
        if let asked = details[item.key] {
            return try await asked.value
        }
        guard let session = session(for: item) else { throw JellyfinError.unauthorized }
        let asking = Task { [client] in try await client.details(of: item, session: session) }
        details[item.key] = asking
        do {
            let found = try await asking.value
            knownDetails[item.key] = found
            return found
        } catch {
            if details[item.key] == asking { details[item.key] = nil }
            throw error
        }
    }

    /// Asks the profile's server where `item` plays from ahead of time, such as once its detail view
    /// opens, so its Play starts sooner. The next player for it uses the answer, within
    /// `preparedSourceLifetime`; asking again meanwhile does nothing. A movie beyond the server, which
    /// Seerr suggested, doesn't play from it.
    public func preparePlayback(of item: MediaItem) {
        guard item.isOnServer else { return }
        // A show plays its next episode, found first.
        if item.kind == .series {
            Task { [weak self] in
                guard let self, let (episode, _) = await nextEpisode(ofShow: item, takingPrepared: false) else { return }
                preparePlayback(of: episode)
            }
            return
        }
        guard let session = session(for: item) else { return }
        let now = ContinuousClock.now
        preparedSources = preparedSources.filter { now - $0.value.asked < Self.preparedSourceLifetime }
        guard preparedSources[item.key] == nil else { return }
        let request = PlaybackDefaults(preferences, item: item).startingRequest
        let finding = Task { [client] in try await client.playbackSource(for: item, request, session: session) }
        preparedSources[item.key] = PreparedSource(finding: finding, asked: now)
    }

    /// The episode Play on `show` plays, and where from: where the user is in it, as its page's row of
    /// episodes starts (`MediaDetailViewModel.startingEpisode(of:in:userData:)`), resuming it if
    /// they're partway through. The show's episodes are asked of the server as Play is pressed, so it
    /// goes by where the user got to wherever they played it, with what they've played here since; asked
    /// ahead (`preparePlayback(of:)`), that answer is used once, within 2 minutes. Nil if the show has no
    /// episodes, or the server couldn't say and none are known.
    public func nextEpisode(ofShow show: MediaItem) async -> (episode: MediaItem, start: PlaybackStart)? {
        await nextEpisode(ofShow: show, takingPrepared: true)
    }

    private func nextEpisode(ofShow show: MediaItem, takingPrepared: Bool) async -> (episode: MediaItem, start: PlaybackStart)? {
        let now = ContinuousClock.now
        preparedEpisodes = preparedEpisodes.filter { now - $0.value.asked < Self.preparedSourceLifetime }
        let prepared = preparedEpisodes[show.key] ?? PreparedEpisodes(finding: Task { [weak self] in
            guard let self, let session = session(for: show) else { return nil }
            return try? await client.episodes(ofShow: show.id, session: session)
        }, asked: now)
        preparedEpisodes[show.key] = takingPrepared ? nil : prepared
        var episodes = await prepared.finding.value
        if episodes == nil { episodes = knownEpisodes[show.key] }
        guard let episodes else { return nil }
        let next = MediaDetailViewModel.startingEpisode(of: show, in: episodes) { [userDataUpdates] in userDataUpdates.userData(for: $0) }
        return next.map { ($0, userDataUpdates.userData(for: $0).canResume ? .resuming : .beginning) }
    }

    /// A player for `item`, played from the profile's server, from the beginning, resuming or from a
    /// position another app named: as it is
    /// wherever the server will send it so, else as a stream the server makes, and as one for any choice
    /// of tracks or quality that needs it, the server stopping each stream the player moves on from.
    /// Resuming starts where the server says the user got to when Play is pressed, wherever they
    /// played it, or else where this app last knew. The server hears when it starts, where it is as it
    /// plays and where it stops; a report that fails changes nothing on screen. Once it has stopped,
    /// The user's state for `item` once they stopped playing it at `position`, as a Jellyfin server
    /// saves it (`MinResumePct`, `MaxResumePct`): nothing to resume in its first 5%, and watched past
    /// 90%, played just now. It stands until the server's own word comes.
    nonisolated static func userData(of item: MediaItem, stoppedAt position: Duration, after previous: UserData) -> UserData {
        let share = item.runtime.map { $0 > .zero ? position / $0 : 0 } ?? 0
        let isFinished = share > 0.9
        return UserData(
            isPlayed: previous.isPlayed || isFinished,
            isFavorite: previous.isFavorite,
            playbackPosition: isFinished || share < 0.05 ? .zero : position,
            playCount: previous.playCount + (isFinished ? 1 : 0),
            lastPlayed: .now
        )
    }

    /// `userDataUpdates` has the server's word on where the user got to.
    /// Where it plays from was found already if it was prepared; if that failed, it's asked again.
    /// Its info panel shows the item, and its cast and format once the server has said, asked once
    /// playback has started, and shared with the item's page.
    /// An episode's player offers the next episode as it ends, as the profile's Settings' Credits says
    /// (Up Next): the one after it, as remote control's Next finds it (`episode(after:)`), asked once
    /// playback has started, its source prepared as it's offered, and played in a player made here, in
    /// this one's engine.
    /// Auto streams no faster than the profile's Settings say, and it starts in their audio and subtitle
    /// languages, on Style's Original if the item, or its show, played last with it, which it keeps for
    /// the item, or for the whole show (`PlaybackDefaults`). Its More menu changes this device's video and
    /// audio settings, as Settings does.
    ///
    /// - Parameters:
    ///   - autoplays: how many episodes in a row Up Next has played up to this one, with nothing pressed.
    ///   - makeEngine: the engine to play it in, of the app's choosing.
    public func makePlayer(
        for item: MediaItem,
        from start: PlaybackStart = .beginning,
        autoplays: Int = 0,
        makeEngine: () throws -> any PlaybackEngine
    ) -> PlayerViewModel {
        let session = session(for: item)
        let prepared = takePreparedSource(for: item.key)
        let defaults = PlaybackDefaults(preferences, item: item)
        // Asked at once, while where it plays from is found, so resuming doesn't wait for it.
        let resumePosition = start == .resuming ? Task { [client, userDataUpdates] in
            guard let session, let userData = try? await client.userData(for: item, session: session) else {
                return userDataUpdates.userData(for: item).playbackPosition
            }
            return userData.playbackPosition
        } : nil
        return PlayerViewModel(
            title: item.name,
            subtitle: PlayerViewModel.subtitle(for: item),
            makeEngine: makeEngine,
            startingAt: { await resumePosition?.value ?? start.position ?? .zero },
            source: { [client] request in
                // Prepared as a player starts.
                if request == defaults.startingRequest, let prepared, let found = try? await prepared.value { return found }
                guard let session else { throw JellyfinError.unauthorized }
                return try await client.playbackSource(for: item, request, session: session)
            },
            describe: { error in
                LoadingFailure.message(for: error, server: session?.server.name ?? "The server", activity: "starting \(item.name)")
            },
            stopTranscoding: { [client] source in
                guard let session else { return }
                try? await client.stopTranscoding(source, session: session)
            },
            reportStarted: { [client] source, position in
                guard let session else { return }
                try? await client.reportPlaybackStarted(of: item, from: source, at: position, session: session)
            },
            reportProgress: { [client] source, position, isPaused in
                guard let session else { return }
                try? await client.reportPlaybackProgress(of: item, from: source, at: position, isPaused: isPaused, session: session)
            },
            reportStopped: { [weak self, client, userDataUpdates] source, position in
                guard let session else { return }
                // Where it stopped, at once, so the detail view Back lands on shows it as the player
                // fades, rather than once the server has answered twice.
                userDataUpdates.update(Self.userData(of: item, stoppedAt: position, after: userDataUpdates.userData(for: item)), for: item.id)
                // Its show's cards describe the episode Play plays now, and how much of it is left, at
                // once too.
                if let show = Self.showKey(of: item) { self?.showNextEpisodes(ofShow: show) }
                try? await client.reportPlaybackStopped(of: item, from: source, at: position, session: session)
                // What the server made of it, such as whether it's watched now, for the cards to show.
                if let userData = try? await client.userData(for: item, session: session) {
                    userDataUpdates.update(userData, for: item.id)
                    if let show = Self.showKey(of: item) { self?.showNextEpisodes(ofShow: show) }
                }
            },
            devicePreferences: devicePreferences,
            playbackDefaults: defaults,
            rememberOriginalSubtitles: { [preferences] in preferences?.setShowsOriginalSubtitles($0, for: item) },
            trickplay: { [client] source in
                guard let session else { return nil }
                return try? await client.trickplay(for: item, versionID: source.versionID, pixelWidth: Self.trickplayWidth, session: session)
            },
            info: PlayerInfoViewModel(
                item: item,
                images: serverImages,
                details: knownDetails[item.key],
                loadDetails: { [weak self] in try? await self?.details(of: item) }
            ),
            // Without them, nothing's skipped.
            segments: { [client] _ in
                guard let session else { return [] }
                return (try? await client.segments(of: item, session: session)) ?? []
            },
            upNext: item.kind == .episode ? upNext(after: item, autoplays: autoplays) : nil,
            subtitleSearch: subtitles.makeSearch(for: item),
            audioReport: subtitles.makeAudioReport(for: item)
        )
    }

    /// How a player of `episode` moves on to the next one, the `autoplays`th in a row.
    private func upNext(after episode: MediaItem, autoplays: Int) -> PlayerViewModel.UpNext {
        PlayerViewModel.UpNext(
            autoplays: autoplays,
            images: serverImages,
            find: { [weak self] in await self?.episode(after: episode) },
            prepare: { [weak self] in self?.preparePlayback(of: $0) },
            makePlayer: { [weak self] next, start, engine, autoplays in
                self?.makePlayer(for: next, from: start, autoplays: autoplays) { engine }
            }
        )
    }

    /// The episode after `episode`, and where it plays from, as remote control's Next finds it: in the
    /// order the server lists its show's episodes now, resuming it if the profile is partway through.
    /// Nil after the last, or if the server couldn't say.
    func episode(after episode: MediaItem) async -> (episode: MediaItem, start: PlaybackStart)? {
        guard let show = episode.episode?.seriesID, let session = session(for: episode),
              let episodes = try? await client.episodes(ofShow: show, session: session) else { return nil }
        return RemoteControlViewModel.episode(1, from: episode, in: episodes) { [userDataUpdates] in userDataUpdates.userData(for: $0) }
    }

    /// How wide, in pixels, the server's pictures for the player's scrubbing preview are best: as the
    /// preview is drawn on a 4K TV, 400 points at 2 pixels each.
    nonisolated static let trickplayWidth = 800

    /// The source found ahead of time for an item, if it's still fresh: used once, since each playback
    /// is a play session of its own.
    private func takePreparedSource(for item: MediaItem.Key) -> Task<PlaybackSource, any Error>? {
        guard let prepared = preparedSources.removeValue(forKey: item),
              ContinuousClock.now - prepared.asked < Self.preparedSourceLifetime else { return nil }
        return prepared.finding
    }

    /// How long where an item plays from, found ahead of Play, is used for.
    static let preparedSourceLifetime = Duration.seconds(120)

    /// The most a collection's page lists of what's in it (mine): more than any film series, and its row
    /// draws only the posters it has come to.
    static let collectionItemLimit = 200

    private struct PreparedSource {
        let finding: Task<PlaybackSource, any Error>
        let asked: ContinuousClock.Instant
    }

    /// A show's episodes, asked ahead of Play on the show: nil if the server couldn't say.
    private struct PreparedEpisodes {
        let finding: Task<[MediaItem]?, Never>
        let asked: ContinuousClock.Instant
    }
}
