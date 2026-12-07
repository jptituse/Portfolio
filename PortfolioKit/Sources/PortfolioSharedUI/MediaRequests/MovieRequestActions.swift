import Foundation
import PortfolioShared

/// What a movie, a show or a collection of movies beyond the server's Request says and draws, and whether
/// it can be selected, for
/// where asking for it has got to: on its full-screen card and at the top of its page
/// (`MovieRequestViewModel.actions`), and under its platter in a row
/// (`MediaCardViewModel.requestActions(serverName:)`), which shows them without taking focus. Its title
/// and indicator say it all, with no words beside them (the owner's call): a failed request is told in
/// an alert (`MovieRequestViewModel.failure`).
public struct MovieRequestActions: Hashable, Sendable {
    /// What Request says: "Request for" the server while it can be asked for, then "Requested" from the
    /// moment it's asked for until it's there (waiting for approval, approved, downloading), and
    /// "Available" once it is. A show with seasons still to ask for, once some are asked for or there,
    /// says "Request More", as Seerr's own button does, and so does a collection with movies still to ask
    /// for, once some are asked for or there.
    public let title: String
    /// What Request draws beside its title, as the top trailing corner of the movie's posters does
    /// (`MediaRequestIndicator`): a plus while it can be asked for, or is being, binoculars while it
    /// waits for approval, and once it's approved, the ring, empty until its download starts and filling
    /// as it downloads. Nil once it's on the server, when Request shows `symbol`.
    public let indicator: MediaRequestIndicator?
    /// Whether Request can be selected and take focus: not once it's asked for, until it's there (the
    /// owner's call: "Requested", its indicator showing how far it has got, and nothing to press). While
    /// it's being asked for it keeps focus, saying "Requesting…", and asks nothing more.
    public let isEnabled: Bool

    /// Request's symbol once there's no `indicator`: it's on the server.
    public var symbol: String {
        "checkmark.circle"
    }

    /// - Parameters:
    ///   - status: where asking for it has got to, as Seerr last said; nil until it has.
    ///   - kind: what it is, which its indicator follows.
    ///   - serverName: the server it would be added to, for what it says.
    ///   - isRequesting: whether Request is on its way to Seerr.
    ///   - canRequestMore: for a show, whether any of its seasons can still be asked for, and for a
    ///     collection, any of its movies, once that's known: nil until it is, when one some of which is
    ///     there can.
    public init(status: MediaRequest.Status?, kind: MediaItem.Kind, serverName: String, isRequesting: Bool = false, canRequestMore: Bool? = nil) {
        let isInParts = kind == .series || kind == .boxSet
        let asksMore = isInParts && (canRequestMore ?? (status == .partiallyAvailable))
        if isRequesting {
            title = String(localized: "Requesting…")
        } else {
            title = switch status {
            case nil: String(localized: "Request")
            case .notRequested, .declined: String(localized: "Request for \(serverName)")
            case _ where asksMore: String(localized: "Request More")
            case .requested, .approved, .downloading: String(localized: "Requested")
            case .partiallyAvailable, .available: String(localized: "Available")
            }
        }
        if !isRequesting, let status {
            // A show or a collection with nothing left to ask for, some of it there, draws no plus.
            indicator = asksMore ? .requestable : status == .partiallyAvailable ? nil : MediaRequestIndicator(status, kind: kind)
        } else {
            indicator = .requestable
        }
        isEnabled = asksMore || status?.isUnderway != true
    }
}
