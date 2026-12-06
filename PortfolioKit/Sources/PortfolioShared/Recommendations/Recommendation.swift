/// Movies recommended to a profile for one reason, from what they've watched or like: movies like one
/// of theirs, or made by or starring someone from one.
public struct Recommendation: Hashable, Sendable, Identifiable {
    /// Why its movies are recommended.
    public enum Reason: Hashable, Sendable {
        /// They're like a movie the profile watched recently: its identifier on the server, if known, and
        /// its name.
        case watched(movieID: String?, name: String)
        /// They're like a movie the profile likes.
        case liked(movieID: String?, name: String)
        /// Someone directed them who directed a movie the profile watched recently, or likes.
        case directedBy(name: String)
        /// Someone stars in them who's in a movie the profile watched recently, or likes.
        case starring(name: String)

        /// The movie they're like, by its identifier on the server, if it's known: for another source of
        /// recommendations to find more like it.
        public var movieID: MediaItem.ID? {
            switch self {
            case .watched(let movieID, _), .liked(let movieID, _): movieID
            case .directedBy, .starring: nil
            }
        }
    }

    public let reason: Reason
    /// The movies, most recommended first. Another source of recommendations, such as a service that
    /// knows movies the server doesn't have, can add its own for the same reason.
    public var items: [MediaItem]

    /// Its reason, which no other recommendation shares.
    public var id: String {
        switch reason {
        case .watched(let movieID, let name): "watched-\(movieID ?? name)"
        case .liked(let movieID, let name): "liked-\(movieID ?? name)"
        case .directedBy(let name): "director-\(name)"
        case .starring(let name): "actor-\(name)"
        }
    }

    public init(reason: Reason, items: [MediaItem]) {
        self.reason = reason
        self.items = items
    }
}
