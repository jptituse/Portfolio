import Foundation
import PortfolioShared
import PortfolioSharedUI

extension MediaCardViewModel {
    /// A short line of details under a card expanded from its poster: an episode's number and name, then
    /// its year, how long it is or how much is left of it, its rating and its first two genres.
    var expandedDetails: String {
        let info = detailInfo
        let parts: [String?] = [
            info.episodeLead,
            info.info(timeLeft: canResume ? timeLeftLabel : nil),
            info.contentRating,
            item.genres.prefix(Self.expandedGenreCount).joined(separator: ", "),
        ]
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// What marking it watched or not says, as the TV's card's action: "Mark as Watched", or once it's
    /// watched, "Mark as Unwatched".
    var watchedActionTitle: String {
        isWatched ? String(localized: "Mark as Unwatched") : String(localized: "Mark as Watched")
    }

    /// Its symbol in a menu, filled once it's watched, as on the TV. A round button draws a plain
    /// checkmark (`WatchedButton`).
    var watchedActionSymbol: String {
        isWatched ? "checkmark.circle.fill" : "checkmark.circle"
    }

    /// What opening its page says in a menu, as Apple's apps say it: "Go to Movie", "Go to Show".
    var pageActionTitle: String {
        switch item.kind {
        case .movie: String(localized: "Go to Movie")
        case .series: String(localized: "Go to Show")
        case .season: String(localized: "Go to Season")
        case .episode: String(localized: "Go to Episode")
        case .musicVideo: String(localized: "Go to Music Video")
        case .boxSet: String(localized: "Go to Collection")
        case .folder, .other: String(localized: "Show Details")
        }
    }

    /// Whether it can be played from here: an item on the server.
    var canPlay: Bool {
        item.isOnServer
    }

    private static let expandedGenreCount = 2
}
