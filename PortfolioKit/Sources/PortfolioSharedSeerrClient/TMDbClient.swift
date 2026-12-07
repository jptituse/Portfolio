import Foundation
import PortfolioShared

/// Talks to The Movie Database's v3 API (`api.themoviedb.org/3`) for what Seerr's answers leave out:
/// title logos, and the keywords TMDb tags each title with. Seerr hands out TMDb's paths to posters,
/// backdrops and pictures of people, but asks TMDb for no logos, so cards of movies beyond the server
/// showed their titles where a server's movie shows its logo; and its lists and searches carry no
/// keywords, which tell adult content that its words don't give away.
///
/// Every request is signed in with the key the app ships with (`TMDbKey`), the owner's, never Seerr's,
/// which TMDb gave Seerr. Nothing it asks is cached, since a v3 key travels in the URL.
public struct TMDbClient: Sendable {
    private let baseURL: URL
    private let session: URLSession

    public init() {
        self.init(baseURL: Self.apiURL, sessionConfiguration: .default)
    }

    /// Lets tests route requests through a stub `URLProtocol`, to a mock at `baseURL`.
    package init(baseURL: URL, sessionConfiguration: URLSessionConfiguration) {
        self.baseURL = baseURL
        let configuration = sessionConfiguration
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = Self.timeout
        session = URLSession(configuration: configuration)
    }

    /// TMDb's API.
    static let apiURL = URL(string: "https://api.themoviedb.org")!

    /// How long a request waits for an answer.
    static let timeout: TimeInterval = 10

    // MARK: Logos

    /// The path of `title`'s logo on TMDb's image server, for `SeerrImageResolver` to find at a size: in
    /// `language` (an ISO 639-1 code) if TMDb has one, else in English, else one in no language; within
    /// each, the best rated. SVG logos are left out, since tvOS can't draw them. Nil if it has none.
    /// `GET /3/movie/{id}/images` or `/3/tv/{id}/images`, asking only for those languages.
    ///
    /// - Throws: `TMDbError.invalidKey` if TMDb turns the key down, else `.unreachable` or
    ///   `.serverError`; `CancellationError` if the task is cancelled.
    public func logo(of title: TMDbTitle, language: String?, key: TMDbKey) async throws -> String? {
        let languages = Self.logoLanguages(preferring: language)
        let languageList = languages.map { $0 ?? "null" }.joined(separator: ",")
        let (data, response) = try await send(title.imagesPath, query: [URLQueryItem(name: "include_image_language", value: languageList)], key: key)
        switch response.statusCode {
        case 200:
            guard let images = try? JSONDecoder().decode(TMDbAPI.Images.self, from: data) else {
                throw TMDbError.serverError(statusCode: response.statusCode)
            }
            return Self.chosenLogo(among: images.logos ?? [], languages: languages)
        case 404:
            // TMDb doesn't have it, such as one it has merged into another.
            return nil
        case 401:
            // It doesn't take the key (`status_code` 7), such as once it's been revoked.
            throw TMDbError.invalidKey
        default:
            throw TMDbError.serverError(statusCode: response.statusCode)
        }
    }

    /// The languages a logo is looked for in, in order: `language`, English, then none (nil).
    static func logoLanguages(preferring language: String?) -> [String?] {
        var languages: [String?] = []
        for candidate in [language?.lowercased(), "en"].compactMap(\.self) where !languages.contains(candidate) {
            languages.append(candidate)
        }
        return languages + [nil]
    }

    /// The logo in the first of `languages` that has any, the best rated there, leaving out SVGs.
    static func chosenLogo(among logos: [TMDbAPI.Image], languages: [String?]) -> String? {
        let drawable = logos.filter { logo in
            guard let path = logo.filePath, !path.isEmpty else { return false }
            return !path.lowercased().hasSuffix(".svg")
        }
        for language in languages {
            let inLanguage = drawable.filter { $0.language?.lowercased() == language }
            // The first of the best, as TMDb lists them.
            if let best = inLanguage.max(by: { ($0.voteAverage ?? 0, $0.voteCount ?? 0) < ($1.voteAverage ?? 0, $1.voteCount ?? 0) }) {
                return best.filePath
            }
        }
        return nil
    }

    // MARK: Keywords

    /// The keywords TMDb tags `title` with, by name, such as "time travel" or "erotic movie", in its
    /// order: `GET /3/movie/{id}/keywords` (a movie's are its `keywords`) or `/3/tv/{id}/keywords` (a
    /// show's are its `results`). None if TMDb doesn't have it. Asked too often, as TMDb says with a 429,
    /// it waits as long as TMDb asks (`Retry-After`, at most `busyWaitLimit`), and asks again, up to
    /// `busyAttempts` times in all.
    ///
    /// - Throws: `TMDbError.invalidKey` if TMDb turns the key down, else `.unreachable` or
    ///   `.serverError`; `CancellationError` if the task is cancelled.
    public func keywords(of title: TMDbTitle, key: TMDbKey) async throws -> [String] {
        for attempt in 1...Self.busyAttempts {
            let (data, response) = try await send(title.keywordsPath, key: key)
            switch response.statusCode {
            case 200:
                guard let found = try? JSONDecoder().decode(TMDbAPI.Keywords.self, from: data) else {
                    throw TMDbError.serverError(statusCode: response.statusCode)
                }
                return (found.keywords ?? found.results ?? []).compactMap(\.name)
            case 404:
                return []
            case 401:
                throw TMDbError.invalidKey
            case 429 where attempt < Self.busyAttempts:
                try await Task.sleep(for: Self.busyWait(response))
            default:
                throw TMDbError.serverError(statusCode: response.statusCode)
            }
        }
        throw TMDbError.serverError(statusCode: 429)
    }

    /// How many times a request TMDb says is one too many is asked, in all.
    static let busyAttempts = 3
    /// The longest it waits for TMDb to take requests again.
    static let busyWaitLimit = Duration.seconds(5)

    /// How long TMDb asks to wait before asking again (`Retry-After`, in seconds), at most
    /// `busyWaitLimit`; a second if it doesn't say.
    static func busyWait(_ response: HTTPURLResponse) -> Duration {
        guard let seconds = response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init), seconds >= 0 else {
            return .seconds(1)
        }
        return min(.seconds(seconds), busyWaitLimit)
    }

    // MARK: Requests

    /// GETs `path` under `/3`, signed in with `key`.
    private func send(_ path: String, query: [URLQueryItem] = [], key: TMDbKey) async throws -> (Data, HTTPURLResponse) {
        var url = baseURL.appending(path: "3").appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        key.authorize(&request)
        do {
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw TMDbError.serverError(statusCode: nil) }
            return (data, response)
        } catch let error as URLError {
            throw error.code == .cancelled ? CancellationError() : TMDbError.unreachable
        }
    }
}

/// A movie or a show on TMDb, by its ID there: the two are numbered apart, so the same number can be
/// both.
public enum TMDbTitle: Hashable, Sendable {
    case movie(Int)
    case show(Int)

    /// What `item` is on TMDb: a movie or a show with a TMDb ID, else nil.
    public init?(_ item: MediaItem) {
        guard let id = item.tmdbID else { return nil }
        switch item.kind {
        case .movie: self = .movie(id)
        case .series: self = .show(id)
        default: return nil
        }
    }

    var imagesPath: String {
        switch self {
        case .movie(let id): "movie/\(id)/images"
        case .show(let id): "tv/\(id)/images"
        }
    }

    var keywordsPath: String {
        switch self {
        case .movie(let id): "movie/\(id)/keywords"
        case .show(let id): "tv/\(id)/keywords"
        }
    }
}

/// Why a request to TMDb failed, in terms the UI can explain. Cancellation is never reported as one: a
/// cancelled request throws `CancellationError`.
public enum TMDbError: Error, Hashable, Sendable {
    /// TMDb doesn't take the key.
    case invalidKey
    /// TMDb couldn't be reached (no network, TLS failure).
    case unreachable
    /// TMDb failed the request, such as asked too often even after waiting. `statusCode` is nil when the
    /// response itself was unusable.
    case serverError(statusCode: Int?)
}

/// What the client reads of TMDb's answers, as its API reference describes them.
enum TMDbAPI {
    /// `GET /3/movie/{id}/keywords`, whose keywords are `keywords`, and `/3/tv/{id}/keywords`, whose are
    /// `results`.
    struct Keywords: Decodable {
        let keywords: [Keyword]?
        let results: [Keyword]?
    }

    struct Keyword: Decodable {
        let id: Int?
        /// Such as "erotic movie": lowercase, as TMDb names them.
        let name: String?
    }

    /// `GET /3/movie/{id}/images` and `/3/tv/{id}/images`: its backdrops, logos and posters.
    struct Images: Decodable {
        let logos: [Image]?
    }

    struct Image: Decodable {
        /// Such as "/c1KLulrIhUqY5fT42nmC5aERGCp.png".
        let filePath: String?
        /// Its language, as an ISO 639-1 code; nil for one in none.
        let language: String?
        let voteAverage: Double?
        let voteCount: Int?

        enum CodingKeys: String, CodingKey {
            case filePath = "file_path"
            case language = "iso_639_1"
            case voteAverage = "vote_average"
            case voteCount = "vote_count"
        }
    }
}
