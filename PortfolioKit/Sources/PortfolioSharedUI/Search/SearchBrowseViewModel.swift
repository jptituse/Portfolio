import Observation
import PortfolioShared
import PortfolioSharedJellyfinClient

/// What Search shows before anything's typed, to browse rather than search (the owner's ask: "can we add
/// some content to the plain search view? Like a quick way to browse collections … something similar to
/// what the apple music app does"): the profile's collections, newest added first, and the genres of
/// their movies and shows, each opening its movies and shows (`makeGenreViewModel(for:)`). What it shows
/// is asked of the server each time Search shows it empty, and stays while it's asked again, or if the
/// server can't answer.
@MainActor
@Observable
public final class SearchBrowseViewModel {
    /// The profile's collections, newest added first, up to `Metrics.collectionCount`.
    public private(set) var collections: [MediaCardViewModel] = []
    /// The genres of the profile's movies and shows, by name.
    public private(set) var genres: [Genre] = []

    @ObservationIgnored private let client: JellyfinServerClient
    @ObservationIgnored private let session: UserSession?
    @ObservationIgnored private let userDataUpdates: UserDataUpdates?
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(client: JellyfinServerClient, session: UserSession?, userDataUpdates: UserDataUpdates? = nil) {
        self.client = client
        self.session = session
        self.userDataUpdates = userDataUpdates
    }

    /// Asks the server for the collections and genres together, and returns once both have answered or
    /// failed. Asked again while it's asking, it waits for that. Like Home's, the load carries on if the
    /// caller goes away.
    public func load() async {
        if let loading { return await loading.value }
        let load = Task {
            async let collections: Void = loadCollections()
            async let genres: Void = loadGenres()
            _ = await (collections, genres)
            loading = nil
        }
        loading = load
        await load.value
    }

    /// The movies and shows in `genre`, across the profile's libraries, to open as a page.
    public func makeGenreViewModel(for genre: Genre) -> LibraryViewModel {
        LibraryViewModel(source: GenreLibrarySource(genre: genre, client: client, session: session), userDataUpdates: userDataUpdates)
    }

    private func loadCollections() async {
        guard let session,
            let page = try? await client.items(.recentlyAdded, in: .kind(.collections), startIndex: 0, limit: Metrics.collectionCount, for: session) else {
            return
        }
        // The cards already made stay, so what they've loaded does too.
        let images = JellyfinImageResolver(server: session.server)
        let cards = page.items.map { item in
            if let card = collections.first(where: { $0.item.id == item.id }) {
                card.item = item
                return card
            }
            return MediaCardViewModel(item: item, images: images, userDataUpdates: userDataUpdates)
        }
        if cards.map(\.item.id) != collections.map(\.item.id) { collections = cards }
    }

    private func loadGenres() async {
        guard let session, let genres = try? await client.genres(in: .kind(.mixed), for: session) else { return }
        if genres != self.genres { self.genres = genres }
    }
}

extension SearchBrowseViewModel {
    public struct Metrics {
        /// How many collections it shows. Mine.
        public static let collectionCount = 24
    }
}
