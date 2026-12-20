import PortfolioShared

/// Where asking for something beyond the server has got to, as the top trailing corner of its poster and
/// its Request button draw it (`MediaRequestIndicatorView`): a plus in a ring while it can be asked
/// for, binoculars in a ring while it waits for approval, and once it's approved, a ring that fills as it
/// downloads.
public enum MediaRequestIndicator: Hashable, Sendable {
    /// It can be asked for: `plus.circle`.
    case requestable
    /// Asked for, and waiting for approval: `binoculars.circle`.
    case requested
    /// Approved: a ring over a faint track, filling clockwise from the top as `progress`
    /// of its download arrives, from 0 to 1. It sits empty until Seerr reports a download.
    case approved(progress: Double)

    /// How `status` is drawn for something of `kind`. Nil once it's on the server: a movie, a show all of
    /// whose seasons are there, or a collection all of whose movies are. Some of a show, or of a
    /// collection, can be on the server with the rest still to ask for.
    init?(_ status: MediaRequest.Status, kind: MediaItem.Kind) {
        switch status {
        case .notRequested, .declined:
            self = .requestable
        case .partiallyAvailable where kind == .series || kind == .boxSet:
            self = .requestable
        case .requested:
            self = .requested
        case .approved:
            self = .approved(progress: 0)
        case .downloading(let progress):
            self = .approved(progress: progress)
        case .partiallyAvailable, .available:
            return nil
        }
    }

    /// The SF Symbol it's drawn as, or nil for the ring, which is drawn in lines
    /// (`MediaRequestIndicatorView`). Both symbols are on tvOS from 17.
    public var symbolName: String? {
        switch self {
        case .requestable: "plus.circle"
        case .requested: "binoculars.circle"
        case .approved: nil
        }
    }

    /// The SF Symbol a poster draws it as on its glass, a plain one, with no ring around it (the owner's
    /// asks: "plus without circle and have a glass background", then "give the binoculars and the ring
    /// glass too"), or nil for the ring, which is drawn in lines. Both symbols are on tvOS from 17.
    public var posterSymbolName: String? {
        switch self {
        case .requestable: "plus"
        case .requested: "binoculars"
        case .approved: nil
        }
    }
}
