import Foundation

/// The genres a profile watches shows in most, from the episodes they've played most recently: Home has
/// a row of the best-rated shows in each.
///
/// - Each show counts half as much for each `Taste.halfLife` its last episode played was played before
///   the most recent play, as a watched movie does in `Taste`, and once more for each doubling of how
///   many of its episodes are among those played: a show they're working through counts more than one
///   they tried.
/// - A genre counts as much as the shows in it, added up. They're the shows' own genres, with the
///   server's identifiers for them: a server can name shows' genres apart from movies' ("Sci-Fi &
///   Fantasy" for "Science Fiction"), so the shows' are what find more shows.
public struct ShowTaste: Sendable {
    /// How much each genre counts.
    private let affinities: [Genre: Double]

    /// - Parameters:
    ///   - episodes: the episodes they've played, each with its show (`EpisodeInfo.seriesID`) and when it
    ///     was played. One without a show is left out.
    ///   - genres: each show's genres, by the show's identifier.
    public init(episodes: [MediaItem], genres: [MediaItem.ID: [Genre]]) {
        let dates = episodes.compactMap(\.userData.lastPlayed)
        let newest = dates.max()
        let oldest = dates.min()
        var shows: [MediaItem.ID: (lastPlayed: Date?, episodes: Int)] = [:]
        for episode in episodes {
            guard let show = episode.episode?.seriesID else { continue }
            let known = shows[show]
            let played = [known?.lastPlayed, episode.userData.lastPlayed].compactMap(\.self).max()
            shows[show] = (played, (known?.episodes ?? 0) + 1)
        }
        var affinities: [Genre: Double] = [:]
        for (show, watched) in shows {
            var recency = 1.0
            if let newest, let played = watched.lastPlayed ?? oldest {
                recency = pow(0.5, max(0, newest.timeIntervalSince(played)) / Taste.halfLife)
            }
            let weight = recency * (1 + log2(Double(watched.episodes)))
            for genre in Set(genres[show] ?? []) {
                affinities[genre, default: 0] += weight
            }
        }
        self.affinities = affinities
    }

    /// Whether it knows nothing of the profile: they haven't watched an episode of a show with a genre.
    public var isEmpty: Bool {
        affinities.isEmpty
    }

    /// The genres that count most with the profile, most first, then in order of name: up to `count`.
    public func leadingGenres(_ count: Int) -> [Genre] {
        affinities
            .sorted { first, second in
                if first.value != second.value { return first.value > second.value }
                return first.key.name != second.key.name ? first.key.name < second.key.name : first.key.id < second.key.id
            }
            .prefix(count)
            .map(\.key)
    }
}
