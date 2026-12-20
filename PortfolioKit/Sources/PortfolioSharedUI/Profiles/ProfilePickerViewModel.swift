import Observation
import PortfolioShared
import PortfolioSharedJellyfinClient

/// "Who's watching?": everyone on the servers added to this device, signed in or not, a profile with
/// accounts on several servers once, where its primary account is. Picking a signed-in profile opens it;
/// anyone else signs in first. Someone who isn't here picks their server
/// next, or adds it. Each profile can also open onto its settings, or be deleted from this device (the
/// owner's ask: "You should also be able to go to a profiles settings or delete it/hide it from the
/// profile picker").
@MainActor
@Observable
public final class ProfilePickerViewModel {
    /// The profile being opened, while its session is checked with the server.
    private var openingProfile: ProfileTile.ID?

    @ObservationIgnored var onSomeoneElse: () -> Void = {}
    /// Called as a profile starts opening, with whether it opens onto Settings › Profile & Accounts.
    @ObservationIgnored var onOpening: (_ onSettings: Bool) -> Void = { _ in }
    /// Called with each of a profile's accounts once it's deleted, to let go of what else it was signed
    /// in to.
    @ObservationIgnored var onDeleted: (ProfileID) -> Void = { _ in }
    /// Called with a profile that has to sign in first.
    @ObservationIgnored var onSignIn: (ServerInfo, User) -> Void = { _, _ in }
    @ObservationIgnored private let client: JellyfinServerClient
    @ObservationIgnored private let sessionManager: SessionManager

    init(client: JellyfinServerClient, sessionManager: SessionManager) {
        self.client = client
        self.sessionManager = sessionManager
    }

    /// Everyone on every server, server by server, with their servers' names under each: a profile's
    /// primary account's name and picture.
    public var tiles: [ProfileTile] {
        sessionManager.profiles.compactMap { profile in
            guard let primary = profile.primary, let user = sessionManager.user(primary),
                let saved = server(primary.serverID) else { return nil }
            return ProfileTile(
                id: Self.tileID(of: profile.id),
                name: user.name,
                detail: ProfileTile.serverNames(serverNames(of: profile)),
                pictureURL: client.pictureURL(for: user, on: saved.server)
            )
        }
    }

    /// The tile to start on: the profile opened last, if it's still here. It's only highlighted, so
    /// someone else can still pick theirs.
    public var initialFocus: ProfileTile.ID? {
        guard let last = sessionManager.lastOpenedProfile else { return nil }
        let tileID = Self.tileID(of: sessionManager.profile(withID: last).id)
        return tiles.contains { $0.id == tileID } ? tileID : nil
    }

    public func isOpening(_ tileID: ProfileTile.ID) -> Bool {
        openingProfile == tileID
    }

    /// Opens a signed-in profile, which takes the app to its Home. A profile that's signed out, or
    /// whose sign-in the server no longer accepts, signs in first.
    public func open(_ tileID: ProfileTile.ID) async {
        await open(tileID, onSettings: false)
    }

    /// Opens a profile onto its settings, Settings › Profile & Accounts, signing in first as opening it
    /// does.
    public func openSettings(_ tileID: ProfileTile.ID) async {
        await open(tileID, onSettings: true)
    }

    /// Asking before deleting a profile.
    public struct Deletion: Identifiable, Equatable {
        public let id: ProfileTile.ID
        public let title: String
        public let message: String
    }

    /// What asking before deleting a profile says.
    public func deletion(of tileID: ProfileTile.ID) -> Deletion? {
        guard let profile = profile(for: tileID), let primary = profile.primary, let user = sessionManager.user(primary) else { return nil }
        let names = serverNames(of: profile)
        let accounts = names.count == 1 ? "Their account on \(names[0]) stays" : "Their accounts on \(ProfileTile.serverNames(names)) stay"
        return Deletion(
            id: tileID,
            title: "Delete \(user.name)?",
            message: "\(user.name) is signed out and taken off the profile picker on this device. \(accounts), and they can sign in again with Someone Else."
        )
    }

    /// Deletes a profile from this device (`SessionManager.deleteProfile(_:)`): each of its accounts is
    /// signed out and taken off the picker. One that can't be deleted stays as it was.
    public func delete(_ tileID: ProfileTile.ID) async {
        guard let profile = profile(for: tileID) else { return }
        do {
            try await sessionManager.deleteProfile(profile.id)
        } catch {
            return
        }
        profile.accounts.forEach(onDeleted)
    }

    /// Opens the profile with any of its accounts signed in; with none, or none its servers take, its
    /// primary account signs in first.
    private func open(_ tileID: ProfileTile.ID, onSettings: Bool) async {
        guard openingProfile == nil, let profile = profile(for: tileID), let primary = profile.primary,
            let user = sessionManager.user(primary), let saved = server(primary.serverID) else { return }
        onOpening(onSettings)
        if profile.accounts.contains(where: { sessionManager.session(of: $0) != nil }) {
            openingProfile = tileID
            let opened = await sessionManager.open(profile)
            openingProfile = nil
            if opened { return }
        }
        onSignIn(saved.server, user)
    }

    /// For someone who isn't on the picker: they pick their server next.
    public func someoneElse() {
        onOpening(false)
        onSomeoneElse()
    }

    /// Asks each server who it lists now, so new people and new pictures show up. A server that can't
    /// be reached keeps what was saved.
    public func refresh() async {
        for saved in sessionManager.servers {
            if let users = try? await client.listedUsers(on: saved.server) {
                sessionManager.updateListedUsers(users, on: saved.id)
            }
        }
    }

    private func profile(for tileID: ProfileTile.ID) -> CombinedProfile? {
        sessionManager.profiles.first { Self.tileID(of: $0.id) == tileID }
    }

    private func server(_ serverID: MediaServer.ID) -> MediaServer? {
        sessionManager.servers.first { $0.id == serverID }
    }

    /// The names of the servers a profile has accounts on, its primary's first.
    private func serverNames(of profile: CombinedProfile) -> [String] {
        profile.accounts.compactMap { server($0.serverID)?.server.name }
    }

    private static func tileID(of profile: ProfileID) -> ProfileTile.ID {
        "\(profile.serverID)/\(profile.userID)"
    }
}
