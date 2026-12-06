import Foundation
import PortfolioShared

/// What a movie beyond the server's Request says and draws, and whether it can be selected, for where
/// asking for it has got to: on its full-screen card and at the top of its page
/// (`MovieRequestViewModel.actions`), and under its platter in a row
/// (`MediaCardViewModel.requestActions(serverName:)`), which shows them without taking focus. Its title
/// and indicator say it all, with no words beside them (the owner's call): a failed request is told in
/// an alert (`MovieRequestViewModel.failure`).
public struct MovieRequestActions: Hashable, Sendable {
    /// What Request says: "Request for" the server while it can be asked for, then "Requested" from the
    /// moment it's asked for until it's there (waiting for approval, approved, downloading), and
    /// "Available" once it is.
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
    public init(status: MediaRequest.Status?, kind: MediaItem.Kind, serverName: String, isRequesting: Bool = false) {
        if isRequesting {
            title = String(localized: "Requesting…")
        } else {
            title = switch status {
            case nil: String(localized: "Request")
            case .notRequested, .declined: String(localized: "Request for \(serverName)")
            case .requested, .approved, .downloading: String(localized: "Requested")
            case .partiallyAvailable, .available: String(localized: "Available")
            }
        }
        if !isRequesting, let status {
            indicator = MediaRequestIndicator(status, kind: kind)
        } else {
            indicator = .requestable
        }
        isEnabled = status?.isUnderway != true
    }
}
