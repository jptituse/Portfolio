import Observation

/// Owns the servers added on this device, who's signed in to them, and the profiles that combine their
/// accounts: loads them at launch, opens a profile, saves a new sign-in, adds an account to a profile,
/// signs accounts out, changes a server's address, and removes servers. `RootView` observes `state`, and
/// the profile picker observes `profiles` and starts on `lastOpenedProfile`.
@MainActor
@Observable
public final class SessionManager {
    public private(set) var state: SessionState = .restoring
    /// The servers added on this device, in the order they were added.
    public private(set) var servers: [MediaServer] = []
    /// The profiles that combine accounts on several servers, in the order they were made. Every other
    /// account is a profile of its own.
    public private(set) var combinedProfiles: [CombinedProfile] = []
    /// The profile opened last (its `CombinedProfile.id`), on this launch or an earlier one, for the
    /// profile picker to start on.
    public private(set) var lastOpenedProfile: ProfileID?

    private let store: MediaServerStore
    private let authority: any SessionAuthority

    public init(store: MediaServerStore, authority: any SessionAuthority) {
        self.store = store
        self.authority = authority
    }

    /// Loads the saved servers at launch. No profile is open until one is picked. Servers that can't
    /// be read leave none, so the app starts as if freshly installed.
    public func restore() {
        load()
        state = .choosingProfile
    }

    /// Loads the saved servers at launch, then opens the profile opened last, as `open(_:)` does,
    /// while it's still signed in. Otherwise, or if the server no longer accepts its session, someone
    /// picks a profile. It's still restoring meanwhile.
    public func restoreOpeningLastProfile() async {
        load()
        if let last = lastOpenedProfile, await open(profile(withID: last)) { return }
        state = .choosingProfile
    }

    private func load() {
        servers = (try? store.load()) ?? []
        combinedProfiles = Self.kept((try? store.loadProfiles()) ?? [], on: servers)
        lastOpenedProfile = try? store.loadLastOpenedProfile()
    }

    // MARK: Profiles

    /// Everyone on the profile picker: each profile once, server by server, where its primary account
    /// is on its server's list.
    public var profiles: [CombinedProfile] {
        var listed = Set<ProfileID>()
        var profiles = [CombinedProfile]()
        for saved in servers {
            for user in saved.users {
                let account = ProfileID(serverID: saved.id, userID: user.id)
                let profile = self.profile(containing: account)
                if profile.primary == account, listed.insert(profile.id).inserted {
                    profiles.append(profile)
                }
            }
        }
        return profiles
    }

    /// The profile an account is on: the combined profile it's one of the accounts of, else its own.
    public func profile(containing account: ProfileID) -> CombinedProfile {
        combinedProfiles.first { $0.accounts.contains(account) } ?? CombinedProfile(account)
    }

    /// A profile by its ID, which may be an account's own as well.
    public func profile(withID id: ProfileID) -> CombinedProfile {
        combinedProfiles.first { $0.id == id } ?? profile(containing: id)
    }

    /// An account's user, as this device knows them.
    public func user(_ account: ProfileID) -> User? {
        servers.first { $0.id == account.serverID }?.users.first { $0.id == account.userID }
    }

    /// An account's session, if it's signed in on this device.
    public func session(of account: ProfileID) -> UserSession? {
        servers.first { $0.id == account.serverID }?.session(for: account.userID)
    }

    // MARK: Opening

    /// Opens a saved profile, checking each of its accounts' sessions with its server first, all at
    /// once.
    ///
    /// - A session the server accepts opens, with the user as the server knows them now.
    /// - If the server can't be reached, the saved session opens anyway: being offline shouldn't sign
    ///   anyone out.
    /// - A session the server rejected is forgotten, and the profile opens without it.
    ///
    /// - Returns: false if none of its accounts opened, so someone has to sign in again: none has a
    ///   session, or the servers rejected each.
    public func open(_ profile: CombinedProfile) async -> Bool {
        let sessions = profile.accounts.compactMap(session(of:))
        guard !sessions.isEmpty else { return false }
        let checks = await withTaskGroup(of: (Int, SessionCheck).self) { [authority] group in
            for (index, session) in sessions.enumerated() {
                group.addTask { (index, await authority.check(session)) }
            }
            var checks = [SessionCheck](repeating: .unavailable, count: sessions.count)
            for await (index, check) in group {
                checks[index] = check
            }
            return checks
        }
        var opened = [UserSession]()
        for (session, check) in zip(sessions, checks) {
            switch check {
            case .valid(let user):
                update(session.server.id) { $0.remember(user) }
                opened.append(UserSession(server: session.server, user: user, accessToken: session.accessToken))
            case .unavailable:
                opened.append(session)
            case .revoked:
                update(session.server.id) { $0.accessTokens[session.user.id] = nil }
            }
        }
        guard !opened.isEmpty else { return false }
        self.opened(OpenProfile(id: profile.id, sessions: opened))
        return true
    }

    /// Opens the profile an account is on, as `open(_:)` does.
    public func open(_ userID: User.ID, on serverID: MediaServer.ID) async -> Bool {
        await open(profile(containing: ProfileID(serverID: serverID, userID: userID)))
    }

    /// Saves a session that onboarding just created, adding its server if it's new, and opens its
    /// profile, with the profile's other accounts signed in here.
    ///
    /// - Throws: the storage error if the session couldn't be saved. Nothing changes then, because a
    ///   session that isn't saved would be lost at the next launch.
    public func signIn(_ session: UserSession) throws {
        try add(session)
        let account = ProfileID(session)
        let profile = self.profile(containing: account)
        opened(OpenProfile(id: profile.id, sessions: profile.accounts.compactMap { $0 == account ? session : self.session(of: $0) }))
    }

    /// Saves a session that onboarding just created, adding its server if it's new, without opening it:
    /// an account added from Settings joins the profile picker, or the open profile, which stays open.
    ///
    /// - Parameter profileID: the profile it joins as another of its accounts, as a server added from
    ///   the profile's settings does, or nil for a profile of its own. It joins only a profile with no
    ///   account on its server yet, leaving any other profile it was on; otherwise it's a profile of its
    ///   own, or stays on the one it's on.
    /// - Returns: whether it's on that profile now.
    /// - Throws: as `signIn(_:)`. If it's saved but its joining couldn't be, it's a profile of its own.
    @discardableResult
    public func add(_ session: UserSession, joining profileID: ProfileID? = nil) throws -> Bool {
        var servers = servers
        if let index = servers.firstIndex(where: { $0.id == session.server.id }) {
            // The server may have been reached at a new address.
            servers[index].server = session.server
            servers[index].remember(session.user)
            servers[index].accessTokens[session.user.id] = session.accessToken
        } else {
            servers.append(
                MediaServer(server: session.server, users: [session.user], accessTokens: [session.user.id: session.accessToken])
            )
        }
        let account = ProfileID(session)
        var profiles = combinedProfiles
        if let profileID, profileID != account {
            var joined = profile(withID: profileID)
            if !joined.accounts.contains(account), joined.add(account) {
                for index in profiles.indices {
                    profiles[index].remove { $0 == account }
                }
                if let index = profiles.firstIndex(where: { $0.id == joined.id }) {
                    profiles[index] = joined
                } else {
                    profiles.append(joined)
                }
            }
        }
        profiles = Self.kept(profiles, on: servers)
        try store.save(servers)
        self.servers = servers
        if profiles != combinedProfiles {
            do {
                try store.saveProfiles(profiles)
                combinedProfiles = profiles
            } catch {
                combinedProfiles = Self.kept(combinedProfiles, on: servers)
            }
        }
        let isOnProfile = profileID.map { profile(withID: $0).accounts.contains(account) } ?? false
        if isOnProfile, let open = state.profile, open.id == profileID {
            changeOpenProfile { sessions in
                sessions.filter { ProfileID($0) != account } + [session]
            }
        }
        return isOnProfile
    }

    /// Makes `profile` the open one, and remembers it as the one opened last. Remembering is best
    /// effort: without it, the profile picker just starts on its first profile.
    private func opened(_ profile: OpenProfile) {
        lastOpenedProfile = profile.id
        try? store.saveLastOpenedProfile(profile.id)
        state = .signedIn(profile)
    }

    // MARK: Changing profiles

    /// Adds another profile's accounts to a profile, which then opens them all together: someone's
    /// accounts on different servers, as one profile. The other profile goes, keeping its preferences
    /// for if its account is a profile of its own again.
    ///
    /// - Returns: false, changing nothing, if the two have an account on the same server, or are one.
    /// - Throws: the storage error if it couldn't be saved. Nothing changes then.
    @discardableResult
    public func combine(_ otherID: ProfileID, into profileID: ProfileID) throws -> Bool {
        var profile = self.profile(withID: profileID)
        let other = self.profile(withID: otherID)
        guard profile.id != other.id,
            !other.accounts.contains(where: { profile.hasAccount(on: $0.serverID) }) else { return false }
        for account in other.accounts {
            profile.add(account)
        }
        var profiles = combinedProfiles.filter { $0.id != other.id && $0.id != profile.id }
        profiles.append(profile)
        try save(Self.kept(profiles, on: servers))
        if let open = state.profile, open.id == other.id {
            state = .choosingProfile
        }
        if let open = state.profile, open.id == profile.id {
            let added = other.accounts.compactMap(session(of:))
            changeOpenProfile { $0 + added }
        }
        return true
    }

    /// Takes an account off the profile it's one of, to be a profile of its own again, with the
    /// preferences it had as one. Its profile keeps its other accounts; the one it started from
    /// can't be taken off, as its preferences are the profile's.
    ///
    /// - Throws: the storage error if it couldn't be saved. Nothing changes then.
    public func separate(_ account: ProfileID) throws {
        guard let index = combinedProfiles.firstIndex(where: { $0.accounts.contains(account) }),
            combinedProfiles[index].id != account else { return }
        var profiles = combinedProfiles
        profiles[index].remove { $0 == account }
        let profileID = profiles[index].id
        try save(Self.kept(profiles, on: servers))
        if let open = state.profile, open.id == profileID {
            changeOpenProfile { $0.filter { ProfileID($0) != account } }
        }
    }

    /// Takes a user as their server knows them now, such as after they were renamed or given a new
    /// picture, here and in the open profile if they're one of its accounts.
    public func updateUser(_ user: User, on serverID: MediaServer.ID) {
        update(serverID) { $0.remember(user) }
        changeOpenProfile { sessions in
            sessions.map { session in
                guard session.server.id == serverID, session.user.id == user.id else { return session }
                return UserSession(server: session.server, user: user, accessToken: session.accessToken)
            }
        }
    }

    /// Takes the users a saved server lists now, keeping anyone else this device knows.
    public func updateListedUsers(_ users: [User], on serverID: MediaServer.ID) {
        update(serverID) { $0.update(listedUsers: users) }
    }

    /// Closes the open profile so someone can pick another. It stays signed in on this device, so it
    /// opens again straight from the profile picker.
    public func closeProfile() {
        guard state.profile != nil else { return }
        state = .choosingProfile
    }

    // MARK: Signing out and removing

    /// Ends each of the open profile's sessions on its server, then forgets its token. It stays on the
    /// profile picker, signed out.
    ///
    /// Telling the server is best effort: signing out works offline too, and the server-side session
    /// can then be revoked from its dashboard.
    public func signOut() async {
        for session in state.profile?.sessions ?? [] {
            await signOut(session.user.id, on: session.server.id)
        }
        state = .choosingProfile
    }

    /// Ends a signed-in account's session on its server, then forgets its token, as `signOut()` does
    /// for the open profile. It stays on the profile picker, and on its profile, signed out. The open
    /// profile goes on without it, and closes if it was its last account signed in.
    public func signOut(_ userID: User.ID, on serverID: MediaServer.ID) async {
        guard let session = servers.first(where: { $0.id == serverID })?.session(for: userID) else { return }
        update(serverID) { $0.accessTokens[userID] = nil }
        changeOpenProfile { $0.filter { $0.server.id != serverID || $0.user.id != userID } }
        try? await authority.endSession(session)
    }

    /// Deletes a profile on this device: each of its accounts is signed out on its server, best effort,
    /// as when signing out, and forgotten here, off the profile picker even where its server lists it,
    /// until it signs in here again (through "Someone Else"). The profile closes if it's open. Its
    /// servers stay.
    ///
    /// - Parameter profileID: the profile, or one of its accounts.
    /// - Throws: the storage error if it couldn't be forgotten. Nothing changes then.
    public func deleteProfile(_ profileID: ProfileID) async throws {
        let profile = self.profile(withID: profileID)
        let sessions = profile.accounts.compactMap(session(of:))
        var servers = servers
        for account in profile.accounts {
            if let index = servers.firstIndex(where: { $0.id == account.serverID }) {
                servers[index].forget(account.userID)
            }
        }
        try store.save(servers)
        self.servers = servers
        let profiles = Self.kept(combinedProfiles.filter { $0.id != profile.id }, on: servers)
        if profiles != combinedProfiles {
            try? store.saveProfiles(profiles)
            combinedProfiles = profiles
        }
        if let last = lastOpenedProfile, last == profile.id || profile.accounts.contains(last) {
            lastOpenedProfile = nil
            try? store.removeLastOpenedProfile()
        }
        if state.profile?.id == profile.id {
            state = .choosingProfile
        }
        for session in sessions {
            try? await authority.endSession(session)
        }
    }

    /// Forgets a server added on this device, with its accounts, as `removeAllServers()` does for every
    /// one: profiles with accounts on other servers go on without it, the open profile closing only if
    /// it has none, and with no servers left the app starts over as if freshly installed. Each of its
    /// signed-in sessions is then ended, best effort.
    ///
    /// - Throws: the storage error if it couldn't be removed. Nothing changes then.
    public func removeServer(_ serverID: MediaServer.ID) async throws {
        guard let removed = servers.first(where: { $0.id == serverID }) else { return }
        let remaining = servers.filter { $0.id != serverID }
        if remaining.isEmpty {
            try store.removeAll()
        } else {
            try store.save(remaining)
        }
        servers = remaining
        let profiles = Self.kept(combinedProfiles, on: remaining)
        if profiles != combinedProfiles {
            if !remaining.isEmpty { try? store.saveProfiles(profiles) }
            combinedProfiles = profiles
        }
        if let last = lastOpenedProfile, profile(withID: last).accounts.allSatisfy({ user($0) == nil }) {
            lastOpenedProfile = nil
            try? store.removeLastOpenedProfile()
        }
        changeOpenProfile { $0.filter { $0.server.id != serverID } }
        for session in removed.users.compactMap({ removed.session(for: $0.id) }) {
            try? await authority.endSession(session)
        }
    }

    /// Takes the address a saved server is reached at now. Its accounts stay signed in, the open
    /// profile's included, which reaches it there from now on.
    ///
    /// - Parameter server: the server as found at its new address. It must be the same server.
    /// - Throws: the storage error if it couldn't be saved. Nothing changes then.
    public func updateAddress(of server: ServerInfo) throws {
        guard let index = servers.firstIndex(where: { $0.id == server.id }) else { return }
        var servers = servers
        servers[index].server = server
        try store.save(servers)
        self.servers = servers
        changeOpenProfile { sessions in
            sessions.map { $0.server.id == server.id ? UserSession(server: server, user: $0.user, accessToken: $0.accessToken) : $0 }
        }
    }

    /// Forgets every server added on this device, with their profiles and the profile opened last, so
    /// the app starts over as if freshly installed. Deleting the app doesn't do this: the Keychain
    /// keeps what's saved there. Each signed-in session is then ended on its server, best effort, as
    /// when signing out.
    ///
    /// - Throws: the storage error if they couldn't be removed. Nothing changes then, since they'd
    ///   come back at the next launch.
    public func removeAllServers() async throws {
        let sessions = servers.flatMap { saved in saved.users.compactMap { saved.session(for: $0.id) } }
        try store.removeAll()
        servers = []
        combinedProfiles = []
        lastOpenedProfile = nil
        state = .choosingProfile
        for session in sessions {
            try? await authority.endSession(session)
        }
    }

    // MARK: Helpers

    /// Changes the open profile's sessions, keeping its lead first; closes it if that leaves none.
    private func changeOpenProfile(_ change: ([UserSession]) -> [UserSession]) {
        guard let open = state.profile else { return }
        guard let changed = open.with(change(open.sessions)) else {
            state = .choosingProfile
            return
        }
        if changed != open { state = .signedIn(changed) }
    }

    /// Saves the combined profiles and takes them.
    private func save(_ profiles: [CombinedProfile]) throws {
        try store.saveProfiles(profiles)
        combinedProfiles = profiles
    }

    /// The combined profiles as they can be kept: each account one this device knows, on one profile
    /// at most, the first it's on, and each profile combined, with an account.
    private static func kept(_ profiles: [CombinedProfile], on servers: [MediaServer]) -> [CombinedProfile] {
        let known = Set(servers.flatMap { saved in saved.users.map { ProfileID(serverID: saved.id, userID: $0.id) } })
        var placed = Set<ProfileID>()
        return profiles.compactMap { profile in
            var profile = profile
            profile.remove { !known.contains($0) || !placed.insert($0).inserted }
            return profile.accounts.isEmpty || !profile.isCombined ? nil : profile
        }
    }

    /// Changes a saved server and saves the result. Saving is best effort here: what's lost if it
    /// fails is refreshed or redone later.
    private func update(_ serverID: MediaServer.ID, _ change: (inout MediaServer) -> Void) {
        guard let index = servers.firstIndex(where: { $0.id == serverID }) else { return }
        change(&servers[index])
        try? store.save(servers)
    }
}
