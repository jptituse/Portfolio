import Foundation
import Observation
import PortfolioShared
import PortfolioSharedSeerrClient

/// What Request opens on a movie's, a show's or a collection's full-screen card or page
/// (`MovieRequestOffer`): a panel drawn as the player's menus are (`PlayerMenu`), as Seerr's own request
/// window offers it. For a show, its seasons, and for a collection of movies, its movies; then the
/// version, Standard or 4K, for someone who may ask for 4K; then, under Advanced, for someone Seerr takes
/// them from, the server (only while there's more than one for the version), quality profile, root folder
/// and a Sonarr's language profile, each a submenu showing what's chosen under it. Everything starts on
/// Seerr's default: the version's default server, and its default profile, folder and language profile
/// (a Sonarr's anime ones for a show TMDb marks anime).
///
/// Request isn't one of its rows but a button at its bottom (`requestButton`), which asks with what's
/// chosen, focus starting on it (the owner's call), or on the first row while it can't ask, as for a
/// show or a collection with nothing left to ask for. It stays there while a submenu opens above it, so
/// what's chosen there can be asked for at once.
///
/// A movie's opens only for someone with anything to choose. A show's always does, for its seasons
/// (`seasons`): All Seasons, then each season with episodes, those asked for already or there in the
/// version marked as such and not to be picked, as Seerr's own window has them. It starts on every season
/// not asked for yet but the specials (the owner's call: Seerr's window starts on none), and lists them
/// only where Seerr takes them. All Seasons picks every season listed that can still be asked for, the
/// specials too, unless they're all picked, when it unpicks them all, and is checked only while they are
/// (the owner's call), so with the specials listed it starts unchecked. Where Seerr takes seasons only all
/// together (partial requests off), there are none to pick, and Request asks for every one not asked for
/// yet.
///
/// A collection's always opens too, for its movies (`movies`), as Seerr's own window for a collection
/// does: All Movies, then each movie in release order, those there or asked for already marked as such
/// and not to be picked. It starts on every movie not asked for yet (Seerr's window starts on none), All
/// Movies picking them all unless they're all picked, when it unpicks them all, as All Seasons does, and
/// its version and Advanced are a movie's, on Radarr.
///
/// Choosing a version changes it in place, a show's seasons starting over on those not asked for in it,
/// and a collection's movies on all those not asked for; choosing in a submenu goes back to the panel, on
/// the row it opened from, but for seasons and movies, which are picked and unpicked in place. Menu goes
/// back out of a submenu, else closes the panel without asking.
///
/// What's sent (`options`) is the version and a show's seasons, and for someone who may choose, the
/// server, and its profile, folder and language profile only where they aren't its defaults: left to
/// Seerr, its override rules still apply to them, as they do to Seerr's own window, which starts on what
/// they pick.
///
/// Approving a request someone made (`init(approving:offer:isAnime:onApprove:onClose:)`, the owner's
/// ask), it's what Seerr's own window offers a manager approving one: the server, quality profile, root
/// folder and a show's language profile, starting on what the request named, else the defaults for its
/// version, which can't change, as Seerr doesn't let an edit change it, and Approve at its bottom.
@MainActor
@Observable
public final class MovieRequestOptionsViewModel: Identifiable {
    public let offer: MovieRequestOffer
    /// Whether the 4K version is chosen.
    public private(set) var is4K = false
    /// The server, profile, folder and language profile chosen, for the version: nil where there's none
    /// to choose.
    public private(set) var serverID: Int?
    public private(set) var profileID: Int?
    public private(set) var rootFolder: String?
    public private(set) var languageProfileID: Int?
    /// A show's seasons picked, by number.
    public private(set) var pickedSeasons: Set<Int> = []
    /// A collection's movies picked.
    public private(set) var pickedMovies: Set<MediaItem.ID> = []
    /// Where focus goes as the panel, or a submenu, opens or comes back: Request, at the panel's bottom,
    /// at first, or the first row while it can't ask.
    public private(set) var focusTarget: PlayerMenu.Item.ID? = Row.request

    /// A show's seasons, with where asking for each has got to: nil for a movie or a collection.
    public let seasons: Seasons?
    /// A collection's movies, with where asking for each has got to: nil for a movie or a show.
    public let movies: Movies?
    /// Whether it's a show TMDb marks anime, for which a Sonarr has defaults of its own.
    private let isAnime: Bool
    /// The submenu open, if one is.
    private var submenu: PlayerMenu.ID?
    /// Approving a request: where it started, and what approves it. Nil while asking for something.
    private let approval: Approval?
    /// Asks with what's chosen, and for a collection, its movies picked.
    @ObservationIgnored private let onRequest: (MovieRequestOptions, [MediaItem]) -> Void
    @ObservationIgnored private let onClose: () -> Void

    /// A request being approved: where it was to go as it opened, to tell whether anything has changed,
    /// whether it's for a show, and what approves it.
    private struct Approval {
        let start: MovieRequestOptions
        let isShow: Bool
        let onApprove: (MovieRequestOptions?) -> Void
    }

    /// A show's seasons, to pick among.
    public struct Seasons {
        /// Its seasons, as its details list them.
        public let all: [ShowSeason]
        /// Where asking for each has got to, in each version.
        public let statuses: MediaRequest.SeasonStatuses

        public init(all: [ShowSeason], statuses: MediaRequest.SeasonStatuses) {
            self.all = all
            self.statuses = statuses
        }
    }

    /// A collection's movies, to pick among.
    public struct Movies {
        /// Its movies, in release order: the server's own where the profile can see them there.
        public let all: [MediaItem]
        /// Where asking for each of those beyond the server has got to, by its identifier.
        public let statuses: [MediaItem.ID: MediaRequest.Status]

        public init(all: [MediaItem], statuses: [MediaItem.ID: MediaRequest.Status]) {
            self.all = all
            self.statuses = statuses
        }

        /// Where asking for `movie` has got to: there, for one on the server.
        func status(of movie: MediaItem) -> MediaRequest.Status {
            movie.isOnServer ? .available : statuses[movie.id] ?? .notRequested
        }

        /// Whether `movie` can be asked for: it isn't on the server, and nobody's asked for it, or a
        /// request for it was declined.
        func isOpen(_ movie: MediaItem) -> Bool {
            let status = status(of: movie)
            return status == .notRequested || status == .declined
        }
    }

    /// For a movie.
    ///
    /// - Parameters:
    ///   - onRequest: asks for the movie with what's chosen, and closes the panel.
    ///   - onClose: closes the panel without asking.
    init(offer: MovieRequestOffer, onRequest: @escaping (MovieRequestOptions) -> Void, onClose: @escaping () -> Void) {
        self.offer = offer
        seasons = nil
        movies = nil
        isAnime = false
        approval = nil
        self.onRequest = { options, _ in onRequest(options) }
        self.onClose = onClose
        chooseVersion(is4K: false)
    }

    /// For a collection of movies, on the movies' offer, Radarr's.
    ///
    /// - Parameters:
    ///   - movies: its movies, and where asking for each has got to.
    ///   - onRequest: asks for the movies picked with what's chosen, and closes the panel.
    ///   - onClose: closes the panel without asking.
    init(offer: MovieRequestOffer, movies: Movies, onRequest: @escaping (MovieRequestOptions, [MediaItem]) -> Void, onClose: @escaping () -> Void) {
        self.offer = offer
        seasons = nil
        self.movies = movies
        isAnime = false
        approval = nil
        self.onRequest = onRequest
        self.onClose = onClose
        chooseVersion(is4K: false)
        // Request can't take focus while it can't ask.
        if !canRequest { focusTarget = menu.firstFocus(asSubmenu: false) }
    }

    /// For a show: starts on the standard version, unless every season's asked for in it while the 4K
    /// one has some left.
    ///
    /// - Parameters:
    ///   - seasons: its seasons, and where asking for each has got to.
    ///   - isAnime: whether TMDb marks it anime.
    ///   - onRequest: asks for the show with what's chosen, and closes the panel.
    ///   - onClose: closes the panel without asking.
    init(offer: MovieRequestOffer, seasons: Seasons, isAnime: Bool, onRequest: @escaping (MovieRequestOptions) -> Void, onClose: @escaping () -> Void) {
        self.offer = offer
        self.seasons = seasons
        movies = nil
        self.isAnime = isAnime
        approval = nil
        self.onRequest = { options, _ in onRequest(options) }
        self.onClose = onClose
        let startsIn4K = offer.offers4K && Self.seasonsOpen(in: seasons, offer: offer, is4K: false).isEmpty && !Self.seasonsOpen(in: seasons, offer: offer, is4K: true).isEmpty
        chooseVersion(is4K: startsIn4K)
        // Request can't take focus while it can't ask.
        if !canRequest { focusTarget = menu.firstFocus(asSubmenu: false) }
    }

    /// For approving `request`, someone else's: its server, quality profile, root folder and, for a show,
    /// language profile, starting on what it named, else the defaults for its version, which stays as it
    /// is.
    ///
    /// - Parameters:
    ///   - isAnime: whether it's for a show TMDb marks anime.
    ///   - onApprove: approves it, with where it goes now if that has changed (`approvalEdit`), and closes
    ///     the panel.
    ///   - onClose: closes the panel without approving.
    init(approving request: MediaRequest, offer: MovieRequestOffer, isAnime: Bool, onApprove: @escaping (MovieRequestOptions?) -> Void, onClose: @escaping () -> Void) {
        self.offer = offer
        seasons = nil
        movies = nil
        self.isAnime = isAnime
        self.onRequest = { _, _ in }
        self.onClose = onClose
        is4K = request.is4K
        let named = request.destination
        let server = named.serverID.flatMap { id in offer.servers(is4K: request.is4K).first { $0.id == id } } ?? offer.defaultServer(is4K: request.is4K)
        let isShow = request.isShow
        let start = MovieRequestOptions(
            is4K: request.is4K,
            serverID: server?.id,
            profileID: named.qualityProfileID ?? server.flatMap { server in server.profiles.first { $0.id == server.defaultProfileID(isAnime: isAnime) }?.id },
            rootFolder: named.rootFolder ?? server.flatMap { server in server.rootFolders.first { $0.path == server.defaultRootFolder(isAnime: isAnime) }?.path },
            languageProfileID: isShow
                ? named.languageProfileID ?? server.flatMap { server in server.languageProfiles.first { $0.id == server.defaultLanguageProfileID(isAnime: isAnime) }?.id }
                : nil
        )
        approval = Approval(start: start, isShow: isShow, onApprove: onApprove)
        serverID = start.serverID
        profileID = start.profileID
        rootFolder = start.rootFolder
        languageProfileID = start.languageProfileID
    }

    /// Where an approved request goes now, every part of it, as Seerr's own window sends it: nil if it's
    /// as it was as the panel opened, so it's approved as it is, with Seerr's defaults and override rules
    /// still applying to what it didn't name.
    public var approvalEdit: MovieRequestOptions? {
        guard let approval else { return nil }
        let now = MovieRequestOptions(is4K: is4K, serverID: serverID, profileID: profileID, rootFolder: rootFolder, languageProfileID: approval.isShow ? languageProfileID : nil)
        return now == approval.start ? nil : now
    }

    /// What Request sends: the version and a show's seasons, and for someone who may choose them, the
    /// server, and its profile, folder and language profile where they aren't its defaults.
    public var options: MovieRequestOptions {
        let seasons = seasons.map { _ in requestedSeasons }
        guard offer.permissions.canChooseRequestOptions, let server else { return MovieRequestOptions(is4K: is4K, seasons: seasons) }
        return MovieRequestOptions(
            is4K: is4K,
            seasons: seasons,
            serverID: server.id,
            profileID: profileID == server.defaultProfileID(isAnime: isAnime) ? nil : profileID,
            rootFolder: rootFolder == server.defaultRootFolder(isAnime: isAnime) ? nil : rootFolder,
            languageProfileID: languageProfileID == server.defaultLanguageProfileID(isAnime: isAnime) ? nil : languageProfileID
        )
    }

    // MARK: Seasons

    /// A show's seasons the panel lists: those with episodes, the specials last, and only where Seerr
    /// takes them.
    public var listedSeasons: [ShowSeason] {
        seasons.map { Self.listed($0, offer: offer) } ?? []
    }

    /// Those of a show's listed seasons that can still be asked for in the version chosen.
    public var openSeasons: [ShowSeason] {
        seasons.map { Self.seasonsOpen(in: $0, offer: offer, is4K: is4K) } ?? []
    }

    /// The seasons Request asks for: those picked, or where Seerr takes seasons only all together, every
    /// one not asked for yet but the specials.
    public var requestedSeasons: [Int] {
        guard offer.settings.partialRequests else { return openSeasons.filter { !$0.isSpecials }.map(\.number) }
        return pickedSeasons.sorted()
    }

    /// Whether every season the panel lists that can still be asked for is picked, the specials too.
    public var picksAllSeasons: Bool {
        !openSeasons.isEmpty && Set(openSeasons.map(\.number)).isSubset(of: pickedSeasons)
    }

    private static func listed(_ seasons: Seasons, offer: MovieRequestOffer) -> [ShowSeason] {
        let withEpisodes = seasons.all.filter { $0.episodeCount > 0 }
        let specials = offer.settings.specialEpisodes ? withEpisodes.filter(\.isSpecials) : []
        return withEpisodes.filter { !$0.isSpecials } + specials
    }

    /// Those of a show's seasons the panel lists that can still be asked for in `is4K`'s version.
    static func seasonsOpen(in seasons: Seasons, offer: MovieRequestOffer, is4K: Bool) -> [ShowSeason] {
        listed(seasons, offer: offer).filter { !seasons.statuses.isTaken($0.number, is4K: is4K) }
    }

    /// Picks every season the panel lists that can still be asked for, the specials too, else, with
    /// them all picked, none.
    private func toggleAllSeasons() {
        let open = Set(openSeasons.map(\.number))
        if picksAllSeasons {
            pickedSeasons.subtract(open)
        } else {
            pickedSeasons.formUnion(open)
        }
    }

    private func toggle(_ season: Int) {
        if pickedSeasons.contains(season) {
            pickedSeasons.remove(season)
        } else {
            pickedSeasons.insert(season)
        }
    }

    // MARK: Movies

    /// A collection's movies that can still be asked for: not on the server, and not asked for yet, or
    /// declined. Unlike a show's seasons, a movie of it asked for or there in either version is taken in
    /// both, as on a movie's own card.
    public var openMovies: [MediaItem] {
        movies.map { movies in movies.all.filter(movies.isOpen) } ?? []
    }

    /// The movies Request asks for: those picked, in release order.
    public var requestedMovies: [MediaItem] {
        openMovies.filter { pickedMovies.contains($0.id) }
    }

    /// Whether every movie not asked for yet is picked.
    public var picksAllMovies: Bool {
        !openMovies.isEmpty && openMovies.allSatisfy { pickedMovies.contains($0.id) }
    }

    /// Picks every movie not asked for yet, else, with them all picked, none.
    private func toggleAllMovies() {
        if picksAllMovies {
            pickedMovies.removeAll()
        } else {
            pickedMovies = Set(openMovies.map(\.id))
        }
    }

    private func toggle(movie: MediaItem.ID) {
        if pickedMovies.contains(movie) {
            pickedMovies.remove(movie)
        } else {
            pickedMovies.insert(movie)
        }
    }

    // MARK: Menus

    /// The panel's rows, as they are now: a show's seasons or a collection's movies, the version, and
    /// Advanced.
    public var menu: PlayerMenu {
        var sections: [PlayerMenu.Section] = []
        if seasons != nil, offer.settings.partialRequests {
            sections.append(PlayerMenu.Section(id: "seasons", header: nil, items: [
                PlayerMenu.Item(
                    id: Row.seasons,
                    title: String(localized: "Seasons"),
                    detail: seasonsDetail,
                    kind: .submenu(seasonsMenu),
                    isEnabled: !openSeasons.isEmpty
                ),
            ]))
        }
        if movies != nil {
            sections.append(PlayerMenu.Section(id: "movies", header: nil, items: [
                PlayerMenu.Item(
                    id: Row.movies,
                    title: String(localized: "Movies"),
                    detail: moviesDetail,
                    kind: .submenu(moviesMenu),
                    isEnabled: !openMovies.isEmpty
                ),
            ]))
        }
        if offer.offers4K, approval == nil {
            sections.append(PlayerMenu.Section(id: "version", header: String(localized: "Version"), items: [
                PlayerMenu.Item(id: Row.standard, title: String(localized: "Standard"), kind: .choice(isChosen: !is4K)) { [weak self] in
                    self?.chooseVersion(is4K: false)
                },
                PlayerMenu.Item(id: Row.fourK, title: String(localized: "4K"), kind: .choice(isChosen: is4K)) { [weak self] in
                    self?.chooseVersion(is4K: true)
                },
            ]))
        }
        if offer.offersAdvanced(is4K: is4K), let server {
            var items: [PlayerMenu.Item] = []
            let servers = offer.servers(is4K: is4K)
            if servers.count > 1 {
                items.append(PlayerMenu.Item(id: Row.server, title: String(localized: "Server"), detail: server.name, kind: .submenu(serverMenu(servers))))
            }
            if !server.profiles.isEmpty {
                let detail = server.profiles.first { $0.id == profileID }?.name ?? String(localized: "Default")
                items.append(PlayerMenu.Item(id: Row.profile, title: String(localized: "Quality Profile"), detail: detail, kind: .submenu(profileMenu(server))))
            }
            if !server.rootFolders.isEmpty {
                items.append(PlayerMenu.Item(id: Row.folder, title: String(localized: "Root Folder"), detail: rootFolder ?? String(localized: "Default"), kind: .submenu(folderMenu(server))))
            }
            if seasons != nil || approval?.isShow == true, !server.languageProfiles.isEmpty {
                let detail = server.languageProfiles.first { $0.id == languageProfileID }?.name ?? String(localized: "Default")
                items.append(PlayerMenu.Item(id: Row.language, title: String(localized: "Language Profile"), detail: detail, kind: .submenu(languageMenu(server))))
            }
            // Approving, they're all it has, so they need no heading.
            sections.append(PlayerMenu.Section(id: "advanced", header: approval == nil ? String(localized: "Advanced") : nil, items: items))
        }
        return PlayerMenu(id: Self.menuID, title: approval == nil ? String(localized: "Request") : String(localized: "Approve"), sections: sections)
    }

    /// The panel, or the submenu open in its place.
    public var openMenu: PlayerMenu {
        let menu = menu
        guard let submenu else { return menu }
        return menu.sections.flatMap(\.items).compactMap(\.submenu).first { $0.id == submenu } ?? menu
    }

    /// How deep what's open is: 1 for the panel, 2 for a submenu opened from it.
    public var depth: Int {
        submenu == nil ? 1 : 2
    }

    /// Request, at the panel's bottom under whichever of its menus is open, which asks with what's
    /// chosen and closes the panel: not while there's nothing to ask for, as for a show with no seasons
    /// picked.
    public var requestButton: PlayerMenu.Item {
        PlayerMenu.Item(id: Row.request, title: requestTitle, kind: .button, isEnabled: canRequest) { [weak self] in
            self?.request()
        }
    }

    /// Select on a row or Request: a version is chosen in place, a season is picked or unpicked in place,
    /// a submenu opens in the panel's place, on what's chosen in it, a choice in a submenu is made and
    /// goes back to the panel, on the row it opened from, and Request asks, from wherever it's pressed. A
    /// row that can't be chosen, or Request while it can't ask, does nothing.
    public func choose(_ item: PlayerMenu.Item) {
        guard item.isEnabled else { return }
        switch item.kind {
        case .submenu(let opened):
            submenu = opened.id
            focusTarget = opened.firstFocus(asSubmenu: true)
        case .toggle:
            item.action()
        case .choice:
            item.action()
            if let closing = submenu {
                submenu = nil
                focusTarget = row(opening: closing)
            }
        case .button:
            // The panel closes as it asks, with whatever's open in it: going back first would push the
            // panel in as it shrank.
            item.action()
        }
    }

    /// Menu: back to the panel from a submenu, on the row it opened from, else closes it without asking.
    public func back() {
        if let closing = submenu {
            submenu = nil
            focusTarget = row(opening: closing)
        } else {
            onClose()
        }
    }

    /// What Request says, as Seerr's own window does: for a movie, "Request", or "Request in 4K" with the
    /// 4K version chosen; for a show, "Request 2 Seasons", "Select Seasons" with none picked, or "Already
    /// Requested" with none left in the version; for a collection, "Request 2 Movies", "Select Movies" or
    /// "Already Requested".
    private var requestTitle: String {
        if approval != nil { return String(localized: "Approve") }
        if movies != nil { return moviesRequestTitle }
        guard seasons != nil else { return is4K ? String(localized: "Request in 4K") : String(localized: "Request") }
        if openSeasons.isEmpty { return String(localized: "Already Requested") }
        let count = requestedSeasons.count
        guard offer.settings.partialRequests else { return is4K ? String(localized: "Request in 4K") : String(localized: "Request") }
        if count == 0 { return String(localized: "Select Seasons") }
        return switch (count, is4K) {
        case (1, false): String(localized: "Request 1 Season")
        case (1, true): String(localized: "Request 1 Season in 4K")
        case (_, false): String(localized: "Request \(count) Seasons")
        case (_, true): String(localized: "Request \(count) Seasons in 4K")
        }
    }

    /// A collection's Request: "Request 2 Movies", "Request 1 Movie in 4K", "Select Movies" with none
    /// picked, or "Already Requested" with none left.
    private var moviesRequestTitle: String {
        if openMovies.isEmpty { return String(localized: "Already Requested") }
        let count = requestedMovies.count
        if count == 0 { return String(localized: "Select Movies") }
        return switch (count, is4K) {
        case (1, false): String(localized: "Request 1 Movie")
        case (1, true): String(localized: "Request 1 Movie in 4K")
        case (_, false): String(localized: "Request \(count) Movies")
        case (_, true): String(localized: "Request \(count) Movies in 4K")
        }
    }

    /// Whether Request can ask: for a show, with seasons to ask for; for a collection, with movies.
    private var canRequest: Bool {
        if seasons != nil { return !requestedSeasons.isEmpty }
        if movies != nil { return !requestedMovies.isEmpty }
        return true
    }

    private func request() {
        if let approval { return approval.onApprove(approvalEdit) }
        guard canRequest else { return }
        onRequest(options, requestedMovies)
    }

    /// The version's default server, at its default profile, folder and language profile, and for a
    /// show, every season not asked for in it yet but the specials; for a collection, every movie not
    /// asked for yet.
    private func chooseVersion(is4K: Bool) {
        self.is4K = is4K
        chooseServer(offer.defaultServer(is4K: is4K))
        pickedSeasons = Set(openSeasons.filter { !$0.isSpecials }.map(\.number))
        pickedMovies = Set(openMovies.map(\.id))
    }

    private func chooseServer(_ server: ServarrServer?) {
        serverID = server?.id
        profileID = server.flatMap { server in server.profiles.first { $0.id == server.defaultProfileID(isAnime: isAnime) }?.id }
        rootFolder = server.flatMap { server in server.rootFolders.first { $0.path == server.defaultRootFolder(isAnime: isAnime) }?.path }
        languageProfileID = server.flatMap { server in server.languageProfiles.first { $0.id == server.defaultLanguageProfileID(isAnime: isAnime) }?.id }
    }

    private var server: ServarrServer? {
        offer.servers(is4K: is4K).first { $0.id == serverID }
    }

    /// Under Seasons: "All Seasons", the specials too where they're listed, "Seasons 1–3 and 5", "Season 2
    /// and Specials", or "None".
    private var seasonsDetail: String {
        if picksAllSeasons { return String(localized: "All Seasons") }
        var parts: [String] = []
        if let label = MediaRequest.seasonsLabel(pickedSeasons.filter { $0 != 0 }.sorted()) {
            parts.append(label)
        }
        if pickedSeasons.contains(0) { parts.append(String(localized: "Specials")) }
        return parts.isEmpty ? String(localized: "None") : parts.formatted(.list(type: .and))
    }

    /// All Seasons, then each season listed, checked while picked, or while asked for already or there,
    /// when it can't be picked and says where it has got to.
    private var seasonsMenu: PlayerMenu {
        let statuses = seasons?.statuses ?? MediaRequest.SeasonStatuses()
        let open = Set(openSeasons.map(\.number))
        var items = [
            PlayerMenu.Item(
                id: Row.allSeasons,
                title: String(localized: "All Seasons"),
                kind: .toggle(isOn: picksAllSeasons),
                isEnabled: !openSeasons.isEmpty
            ) { [weak self] in self?.toggleAllSeasons() },
        ]
        for season in listedSeasons {
            let isOpen = open.contains(season.number)
            let detail = isOpen ? Self.episodes(season.episodeCount) : statuses.status(of: season.number, is4K: is4K).seasonStatusName
            items.append(PlayerMenu.Item(
                id: Row.season(season.number),
                title: Self.name(of: season),
                detail: detail,
                kind: .toggle(isOn: !isOpen || pickedSeasons.contains(season.number)),
                isEnabled: isOpen
            ) { [weak self] in self?.toggle(season.number) })
        }
        return PlayerMenu(id: Self.seasonsMenuID, title: String(localized: "Seasons"), sections: [
            PlayerMenu.Section(id: "seasons", header: String(localized: "Seasons"), items: items),
        ])
    }

    /// Under Movies: "All Movies", the movie's name for one, "2 Movies", or "None".
    private var moviesDetail: String {
        let picked = requestedMovies
        if picksAllMovies { return String(localized: "All Movies") }
        return switch picked.count {
        case 0: String(localized: "None")
        case 1: picked[0].name
        default: String(localized: "\(picked.count) Movies")
        }
    }

    /// All Movies, then each movie in release order, checked while picked, or while there or asked for
    /// already, when it can't be picked and says where it has got to; one that can says the year it came
    /// out.
    private var moviesMenu: PlayerMenu {
        var items = [
            PlayerMenu.Item(
                id: Row.allMovies,
                title: String(localized: "All Movies"),
                kind: .toggle(isOn: picksAllMovies),
                isEnabled: !openMovies.isEmpty
            ) { [weak self] in self?.toggleAllMovies() },
        ]
        for movie in movies?.all ?? [] {
            let isOpen = movies?.isOpen(movie) == true
            let detail = isOpen ? movie.productionYear.map(String.init) : movies?.status(of: movie).seasonStatusName
            items.append(PlayerMenu.Item(
                id: Row.movie(movie.id),
                title: movie.name,
                detail: detail,
                kind: .toggle(isOn: !isOpen || pickedMovies.contains(movie.id)),
                isEnabled: isOpen
            ) { [weak self] in self?.toggle(movie: movie.id) })
        }
        return PlayerMenu(id: Self.moviesMenuID, title: String(localized: "Movies"), sections: [
            PlayerMenu.Section(id: "movies", header: String(localized: "Movies"), items: items),
        ])
    }

    /// "Season 2", or "Specials".
    static func name(of season: ShowSeason) -> String {
        season.isSpecials ? String(localized: "Specials") : String(localized: "Season \(season.number)")
    }

    /// "1 Episode", "10 Episodes".
    static func episodes(_ count: Int) -> String {
        count == 1 ? String(localized: "1 Episode") : String(localized: "\(count) Episodes")
    }

    private func serverMenu(_ servers: [ServarrServer]) -> PlayerMenu {
        PlayerMenu(id: Self.serverMenuID, title: String(localized: "Server"), sections: [
            PlayerMenu.Section(id: "servers", header: String(localized: "Server"), items: servers.map { server in
                PlayerMenu.Item(id: "server.\(server.id)", title: Self.title(server.name, isDefault: server.isDefault), kind: .choice(isChosen: server.id == serverID)) { [weak self] in
                    self?.chooseServer(server)
                }
            }),
        ])
    }

    private func profileMenu(_ server: ServarrServer) -> PlayerMenu {
        let defaultID = server.defaultProfileID(isAnime: isAnime)
        return PlayerMenu(id: Self.profileMenuID, title: String(localized: "Quality Profile"), sections: [
            PlayerMenu.Section(id: "profiles", header: String(localized: "Quality Profile"), items: server.profiles.map { profile in
                let title = Self.title(profile.name, isDefault: profile.id == defaultID)
                return PlayerMenu.Item(id: "profile.\(profile.id)", title: title, kind: .choice(isChosen: profile.id == profileID)) { [weak self] in
                    self?.profileID = profile.id
                }
            }),
        ])
    }

    private func folderMenu(_ server: ServarrServer) -> PlayerMenu {
        let defaultFolder = server.defaultRootFolder(isAnime: isAnime)
        return PlayerMenu(id: Self.folderMenuID, title: String(localized: "Root Folder"), sections: [
            PlayerMenu.Section(id: "folders", header: String(localized: "Root Folder"), items: server.rootFolders.map { folder in
                let title = Self.title(folder.path, isDefault: folder.path == defaultFolder)
                let free = folder.freeSpace.map { String(localized: "\($0.formatted(.byteCount(style: .file))) free") }
                return PlayerMenu.Item(id: "folder.\(folder.path)", title: title, detail: free, kind: .choice(isChosen: folder.path == rootFolder)) { [weak self] in
                    self?.rootFolder = folder.path
                }
            }),
        ])
    }

    private func languageMenu(_ server: ServarrServer) -> PlayerMenu {
        let defaultID = server.defaultLanguageProfileID(isAnime: isAnime)
        return PlayerMenu(id: Self.languageMenuID, title: String(localized: "Language Profile"), sections: [
            PlayerMenu.Section(id: "languages", header: String(localized: "Language Profile"), items: server.languageProfiles.map { language in
                let title = Self.title(language.name, isDefault: language.id == defaultID)
                return PlayerMenu.Item(id: "language.\(language.id)", title: title, kind: .choice(isChosen: language.id == languageProfileID)) { [weak self] in
                    self?.languageProfileID = language.id
                }
            }),
        ])
    }

    /// The row a submenu opens from.
    private func row(opening submenu: PlayerMenu.ID) -> PlayerMenu.Item.ID? {
        menu.sections.flatMap(\.items).first { $0.submenu?.id == submenu }?.id
    }

    /// "HD-1080p (Default)" for Seerr's default, as Seerr's own window marks it.
    private static func title(_ name: String, isDefault: Bool) -> String {
        isDefault ? String(localized: "\(name) (Default)") : name
    }

    /// The panel's rows, and Request below them, that UI and tests name.
    public enum Row {
        public static let request = "request"
        public static let seasons = "seasons"
        public static let allSeasons = "season.all"
        public static let standard = "standard"
        public static let fourK = "4k"
        public static let server = "server"
        public static let profile = "profile"
        public static let folder = "folder"
        public static let language = "language"
        public static let movies = "movies"
        public static let allMovies = "movie.all"

        /// A show's season, by its number.
        public static func season(_ number: Int) -> String {
            "season.\(number)"
        }

        /// A collection's movie, by its identifier.
        public static func movie(_ id: MediaItem.ID) -> String {
            "movie.\(id)"
        }
    }

    static let menuID = "requestOptions"
    static let seasonsMenuID = "requestOptions.seasons"
    static let moviesMenuID = "requestOptions.movies"
    static let serverMenuID = "requestOptions.server"
    static let profileMenuID = "requestOptions.profile"
    static let folderMenuID = "requestOptions.folder"
    static let languageMenuID = "requestOptions.language"
}
