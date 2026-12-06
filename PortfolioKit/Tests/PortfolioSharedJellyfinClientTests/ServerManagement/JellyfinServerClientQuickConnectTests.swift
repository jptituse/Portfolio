import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedJellyfinClient

/// Entering a code another app shows, as Jellyfin's Quick Connect does, which is how a profile signs in
/// to Seerr without a password.
struct JellyfinServerClientQuickConnectTests {
    let client = JellyfinServerClient.mocked

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    @Test func authorizesAnotherAppsSignInAsTheUser() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)
        let started = try #require(mock.startQuickConnect())

        try await client.authorizeQuickConnect(code: started.code, session: session)

        #expect(mock.quickConnectAccount(secret: started.secret)?.name == "alex")
        let request = try #require(mock.requests.last)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/QuickConnect/Authorize")
        #expect(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?
            .contains(URLQueryItem(name: "code", value: started.code)) == true)
    }

    @Test func saysWhenTheServerDoesntKnowTheCode() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)

        // As a code another server made would be.
        await #expect(throws: JellyfinError.serverError(statusCode: 404)) {
            try await client.authorizeQuickConnect(code: "123456", session: session)
        }
    }

    @Test func saysWhenTheServerHasQuickConnectOff() async throws {
        let mock = MockJellyfinServer(isQuickConnectEnabled: false)
        let session = try await signIn(to: mock)

        await #expect(throws: JellyfinError.unauthorized) {
            try await client.authorizeQuickConnect(code: "123456", session: session)
        }
    }
}
