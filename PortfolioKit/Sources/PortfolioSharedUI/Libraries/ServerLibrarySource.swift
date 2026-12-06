import PortfolioShared
import PortfolioSharedJellyfinClient

/// One of the profile's libraries on their server, or every library of a kind together, as a library
/// view lists it: Recently Added and all its items, then its genres.
struct ServerLibrarySource: LibrarySource {
    let scope: LibraryScope
    let client: JellyfinServerClient
    let session: UserSession?

    var title: String { scope.title }
    var kind: Library.Kind { scope.kind }
    var mainSidebarItems: [LibrarySidebarItem] { [.recentlyAdded, .all] }
    var images: (any MediaImageResolver)? { session.map { JellyfinImageResolver(server: $0.server) } }

    func genres() async throws -> [Genre] {
        guard let session else { throw JellyfinError.unauthorized }
        return try await client.genres(in: scope, for: session)
    }

    func items(_ sidebarItem: LibrarySidebarItem, startIndex: Int, limit: Int) async throws -> MediaItemPage {
        guard let session else { throw JellyfinError.unauthorized }
        return try await client.items(sidebarItem, in: scope, startIndex: startIndex, limit: limit, for: session)
    }

    func failureMessage(for error: any Error) -> String {
        LoadingFailure.message(for: error, server: session?.server.name ?? "The server", activity: "loading this library")
    }
}
