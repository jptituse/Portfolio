import Foundation
import PortfolioShared
import PortfolioSharedSeerrClient

extension MovieRequests {
    /// Whether the profile uses a Seerr they signed in to on this device, rather than one their server
    /// reaches for them (`findSeerrThroughServer(waitingAtMost:)`): their own sign-in wins, and it may be
    /// another Seerr than the server's, so Home's rows are Home's own, which hold its titles, rather than
    /// the server's. Known at once, without asking anything.
    var usesSeerrOfTheirOwn: Bool {
        guard let profile, preferences?.usesSeerr ?? true else { return false }
        return accounts.session(for: profile) != nil
    }

    /// The titles beyond the server in Home's rows from the server's plugin, each as Seerr's lists describe
    /// it (`SeerrClient.listedTitle(fromJSON:isShow:)`), with where asking for it has got to, which
    /// `updates` takes on, as it does from Seerr's lists asked here: each in the place of its description,
    /// nil for one it can't read.
    func listedTitles(_ titles: [(json: Data, isShow: Bool)]) -> [MediaItem?] {
        let items = titles.map { SeerrClient.listedTitle(fromJSON: $0.json, isShow: $0.isShow) }
        updates.record(items.compactMap(\.self))
        return items
    }
}
