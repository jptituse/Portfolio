import Foundation
import PortfolioShared

// Seerr suggests only movies out to watch at home (the owner's call): on digital or disc, not only in
// theaters, which is when Radarr can usually find one to download. Search doesn't ask this, since
// someone looking for a film by name may want to ask for it ahead.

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
    static let homeReleaseWait = DateComponents(month: 6)

    /// What `premiere`, a movie's first release date, says of whether it's out at home `now`.
    static func releaseCheck(premiering premiere: Date?, now: Date) -> ReleaseCheck {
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
    func released(_ movies: [MediaItem], limit: Int = .max, now: Date = .now) async -> [MediaItem] {
        var candidates = movies.filter { Self.releaseCheck(premiering: $0.premiereDate, now: now) != .notOut }[...]
        var kept: [MediaItem] = []
        while kept.count < limit, !candidates.isEmpty, !Task.isCancelled {
            let batch = candidates.prefix(limit - kept.count)
            candidates = candidates.dropFirst(batch.count)
            let recent = batch.filter { Self.releaseCheck(premiering: $0.premiereDate, now: now) == .recent }
            let outAtHome = await withTaskGroup(of: (MediaItem.ID, Bool).self) { group in
                for movie in recent {
                    group.addTask { await (movie.id, self.isOutAtHome(movie, now: now)) }
                }
                var out = Set<MediaItem.ID>()
                for await (id, isOut) in group where isOut {
                    out.insert(id)
                }
                return out
            }
            kept += batch.filter { Self.releaseCheck(premiering: $0.premiereDate, now: now) == .out || outAtHome.contains($0.id) }
        }
        return kept
    }

    /// Whether `movie`'s details list a digital or disc release by `now`: false if they can't be found out.
    private func isOutAtHome(_ movie: MediaItem, now: Date) async -> Bool {
        guard let released = try? await homeReleaseDate(of: movie) else { return false }
        return released <= now
    }
}
