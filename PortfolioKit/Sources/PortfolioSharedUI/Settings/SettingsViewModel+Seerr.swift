import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// Settings › Services › Seerr, for the open profile: connecting their server's Seerr by its address,
/// picking the account to sign in to it with and signing out again, turning it and Hide Adult Content
/// on and off for them, and disconnecting it.
///
/// Everyone on a server shares the Seerr connected for it, each with a sign-in of their own. Signing in
/// picks the account (`SeerrAccountPickerViewModel`, in `seerrSignIn`): one this device knows on the
/// server, which signs in with no password through Jellyfin's Quick Connect while it's signed in here,
/// else with its Jellyfin password, or another account, by its username or the email address of one of
/// Seerr's own accounts, and its password. A password goes to Seerr once, and isn't kept.
extension SettingsViewModel {
    /// The open profile, whose Seerr sign-in the menu shows.
    var profile: ProfileID? {
        session.map { ProfileID(serverID: $0.server.id, userID: $0.user.id) }
    }

    /// Whether the open profile's server has a Seerr connected.
    public var isSeerrConnected: Bool {
        session.map { seerr.server(for: $0.server.id) != nil } ?? false
    }

    /// Whether the open profile's Seerr is the one their server reaches for them through Portfolio's
    /// plugin, which Settings shows as though they'd signed in to it here (the owner's ask: "look like
    /// you've already loged into seerr if it's setup in the plugin"): while they have no sign-in of their
    /// own on this device, which would win, and the server reaches Seerr for them as their own account,
    /// or, with no Seerr of this device's connected, says Seerr has no account for them. A Seerr connected
    /// here that they aren't signed in to isn't used, so it doesn't take its place.
    var seerrComesFromServer: Bool {
        guard let session, let profile, seerr.session(for: profile) == nil,
            let throughServer = seerr.seerrThroughServer(for: profile) else { return false }
        return throughServer.account != nil
            || (throughServer == .noAccount && seerr.server(for: session.server.id) == nil)
    }

    /// Whether Seerr's page is its menu, rather than a form to connect one: once one is connected here,
    /// or their server reaches one for them (`seerrComesFromServer`).
    public var showsSeerrMenu: Bool {
        isSeerrConnected || seerrComesFromServer
    }

    /// Where the open profile's server's Seerr is, as a form of two fields has it, to change it: the one
    /// connected here, else empty. While their server signs them in to Seerr, there's no address to
    /// change (`seerrMenu`).
    public var seerrAddressFields: SeerrAddressFields {
        guard let session else { return SeerrAddressFields() }
        return seerr.server(for: session.server.id).map { SeerrAddressFields(url: $0.url) } ?? SeerrAddressFields()
    }

    /// What a form of Seerr's address and port says of them.
    public var seerrAddressFieldsDescription: String {
        let server = session?.server.name ?? String(localized: "your server")
        return String(localized: "Where this \(Self.device) reaches Seerr. Without a port, Portfolio tries HTTPS, then Seerr’s own port, \(String(SeerrAddressFields.defaultPort)). Everyone on \(server) uses the same Seerr, each with a sign-in of their own.")
    }

    /// Connects Seerr at the address and port typed in a form of two fields, as `connectSeerr(at:)`
    /// does. Whether it connected.
    @discardableResult
    public func connectSeerr(_ fields: SeerrAddressFields) async -> Bool {
        await connectSeerr(at: fields.address)
    }

    /// Finds Seerr at a typed address and connects it to the open profile's server, then has them pick
    /// the account to sign in to it with, unless Seerr there still takes their sign-in, as it does when
    /// it has only moved. Whether it connected.
    @discardableResult
    func connectSeerr(at address: String) async -> Bool {
        guard !isConnectingSeerr, let session, let profile, !address.isEmpty else { return false }
        isConnectingSeerr = true
        do {
            let server = try await findSeerr(at: address)
            try seerr.connect(server, to: session.server.id)
            isConnectingSeerr = false
        } catch {
            isConnectingSeerr = false
            confirm(SettingsConfirmation(
                title: "Couldn't Connect Seerr",
                message: SeerrFailure.message(for: error, activity: "connecting")
            ))
            return false
        }
        if let signedIn = seerr.session(for: profile) {
            do {
                _ = try await seerr.client.user(of: signedIn)
                return true
            } catch SeerrError.signedOut {
                seerr.forget(profile)
            } catch {
                return true
            }
        }
        signInToSeerr()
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

    /// Has the open profile pick the account to sign in to Seerr with, in `seerrSignIn`, which goes once
    /// they're signed in or they go back out of it.
    func signInToSeerr() {
        guard seerrSignIn == nil, let profile, let server = seerr.server(for: profile.serverID) else { return }
        let picker = SeerrAccountPickerViewModel(profile: profile, seerrServer: server, accounts: seerr, client: client, sessionManager: sessionManager)
        picker.onSignedIn = { [weak self] in self?.seerrSignIn = nil }
        #if DEBUG
        picker.signsInToSample = usesSampleSeerr
        #endif
        seerrSignIn = picker
    }

    /// Asks the open profile's server again whether it reaches Seerr for them through Portfolio's
    /// plugin, as Services or Seerr's menu opens, so a Seerr its admin has just set up shows. What it
    /// last said stands while it can't be reached.
    func findSeerrThroughServer() async {
        #if DEBUG
        if usesSampleSeerr { return }
        #endif
        guard let session, let profile,
            let answer = try? await seerr.client.seerr(throughServerAt: session.server.url, authorization: client.authorization(for: session)) else {
            return
        }
        seerr.setSeerrThroughServer(answer, for: profile)
    }

    /// Signs the open profile out of Seerr on this device.
    func signOutOfSeerr() async {
        guard let profile else { return }
        await seerr.signOut(profile)
    }

    /// Who the open profile is signed in to Seerr as, in words: Seerr's name for them, with the account
    /// it is, where Seerr says one this device knows on the server.
    func seerrAccountDescription(of signedIn: SeerrSession, on serverID: MediaServer.ID) -> String {
        let mediaServer = sessionManager.servers.first { $0.id == serverID }
        let user = mediaServer.flatMap { signedIn.account.user(on: $0) }
        let serverName = mediaServer?.server.name ?? "your server"
        let account = switch signedIn.account {
        case .local:
            "its own account, \(signedIn.user.name)"
        case .jellyfin where user?.id == profile?.userID:
            "your account on \(serverName)"
        case .jellyfin:
            user.map { "\($0.name)’s account on \(serverName)" } ?? "an account on \(serverName)"
        }
        // Signed in here, the account signs in to Seerr again by itself.
        let renews = user.map { mediaServer?.isSignedIn($0.id) == true } ?? false
        return "Signed in to Seerr with \(account). Signs out on this \(Self.device)."
            + (renews ? "" : " Seerr lets a sign-in go after 30 days, and signing in again then needs the password.")
    }

    #if DEBUG
    /// Makes Seerr believe, for UI tests: an address connects without asking it, an account signed in
    /// here signs in at once, and any password signs in another.
    public func useSampleSeerr() {
        usesSampleSeerr = true
    }
    #endif

    /// Asks before disconnecting Seerr from the open profile's server, which signs everyone on it out.
    func confirmDisconnectingSeerr() {
        guard let session else { return }
        let serverID = session.server.id
        confirm(SettingsConfirmation(
            title: "Disconnect Seerr?",
            message: "Seerr is forgotten for \(session.server.name), and everyone on it is signed out of Seerr on this \(Self.device).",
            actions: [.init(title: "Disconnect Seerr", isDestructive: true) { [weak self] in
                self?.disconnectSeerr(from: serverID)
            }]
        ))
    }

    /// Goes back out of Seerr's menu at once, then disconnects it once the menu has gone, so the row
    /// that has focus isn't taken away from under it.
    private func disconnectSeerr(from serverID: MediaServer.ID) {
        let wentBack = path.last == .seerr
        if wentBack { back() }
        Task {
            if wentBack { try? await Task.sleep(for: Self.goingBack) }
            do {
                try await seerr.disconnect(serverID)
            } catch {
                confirm(SettingsConfirmation(title: "Couldn't Disconnect Seerr", message: "It couldn't be forgotten on this \(Self.device). Try again."))
            }
        }
    }
}
