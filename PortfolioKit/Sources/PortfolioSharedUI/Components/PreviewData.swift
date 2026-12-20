import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

extension MediaItem {
    /// Sample movies, enough of them to overflow a row so that it scrolls.
    // FIXME: Only previews should need these once the section views load their rows from the server
    // (#10, #11). Move them into the DEBUG block below then.
    public static let samples: [MediaItem] = (1...20).map { number in
        MediaItem(
            id: "sample-movie-\(number)",
            name: "Sample Movie \(number)",
            kind: .movie,
            overview: "A sample used to try the browse, carousel and detail navigation before real "
                + "content arrives from the server.",
            productionYear: 2000 + number,
            runtime: .seconds(5400 + number * 420),
            officialRating: "PG-13",
            genres: ["Drama", "Science Fiction"]
        )
    }
}

extension RelatedMediaGroup {
    // FIXME: Only previews should need this once the section views load their groups from the server
    // (#10, #11). Move it into the DEBUG block below then.
    public static let sample = RelatedMediaGroup(id: "sample", title: "Sample Movies", items: MediaItem.samples)
}

#if DEBUG
extension MediaItem {
    /// Sample movies beyond the server, as Seerr suggests them, one at each stage of asking for it: the
    /// first not asked for, then requested, approved, downloading, and on the server.
    static let sampleSuggestions: [MediaItem] = sampleRequestStatuses.enumerated().map { index, status in
        let number = index + 1
        return MediaItem(
            id: "seerr-movie-\(number)",
            name: "Sample Suggestion \(number)",
            kind: .movie,
            overview: "A sample of a movie that isn't on the server, which Seerr suggested.",
            productionYear: 2010 + number,
            communityRating: 8 - Double(number) / 10,
            communityRatingCount: 1000,
            genres: ["Drama"],
            tmdbID: number,
            isOnServer: false,
            requestStatus: status
        )
    }

    private static let sampleRequestStatuses: [MediaRequest.Status] = [
        .notRequested, .requested, .approved, .downloading(progress: 0.4), .available,
    ]

    /// A sample show beyond the server, as Seerr suggests it, its first season there and its second
    /// asked for (`MediaItemDetails.sampleShow`, `MediaRequest.SeasonStatuses.sampleShow`), so the rest
    /// can be asked for.
    static let sampleShowSuggestion = MediaItem(
        id: "seerr-tv-1",
        name: "Sample Show Suggestion",
        kind: .series,
        overview: "A sample of a show that isn't all on the server, which Seerr suggested.",
        productionYear: 2019,
        communityRating: 8.2,
        communityRatingCount: 1000,
        genres: ["Drama"],
        tmdbID: 1,
        isOnServer: false,
        requestStatus: .partiallyAvailable
    )
}

extension MediaItem {
    /// A sample collection of movies beyond the server, as a search or a movie's page finds it: a sample
    /// movie on the server, then three beyond it (`sampleCollectionMovies`), the second asked for, so the
    /// rest can be asked for.
    static let sampleCollectionSuggestion = MediaItem(
        id: "seerr-collection-1",
        name: "Sample Collection",
        kind: .boxSet,
        overview: "A sample of a collection of movies not all on the server.",
        genres: ["Drama"],
        tmdbID: 1,
        isOnServer: false,
        requestStatus: .partiallyAvailable
    )

    /// The sample collection's movies, in release order: the first sample movie, on the server, then
    /// three beyond it, the second waiting for approval. Seerr made believe turns down the last
    /// (`MovieRequests.sampleRequest(_:options:)`).
    static let sampleCollectionMovies: [MediaItem] = [samples[0]] + [MediaRequest.Status.notRequested, .requested, .notRequested]
        .enumerated()
        .map { index, status in
            let number = index + 1
            return MediaItem(
                id: "seerr-movie-\(100 + number)",
                name: "Sample Collection Movie \(number)",
                kind: .movie,
                overview: "A sample of a movie in a collection, which isn't on the server.",
                productionYear: 2020 + number,
                genres: ["Drama"],
                tmdbID: 100 + number,
                isOnServer: false,
                requestStatus: status
            )
        }
}

extension MediaItemDetails {
    /// The sample show's details: its specials, three seasons with episodes and one still to air, and
    /// where it airs.
    static let sampleShow = MediaItemDetails(
        studios: ["Sample Studio"],
        seasons: [
            ShowSeason(number: 0, name: "Specials", episodeCount: 2),
            ShowSeason(number: 1, name: "Season 1", episodeCount: 8),
            ShowSeason(number: 2, name: "Season 2", episodeCount: 10),
            ShowSeason(number: 3, name: "Season 3", episodeCount: 10),
            ShowSeason(number: 4, name: "Season 4", episodeCount: 0),
        ],
        networks: ["Sample Network"],
        showStatus: .returning
    )
}

extension MediaRequest.SeasonStatuses {
    /// The sample show's: its first season there, its second waiting for approval.
    static let sampleShow = MediaRequest.SeasonStatuses(standard: [1: .available, 2: .requested])
}

extension MovieRequestSearch {
    /// Finds the sample movies beyond the server for anything typed, with no artwork, all but the one on
    /// the server, with the sample show and the sample collection among them, as Seerr mixes them, and the
    /// first sample movies on it, as Seerr finds those the server's own search missed, for UI tests without
    /// a Seerr.
    static func sample() -> MovieRequestSearch {
        MovieRequestSearch(
            isAvailable: { true },
            prepare: {},
            find: { _ in
                let movies = MediaItem.sampleSuggestions.filter { $0.requestStatus != .available }
                return Found(
                    beyondServer: Array(movies.prefix(1)) + [MediaItem.sampleShowSuggestion, MediaItem.sampleCollectionSuggestion]
                        + movies.dropFirst(),
                    onServer: Array(MediaItem.samples.prefix(4))
                )
            },
            images: SeerrImageResolver()
        )
    }
}

extension CurrentProfileViewModel {
    /// Search of the profile's server, finding the sample movies, show and collection beyond it for
    /// anything typed, as Seerr would, and sample movies on it, for UI tests without a Seerr. The sample
    /// session's server doesn't exist, so they show beside why it couldn't be searched.
    public func makeSampleSeerrSearchViewModel() -> SearchViewModel {
        makeSearchViewModel(requests: .sample())
    }
}

extension RelatedMediaGroup {
    /// A sample row of recommendations, as Home mixes them: sample movies on the server, then movies
    /// beyond it that Seerr suggests, a show and a collection, for previews, and for UI tests without a
    /// Seerr.
    public static let sampleWithSuggestions = RelatedMediaGroup(
        id: "sample-suggestions",
        title: "Because You Watched Sample Movie 1",
        items: Array(MediaItem.samples.prefix(2)) + MediaItem.sampleSuggestions + [MediaItem.sampleShowSuggestion, MediaItem.sampleCollectionSuggestion]
    )
}

extension RelatedMediaGroup {
    /// A sample ranking, as Home's Top 10s are drawn: the first ten sample movies, each a bigger poster
    /// with its place, for previews, and for UI tests without a Seerr.
    public static let sampleRanked = RelatedMediaGroup(
        id: "sample-ranked",
        title: "Sample Top 10",
        items: Array(MediaItem.samples.prefix(10)),
        style: .ranked
    )
}

extension RelatedMediaGroup {
    /// A sample collection's row, as Home draws the profile's collections: a collection on the server
    /// with an overview, and the first six sample movies, for previews, and for checking the row without
    /// a server (`PORTFOLIO_SAMPLE_COLLECTION_ROW`). It has no artwork, as the sample server doesn't
    /// exist.
    public static let sampleCollection = RelatedMediaGroup(
        id: "sample-collection",
        title: "Sample Collection",
        items: Array(MediaItem.samples.prefix(6)),
        style: .collection(MediaItem(
            id: "sample-collection",
            name: "Sample Collection",
            kind: .boxSet,
            overview: "A sample collection on the server: six sample movies, from the first to the last that came out, gathered as a saga would be."
        ))
    )
}

extension UserSession {
    /// A session for previews and the debug sign-in. Its server doesn't exist.
    static let preview = UserSession(
        server: ServerInfo(
            id: "preview-server",
            name: "Preview Server",
            version: "10.11.2",
            url: URL(string: "http://preview.invalid:8096")!
        ),
        user: User(id: "preview-user", name: "Preview User", serverID: "preview-server", primaryImageTag: nil),
        accessToken: "preview-token"
    )
}

extension JellyfinServerClient {
    /// A client for previews.
    static let preview = JellyfinServerClient(
        identity: ClientIdentity(clientName: "Portfolio", version: "1.0", deviceName: "Preview", deviceID: "preview")
    )
}

extension SessionManager {
    /// A session manager with no profile open for previews, keeping anything saved apart from the
    /// app's own.
    static func preview() -> SessionManager {
        SessionManager(store: MediaServerStore(storage: KeychainStorage(service: "preview")), authority: JellyfinServerClient.preview)
    }
}

extension SeerrAccounts {
    /// No Seerr connected, for previews, keeping anything saved apart from the app's own.
    static func preview() -> SeerrAccounts {
        SeerrAccounts(storage: KeychainStorage(service: "preview"))
    }
}

extension DevicePreferences {
    /// Settings for previews, kept apart from the app's own.
    public static func preview() -> DevicePreferences {
        DevicePreferences(defaults: UserDefaults(suiteName: "preview") ?? .standard)
    }
}

extension CurrentProfileViewModel {
    /// For previews of the main UI. No profile is open, so there's nobody to show.
    public static func preview() -> CurrentProfileViewModel {
        CurrentProfileViewModel(client: .preview, sessionManager: .preview(), seerr: .preview(), devicePreferences: .preview())
    }
}

extension SettingsViewModel {
    /// For previews of Settings, with this device's servers kept apart from the app's own.
    public static func preview() -> SettingsViewModel {
        SettingsViewModel(
            devicePreferences: .preview(),
            profilePreferences: ProfilePreferences(profile: ProfileID(serverID: "preview", userID: "preview"), defaults: UserDefaults(suiteName: "preview") ?? .standard),
            sessionManager: .preview(),
            client: .preview,
            seerr: .preview(),
            engine: ("AetherEngine", "1.0")
        )
    }
}

extension LibrariesViewModel {
    /// For previews and tests of the main navigation: `libraries`, arranged as the server's would be.
    /// They aren't loaded from anywhere.
    public static func preview(libraries: [Library] = []) -> LibrariesViewModel {
        let viewModel = LibrariesViewModel(client: .preview, session: nil)
        viewModel.show(libraries)
        return viewModel
    }
}

extension HomeViewModel {
    /// For previews of Home. Its server doesn't exist, so it shows that it couldn't be reached.
    public static func preview() -> HomeViewModel {
        HomeViewModel(client: .preview, session: .preview)
    }
}

extension LibraryViewModel {
    /// Discover, for previews and UI tests without a Seerr: every list and genre the sample movies
    /// beyond the server, each growing to full screen with Request.
    public static func sampleDiscover() -> LibraryViewModel {
        LibraryViewModel(source: SampleDiscoverSource())
    }
}

/// Discover's lists and genres, each the sample movies beyond the server, with no artwork.
private struct SampleDiscoverSource: LibrarySource {
    var title: String { String(localized: "Discover") }
    var kind: Library.Kind { .movies }
    var mainSidebarItems: [LibrarySidebarItem] { DiscoverList.allCases.map(LibrarySidebarItem.discover) }
    var images: (any MediaImageResolver)? { nil }

    func genres() async throws -> [Genre] {
        [Genre(id: "18", name: "Drama"), Genre(id: "878", name: "Science Fiction")]
    }

    func items(_ sidebarItem: LibrarySidebarItem, startIndex: Int, limit: Int) async throws -> MediaItemPage {
        let movies = Array(MediaItem.sampleSuggestions.dropFirst(startIndex).prefix(limit))
        return MediaItemPage(items: movies, startIndex: startIndex, totalCount: MediaItem.sampleSuggestions.count)
    }

    func failureMessage(for error: any Error) -> String {
        error.localizedDescription
    }
}
#endif
