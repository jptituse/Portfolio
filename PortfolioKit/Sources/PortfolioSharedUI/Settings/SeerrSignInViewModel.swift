import Foundation
import Observation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// Signing the open profile in to Seerr with a password, beside Seerr's own icon: as an account picked
/// on the server (`SeerrAccountPickerViewModel`) that isn't signed in on this device, or that Quick
/// Connect couldn't sign in, or as another account, typed. The password goes to Seerr once, and isn't
/// kept.
///
/// Another account is a Jellyfin username, signing in with Jellyfin (`POST /auth/jellyfin`), or the
/// email address of one of Seerr's own accounts (`POST /auth/local`). What looks like an email address
/// tries Seerr's own accounts first, then Jellyfin's, since a Jellyfin username can be one too.
@MainActor
@Observable
public final class SeerrSignInViewModel {
    /// Another account's username or email address, as typed.
    public var username = ""
    public var password = ""
    public private(set) var isSigningIn = false
    /// Why the last attempt didn't work, ready to show.
    public private(set) var errorMessage: String?

    /// Called once the profile is signed in to Seerr.
    @ObservationIgnored var onSignedIn: () -> Void = {}
    /// The account picked, or nil for another account, typed.
    @ObservationIgnored private let user: User?
    @ObservationIgnored private let quickConnectFailed: Bool
    @ObservationIgnored private let profile: ProfileID
    @ObservationIgnored private let mediaServer: ServerInfo
    @ObservationIgnored private let seerrServer: SeerrServer
    @ObservationIgnored private let accounts: SeerrAccounts
    @ObservationIgnored private let client: JellyfinServerClient
    #if DEBUG
    /// Whether it signs in to a Seerr made believe, for UI tests.
    @ObservationIgnored var signsInToSample = false
    #endif

    /// - Parameters:
    ///   - user: the account picked, or nil for another account, typed.
    ///   - quickConnectFailed: whether it's asked for because Quick Connect couldn't sign `user` in.
    init(
        user: User?,
        quickConnectFailed: Bool,
        profile: ProfileID,
        mediaServer: ServerInfo,
        seerrServer: SeerrServer,
        accounts: SeerrAccounts,
        client: JellyfinServerClient
    ) {
        self.user = user
        self.quickConnectFailed = quickConnectFailed
        self.profile = profile
        self.mediaServer = mediaServer
        self.seerrServer = seerrServer
        self.accounts = accounts
        self.client = client
    }

    /// The account picked, if one was.
    public var tile: ProfileTile? {
        user.map { ProfileTile(id: $0.id, name: $0.name, pictureURL: client.pictureURL(for: $0, on: mediaServer)) }
    }

    public var title: String { user?.name ?? "Other Account" }

    public var prompt: String {
        switch user {
        case nil:
            "Enter a username on \(mediaServer.name), or the email address of an account on Seerr, and its password. They go to Seerr once, and aren’t kept."
        case let user? where !user.hasPassword:
            "\(user.name)’s account on \(mediaServer.name) doesn’t need a password."
        case let user? where quickConnectFailed:
            "Seerr couldn’t sign \(user.name) in with Quick Connect. Enter \(user.name)’s password on \(mediaServer.name) to sign in to Seerr as them. It goes to Seerr once, and isn’t kept."
        case let user?:
            "Enter \(user.name)’s password on \(mediaServer.name) to sign in to Seerr as them. It goes to Seerr once, and isn’t kept."
        }
    }

    public var asksForUsername: Bool { user == nil }
    public var asksForPassword: Bool { user?.hasPassword ?? true }
    public var usernamePrompt: String { "Username or Email Address" }

    public var seerrName: String { "Seerr" }
    public var seerrDetails: String { "Seerr \(seerrServer.version) at \(seerrServer.url.absoluteString)" }
    public var seerrIconURL: URL { seerrServer.iconURL }

    /// Whether there's someone to sign in as. A Jellyfin password can be empty, as Jellyfin allows
    /// accounts without one; Seerr's own accounts always have one.
    public var canSignIn: Bool {
        guard user == nil else { return true }
        return !typedName.isEmpty && (!Self.isEmailAddress(typedName) || !password.isEmpty)
    }

    public func signIn() async {
        guard canSignIn, !isSigningIn else { return }
        isSigningIn = true
        errorMessage = nil
        defer { isSigningIn = false }
        do {
            try await signInAsAccount()
            password = ""
            onSignedIn()
        } catch is CancellationError {
            return
        } catch SeerrError.wrongPassword {
            password = ""
            errorMessage = user == nil ? "The username, email address or password is incorrect." : "That password is incorrect."
        } catch {
            errorMessage = SeerrFailure.message(for: error, user: user?.name ?? typedName, activity: "signing in")
        }
    }

    /// Whether `text` is an email address, as Seerr's own accounts sign in with: something, then one "@",
    /// then a domain, with no spaces.
    nonisolated static func isEmailAddress(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && parts.allSatisfy { !$0.isEmpty } && !text.contains(where: \.isWhitespace)
    }

    private var typedName: String {
        username.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Signs in as the account picked, with its Jellyfin password, or as the one typed.
    private func signInAsAccount() async throws {
        #if DEBUG
        if signsInToSample {
            let account = user.map { SeerrSession.Account.jellyfin(userID: $0.id) } ?? .local
            try accounts.signInToSample(profile, as: user?.name ?? typedName, account: account)
            return
        }
        #endif
        if let user {
            try await accounts.signIn(profile, username: user.name, password: password)
            return
        }
        let name = typedName
        guard Self.isEmailAddress(name) else {
            try await accounts.signIn(profile, username: name, password: password)
            return
        }
        do {
            try await accounts.signIn(profile, email: name, password: password)
        } catch let local as SeerrError where local == .wrongPassword || local == .localSignInOff {
            // A Jellyfin username can look like an email address. If it isn't one either, what Seerr's
            // own accounts said stands.
            do {
                try await accounts.signIn(profile, username: name, password: password)
            } catch let jellyfin as SeerrError where jellyfin == .wrongPassword || jellyfin == .jellyfinSignInOff {
                throw local
            }
        }
    }
}

extension SeerrSignInViewModel: Hashable {
    /// Navigation values have to be Hashable. A step is equal only to itself, so two steps signing in as
    /// the same account stay two entries on the path.
    nonisolated public static func == (lhs: SeerrSignInViewModel, rhs: SeerrSignInViewModel) -> Bool {
        lhs === rhs
    }

    nonisolated public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}
