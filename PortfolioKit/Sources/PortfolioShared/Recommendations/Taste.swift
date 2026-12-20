import Foundation

/// What a profile tends to watch, from the movies they've watched: how much each genre, director, actor,
/// studio and audio language counts with them, recent and rewatched movies counting more. Tailored for
/// You scores the movies they haven't watched by how much they share with it (`best(of:limit:)`).
///
/// - Each watched movie counts half as much for each `halfLife` it was played before the most recent
///   play, and once more for each doubling of how many times it's been played: twice as much played
///   twice, three times as much played four times. A movie with no date it was played counts as if played
///   when the oldest that has one was.
/// - A trait's affinity is how much the watched movies with it count, as a share of the trait of its kind
///   that counts most, which is 1. Shares within a kind, rather than of every movie, keep people, who are
///   each in few movies, from counting for little beside genres, which many movies share.
/// - A movie's score adds up, for each kind, its strongest affinities, as many as that kind counts
///   (`Kind.counted`), times how much that kind weighs (`Kind.weight`).
public struct Taste: Sendable {
    /// The kinds of trait a movie has, how many of each count toward its score, and how much.
    enum Kind: CaseIterable, Sendable {
        case genre
        case director
        case actor
        case studio
        /// The language of its default audio track, else of its first.
        case language

        /// How many of a movie's traits of this kind count toward its score: its strongest.
        var counted: Int {
            switch self {
            case .genre, .actor: 2
            case .director, .studio, .language: 1
            }
        }

        /// How much each of them counts.
        var weight: Double {
            switch self {
            case .genre, .director: 1
            case .actor: 0.75
            case .studio, .language: 0.5
            }
        }
    }

    /// How long before the most recent play a movie was played to count half as much: 90 days.
    static let halfLife: TimeInterval = 90 * 24 * 60 * 60

    /// Each kind's traits, by name or a person's identifier, and their affinity: 1 for the one that
    /// counts most.
    private let affinities: [Kind: [String: Double]]
    /// The movies it's made from, which are never among the best for it.
    private let watched: Set<MediaItem.ID>
    /// The names of the people credited on them, by their identifiers.
    private let names: [String: String]

    /// What `watched` says of the profile: the movies they've watched, each with its details.
    public init(watched: [(item: MediaItem, details: MediaItemDetails)]) {
        let dates = watched.compactMap { $0.item.userData.lastPlayed }
        let newest = dates.max()
        let oldest = dates.min()
        var totals: [Kind: [String: Double]] = [:]
        for movie in watched {
            let weight = Self.weight(of: movie.item, newestPlay: newest, oldestPlay: oldest)
            for kind in Kind.allCases {
                for trait in Self.traits(kind, of: movie.item, details: movie.details) {
                    totals[kind, default: [:]][trait, default: 0] += weight
                }
            }
        }
        affinities = totals.mapValues { traits in
            guard let most = traits.values.max(), most > 0 else { return [:] }
            return traits.mapValues { $0 / most }
        }
        self.watched = Set(watched.map { $0.item.id })
        names = Dictionary(watched.flatMap { $0.details.credits.map { ($0.personID, $0.name) } }, uniquingKeysWith: { first, _ in first })
    }

    /// Whether it knows nothing of the profile: they haven't watched anything with a trait it weighs.
    public var isEmpty: Bool {
        affinities.values.allSatisfy(\.isEmpty)
    }

    /// How much a watched movie counts: by how long before `newestPlay` it was played, and how many
    /// times.
    static func weight(of item: MediaItem, newestPlay: Date?, oldestPlay: Date?) -> Double {
        var recency = 1.0
        if let newestPlay, let played = item.userData.lastPlayed ?? oldestPlay {
            recency = pow(0.5, max(0, newestPlay.timeIntervalSince(played)) / halfLife)
        }
        let rewatching = 1 + log2(Double(max(1, item.userData.playCount)))
        return recency * rewatching
    }

    /// A movie's traits of `kind`: genres and studios by name, people by their identifiers, and its audio
    /// language as its server names it, without case.
    static func traits(_ kind: Kind, of item: MediaItem, details: MediaItemDetails) -> Set<String> {
        switch kind {
        case .genre:
            return Set(item.genres)
        case .director:
            return Set(details.credits.filter { $0.kind == .director }.map(\.personID))
        case .actor:
            return Set(details.credits.filter { $0.kind == .actor }.map(\.personID))
        case .studio:
            return Set(details.studios)
        case .language:
            let audio = (details.version ?? item.version)?.audio ?? []
            guard let language = (audio.first(where: \.isDefault) ?? audio.first)?.language?.lowercased(),
                !language.isEmpty, language != "und" else {
                return []
            }
            return [language]
        }
    }

    /// How much `item` shares with what the profile watches: 0 if nothing.
    public func score(_ item: MediaItem, details: MediaItemDetails) -> Double {
        Kind.allCases.reduce(0) { $0 + match($1, of: item, details: details) * $1.weight }
    }

    /// How much `item`'s traits of `kind` share with what the profile watches: its strongest affinities,
    /// as many as the kind counts, added up.
    private func match(_ kind: Kind, of item: MediaItem, details: MediaItemDetails) -> Double {
        guard let affinities = affinities[kind] else { return 0 }
        return Self.traits(kind, of: item, details: details)
            .compactMap { affinities[$0] }
            .sorted(by: >)
            .prefix(kind.counted)
            .reduce(0, +)
    }

    /// The movies among `candidates` that suit the profile best, best first, up to `limit`, each once.
    ///
    /// Only movies they haven't watched or started, which share a genre, someone or a studio with what
    /// they've watched: a language alone doesn't make a movie suit them, though it tips the balance
    /// between movies that share more. Those that score the same go by their community rating, then by
    /// name.
    public func best(of candidates: [(item: MediaItem, details: MediaItemDetails)], limit: Int) -> [MediaItem] {
        var seen: Set<MediaItem.ID> = []
        let scored = candidates.compactMap { candidate -> (item: MediaItem, score: Double)? in
            let item = candidate.item
            guard seen.insert(item.id).inserted, !watched.contains(item.id), !item.userData.isPlayed, !item.userData.canResume,
                Kind.allCases.contains(where: { $0 != .language && match($0, of: item, details: candidate.details) > 0 }) else {
                return nil
            }
            return (item, score(item, details: candidate.details))
        }
        return scored
            .sorted { first, second in
                if first.score != second.score { return first.score > second.score }
                let firstRating = first.item.communityRating ?? 0
                let secondRating = second.item.communityRating ?? 0
                if firstRating != secondRating { return firstRating > secondRating }
                switch first.item.name.localizedStandardCompare(second.item.name) {
                case .orderedAscending: return true
                case .orderedDescending: return false
                case .orderedSame: return first.item.id < second.item.id
                }
            }
            .prefix(limit)
            .map(\.item)
    }

    /// The people who count most with the profile, directors and actors together, by their identifiers,
    /// most first: up to `count`. Movies with them are where those that suit the profile are likeliest.
    public func leadingPeople(_ count: Int) -> [String] {
        var people: [String: Double] = [:]
        for kind in [Kind.director, .actor] {
            for (person, affinity) in affinities[kind] ?? [:] {
                people[person] = max(people[person] ?? 0, affinity * kind.weight)
            }
        }
        return Self.leading(people, count)
    }

    /// The people who count most with the profile, as `leadingPeople(_:)` finds them, each with their name
    /// and what they count most for, directing (`.director`) or acting (`.actor`): up to `count`. Home has
    /// a row of the movies of each.
    public func leadingCredits(_ count: Int) -> [Credit] {
        var people: [String: (affinity: Double, kind: Credit.Kind)] = [:]
        for kind in [Kind.director, .actor] {
            for (person, affinity) in affinities[kind] ?? [:] where affinity * kind.weight > people[person]?.affinity ?? 0 {
                people[person] = (affinity * kind.weight, kind == .director ? .director : .actor)
            }
        }
        return Self.leading(people.mapValues(\.affinity), count).compactMap { id in
            guard let name = names[id], let kind = people[id]?.kind else { return nil }
            return Credit(personID: id, name: name, kind: kind)
        }
    }

    /// The genres that count most with the profile, by name, most first: up to `count`.
    public func leadingGenres(_ count: Int) -> [String] {
        Self.leading(affinities[.genre] ?? [:], count)
    }

    /// The `count` traits with the highest affinity, highest first, then in order of name.
    private static func leading(_ traits: [String: Double], _ count: Int) -> [String] {
        traits.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(count)
            .map(\.key)
    }
}
