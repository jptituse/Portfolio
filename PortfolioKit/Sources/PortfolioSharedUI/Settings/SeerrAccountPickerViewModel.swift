import Foundation
import Observation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// Which account signs the open profile in to their server's Seerr, laid out as "Who's watching?": a tile
/// for each account this device knows on the server Seerr goes with, signed in here or not, the
/// profile's own first, then one for another account.
///
/// An account signed in on this device signs in through Quick Connect, with no password, else with its
/// password. One that isn't asks for its password, and another account for its username, or the email
/// address of one of Seerr's own accounts, and its password (`SeerrSignInViewModel`), each pushed on
/// `path`. The sign-in remembers which account it is (`SeerrSession.account`), so Seerr letting it go
/// signs in again as that account.
@MainActor
@Observable
public final class SeerrAccountPickerViewModel {
    /// The steps pushed on top of the picker: signing in with a password.
    public var path: [SeerrSignInViewModel] = []
    /// The account signing in through Quick Connect, while it is.
    private var signingIn: ProfileTile.ID?
    /// Why the account picked last couldn't sign in, ready to show.
    public private(set) var errorMessage: String?

    /// Called once the profile is signed in to Seerr.
    @ObservationIgnored var onSignedIn: () -> Void = {}
    /// The profile whose sign-in to Seerr this is.
    @ObservationIgnored let profile: ProfileID
    @ObservationIgnored private let seerrServer: SeerrServer
    @ObservationIgnored private let accounts: SeerrAccounts
    @ObservationIgnored private let client: JellyfinServerClient
    @ObservationIgnored private let sessionManager: SessionManager
    #if DEBUG
    /// Whether it signs in to a Seerr made believe, for UI tests (`SettingsViewModel.useSampleSeerr()`).
    @ObservationIgnored var signsInToSample = false
    #endif

    init(profile: ProfileID, seerrServer: SeerrServer, accounts: SeerrAccounts, client: JellyfinServerClient, sessionManager: SessionManager) {
        self.profile = profile
        self.seerrServer = seerrServer
        self.accounts = accounts
        self.client = client
        self.sessionManager = sessionManager
    }

    public var title: String { "Sign In to Seerr As" }
    /// Which Seerr it is, under the title.
    public var seerrDetails: String { "Seerr \(seerrServer.version) at \(seerrServer.url.absoluteString)" }

    /// Everyone this device knows on the profile's server, the profile first, then the rest in the
    /// server's order, each with the server's name under them, as the profile picker has them.
    public var tiles: [ProfileTile] {
        guard let mediaServer else { return [] }
        let users = mediaServer.users.filter { $0.id == profile.userID } + mediaServer.users.filter { $0.id != profile.userID }
        return users.map { user in
            ProfileTile(
                id: user.id,
                name: user.name,
                detail: mediaServer.server.name,
                pictureURL: client.pictureURL(for: user, on: mediaServer.server)
            )
        }
    }

    /// The tile to start on: the profile's own.
    public var initialFocus: ProfileTile.ID? {
        profile.userID
    }

    public func isSigningIn(_ tileID: ProfileTile.ID) -> Bool {
        signingIn == tileID
    }

    /// Signs in as the account picked: through Quick Connect if it's signed in here, else with its
    /// password, which is asked for next. Where Quick Connect can't, it asks for the password too.
    public func pick(_ tileID: ProfileTile.ID) async {
        guard signingIn == nil, let mediaServer, let user = mediaServer.users.first(where: { $0.id == tileID }) else { return }
        errorMessage = nil
        guard let session = mediaServer.session(for: user.id) else {
            path.append(signIn(as: user, on: mediaServer.server, becauseQuickConnectFailed: false))
            return
        }
        signingIn = tileID
        defer { signingIn = nil }
        do {
            #if DEBUG
            if signsInToSample {
                try accounts.signInToSample(profile, as: user.name, account: .jellyfin(userID: user.id))
                onSignedIn()
                return
            }
            #endif
            try await accounts.signIn(profile, as: session, jellyfin: client)
            onSignedIn()
        } catch SeerrError.quickConnectUnavailable {
            path.append(signIn(as: user, on: mediaServer.server, becauseQuickConnectFailed: true))
        } catch let error as JellyfinError where error != .unreachable {
            // Jellyfin didn't take the code: Seerr may be set up with another address for it, or Quick
            // Connect is off there.
            path.append(signIn(as: user, on: mediaServer.server, becauseQuickConnectFailed: true))
        } catch is CancellationError {
        } catch {
            errorMessage = error is JellyfinError
                ? LoadingFailure.message(for: error, server: mediaServer.server.name, activity: "signing in to Seerr")
                : SeerrFailure.message(for: error, user: user.name, activity: "signing in")
        }
    }

    /// For an account that isn't on the picker: a username on the server, or one of Seerr's own accounts.
    public func pickOtherAccount() {
        guard signingIn == nil, let mediaServer else { return }
        errorMessage = nil
        path.append(signIn(as: nil, on: mediaServer.server, becauseQuickConnectFailed: false))
    }

    /// The profile's server, as this device knows it now.
    private var mediaServer: MediaServer? {
        sessionManager.servers.first { $0.id == profile.serverID }
    }

    private func signIn(as user: User?, on server: ServerInfo, becauseQuickConnectFailed: Bool) -> SeerrSignInViewModel {
        let step = SeerrSignInViewModel(
            user: user,
            quickConnectFailed: becauseQuickConnectFailed,
            profile: profile,
            mediaServer: server,
            seerrServer: seerrServer,
            accounts: accounts,
            client: client
        )
        step.onSignedIn = { [weak self] in self?.onSignedIn() }
        #if DEBUG
        step.signsInToSample = signsInToSample
        #endif
        return step
    }
}
