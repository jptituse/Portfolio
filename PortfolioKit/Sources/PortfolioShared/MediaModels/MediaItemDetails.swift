import Foundation

/// What an item's page shows beyond its card: who made it and is in it, where and when it's from, and
/// its file.
public struct MediaItemDetails: Hashable, Sendable {
    /// The cast, then the crew, in the server's order.
    public let credits: [Credit]
    public let studios: [String]
    /// When it first came out.
    public let releaseDate: Date?
    /// The countries it was made in.
    public let countries: [String]
    public let tagline: String?
    /// Critics' score out of 100, such as Rotten Tomatoes'.
    public let criticRating: Double?
    /// Its first version, the one Play plays, if the server knows its file.
    public let version: MediaVersion?
    /// The language it was made in, and those spoken in it, as ISO 639-1 codes ("en"), where a source
    /// such as The Movie Database says. A file's own languages are its tracks', in `version`.
    public let originalLanguage: String?
    public let spokenLanguages: [String]
    /// What it cost to make, and what it took at the box office, in US dollars, where a source such as
    /// The Movie Database says.
    public let budget: Int?
    public let revenue: Int?
    /// When it first came out to watch at home, on digital or disc, anywhere, where a source such as The
    /// Movie Database says: a movie still only in theaters has none, or one to come.
    public let homeReleaseDate: Date?
    /// A show's seasons, in order, where a source such as The Movie Database lists them, for a show
    /// beyond the server, whose seasons can be asked for: none for a show on it, whose page lists its
    /// episodes.
    public let seasons: [ShowSeason]
    /// The networks a show airs on, and where it is in its run, where a source such as The Movie
    /// Database says.
    public let networks: [String]
    public let showStatus: ShowStatus?
    /// The collection it's part of, such as a series of films, as a poster shows it, where a source such
    /// as The Movie Database says. A page can leave it out, as one hiding adult content does.
    public var collection: MediaItem?
    /// Its trailer's video ID on YouTube, where a source such as The Movie Database lists one: for a title
    /// beyond the server, whose trailer the server can stream.
    public let youTubeTrailerID: String?

    public init(
        credits: [Credit] = [],
        studios: [String] = [],
        releaseDate: Date? = nil,
        countries: [String] = [],
        tagline: String? = nil,
        criticRating: Double? = nil,
        version: MediaVersion? = nil,
        originalLanguage: String? = nil,
        spokenLanguages: [String] = [],
        budget: Int? = nil,
        revenue: Int? = nil,
        homeReleaseDate: Date? = nil,
        seasons: [ShowSeason] = [],
        networks: [String] = [],
        showStatus: ShowStatus? = nil,
        collection: MediaItem? = nil,
        youTubeTrailerID: String? = nil
    ) {
        self.credits = credits
        self.studios = studios
        self.releaseDate = releaseDate
        self.countries = countries
        self.tagline = tagline
        self.criticRating = criticRating
        self.version = version
        self.originalLanguage = originalLanguage
        self.spokenLanguages = spokenLanguages
        self.budget = budget
        self.revenue = revenue
        self.homeReleaseDate = homeReleaseDate
        self.seasons = seasons
        self.networks = networks
        self.showStatus = showStatus
        self.collection = collection
        self.youTubeTrailerID = youTubeTrailerID
    }
}
