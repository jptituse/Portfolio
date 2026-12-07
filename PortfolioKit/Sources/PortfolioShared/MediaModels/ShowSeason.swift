import Foundation

/// One of a show's seasons, as a source such as The Movie Database lists it: for a show beyond the
/// server, whose seasons can be asked for one by one.
public struct ShowSeason: Hashable, Sendable, Identifiable {
    /// Its number: 0 for specials.
    public let number: Int
    /// Its name, such as "Season 1" or "Specials", where the source names it.
    public let name: String?
    public let episodeCount: Int
    /// When it first aired, if known: midnight UTC on that day.
    public let airDate: Date?

    public var id: Int { number }

    public init(number: Int, name: String? = nil, episodeCount: Int, airDate: Date? = nil) {
        self.number = number
        self.name = name
        self.episodeCount = episodeCount
        self.airDate = airDate
    }

    /// Whether it's the show's specials, which are asked for only when picked.
    public var isSpecials: Bool {
        number == 0
    }
}

/// Where a show is in its run, as a source such as The Movie Database has it.
public enum ShowStatus: Hashable, Sendable {
    /// More is coming.
    case returning
    case ended
    case canceled
    /// Being made, not yet aired.
    case inProduction
    /// Planned, not yet made.
    case planned
    /// Only a pilot so far.
    case pilot
}
