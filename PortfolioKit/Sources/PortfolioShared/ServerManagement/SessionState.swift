/// Where the app is with signing in, for `RootView` to switch on.
public enum SessionState: Hashable, Sendable {
    /// Loading the saved servers at launch.
    case restoring
    /// No profile is open: someone picks one, or adds a server if there are none yet. Profiles signed
    /// in on this device stay signed in, ready to open.
    case choosingProfile
    case signedIn(OpenProfile)

    /// The open profile, if one is.
    public var profile: OpenProfile? {
        if case .signedIn(let profile) = self { profile } else { nil }
    }

    /// The open profile's lead session (`OpenProfile.session`), if one is open.
    public var session: UserSession? { profile?.session }
}
