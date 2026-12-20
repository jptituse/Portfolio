import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// Each account's Seerr, under the account (Settings › Accounts & Profiles › Accounts › an account ›
/// Seerr; the owner's ask: "Accounts and profiles > accounts (media servers) > Seerr (Seerr server for
/// this specific media server)"): signing it in to its server's Seerr and out again, turning Seerr and
/// Hide Adult Content on and off for it, changing Seerr's address, and disconnecting it.
///
/// Everyone on a server shares the Seerr connected for it, each account with a sign-in of its own,
/// made in one form of Seerr's address, a username and a password (`SeerrSignInViewModel`), the account's
/// own while they're left empty. Where the account's server reaches Seerr for it through Portfolio's
/// plugin, as its own Seerr account, that wins over a sign-in of its own here (the owner's call:
/// "Server's plugin wins"), and the menu shows it as signed in.
extension SettingsViewModel {
    /// The open profile.
    var profile: ProfileID? {
        session.map { ProfileID(serverID: $0.server.id, userID: $0.user.id) }
    }

    /// An account signed in on this device: its server, who it is and its session there.
    func signedIn(_ account: ProfileID) -> (server: MediaServer, user: User, session: UserSession)? {
        guard let saved = sessionManager.servers.first(where: { $0.id == account.serverID }),
            let user = saved.users.first(where: { $0.id == account.userID }),
            let session = saved.session(for: user.id) else {
            return nil
        }
        return (saved, user, session)
    }

    /// An account's own settings, Seerr and Hide Adult Content among them: the open profile's, which the
    /// rest of the main UI shares, or another account's, each made once.
    func preferences(of account: ProfileID) -> ProfilePreferences? {
        if account == profile { return profilePreferences }
        if let made = accountPreferences[account] { return made }
        let made = ProfilePreferences(profile: account, defaults: devicePreferences.defaults)
        accountPreferences[account] = made
        return made
    }

    /// Whether the account's server has a Seerr connected on this device.
    public func isSeerrConnected(for account: ProfileID) -> Bool {
        seerr.server(for: account.serverID) != nil
    }

    /// Whether the account's Seerr is the one its server reaches for it through Portfolio's plugin, as its
    /// own Seerr account: that wins over a sign-in of its own here (the owner's call: "Server's plugin
    /// wins"), and Settings shows it as though it had signed in to it here (the owner's ask: "look like
    /// you've already loged into seerr if it's setup in the plugin").
    func seerrComesFromServer(for account: ProfileID) -> Bool {
        seerr.seerrThroughServer(for: account)?.account != nil
    }

    /// Whether the account's Seerr page is its menu, rather than the form to sign in to it: once it's
    /// signed in, here or by its server.
    public func showsSeerrMenu(for account: ProfileID) -> Bool {
        seerrComesFromServer(for: account) || seerr.session(for: account) != nil
    }

    /// Where the account's server's Seerr is, as a form of two fields has it, to change it: the one
    /// connected here, else empty.
    public func seerrAddressFields(for account: ProfileID) -> SeerrAddressFields {
        seerr.server(for: account.serverID).map { SeerrAddressFields(url: $0.url) } ?? SeerrAddressFields()
    }

    /// What a form of Seerr's address and port says of them.
    public func seerrAddressFieldsDescription(for account: ProfileID) -> String {
        let server = signedIn(account)?.server.server.name ?? String(localized: "your server")
        return String(localized: "Where this \(Self.device) reaches Seerr. Without a port, Portfolio tries HTTPS, then Seerr’s own port, \(String(SeerrAddressFields.defaultPort)). Everyone on \(server) uses the same Seerr, each with a sign-in of their own.")
    }

    /// Moves the account's server's Seerr to the address and port typed in a form of two fields, as
    /// `connectSeerr(at:for:)` does. Whether it connected.
    @discardableResult
    public func connectSeerr(_ fields: SeerrAddressFields, for account: ProfileID) async -> Bool {
        await connectSeerr(at: fields.address, for: account)
    }

    /// Finds Seerr at a typed address and connects it to the account's server in place of the one there,
    /// as when Seerr has moved: the account's sign-in reaches it there, and if Seerr there doesn't take
    /// it, it's forgotten, and the account signs in again. Whether it connected.
    @discardableResult
    func connectSeerr(at address: String, for account: ProfileID) async -> Bool {
        guard !isConnectingSeerr, !address.isEmpty else { return false }
        isConnectingSeerr = true
        do {
            let server = try await findSeerr(at: address)
            try seerr.connect(server, to: account.serverID)
            isConnectingSeerr = false
        } catch {
            isConnectingSeerr = false
            confirm(SettingsConfirmation(
                title: "Couldn't Connect Seerr",
                message: SeerrFailure.message(for: error, activity: "connecting")
            ))
            return false
        }
        if let signedIn = seerr.session(for: account) {
            do {
                _ = try await seerr.client.user(of: signedIn)
                return true
            } catch SeerrError.signedOut {
                seerr.forget(account)
            } catch {
                return true
            }
        }
        // iPhone's, iPad's and a Mac's Seerr page is the form while it isn't signed in.
        #if os(tvOS)
        signInToSeerr(account)
        #endif
        return true
    }

    /// Seerr at a typed address, or a Seerr made believe there, for UI tests.
    private func findSeerr(at address: String) async throws -> SeerrServer {
        #if DEBUG
        if usesSampleSeerr, let url = URL(string: address.contains("://") ? address : "http://\(address)") {
            return SeerrServer(url: url, version: "3.5.2")
        }
        #endif
        return try await seerr.client.validateServer(at: address)
    }

    /// The form to sign the account in to Seerr with: Seerr's address, a username and a password.
    public func makeSeerrSignIn(for account: ProfileID) -> SeerrSignInViewModel {
        let signIn = SeerrSignInViewModel(profile: account, accounts: seerr, client: client, sessionManager: sessionManager)
        signIn.onSignedIn = { [weak self] in self?.seerrSignIn = nil }
        #if DEBUG
        signIn.signsInToSample = usesSampleSeerr
        #endif
        return signIn
    }

    /// Shows the form to sign the account in to Seerr, in `seerrSignIn`, which goes once it's signed in
    /// or they go back out of it: the TV's, over Settings.
    func signInToSeerr(_ account: ProfileID) {
        guard seerrSignIn == nil else { return }
        seerrSignIn = makeSeerrSignIn(for: account)
    }

    /// Asks the account's server again whether it reaches Seerr for it through Portfolio's plugin, as its
    /// Seerr menu or the account's menu opens, so a Seerr its admin has just set up shows. What it last
    /// said stands while it can't be reached.
    func findSeerrThroughServer(for account: ProfileID) async {
        #if DEBUG
        if usesSampleSeerr { return }
        #endif
        guard let session = signedIn(account)?.session,
            let answer = try? await seerr.client.seerr(throughServerAt: session.server.url, authorization: client.authorization(for: session)) else {
            return
        }
        seerr.setSeerrThroughServer(answer, for: account)
    }

    /// Signs the account out of Seerr on this device.
    func signOutOfSeerr(_ account: ProfileID) async {
        await seerr.signOut(account)
    }

    /// Who the account is signed in to Seerr as, in words: Seerr's name for them, with the account it is,
    /// where Seerr says one this device knows on the server.
    func seerrAccountDescription(of signedIn: SeerrSession, for account: ProfileID) -> String {
        let mediaServer = sessionManager.servers.first { $0.id == account.serverID }
        let user = mediaServer.flatMap { signedIn.account.user(on: $0) }
        let serverName = mediaServer?.server.name ?? "your server"
        let described = switch signedIn.account {
        case .local:
            "its own account, \(signedIn.user.name)"
        case .jellyfin where user?.id == account.userID:
            "your account on \(serverName)"
        case .jellyfin:
            user.map { "\($0.name)’s account on \(serverName)" } ?? "an account on \(serverName)"
        }
        // Signed in here, the account signs in to Seerr again by itself.
        let renews = user.map { mediaServer?.isSignedIn($0.id) == true } ?? false
        return "Signed in to Seerr with \(described). Signs out on this \(Self.device)."
            + (renews ? "" : " Seerr lets a sign-in go after 30 days, and signing in again then needs the password.")
    }

    #if DEBUG
    /// Makes Seerr believe, for UI tests: an address connects without asking it, an account signed in
    /// here signs in at once, and any password signs in another.
    public func useSampleSeerr() {
        usesSampleSeerr = true
    }
    #endif

    /// Asks before disconnecting Seerr from the account's server, which signs everyone on it out.
    func confirmDisconnectingSeerr(_ account: ProfileID) {
        guard let server = signedIn(account)?.server.server else { return }
        confirm(SettingsConfirmation(
            title: "Disconnect Seerr?",
            message: "Seerr is forgotten for \(server.name), and everyone on it is signed out of Seerr on this \(Self.device).",
            actions: [.init(title: "Disconnect Seerr", isDestructive: true) { [weak self] in
                self?.disconnectSeerr(of: account)
            }]
        ))
    }

    /// Goes back out of Seerr's menu at once, then disconnects it once the menu has gone, so the row
    /// that has focus isn't taken away from under it.
    private func disconnectSeerr(of account: ProfileID) {
        let wentBack = path.last == .seerr(account)
        if wentBack { back() }
        Task {
            if wentBack { try? await Task.sleep(for: Self.goingBack) }
            do {
                try await seerr.disconnect(account.serverID)
            } catch {
                confirm(SettingsConfirmation(title: "Couldn't Disconnect Seerr", message: "It couldn't be forgotten on this \(Self.device). Try again."))
            }
        }
    }
}
