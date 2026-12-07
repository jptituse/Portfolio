import Foundation
import Synchronization

/// An in-process stand-in for The Movie Database's API, for unit tests.
///
/// It answers the parts of TMDb's v3 API the client uses, shaped as its API reference describes them:
/// the logos of its movies and shows (`/3/movie/{id}/images`, `/3/tv/{id}/images`), filtered by
/// `include_image_language` as TMDb filters them ("null" for those in no language), and their keywords
/// (`/3/movie/{id}/keywords`, as `keywords`, and `/3/tv/{id}/keywords`, as `results`). It takes one API
/// key, as the `api_key` query item, and turns away anything else with TMDb's 401. It records every
/// request. Requests never leave the process: `MockTMDbServer.sessionConfiguration` routes each
/// one to the server listening at its scheme, host and port. Each instance gets its own host unless it's
/// given a URL, so tests can run in parallel.
public final class MockTMDbServer: Sendable {
    /// A logo as TMDb lists it.
    public struct Logo: Sendable {
        /// Such as "/arrival.png".
        public var filePath: String
        /// Its language, as an ISO 639-1 code; nil for one in no language.
        public var language: String?
        public var voteAverage: Double
        public var voteCount: Int

        public init(_ filePath: String, language: String?, voteAverage: Double = 5, voteCount: Int = 1) {
            self.filePath = filePath
            self.language = language
            self.voteAverage = voteAverage
            self.voteCount = voteCount
        }
    }

    public let url: URL
    /// The API key it takes, 32 hexadecimal digits.
    public let apiKey: String
    private let movieLogos: [Int: [Logo]]
    private let showLogos: [Int: [Logo]]
    private let movieKeywords: [Int: [String]]
    private let showKeywords: [Int: [String]]
    private let recorded = Mutex<[URLRequest]>([])
    /// What it answers instead for some paths, how many more times, and how long it says to wait.
    private let troubles = Mutex<[String: (status: Int, times: Int, retryAfter: Int?)]>([:])

    /// An API key shaped as TMDb's are, made up for tests.
    public static let sampleAPIKey = "0123456789abcdef0123456789abcdef"

    /// - Parameters:
    ///   - movieLogos: the logos of each movie it has, by TMDb ID. A movie it doesn't have is a 404.
    ///   - showLogos: the same for shows.
    ///   - movieKeywords: the names of TMDb's keywords for each movie, by TMDb ID. Any other movie has
    ///     none.
    ///   - showKeywords: the same for shows.
    public init(
        url: URL = MockTMDbServer.uniqueURL(),
        apiKey: String = MockTMDbServer.sampleAPIKey,
        movieLogos: [Int: [Logo]] = [:],
        showLogos: [Int: [Logo]] = [:],
        movieKeywords: [Int: [String]] = [:],
        showKeywords: [Int: [String]] = [:]
    ) {
        self.url = url
        self.apiKey = apiKey
        self.movieLogos = movieLogos
        self.showLogos = showLogos
        self.movieKeywords = movieKeywords
        self.showKeywords = showKeywords
        Self.registry.withLock { $0[Self.origin(of: url)] = WeakServer(server: self) }
    }

    deinit {
        let origin = Self.origin(of: url)
        Self.registry.withLock { _ = $0.removeValue(forKey: origin) }
    }

    /// A URL on a host no other mock uses.
    public static func uniqueURL() -> URL {
        URL(string: "https://mock-\(UUID().uuidString.lowercased()).tmdb.test")!
    }

    /// Hand this to the client under test so its requests reach mock servers.
    public static var sessionConfiguration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockTMDbURLProtocol.self]
        return configuration
    }

    /// Every request the server received, in order.
    public var requests: [URLRequest] { recorded.withLock { $0 } }

    /// The requests for images it received, in order.
    public var imageRequests: [URLRequest] { requests.filter { $0.url?.path.hasSuffix("/images") == true } }

    /// The requests for keywords it received, in order.
    public var keywordRequests: [URLRequest] { requests.filter { $0.url?.path.hasSuffix("/keywords") == true } }

    /// Answers the next `times` requests for `path`, such as "/3/movie/7/keywords", with `status` and
    /// nothing else, saying to wait `retryAfter` seconds if given: 429 as TMDb says it's asked too
    /// often, 500 as it fails.
    public func answer(_ path: String, with status: Int, times: Int = 1, retryAfter: Int? = nil) {
        troubles.withLock { $0[path] = (status, times, retryAfter) }
    }

    // MARK: Responses

    struct Response {
        var status: Int
        var json: Any
        var headers: [String: String] = [:]
    }

    fileprivate func respond(to request: URLRequest) -> Response {
        recorded.withLock { $0.append(request) }
        guard request.httpMethod ?? "GET" == "GET", let url = request.url,
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return Response(status: 404, json: Self.notFound)
        }
        guard (components.queryItems ?? []).filter({ $0.name == "api_key" }).compactMap(\.value) == [apiKey] else {
            return Response(status: 401, json: ["status_code": 7, "status_message": "Invalid API key: You must be granted a valid key.", "success": false] as [String: Any])
        }
        let trouble = troubles.withLock { troubles -> (status: Int, retryAfter: Int?)? in
            guard let trouble = troubles[url.path], trouble.times > 0 else { return nil }
            troubles[url.path]?.times -= 1
            return (trouble.status, trouble.retryAfter)
        }
        if let trouble {
            return Response(
                status: trouble.status,
                json: trouble.status == 429
                    ? ["success": false, "status_code": 25, "status_message": "Your request count is over the allowed limit."] as [String: Any]
                    : ["success": false, "status_code": 11, "status_message": "Internal error: Something went wrong, contact TMDb."] as [String: Any],
                headers: trouble.retryAfter.map { ["Retry-After": String($0)] } ?? [:]
            )
        }
        let parts = url.path.split(separator: "/").map(String.init)
        switch parts {
        case _ where parts.count == 4 && parts[0] == "3" && parts[3] == "keywords":
            guard let id = Int(parts[2]) else { return Response(status: 404, json: Self.notFound) }
            let keywords = (parts[1] == "tv" ? showKeywords : movieKeywords)[id] ?? []
            let listed = keywords.enumerated().map { ["id": 1000 + $0, "name": $1] as [String: Any] }
            // A movie's are its `keywords`, a show's its `results`.
            return Response(status: 200, json: ["id": id, parts[1] == "tv" ? "results" : "keywords": listed] as [String: Any])
        case _ where parts.count == 4 && parts[0] == "3" && parts[3] == "images":
            let logos: [Int: [Logo]] = switch parts[1] {
            case "movie": movieLogos
            case "tv": showLogos
            default: [:]
            }
            guard let id = Int(parts[2]), let found = logos[id] else { return Response(status: 404, json: Self.notFound) }
            let languages = components.queryItems?.first { $0.name == "include_image_language" }?.value
                .map { $0.split(separator: ",").map { $0 == "null" ? nil : String($0) } }
            let listed = found.filter { logo in languages.map { $0.contains(logo.language) } ?? true }
            return Response(status: 200, json: [
                "id": id,
                "backdrops": [],
                "posters": [],
                "logos": listed.map { logo in
                    [
                        "aspect_ratio": 4.0,
                        "height": 200,
                        "width": 800,
                        "iso_639_1": logo.language.map { $0 as Any } ?? NSNull(),
                        "file_path": logo.filePath,
                        "vote_average": logo.voteAverage,
                        "vote_count": logo.voteCount,
                    ] as [String: Any]
                },
            ] as [String: Any])
        default:
            return Response(status: 404, json: Self.notFound)
        }
    }

    private static var notFound: [String: Any] {
        ["success": false, "status_code": 34, "status_message": "The resource you requested could not be found."]
    }

    // MARK: Routing

    fileprivate struct WeakServer {
        weak var server: MockTMDbServer?
    }

    fileprivate static let registry = Mutex<[String: WeakServer]>([:])

    fileprivate static func origin(of url: URL) -> String {
        "\(url.scheme ?? "")://\(url.host() ?? ""):\(url.port ?? (url.scheme == "https" ? 443 : 80))"
    }
}

private final class MockTMDbURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url,
            let server = MockTMDbServer.registry.withLock({ $0[MockTMDbServer.origin(of: url)]?.server }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let response = server.respond(to: request)
        let body = (try? JSONSerialization.data(withJSONObject: response.json)) ?? Data()
        let headers = response.headers.merging(["Content-Type": "application/json;charset=utf-8"]) { mine, _ in mine }
        let http = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
}
