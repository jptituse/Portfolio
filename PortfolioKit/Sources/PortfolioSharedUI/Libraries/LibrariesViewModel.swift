import Observation
import PortfolioShared
import PortfolioSharedJellyfinClient

/// The open profile's libraries, arranged for the main navigation. The standard kinds (Movies, TV Shows,
/// Collections, Playlists and Music Videos) each get one entry with every library of that kind
/// together. Libraries of any other kind come after, each on its own, and so does each library of a
/// standard kind that has several, such as "4K Movies" beside "Movies". A profile's other servers'
/// libraries (#29) come last, each on its own, named for its server: "Movies on Office".
@MainActor
@Observable
public final class LibrariesViewModel {
    /// One entry per standard kind the profile has, in a fixed order.
    public private(set) var standard: [LibraryScope] = []
    /// Libraries on their own, in the server's order.
    public private(set) var special: [LibraryScope] = []

    @ObservationIgnored private let client: JellyfinServerClient
    @ObservationIgnored private let session: UserSession?
    /// The open profile's sessions on its other servers.
    @ObservationIgnored private let otherSessions: [UserSession]
    @ObservationIgnored private let userDataUpdates: UserDataUpdates?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var libraryViewModels: [LibraryScope: LibraryViewModel] = [:]

    init(client: JellyfinServerClient, session: UserSession?, otherSessions: [UserSession] = [], userDataUpdates: UserDataUpdates? = nil) {
        self.client = client
        self.session = session
        self.otherSessions = otherSessions
        self.userDataUpdates = userDataUpdates
    }

    /// Loads the libraries, and returns once they've loaded or failed. Libraries already listed stay
    /// if they can't be loaded again. Like Home's, the load carries on if the caller goes away.
    public func load() async {
        if let loading { return await loading.value }
        let load = Task {
            async let others = otherLibraries()
            if let session, let libraries = try? await client.libraries(for: session) {
                show(libraries, others: await others)
            }
            loading = nil
        }
        loading = load
        await load.value
    }

    func show(_ libraries: [Library], others: [Library] = []) {
        let (standard, special) = Self.arrange(libraries)
        let all = special + others.map(LibraryScope.library)
        if standard != self.standard { self.standard = standard }
        if all != self.special { self.special = all }
    }

    /// Every library on the profile's other servers, server by server, each named for its server, as it
    /// stays in the sidebar beside the lead server's. A server that can't list them adds none.
    private func otherLibraries() async -> [Library] {
        let lists = await withTaskGroup(of: (Int, [Library]).self) { group in
            for (index, other) in otherSessions.enumerated() {
                group.addTask { [client] in
                    let libraries = (try? await client.libraries(for: other)) ?? []
                    return (index, libraries.map { library in
                        Library(id: library.id, name: String(localized: "\(library.name) on \(other.server.name)"), kind: library.kind,
                                images: library.images, serverID: library.serverID ?? other.server.id)
                    })
                }
            }
            var lists = Array(repeating: [Library](), count: otherSessions.count)
            for await (index, libraries) in group { lists[index] = libraries }
            return lists
        }
        return lists.flatMap(\.self)
    }

    /// The session a library entry is listed from: its own server's for one on another of the profile's
    /// servers, else the lead's.
    private func session(for scope: LibraryScope) -> UserSession? {
        guard case .library(let library) = scope, let serverID = library.serverID,
            !(session?.server.hasID(serverID) ?? false) else { return session }
        return otherSessions.first { $0.server.hasID(serverID) } ?? session
    }

    /// The view model of an entry's library view. It's kept, so coming back to a library finds it as
    /// it was left.
    public func viewModel(for scope: LibraryScope) -> LibraryViewModel {
        if let viewModel = libraryViewModels[scope] { return viewModel }
        let viewModel = LibraryViewModel(scope: scope, client: client, session: session(for: scope), userDataUpdates: userDataUpdates)
        libraryViewModels[scope] = viewModel
        return viewModel
    }

    /// The kinds that get an entry of their own, combining their libraries, in the order they're listed.
    static let standardKinds: [Library.Kind] = [.movies, .tvShows, .collections, .playlists, .musicVideos]

    static func arrange(_ libraries: [Library]) -> (standard: [LibraryScope], special: [LibraryScope]) {
        let standard = standardKinds.filter { kind in libraries.contains { $0.kind == kind } }
        let special = libraries.filter { library in
            !standardKinds.contains(library.kind) || libraries.count { $0.kind == library.kind } > 1
        }
        return (standard.map(LibraryScope.kind), special.map(LibraryScope.library))
    }
}
