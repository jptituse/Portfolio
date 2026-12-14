import PortfolioShared
import PortfolioSharedJellyfinClient

/// The movies and shows in one genre, across the profile's libraries, as a library view lists them: the
/// genre's list alone, by name, with no genres of its own to choose. Search's browsing opens it from a
/// genre's tile (`SearchBrowseViewModel`).
struct GenreLibrarySource: LibrarySource {
    let genre: Genre
    let client: JellyfinServerClient
    let session: UserSession?

    var title: String { genre.name }
    var kind: Library.Kind { .mixed }
    var mainSidebarItems: [LibrarySidebarItem] { [.genre(genre)] }
    var images: (any MediaImageResolver)? { session.map { JellyfinImageResolver(server: $0.server) } }

    func genres() async throws -> [Genre] { [] }

    func items(_ sidebarItem: LibrarySidebarItem, startIndex: Int, limit: Int) async throws -> MediaItemPage {
        guard let session else { throw JellyfinError.unauthorized }
        return try await client.items(sidebarItem, in: .kind(.mixed), startIndex: startIndex, limit: limit, for: session)
    }

    func failureMessage(for error: any Error) -> String {
        LoadingFailure.message(for: error, server: session?.server.name ?? "The server", activity: "loading this genre")
    }
}
