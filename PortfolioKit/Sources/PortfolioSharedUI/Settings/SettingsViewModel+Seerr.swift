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

    /// Finds Seerr at a typed address and connects it to the open profile's server, then has them pick
    /// the account to sign in to it with, unless Seerr there still takes their sign-in, as it does when
    /// it has only moved.
    func connectSeerr(at address: String) async {
        guard !isConnectingSeerr, let session, let profile, !address.isEmpty else { return }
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
            return
        }
        if let signedIn = seerr.session(for: profile) {
            do {
                _ = try await seerr.client.user(of: signedIn)
                return
            } catch SeerrError.signedOut {
                seerr.forget(profile)
            } catch {
                return
            }
        }
        signInToSeerr()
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

    /// Signs the open profile out of Seerr on this Apple TV.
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
        return "Signed in to Seerr with \(account). Signs out on this Apple TV."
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
            message: "Seerr is forgotten for \(session.server.name), and everyone on it is signed out of Seerr on this Apple TV.",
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
                confirm(SettingsConfirmation(title: "Couldn't Disconnect Seerr", message: "It couldn't be forgotten on this Apple TV. Try again."))
            }
        }
    }
}
