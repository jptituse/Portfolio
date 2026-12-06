import Foundation
import PortfolioShared
import PortfolioSharedSeerrClient

extension SeerrClient {
    /// A client whose requests go to `MockSeerrServer` instances.
    public static let mocked = SeerrClient(sessionConfiguration: { MockSeerrServer.sessionConfiguration })
}

extension TMDbClient {
    /// A client whose requests go to `server`.
    public static func mocked(_ server: MockTMDbServer) -> TMDbClient {
        TMDbClient(baseURL: server.url, sessionConfiguration: MockTMDbServer.sessionConfiguration)
    }

    /// A client whose requests go to mock servers, at TMDb's own address, where none listens: it never
    /// reaches TMDb, and gets no answer.
    public static let mocked = TMDbClient(baseURL: URL(string: "https://api.themoviedb.org")!, sessionConfiguration: MockTMDbServer.sessionConfiguration)
}

extension SeerrAccounts {
    /// No Seerr connected yet, kept in memory, with requests going to `MockSeerrServer` instances, and
    /// TMDb's to `tmdb`, with the app shipping `tmdbKey`: none unless a test says.
    @MainActor
    public static func mocked(
        storage: InMemorySecureStorage = InMemorySecureStorage(),
        tmdb: TMDbClient = .mocked,
        tmdbKey: TMDbKey? = nil
    ) -> SeerrAccounts {
        SeerrAccounts(storage: storage, client: .mocked, tmdb: tmdb, tmdbKey: tmdbKey)
    }
}
