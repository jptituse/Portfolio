import Foundation
import OSLog
import PortfolioShared

/// How Search ranked a title beyond the server and why it made the cut (`SearchRanking`), for Settings'
/// Developer › Search Ranking, which shows it over each such poster, and what became of each title Seerr
/// found, logged at the debug level under the category "SearchRanking": Console shows it with debug
/// messages on, filtered to Portfolio's subsystem.
enum SearchRankingDetails {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Portfolio", category: "SearchRanking")

    /// Three lines: how well it matches `term` and its weighted rating, which rank it; its own rating and
    /// how many gave it; why it makes the cut, and whether the adult content filter trusts it.
    static func label(for title: MediaItem, term: String) -> String {
        let match = SearchRanking.match(of: title, to: term)
        let weighted = WeightedRating.of(title)
        let rating = title.communityRating.map { String(format: "%.1f", $0) } ?? "–"
        let votes = title.communityRatingCount ?? 0
        let trusted = WeightedRating.isTrusted(title) ? "trusted" : "not trusted"
        return """
        \(match) · W \(String(format: "%.2f", weighted))
        \(rating) × \(votes) votes
        cut: \(cutReason(title, match: match, weighted: weighted)) · \(trusted)
        """
    }

    private static func cutReason(_ title: MediaItem, match: SearchRanking.Match, weighted: Double) -> String {
        if title.kind == .boxSet { return "collection" }
        if (title.communityRatingCount ?? 0) < SearchRanking.minimumVotes { return "BELOW votes" }
        if match == .exact { return "exact" }
        if title.premiereDate != nil, MovieRequests.releaseCheck(premiering: title.premiereDate, now: .now) != .out { return "new" }
        return weighted >= SearchRanking.minimumRating ? "rating" : "BELOW"
    }

    /// Logs, for what's typed, a title Seerr found and what became of it.
    static func log(_ title: MediaItem, isOffered: Bool, onServer: Bool, term: String) {
        let votes = title.communityRatingCount ?? 0
        let rating = title.communityRating.map { String(format: "%.1f", $0) } ?? "–"
        let poster = title.images[.primary] == nil ? "no poster" : "poster"
        let what = "\(title.name) [\(title.kind) tmdb \(title.tmdbID.map(String.init) ?? "none")] \(rating) × \(votes) votes, Seerr: \(title.requestStatus.map { "\($0)" } ?? "nothing"), \(poster)"
        let fate: String
        if title.tmdbID == nil {
            fate = "DROPPED: no TMDb ID"
        } else if title.kind == .boxSet {
            fate = isOffered ? "kept: collection" : "DROPPED: collection not offered (adult or no poster)"
        } else if onServer {
            fate = "on the server: joins the server's grid"
        } else if !isOffered {
            fate = "DROPPED: not offered (Seerr has it all on its server, or blocklisted, or no poster)"
        } else if !SearchRanking.makesTheCut(title, for: term, now: .now) {
            fate = "DROPPED: below the cut (\(cutReason(title, match: SearchRanking.match(of: title, to: term), weighted: WeightedRating.of(title))))"
        } else {
            fate = "kept: \(cutReason(title, match: SearchRanking.match(of: title, to: term), weighted: WeightedRating.of(title)))"
        }
        logger.debug("\"\(term, privacy: .private)\": \(what, privacy: .public) → \(fate, privacy: .public)")
    }

    /// Logs the pages of Seerr's search asked for, how many titles they had and how many pages there are.
    static func logPages(_ pages: ClosedRange<Int>, titles: Int, pageCount: Int, term: String) {
        logger.debug("\"\(term, privacy: .private)\": pages \(pages.lowerBound, privacy: .public)–\(pages.upperBound, privacy: .public) gave \(titles, privacy: .public) titles; Seerr has \(pageCount, privacy: .public) pages")
    }
}
