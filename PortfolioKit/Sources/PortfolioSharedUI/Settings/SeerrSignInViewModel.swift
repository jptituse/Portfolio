import Foundation
import Observation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// Signing an account in to Seerr, from its Seerr menu (Settings › Accounts & Profiles › Accounts › the
/// account › Seerr): where Seerr is and who to sign in to it as, in one form (the owner's ask: "The
/// Seerr adding flow should allow you to specify those or if they are clear the place holder should
/// display the associated server's username and password").
///
/// The address is the Seerr the account's server goes with, which everyone on it shares, so it starts on
/// the one connected, if any; another address connects Seerr there in its place as it signs in
/// (`SeerrAccounts.connect(_:to:)`). Left empty, the username and password are the account's own, its
/// name the username's placeholder: it signs in through Jellyfin's Quick Connect with no password, as the
/// account is signed in on this device, and where Seerr can't take that, it asks for the password, which
/// signs in with Jellyfin. Another username is a Jellyfin account's on the server, signed in with its
/// password, or through Quick Connect with none typed while it's signed in here too; or the email
/// address of one of Seerr's own accounts (`POST /auth/local`), with its password. What looks like an
/// email address tries Seerr's own accounts first, then Jellyfin's, since a Jellyfin username can be one.
/// A password goes to Seerr once, and isn't kept. The sign-in remembers which account it is
/// (`SeerrSession.account`), so Seerr letting it go signs in again as that account.
@MainActor
@Observable
public final class SeerrSignInViewModel {
    /// Where Seerr is, as typed: where it's connected, to start with.
    public var address: SeerrAddressFields
    /// The address as one field types it, as the TV's form does: its port after its host, so a Seerr
    /// connected on a port of its own shows it.
    public var addressText: String {
        get { address.address }
        set { address = SeerrAddressFields(host: newValue) }
    }
    /// Another account's username or email address, as typed: empty for the account's own.
    public var username = ""
    public var password = ""
    public private(set) var isSigningIn = false
    /// Why the last attempt didn't work, ready to show.
    public private(set) var errorMessage: String?

    /// Called once the account is signed in to Seerr.
    @ObservationIgnored var onSignedIn: () -> Void = {}
    /// The account signing in.
    @ObservationIgnored public let profile: ProfileID
    @ObservationIgnored private let accounts: SeerrAccounts
    @ObservationIgnored private let client: JellyfinServerClient
    @ObservationIgnored private let sessionManager: SessionManager
    #if DEBUG
    /// Whether it signs in to a Seerr made believe, for UI tests (`SettingsViewModel.useSampleSeerr()`):
    /// an address connects without asking it, an account signed in here signs in at once, and any
    /// password signs in another.
    @ObservationIgnored var signsInToSample = false
    #endif

    init(profile: ProfileID, accounts: SeerrAccounts, client: JellyfinServerClient, sessionManager: SessionManager) {
        self.profile = profile
        self.accounts = accounts
        self.client = client
        self.sessionManager = sessionManager
        address = accounts.server(for: profile.serverID).map { SeerrAddressFields(url: $0.url) } ?? SeerrAddressFields()
    }

    public var title: String { "Sign In to Seerr" }

    /// The account signing in, as the profile picker shows it, with its server's name under it.
    public var tile: ProfileTile? {
        guard let mediaServer, let user else { return nil }
        return ProfileTile(id: user.id, name: user.name, detail: mediaServer.server.name, pictureURL: client.pictureURL(for: user, on: mediaServer.server))
    }

    /// What the form asks for, under its title.
    public var prompt: String {
        "Leave Username and Password empty to sign in as \(accountName), with no password. Or enter a username on \(serverName), or the email address of an account on Seerr, and its password. They go to Seerr once, and aren’t kept."
    }

    /// What the address is, under its field: everyone on the server shares it.
    public var addressDescription: String {
        "Where this \(SettingsViewModel.device) reaches Seerr, for everyone on \(serverName). Without a port, Portfolio tries HTTPS, then Seerr’s own port, \(String(SeerrAddressFields.defaultPort))."
    }

    /// The username's placeholder: the account's own name, which an empty username signs in as.
    public var usernamePlaceholder: String { accountName }
    /// The password's placeholder: an empty one is the account's sign-in on its server, through Quick
    /// Connect.
    public var passwordPlaceholder: String { "\(accountName)’s sign-in to \(serverName)" }

    /// The Seerr connected for the account's server, if one is: its icon, as its web app offers it for
    /// home screens.
    public var seerrIconURL: URL? { connected?.iconURL }
    /// Which Seerr is connected, under its name.
    public var seerrDetails: String? { connected.map { "Seerr \($0.version) at \($0.url.absoluteString)" } }

    /// Whether there's an address, and someone to sign in as. A Jellyfin password can be empty, as
    /// Jellyfin allows accounts without one; Seerr's own accounts always have one.
    public var canSignIn: Bool {
        !isSigningIn && !address.address.isEmpty && (!Self.isEmailAddress(typedName) || !password.isEmpty)
    }

    /// Connects Seerr at the address typed, unless it's connected there already, then signs in as the
    /// account typed, else the account's own.
    public func signIn() async {
        guard canSignIn else { return }
        isSigningIn = true
        errorMessage = nil
        defer { isSigningIn = false }
        do {
            try await connect()
        } catch is CancellationError {
            return
        } catch {
            errorMessage = SeerrFailure.message(for: error, activity: "connecting")
            return
        }
        do {
            try await signInAsAccount()
            password = ""
            onSignedIn()
        } catch is CancellationError {
            return
        } catch SeerrError.wrongPassword {
            password = ""
            errorMessage = typedName.isEmpty ? "That password is incorrect." : "The username, email address or password is incorrect."
        } catch let failure as QuickConnectFailure {
            errorMessage = "Seerr couldn’t sign \(failure.name) in with Quick Connect. Enter \(failure.name)’s password on \(serverName) to sign in to Seerr as them."
        } catch let error as JellyfinError {
            errorMessage = LoadingFailure.message(for: error, server: serverName, activity: "signing in to Seerr")
        } catch {
            errorMessage = SeerrFailure.message(for: error, user: typedName.isEmpty ? accountName : typedName, activity: "signing in")
        }
    }

    /// Whether `text` is an email address, as Seerr's own accounts sign in with: something, then one "@",
    /// then a domain, with no spaces.
    nonisolated static func isEmailAddress(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && parts.allSatisfy { !$0.isEmpty } && !text.contains(where: \.isWhitespace)
    }

    // MARK: Connecting and signing in

    /// Connects Seerr at the address typed to the account's server, unless it's there already.
    private func connect() async throws {
        let typed = address.address
        if let connected, SeerrAddressFields(url: connected.url).address == typed { return }
        let server = try await findSeerr(at: typed)
        try accounts.connect(server, to: profile.serverID)
    }

    /// Seerr at a typed address, or a Seerr made believe there, for UI tests.
    private func findSeerr(at address: String) async throws -> SeerrServer {
        #if DEBUG
        if signsInToSample, let url = URL(string: address.contains("://") ? address : "http://\(address)") {
            return SeerrServer(url: url, version: "3.5.2")
        }
        #endif
        return try await accounts.client.validateServer(at: address)
    }

    /// Signs in as the account typed, else the account's own: through Quick Connect while no password is
    /// typed and that account is signed in here, else with its password.
    private func signInAsAccount() async throws {
        let name = typedName
        if password.isEmpty, let user = signedInUser(named: name), let session = mediaServer?.session(for: user.id) {
            try await signInWithQuickConnect(as: user, session: session)
            return
        }
        let username = name.isEmpty ? accountName : name
        #if DEBUG
        if signsInToSample {
            let account = mediaServer?.users.first { $0.name.caseInsensitiveCompare(username) == .orderedSame }
                .map { SeerrSession.Account.jellyfin(userID: $0.id) } ?? .local
            try accounts.signInToSample(profile, as: username, account: account)
            return
        }
        #endif
        guard Self.isEmailAddress(username) else {
            try await accounts.signIn(profile, username: username, password: password)
            return
        }
        do {
            try await accounts.signIn(profile, email: username, password: password)
        } catch let local as SeerrError where local == .wrongPassword || local == .localSignInOff {
            // A Jellyfin username can look like an email address. If it isn't one either, what Seerr's
            // own accounts said stands.
            do {
                try await accounts.signIn(profile, username: username, password: password)
            } catch let jellyfin as SeerrError where jellyfin == .wrongPassword || jellyfin == .jellyfinSignInOff {
                throw local
            }
        }
    }

    /// Signs in as `user`, signed in here, with no password: Seerr starts a Quick Connect sign-in, which
    /// the app authorizes on Jellyfin as them. Where Seerr or Jellyfin can't, it's their password next.
    private func signInWithQuickConnect(as user: User, session: UserSession) async throws {
        #if DEBUG
        if signsInToSample {
            try accounts.signInToSample(profile, as: user.name, account: .jellyfin(userID: user.id))
            return
        }
        #endif
        do {
            try await accounts.signIn(profile, as: session, jellyfin: client)
        } catch SeerrError.quickConnectUnavailable {
            throw QuickConnectFailure(name: user.name)
        } catch let error as JellyfinError where error != .unreachable {
            // Jellyfin didn't take the code: Seerr may be set up with another address for it, or Quick
            // Connect is off there.
            throw QuickConnectFailure(name: user.name)
        }
    }

    /// The account an empty username stands for, or another on its server named `name`, while signed in
    /// on this device.
    private func signedInUser(named name: String) -> User? {
        guard let mediaServer else { return nil }
        let user = name.isEmpty
            ? mediaServer.users.first { $0.id == profile.userID }
            : mediaServer.users.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        return user.flatMap { mediaServer.isSignedIn($0.id) ? $0 : nil }
    }

    // MARK: Helpers

    private struct QuickConnectFailure: Error {
        let name: String
    }

    private var typedName: String {
        username.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The account's server, as this device knows it now.
    private var mediaServer: MediaServer? {
        sessionManager.servers.first { $0.id == profile.serverID }
    }

    private var user: User? {
        mediaServer?.users.first { $0.id == profile.userID }
    }

    private var accountName: String { user?.name ?? "this account" }
    private var serverName: String { mediaServer?.server.name ?? "your server" }

    private var connected: SeerrServer? {
        accounts.server(for: profile.serverID)
    }
}
