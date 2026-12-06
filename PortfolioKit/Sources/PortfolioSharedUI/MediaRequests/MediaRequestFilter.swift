import PortfolioShared

/// Which requests the Requests section lists: those waiting to be approved, to start, as Seerr's own
/// Requests page starts on, then those approved, those declined, and all of them.
public enum MediaRequestFilter: Hashable, Sendable, CaseIterable {
    case pending
    case approved
    case declined
    case all

    public var title: String {
        switch self {
        case .pending: String(localized: "Pending")
        case .approved: String(localized: "Approved")
        case .declined: String(localized: "Declined")
        case .all: String(localized: "All")
        }
    }

    /// The status of the requests it lists, nil for all of them.
    var status: MediaRequest.Status? {
        switch self {
        case .pending: .requested
        case .approved: .approved
        case .declined: .declined
        case .all: nil
        }
    }

    /// Whether a request at `status` belongs in it, such as one approved meanwhile, which leaves Pending.
    /// One downloading is approved, as Seerr lists it.
    func includes(_ status: MediaRequest.Status) -> Bool {
        guard let listed = self.status else { return true }
        if case .downloading = status { return listed == .approved }
        return listed == status
    }
}
