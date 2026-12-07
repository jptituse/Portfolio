import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// Settings › Services › Seerr, for the open profile: connecting their server's Seerr by its address,
/// signing in to it as themselves and out again, turning it and Hide Adult Content on and off for them,
/// and disconnecting it.
///
/// Everyone on a server shares the Seerr connected for it, each signed in as themselves. Signing in
/// takes no password: the app signs in with the profile's Jellyfin account through Jellyfin's Quick
/// Connect, entering the code Seerr shows on Jellyfin itself. Where that can't work, such as on a Seerr
/// older than 3.4, it asks for their Jellyfin password, which goes to Seerr once and isn't kept.
extension SettingsViewModel {
    /// What Seerr is doing for the open profile.
    enum SeerrActivity: Equatable {
        case connecting
        case signingIn
    }

    /// The open profile, whose Seerr sign-in the menu shows.
    var profile: ProfileID? {
        session.map { ProfileID(serverID: $0.server.id, userID: $0.user.id) }
    }

    /// Finds Seerr at a typed address and connects it to the open profile's server, then signs the
    /// profile in to it, unless Seerr there still takes their sign-in, as it does when it has only moved.
    func connectSeerr(at address: String) async {
        guard seerrActivity == nil, let session, let profile, !address.isEmpty else { return }
        seerrActivity = .connecting
        do {
            let server = try await seerr.client.validateServer(at: address)
            try seerr.connect(server, to: session.server.id)
            seerrActivity = nil
        } catch {
            seerrActivity = nil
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
        await signInToSeerr()
    }

    /// Signs the open profile in to Seerr with their Jellyfin account, through Quick Connect. Where Quick
    /// Connect can't, it asks for their Jellyfin password instead.
    func signInToSeerr() async {
        guard seerrActivity == nil, let session else { return }
        seerrActivity = .signingIn
        defer { seerrActivity = nil }
        do {
            try await seerr.signIn(as: session, jellyfin: client)
        } catch SeerrError.quickConnectUnavailable {
            askForSeerrPassword()
        } catch let error as JellyfinError where error != .unreachable {
            // Jellyfin didn't take the code: Seerr may be set up with another address for it, or Quick
            // Connect is off there.
            askForSeerrPassword()
        } catch is CancellationError {
        } catch {
            confirm(SettingsConfirmation(
                title: "Couldn't Sign In to Seerr",
                message: error is JellyfinError
                    ? LoadingFailure.message(for: error, server: session.server.name, activity: "signing in to Seerr")
                    : SeerrFailure.message(for: error, user: session.user.name, activity: "signing in")
            ))
        }
    }

    /// Asks for the open profile's Jellyfin password, to sign in to Seerr with.
    private func askForSeerrPassword() {
        guard let session else { return }
        let name = session.user.name
        edit(
            "Jellyfin Password",
            message: "Seerr couldn’t sign \(name) in with Quick Connect. Enter \(name)’s password on \(session.server.name) to sign in to Seerr with it. It goes to Seerr once, and isn’t kept.",
            text: "",
            isSecure: true
        ) { [weak self] password in
            Task { await self?.signInToSeerr(password: password) }
        }
    }

    /// Signs the open profile in to Seerr with their Jellyfin username and this password.
    func signInToSeerr(password: String) async {
        guard seerrActivity == nil, let session, let profile, !password.isEmpty else { return }
        seerrActivity = .signingIn
        defer { seerrActivity = nil }
        do {
            try await seerr.signIn(profile, username: session.user.name, password: password)
        } catch is CancellationError {
        } catch {
            confirm(SettingsConfirmation(
                title: "Couldn't Sign In to Seerr",
                message: SeerrFailure.message(for: error, user: session.user.name, activity: "signing in")
            ))
        }
    }

    /// Signs the open profile out of Seerr on this Apple TV. Signing in again needs no password.
    func signOutOfSeerr() async {
        guard let profile else { return }
        await seerr.signOut(profile)
    }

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
