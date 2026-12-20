import Foundation
import PortfolioShared

// Seerr suggests only movies out to watch at home (the owner's call): on digital or disc, not only in
// theaters, which is when Radarr can usually find one to download. Search doesn't ask this, since
// someone looking for a film by name may want to ask for it ahead. Whether TMDb's keywords mark one adult
// content is asked along with it (`MovieRequests+AdultContent.swift`).

extension MovieRequests {
    /// What a movie's first release date says of whether it's out at home.
    enum ReleaseCheck: Equatable {
        /// None, or one still to come: not out anywhere, so not at home either.
        case notOut
        /// Out more than `homeReleaseWait` ago: out at home, as good as certainly. TMDb often lacks
        /// digital release dates for older films, so its details would be no surer.
        case out
        /// Out lately: maybe only in theaters, which only its details' digital and disc releases tell.
        case recent
    }

    /// How long after a movie first comes out it counts as out at home without asking: films usually come
    /// out on digital within a few months of reaching theaters.
    nonisolated static let homeReleaseWait = DateComponents(month: 6)

    /// What `premiere`, a movie's first release date, says of whether it's out at home `now`. Search asks
    /// it too, off the main actor, to show what isn't out long however it's rated, by enough people (`SearchRanking`).
    nonisolated static func releaseCheck(premiering premiere: Date?, now: Date) -> ReleaseCheck {
        guard let premiere, premiere <= now else { return .notOut }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let waited = calendar.date(byAdding: homeReleaseWait, to: premiere) else { return .recent }
        return waited < now ? .out : .recent
    }

    /// Whether a movie's details say it's out at home `now`: a digital or disc release in any country on
    /// or before then.
    static func isOutAtHome(_ details: MediaItemDetails, now: Date) -> Bool {
        details.homeReleaseDate.map { $0 <= now } ?? false
    }

    /// Of `movies`, in their order, up to `limit` that are out to watch at home `now`. A movie with no
    /// first release date, or one still to come, is left out without asking anything, and one out more
    /// than `homeReleaseWait` ago is kept without asking anything; one out since is kept only if its
    /// details list a digital or disc release by now (`homeReleaseDate(of:)`, kept for each movie). Those
    /// are asked together, only for as many as could still make up `limit`, then for the next if some
    /// aren't out. One whose details can't be found out is left out this time, and asked again next time.
    /// While the profile hides adult content, TMDb's keywords for each are asked along with them
    /// (`checkKeywords(of:)`), and one they mark adult content is left out too, as is one whose words are.
    ///
    /// Where the profile's server checks titles (`checksTitlesOnServer()`), it's asked instead, about each
    /// batch's keywords and releases in one ask (`checkOnServer(_:)`).
    func released(_ movies: [MediaItem], limit: Int = .max, now: Date = .now) async -> [MediaItem] {
        var candidates = movies.filter { !hidesWithoutAsking($0) && Self.releaseCheck(premiering: $0.premiereDate, now: now) != .notOut }[...]
        var kept: [MediaItem] = []
        let checksOnServer = await checksTitlesOnServer()
        while kept.count < limit, !candidates.isEmpty, !Task.isCancelled {
            let batch = candidates.prefix(limit - kept.count)
            candidates = candidates.dropFirst(batch.count)
            let recent = batch.filter { Self.releaseCheck(premiering: $0.premiereDate, now: now) == .recent }
            let outAtHome: Set<MediaItem.ID>
            if checksOnServer {
                let recentIDs = Set(recent.map(\.id))
                await checkOnServer(batch.filter { (hidesAdultContent && !WeightedRating.isTrusted($0)) || recentIDs.contains($0.id) })
                outAtHome = Set(recent.filter { movie in
                    guard case let released?? = serverHomeReleases[movie.id] else { return false }
                    return released <= now
                }.map(\.id))
            } else {
                async let keywordsChecked: Void = checkKeywords(of: Array(batch))
                outAtHome = await withTaskGroup(of: (MediaItem.ID, Bool).self) { group in
                    for movie in recent {
                        group.addTask { await (movie.id, self.isOutAtHome(movie, now: now)) }
                    }
                    var out = Set<MediaItem.ID>()
                    for await (id, isOut) in group where isOut {
                        out.insert(id)
                    }
                    return out
                }
                await keywordsChecked
            }
            kept += batch.filter { movie in
                !hides(movie) && (Self.releaseCheck(premiering: movie.premiereDate, now: now) == .out || outAtHome.contains(movie.id))
            }
        }
        return kept
    }

    /// Whether `movie`'s details list a digital or disc release by `now`: false if they can't be found out.
    private func isOutAtHome(_ movie: MediaItem, now: Date) async -> Bool {
        guard let released = try? await homeReleaseDate(of: movie) else { return false }
        return released <= now
    }
}
