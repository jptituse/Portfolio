/// A profile: someone's accounts on one or more of the servers added to this device, opened together
/// (#29; the owner's ask: "Every profile should be able to have many servers and many Seerr instances
/// associated with it. Each could have different user names or different passwords"). An account on no
/// combined profile is a profile of its own.
public struct CombinedProfile: Hashable, Sendable, Codable, Identifiable {
    /// The account it started from, which keeps the profile's preferences, whatever becomes of it, so
    /// adding or taking away an account changes none of them.
    public let id: ProfileID
    /// Its accounts, at most one on each server, its primary first: the one whose name and picture it
    /// shows (mine: the account it started from, until that's taken away).
    public private(set) var accounts: [ProfileID]

    /// A profile of one account.
    public init(_ account: ProfileID) {
        id = account
        accounts = [account]
    }

    public init(id: ProfileID, accounts: [ProfileID]) {
        self.id = id
        self.accounts = accounts
    }

    /// Its primary account, whose name and picture it shows.
    public var primary: ProfileID? { accounts.first }

    /// Whether it has an account on a server.
    public func hasAccount(on serverID: MediaServer.ID) -> Bool {
        accounts.contains { $0.serverID == serverID }
    }

    /// Whether it's more than an account of its own, which only it can say: one of a single account
    /// that isn't the one it started from still keeps its preferences.
    var isCombined: Bool { accounts != [id] }

    /// Adds an account, last. One on a server it has an account on already isn't added.
    ///
    /// - Returns: whether it was added.
    @discardableResult
    mutating func add(_ account: ProfileID) -> Bool {
        guard !accounts.contains(account), !hasAccount(on: account.serverID) else { return false }
        accounts.append(account)
        return true
    }

    /// Takes accounts away, keeping its own ID.
    mutating func remove(where shouldRemove: (ProfileID) -> Bool) {
        accounts.removeAll(where: shouldRemove)
    }
}
