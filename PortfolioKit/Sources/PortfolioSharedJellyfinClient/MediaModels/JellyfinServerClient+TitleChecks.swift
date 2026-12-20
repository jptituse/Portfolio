import Foundation
import Get
import PortfolioShared

/// What Portfolio's plugin says of a title beyond the server, a movie or a show on TMDb: whether it's
/// adult content, and whether a movie is out to watch at home, as Portfolio's own rules decide them, from
/// the title's details on the Seerr the server's admin set up (`POST /Portfolio/Seerr/Checks`). The plugin
/// looks each title up once for everyone on the server and keeps it a while.
public struct TitleCheck: Hashable, Sendable {
    /// A movie or a show on TMDb, by its ID there: TMDb numbers the two apart.
    public struct Title: Hashable, Sendable {
        public enum Kind: String, Hashable, Sendable {
            case movie = "Movie"
            case show = "Show"
        }

        public let kind: Kind
        public let tmdbID: Int

        public init(kind: Kind, tmdbID: Int) {
            self.kind = kind
            self.tmdbID = tmdbID
        }

        /// What `item` is on TMDb: a movie or a show with a TMDb ID, else nil.
        public init?(_ item: MediaItem) {
            guard let id = item.tmdbID else { return nil }
            switch item.kind {
            case .movie: self.init(kind: .movie, tmdbID: id)
            case .series: self.init(kind: .show, tmdbID: id)
            default: return nil
            }
        }
    }

    public let title: Title
    /// Whether it's adult content: TMDb marks it adult, or, unless it's rated well by many, its name,
    /// overview or original title has one of Portfolio's keywords, or TMDb's keywords for it mark it.
    /// Nil if the server couldn't find out, for now.
    public let isAdultContent: Bool?
    /// Whether a movie is out to watch at home now: out more than 6 months ago, or since, on digital or
    /// disc. Nil for a show, or if the server couldn't find out, for now.
    public let isOutAtHome: Bool?
    /// When a movie first came out on digital or disc, in any country, as TMDb lists its releases: nil
    /// if it lists none, for a show, or if the server couldn't find out.
    public let homeReleaseDate: Date?

    public init(title: Title, isAdultContent: Bool?, isOutAtHome: Bool?, homeReleaseDate: Date? = nil) {
        self.title = title
        self.isAdultContent = isAdultContent
        self.isOutAtHome = isOutAtHome
        self.homeReleaseDate = homeReleaseDate
    }
}

extension JellyfinServerClient {
    /// What Portfolio's plugin calls checking titles, among what it offers (`portfolioFeatures(session:)`).
    public static let titleChecksFeature = "TitleChecks"

    /// The most titles the plugin takes in one ask.
    static let titleChecksPerAsk = 200

    /// What Portfolio's plugin on `session`'s server says of each of `titles` (`TitleCheck`), by title,
    /// asked `titleChecksPerAsk` at a time. The plugin waits up to 10 s for titles it hasn't looked up
    /// yet, and says nothing of those it hasn't by then, so they're asked again later.
    ///
    /// - Throws: as `previewSource(for:session:)`. A server without the plugin, or whose admin hasn't set
    ///   up a Seerr, answers 404, `.serverError`.
    public func checkTitles(_ titles: [TitleCheck.Title], session: UserSession) async throws -> [TitleCheck.Title: TitleCheck] {
        var checks: [TitleCheck.Title: TitleCheck] = [:]
        let unique = Array(Set(titles))
        for start in stride(from: 0, to: unique.count, by: Self.titleChecksPerAsk) {
            let asked = unique[start..<min(start + Self.titleChecksPerAsk, unique.count)]
            let request = Request<TitleChecksAnswer>(
                path: "/Portfolio/Seerr/Checks",
                method: .post,
                body: TitleChecksBody(titles: asked.map { .init(kind: $0.kind.rawValue, tmdbID: $0.tmdbID) })
            )
            let answer = try await perform(.request) {
                try await makeClient(url: session.server.url, accessToken: session.accessToken).send(request).value
            }
            for answered in answer.titles ?? [] {
                guard let kind = answered.kind.flatMap(TitleCheck.Title.Kind.init(rawValue:)), let id = answered.tmdbID else { continue }
                let title = TitleCheck.Title(kind: kind, tmdbID: id)
                checks[title] = TitleCheck(
                    title: title,
                    isAdultContent: answered.isAdultContent,
                    isOutAtHome: answered.isOutAtHome,
                    homeReleaseDate: answered.homeReleaseDate
                )
            }
        }
        return checks
    }

    /// `TitleChecksRequest`, of `POST /Portfolio/Seerr/Checks`.
    private struct TitleChecksBody: Encodable {
        let titles: [Title]

        struct Title: Encodable {
            let kind: String
            let tmdbID: Int

            enum CodingKeys: String, CodingKey {
                case kind = "Kind"
                case tmdbID = "TmdbId"
            }
        }

        enum CodingKeys: String, CodingKey {
            case titles = "Titles"
        }
    }

    /// `TitleChecksAnswer`, of `POST /Portfolio/Seerr/Checks`.
    private struct TitleChecksAnswer: Decodable {
        let titles: [Title]?

        struct Title: Decodable {
            let kind: String?
            let tmdbID: Int?
            let isAdultContent: Bool?
            let isOutAtHome: Bool?
            let homeReleaseDate: Date?

            enum CodingKeys: String, CodingKey {
                case kind = "Kind"
                case tmdbID = "TmdbId"
                case isAdultContent = "IsAdultContent"
                case isOutAtHome = "IsOutAtHome"
                case homeReleaseDate = "HomeReleaseDate"
            }

            init(from decoder: any Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                kind = try container.decodeIfPresent(String.self, forKey: .kind)
                tmdbID = try container.decodeIfPresent(Int.self, forKey: .tmdbID)
                isAdultContent = try container.decodeIfPresent(Bool.self, forKey: .isAdultContent)
                isOutAtHome = try container.decodeIfPresent(Bool.self, forKey: .isOutAtHome)
                // A date the client's coder doesn't read says nothing, rather than failing the whole answer.
                homeReleaseDate = try? container.decodeIfPresent(Date.self, forKey: .homeReleaseDate)
            }
        }

        enum CodingKeys: String, CodingKey {
            case titles = "Titles"
        }
    }
}
