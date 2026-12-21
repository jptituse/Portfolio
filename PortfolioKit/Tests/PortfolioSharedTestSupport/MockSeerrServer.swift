import Foundation
import Synchronization

/// An in-process stand-in for a Seerr server, for unit tests.
///
/// It answers the parts of Seerr's API (`/api/v1`) the client uses with responses shaped like Seerr's,
/// as its OpenAPI spec and server describe them: its movies, with what's downloading for each, and
/// everyone in their casts and crews, by TMDb IDs of their own (`personID(named:)`), with what each is
/// credited on (`/person/{id}/combined_credits`). It signs people in with the Jellyfin accounts of the
/// `MockJellyfinServer` it's set up with: through Quick Connect, once that server has had the code
/// authorized, or with a username and password; and its own accounts (`localAccounts`) by email address
/// and password (`/auth/local`). It keeps their session cookies, turns away a request
/// without one as Seerr does, and records every request. Requests never leave the process:
/// `MockSeerrServer.sessionConfiguration` routes each one to the server listening at its scheme, host
/// and port. Each instance gets its own host unless it's given a URL, so tests can run in parallel.
public final class MockSeerrServer: Sendable {
    /// A movie as TMDb has it, and what Seerr knows of it.
    public struct Movie: Sendable {
        /// Its TMDb ID.
        public var id: Int
        public var title: String
        /// Its title as it first came out, in its own language, where that isn't `title`: Seerr lists
        /// `title` in the language it's asked in.
        public var originalTitle: String?
        /// What else TMDb knows it as, such as in another country, which its search matches as well:
        /// "Seven", for Se7en.
        public var alternativeTitles: [String] = []
        public var overview: String?
        public var posterPath: String?
        public var backdropPath: String?
        /// When it first came out, "2008-07-16": long enough ago to be out at home, unless a test says.
        public var releaseDate: String?
        /// Its releases in each country, as TMDb lists them (`release_dates`), beside its first in
        /// theaters, `releaseDate`: such as when it came out on digital or disc.
        public var releases: [Release] = []
        /// Whether Seerr can't describe it (`/movie/{id}` answers 500), as when TMDb doesn't answer.
        public var failsDetails = false
        /// TMDb's community rating, out of 10, and how many people rated it, unless a test says: rated well
        /// by enough people that Search shows it (`SearchRanking`), but too few for the adult content filter
        /// to trust it whatever its words say (`WeightedRating.isTrusted(_:)`).
        public var voteAverage: Double? = 7
        public var voteCount = 100
        /// In minutes.
        public var runtime: Int?
        public var genres: [String] = []
        /// Its content rating in the US.
        public var certification: String?
        public var cast: [String] = []
        public var director: String?
        /// Its videos, as TMDb lists them and Seerr passes them on (`relatedVideos`).
        public var videos: [Video] = []
        public var adult = false
        /// Rotten Tomatoes' critics' score, out of 100, or nil if Seerr finds none, as for a movie RT
        /// doesn't list.
        public var criticsScore: Int?
        /// In US dollars; 0 where TMDb doesn't know, as it sends them.
        public var budget = 0
        public var revenue = 0
        /// ISO 639-1 codes.
        public var originalLanguage = "en"
        public var spokenLanguages: [String] = []
        /// Seerr's `MediaStatus` for it, or nil if Seerr has no record of it: 2 PENDING, 3 PROCESSING,
        /// 5 AVAILABLE, 6 BLOCKLISTED, 7 DELETED.
        public var mediaStatus: Int?
        /// The same for its 4K version, which Seerr keeps apart.
        public var mediaStatus4k: Int?
        /// What's downloading for it, as Radarr's queue has it, which Seerr sends with its record of it
        /// (`downloadStatus`, and `downloadStatus4k` for its 4K version): for a movie a test has
        /// downloading, approved (`mediaStatus` 3).
        public var downloads: [Download] = []
        public var downloads4k: [Download] = []
        /// The movies TMDb recommends to someone who watched it, and those it finds similar, by TMDb ID,
        /// in order.
        public var recommendations: [Int] = []
        public var similar: [Int] = []
        /// How popular it is on TMDb, which orders the lists to discover (`MockSeerrServer+Discover`) and
        /// the movies someone is credited on.
        public var popularity = 0.0
        /// Where it is among the movies trending today, from 1, if it's one of them.
        public var trendingRank: Int?

        /// A movie with a poster, unless a test says (`posterPath: nil`), since Seerr's lists leave out
        /// movies without one.
        public init(id: Int, title: String, posterPath: String? = Movie.poster, backdropPath: String? = nil, releaseDate: String? = Movie.releasedLongAgo) {
            self.id = id
            self.title = title
            self.posterPath = posterPath
            self.backdropPath = backdropPath
            self.releaseDate = releaseDate
        }

        /// The poster a movie, a show or a collection has unless a test says.
        public static let poster = "/poster.jpg"
    }

    /// A download in Radarr's queue, in bytes: all of it, and what's still to arrive.
    public struct Download: Sendable {
        public var size: Int
        public var sizeLeft: Int

        public init(size: Int, sizeLeft: Int) {
            self.size = size
            self.sizeLeft = sizeLeft
        }
    }

    /// A request someone made, as Seerr keeps it: for a movie, or for a show's seasons
    /// (`addRequest(forShow:seasons:by:status:at:)`).
    public struct MovieRequest: Sendable {
        public let id: Int
        /// The movie's TMDb ID, or the show's.
        public let tmdbID: Int
        /// Who asked, by their Jellyfin username.
        public let requestedBy: String
        /// `MediaRequestStatus`: 1 PENDING, 2 APPROVED, 3 DECLINED, 4 FAILED, 5 COMPLETED.
        public var status: Int
        public var is4k = false
        /// The Radarr server, quality profile and root folder asked for, as Seerr kept them: only from
        /// someone it takes them from (`MockSeerrServer+RequestOptions.swift`).
        public var serverID: Int?
        public var profileID: Int?
        public var rootFolder: String?
        /// For a show, the Sonarr language profile asked for, as Seerr kept it.
        public var languageProfileID: Int?
        /// The Radarr or Sonarr tags it carries.
        public var tags: [Int]?
        /// "movie" or "tv".
        public var mediaType = "movie"
        /// For a show, the seasons asked for.
        public var seasons: [Int] = []
        public var createdAt = Date.now
        /// Who approved or declined it last, by their Jellyfin username.
        public var modifiedBy: String?
    }

    /// One of Seerr's own accounts, which signs in with an email address and a password, as Seerr's
    /// local users do.
    public struct LocalAccount: Sendable {
        public var email: String
        public var password: String

        public init(email: String, password: String) {
            self.email = email
            self.password = password
        }
    }

    /// How the server responds.
    public enum Behavior: Sendable {
        /// Behaves like a working Seerr.
        case seerr
        /// Nothing is listening: every request fails to connect.
        case offline
        /// Some other web server: every request gets this status and an HTML page.
        case otherWebServer(status: Int)
    }

    /// Where the server listens. Its scheme, host and port are all it answers on.
    public let url: URL
    public let version: String
    /// The Jellyfin server Seerr is set up with, whose accounts sign in to it.
    public let jellyfin: MockJellyfinServer?
    /// Whether it signs in through Jellyfin's Quick Connect, as Seerr has since 3.4.
    public let supportsQuickConnect: Bool
    /// Whether it lets in a Jellyfin account it hasn't imported (Seerr's "Enable New Jellyfin Sign-In").
    public let allowsNewUsers: Bool
    /// The Jellyfin usernames it has imported, which sign in whether or not it lets in new ones.
    public let importedUsers: [String]
    /// Its own accounts, which sign in by email address.
    public let localAccounts: [LocalAccount]
    /// Whether it takes Jellyfin passwords (Settings › Users › Enable Jellyfin Sign-In), and its own
    /// accounts' email addresses (Enable Local Sign-In), as it does unless someone turns them off.
    public let allowsJellyfinSignIn: Bool
    public let allowsLocalSignIn: Bool
    /// Whether its CSRF protection is on (Settings › Network).
    public let csrfProtection: Bool
    /// Whether the people signed in can request movies, and whether their requests are approved at
    /// once, as an admin's or an auto-approver's are.
    public let canRequest: Bool
    public let autoApproves: Bool
    public let behavior: Behavior
    /// TMDb's movies, as Seerr finds them. A test can change them, as if someone requested one elsewhere.
    public var movies: [Movie] {
        get { movieStore.withLock { $0 } }
        set { movieStore.withLock { $0 = newValue } }
    }
    /// How long it takes to answer each request, as a Seerr that's slow or far away does: none unless a
    /// test says, such as once someone has signed in. A request given up on meanwhile gets no answer.
    public var responseDelay: Duration {
        get { delay.withLock { $0 } }
        set { delay.withLock { $0 = newValue } }
    }

    private let movieStore: Mutex<[Movie]>
    private let delay = Mutex(Duration.zero)
    private let recorded = Mutex<[URLRequest]>([])
    let requestStore = Mutex<[MovieRequest]>([])
    /// What each person may do, Seerr's Radarr servers, whether listing them fails, and the bodies of
    /// the requests made: see `MockSeerrServer+RequestOptions.swift`.
    let permissionStore = Mutex<[String: Int]>([:])
    let radarrStore = Mutex<[RadarrServer]>([])
    /// Seerr's Sonarr servers, and how it takes a show's seasons: see `MockSeerrServer+Shows.swift`.
    let sonarrStore = Mutex<[SonarrServer]>([])
    let seasonSettingsStore = Mutex((partialRequests: true, specialEpisodes: false))
    let applicationURLStore = Mutex<String?>(nil)
    let failsToListServersStore = Mutex(false)
    let requestBodyStore = Mutex<[Data]>([])
    let requestEditStore = Mutex<[Data]>([])
    /// Seerr's users, by Jellyfin username, or by email address for its own accounts: their Seerr IDs.
    let users: Mutex<[String: Int]>
    /// TMDb's shows: see `MockSeerrServer+Requests.swift`.
    let showStore = Mutex<[Show]>([])
    /// TMDb's collections: see `MockSeerrServer+Collections.swift`.
    let collectionStore = Mutex<[Collection]>([])
    /// The issues reported (`MockSeerrServer+Issues.swift`).
    let issueStore = Mutex<[MockSeerrServer.Issue]>([])
    /// Sessions Seerr keeps, by cookie: whose each is.
    private let sessions = Mutex<[String: String]>([:])
    /// CSRF tokens handed out, by the secret behind each.
    private let csrfTokens = Mutex<[String: String]>([:])

    public init(
        url: URL = MockSeerrServer.uniqueURL(),
        version: String = "3.5.2",
        jellyfin: MockJellyfinServer? = nil,
        supportsQuickConnect: Bool = true,
        allowsNewUsers: Bool = true,
        importedUsers: [String] = [],
        localAccounts: [LocalAccount] = [],
        allowsJellyfinSignIn: Bool = true,
        allowsLocalSignIn: Bool = true,
        csrfProtection: Bool = false,
        canRequest: Bool = true,
        autoApproves: Bool = false,
        movies: [Movie] = [],
        behavior: Behavior = .seerr
    ) {
        self.url = url
        self.version = version
        self.jellyfin = jellyfin
        self.supportsQuickConnect = supportsQuickConnect
        self.allowsNewUsers = allowsNewUsers
        self.importedUsers = importedUsers
        self.localAccounts = localAccounts
        self.allowsJellyfinSignIn = allowsJellyfinSignIn
        self.allowsLocalSignIn = allowsLocalSignIn
        self.csrfProtection = csrfProtection
        self.canRequest = canRequest
        self.autoApproves = autoApproves
        self.behavior = behavior
        movieStore = Mutex(movies)
        let known = importedUsers + localAccounts.map { $0.email.lowercased() }
        users = Mutex(Dictionary(uniqueKeysWithValues: known.enumerated().map { ($1, $0 + 1) }))
        Self.registry.withLock { $0[Self.origin(of: url)] = WeakServer(server: self) }
    }

    deinit {
        let origin = Self.origin(of: url)
        Self.registry.withLock { _ = $0.removeValue(forKey: origin) }
    }

    /// A URL on a host no other mock uses, on Seerr's own port over HTTP unless told otherwise.
    public static func uniqueURL(scheme: String = "http", port: Int? = 5055) -> URL {
        let host = "mock-\(UUID().uuidString.lowercased()).seerr.test"
        return URL(string: "\(scheme)://\(host)\(port.map { ":\($0)" } ?? "")")!
    }

    /// Hand this to the client under test so its requests reach mock servers: a Seerr's, and a Jellyfin
    /// server's, which passes Seerr on through Portfolio's plugin (`MockJellyfinServer.PortfolioPlugin`).
    public static var sessionConfiguration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockSeerrURLProtocol.self] + (MockJellyfinServer.sessionConfiguration.protocolClasses ?? [])
        return configuration
    }

    /// Every request the server received, in order.
    public var requests: [URLRequest] { recorded.withLock { $0 } }

    /// The requests people made, in order.
    public var movieRequests: [MovieRequest] { requestStore.withLock { $0 } }

    /// The session cookies it accepts now.
    public var activeSessions: Set<String> { sessions.withLock { Set($0.keys) } }

    /// Ends every session, as Seerr does when one runs out.
    public func expireAllSessions() {
        sessions.withLock { $0.removeAll() }
    }

    /// The TMDb ID of the person named `name`, in the casts and crews of its movies: the same for them in
    /// every movie, and on every mock, as TMDb's is.
    public static func personID(named name: String) -> Int {
        // FNV-1a, which, unlike `hashValue`, is the same from one run to the next.
        let hash = name.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        return 1_000 + Int(hash % 1_000_000)
    }

    /// Changes a request's status, as someone who runs Seerr approving or declining it would.
    public func setStatus(_ status: Int, ofRequest id: Int) {
        requestStore.withLock { requests in
            guard let index = requests.firstIndex(where: { $0.id == id }) else { return }
            requests[index].status = status
        }
    }

    // MARK: Responses

    struct Response {
        var status: Int
        var json: Any?
        var html: String?
        var cookies: [String] = []
    }

    fileprivate func respond(to request: URLRequest) throws(URLError) -> Response {
        recorded.withLock { $0.append(request) }
        switch behavior {
        case .offline:
            throw URLError(.cannotConnectToHost)
        case .otherWebServer(let status):
            return Response(status: status, html: "<html><body>Router login</body></html>")
        case .seerr:
            break
        }
        var response = route(request)
        // With CSRF protection on, Seerr hands out a token on every answer.
        if csrfProtection {
            let secret = UUID().uuidString.lowercased()
            let token = UUID().uuidString.lowercased()
            csrfTokens.withLock { $0[secret] = token }
            response.cookies += ["_csrf=\(secret); Path=/; HttpOnly; SameSite=Strict", "XSRF-TOKEN=\(token); Path=/; SameSite=Strict"]
        }
        return response
    }

    /// Answers `request`, which a Jellyfin server's Portfolio plugin passes on to Seerr's API at `path`
    /// (such as "movie/603") with Seerr's API key, as `name`'s own Seerr account, which Seerr takes
    /// (`X-API-User`): their account, made for them if Seerr hasn't one, and with the CSRF token the plugin
    /// fetches. The plugin answers 502 when Seerr can't be reached.
    func answerThroughPlugin(_ request: URLRequest, path: String, as name: String) -> Response {
        guard case .seerr = behavior else { return Response(status: 502, json: ["error": "SeerrUnavailable"]) }
        users.withLock { users in
            if users[name] == nil { users[name] = users.count + 1 }
        }
        let cookie = "s%3A\(UUID().uuidString.lowercased()).plugin"
        sessions.withLock { $0[cookie] = name }
        defer { sessions.withLock { _ = $0.removeValue(forKey: cookie) } }
        var forwarded = request
        var components = URLComponents(url: url.appending(path: "api/v1/" + path), resolvingAgainstBaseURL: false)
        components?.percentEncodedQuery = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.percentEncodedQuery
        forwarded.url = components?.url
        forwarded.setValue(nil, forHTTPHeaderField: "Authorization")
        forwarded.setValue("connect.sid=\(cookie)", forHTTPHeaderField: "Cookie")
        recorded.withLock { $0.append(forwarded) }
        return route(forwarded, checksCSRF: false)
    }

    private func route(_ request: URLRequest, checksCSRF: Bool = true) -> Response {
        let path = request.url?.path ?? ""
        guard path.hasPrefix("/api/v1/") else { return Response(status: 404, html: "Not found") }
        let route = String(path.dropFirst("/api/v1/".count))
        let method = request.httpMethod ?? "GET"
        if checksCSRF, method != "GET", csrfProtection, !hasCSRFToken(request) {
            return Response(status: 403, json: ["message": "invalid csrf token"])
        }

        switch (method, route) {
        case ("GET", "status"):
            return Response(status: 200, json: ["version": version, "commitTag": "v\(version)"])
        case ("GET", "settings/public"):
            // Anyone may read it, signed in or not.
            return Response(status: 200, json: publicSettingsJSON())
        case ("POST", "auth/jellyfin/quickconnect/initiate"):
            guard supportsQuickConnect else { return Response(status: 404, json: ["message": "not found"]) }
            guard let started = jellyfin?.startQuickConnect() else {
                return Response(status: 500, json: ["message": "Failed to initiate quick connect."])
            }
            return Response(status: 200, json: ["code": started.code, "secret": started.secret])
        case ("POST", "auth/jellyfin/quickconnect/authenticate"):
            guard supportsQuickConnect else { return Response(status: 404, json: ["message": "not found"]) }
            guard let secret = body(of: request)?["secret"] as? String,
                let account = jellyfin?.quickConnectAccount(secret: secret) else {
                return Response(status: 401, json: ["message": "INVALID_CREDENTIALS"])
            }
            return signIn(account.name)
        case ("POST", "auth/jellyfin"):
            guard allowsJellyfinSignIn else { return Response(status: 500, json: ["error": "Jellyfin login is disabled"]) }
            let body = body(of: request)
            guard let name = body?["username"] as? String,
                let account = jellyfin?.accounts.first(where: { $0.name == name }),
                account.password == body?["password"] as? String else {
                return Response(status: 401, json: ["message": "INVALID_CREDENTIALS"])
            }
            return signIn(account.name)
        case ("POST", "auth/local"):
            // As Seerr's own accounts sign in: by email address, in lowercase, turning away one it doesn't
            // know as it does a wrong password.
            guard allowsLocalSignIn else { return Response(status: 500, json: ["error": "Password sign-in is disabled."]) }
            let body = body(of: request)
            guard let email = (body?["email"] as? String)?.lowercased(), let password = body?["password"] as? String,
                !email.isEmpty, !password.isEmpty else {
                return Response(status: 500, json: ["error": "You must provide both an email address and a password."])
            }
            guard localAccounts.contains(where: { $0.email.lowercased() == email && $0.password == password }) else {
                return Response(status: 403, json: ["message": "Access denied."])
            }
            return signIn(email, isLocal: true)
        case ("POST", "auth/logout"):
            if let cookie = cookies(in: request)["connect.sid"] { sessions.withLock { _ = $0.removeValue(forKey: cookie) } }
            return Response(status: 200, json: ["status": "ok"])
        default:
            break
        }

        // Everything else needs someone signed in, as Seerr's `isAuthenticated` checks.
        guard let user = signedIn(request) else {
            return Response(status: 403, json: ["status": 403, "error": "You do not have permission to access this endpoint"])
        }
        let parts = route.split(separator: "/").map(String.init)
        switch (method, parts.first, parts.count) {
        case ("GET", "discover", _), ("GET", "genres", _):
            return discover(parts, request)
        case ("GET", "search", 1):
            return search(request)
        case ("GET", "auth", 2) where parts[1] == "me":
            return Response(status: 200, json: userJSON(user))
        case ("GET", "movie", 2):
            guard let movie = movie(parts[1]), !movie.failsDetails else { return Response(status: 500, json: ["message": "Unable to retrieve movie."]) }
            return Response(status: 200, json: detailsJSON(movie))
        case ("GET", "movie", 3) where parts[2] == "ratings":
            // Seerr finds Rotten Tomatoes' scores by the movie's title and year, and says when it finds none.
            guard let movie = movie(parts[1]), let score = movie.criticsScore else {
                return Response(status: 404, json: ["message": "Rotten Tomatoes ratings not found."])
            }
            return Response(status: 200, json: [
                "title": movie.title,
                "year": Int(movie.releaseDate?.prefix(4) ?? "") ?? 0,
                "url": "http://www.rottentomatoes.com/m/\(movie.id)",
                "criticsScore": score,
                "criticsRating": score >= 60 ? "Fresh" : "Rotten",
                "audienceScore": 70,
                "audienceRating": "Upright",
            ] as [String: Any])
        case ("GET", "movie", 3) where ["recommendations", "similar"].contains(parts[2]):
            guard let movie = movie(parts[1]) else { return Response(status: 500, json: ["message": "Unable to retrieve movie recommendations."]) }
            let ids = parts[2] == "recommendations" ? movie.recommendations : movie.similar
            let results = ids.compactMap { id in movies.first { $0.id == id } }.map(resultJSON)
            return Response(status: 200, json: ["page": 1, "totalPages": 1, "totalResults": results.count, "results": results] as [String: Any])
        case ("GET", "person", 3) where parts[2] == "combined_credits":
            guard let personID = Int(parts[1]) else { return Response(status: 500, json: ["message": "Unable to retrieve combined credits."]) }
            return Response(status: 200, json: combinedCreditsJSON(personID))
        case ("POST", "request", 1):
            return makeRequest(request, by: user)
        case ("GET", "service", 2) where parts[1] == "radarr":
            return listRadarrServers()
        case ("GET", "service", 3) where parts[1] == "radarr":
            return radarrServerDetails(parts[2])
        case ("GET", "request", 1):
            return listRequests(request, for: user)
        case ("POST", "request", 3):
            return decide(parts[1], parts[2], by: user)
        case ("PUT", "request", 2):
            return editRequest(parts[1], request, by: user)
        case ("POST", "issue", 1):
            return reportIssue(request, by: user)
        case ("GET", "issue", 2):
            return issueDetails(parts[1], for: user)
        case ("GET", "tv", 2):
            return showDetails(parts[1])
        case ("GET", "tv", 3) where ["recommendations", "similar"].contains(parts[2]):
            return relatedShows(parts[1], parts[2])
        case ("GET", "tv", 3) where parts[2] == "ratings":
            return showRatings(parts[1])
        case ("GET", "service", 2) where parts[1] == "sonarr":
            return listSonarrServers()
        case ("GET", "service", 3) where parts[1] == "sonarr":
            return sonarrServerDetails(parts[2])
        case ("GET", "collection", 2):
            return collectionDetails(parts[1])
        case ("GET", "request", 2):
            guard let found = movieRequests.first(where: { String($0.id) == parts[1] }) else {
                return Response(status: 404, json: ["message": "Request not found."])
            }
            guard found.requestedBy == user || canViewRequests(user) else {
                return Response(status: 403, json: ["message": "You do not have permission to view this request."])
            }
            return Response(status: 200, json: requestJSON(found))
        default:
            return Response(status: 404, json: ["message": "not found"])
        }
    }

    /// Signs a Jellyfin account in, if Seerr lets it in, or one of its own: a new session, and its cookie.
    private func signIn(_ name: String, isLocal: Bool = false) -> Response {
        let isKnown = users.withLock { $0[name] != nil }
        guard isKnown || allowsNewUsers else { return Response(status: 403, json: ["message": "Access denied."]) }
        users.withLock { users in
            if users[name] == nil { users[name] = users.count + 1 }
        }
        let cookie = "s%3A\(UUID().uuidString.lowercased()).signature"
        sessions.withLock { $0[cookie] = name }
        var json = userJSON(name)
        if isLocal {
            // `/auth/local` reads only the user's identifier, email and password, so its answer names them
            // by their email address, and says nothing of Jellyfin.
            json = ["id": json["id"] ?? 0, "displayName": name, "permissions": 0, "warnings": [String]()]
        } else if !isKnown {
            // A user Seerr has just made has no display name yet.
            json["displayName"] = nil
        }
        return Response(status: 200, json: json, cookies: ["connect.sid=\(cookie); Path=/; Max-Age=2592000; HttpOnly; SameSite=Lax"])
    }

    private func makeRequest(_ request: URLRequest, by user: String) -> Response {
        guard canRequest else { return Response(status: 403, json: ["message": "You do not have permission to request movies."]) }
        // Read once: the body comes as a stream.
        let data = request.bodyData
        if let data { requestBodyStore.withLock { $0.append(data) } }
        let body = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        if let body, body["mediaType"] as? String == "tv" { return makeShowRequest(body, by: user) }
        guard let body, body["mediaType"] as? String == "movie", let tmdbID = body["mediaId"] as? Int,
            let index = movies.firstIndex(where: { $0.id == tmdbID }) else {
            return Response(status: 500, json: ["message": "Unable to request."])
        }
        // Seerr won't take a request for a blocklisted movie (`BlocklistedMediaError`).
        guard movies[index].mediaStatus != 6 else {
            return Response(status: 403, json: ["message": "This media is blocklisted."])
        }
        let is4k = body["is4k"] as? Bool ?? false
        guard !is4k || mayRequest4K(user) else {
            return Response(status: 403, json: ["message": "You do not have permission to make 4K movie requests."])
        }
        // Asked for already, here or by someone else, or on the server, in the same version.
        let active = movieRequests.contains { $0.tmdbID == tmdbID && $0.is4k == is4k && [1, 2].contains($0.status) }
        guard !active, ![2, 3, 5].contains(is4k ? movies[index].mediaStatus4k : movies[index].mediaStatus) else {
            return Response(status: 409, json: ["message": "Request for this media already exists."])
        }
        let options = requestOptions(in: body, is4k: is4k, by: user)
        let made = requestStore.withLock { requests in
            var made = MovieRequest(id: requests.count + 1, tmdbID: tmdbID, requestedBy: user, status: autoApproves ? 2 : 1, is4k: is4k)
            made.serverID = options.serverID
            made.profileID = options.profileID
            made.rootFolder = options.rootFolder
            requests.append(made)
            return made
        }
        movieStore.withLock {
            if is4k { $0[index].mediaStatus4k = autoApproves ? 3 : 2 } else { $0[index].mediaStatus = autoApproves ? 3 : 2 }
        }
        return Response(status: 201, json: requestJSON(made))
    }

    private func hasCSRFToken(_ request: URLRequest) -> Bool {
        guard let secret = cookies(in: request)["_csrf"], let token = request.value(forHTTPHeaderField: "X-XSRF-TOKEN") else { return false }
        return csrfTokens.withLock { $0[secret] } == token
    }

    private func signedIn(_ request: URLRequest) -> String? {
        guard let cookie = cookies(in: request)["connect.sid"] else { return nil }
        return sessions.withLock { $0[cookie] }
    }

    private func cookies(in request: URLRequest) -> [String: String] {
        let header = request.value(forHTTPHeaderField: "Cookie") ?? ""
        return header.split(separator: ";").reduce(into: [:]) { cookies, pair in
            let parts = pair.trimmingCharacters(in: .whitespaces).split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { cookies[parts[0]] = parts[1] }
        }
    }

    func body(of request: URLRequest) -> [String: Any]? {
        request.bodyData.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    private func movie(_ id: String) -> Movie? {
        movies.first { String($0.id) == id }
    }

    // MARK: JSON

    private func userJSON(_ name: String) -> [String: Any] {
        let id = users.withLock { $0[name] } ?? 0
        let permissions = permissionStore.withLock { $0[name] } ?? Self.requestPermission
        if localAccounts.contains(where: { $0.email.lowercased() == name }) {
            return ["id": id, "displayName": name, "userType": 2, "permissions": permissions, "requestCount": 0]
        }
        var json: [String: Any] = ["id": id, "displayName": name, "jellyfinUsername": name, "userType": 3, "permissions": permissions, "requestCount": 0]
        // Who they are on Seerr's Jellyfin server, which Seerr keeps for each Jellyfin user it signs in.
        if let account = jellyfin?.accounts.first(where: { $0.name == name }) { json["jellyfinUserId"] = account.id }
        return json
    }

    /// `MovieResult`, as Seerr lists a movie, with its media's status if Seerr has a record of it.
    func resultJSON(_ movie: Movie) -> [String: Any] {
        var json: [String: Any] = [
            "id": movie.id,
            "mediaType": "movie",
            "title": movie.title,
            "originalTitle": movie.originalTitle ?? movie.title,
            "adult": movie.adult,
            "genreIds": movie.genres.compactMap { Self.movieGenreID($0) },
            "popularity": movie.popularity,
            "posterPath": movie.posterPath ?? NSNull(),
            "backdropPath": movie.backdropPath ?? NSNull(),
        ]
        json["overview"] = movie.overview ?? ""
        json["releaseDate"] = movie.releaseDate ?? ""
        json["voteAverage"] = movie.voteAverage ?? 0
        json["voteCount"] = movie.voteCount
        json["mediaInfo"] = movie.mediaStatus == nil && movie.mediaStatus4k == nil ? nil : mediaInfoJSON(movie)
        return json
    }

    /// `MediaInfo`: Seerr's record of a movie, with what's downloading for it, as Seerr fills it in as it
    /// loads the record (empty while nothing is), and its requests where they're given, as on its details.
    private func mediaInfoJSON(_ movie: Movie, requests: [MovieRequest]? = nil) -> [String: Any] {
        var json: [String: Any] = [
            "id": Self.recordID(ofMovie: movie.id),
            "tmdbId": movie.id,
            "status": movie.mediaStatus ?? 1,
            "status4k": movie.mediaStatus4k ?? 1,
            "downloadStatus": movie.downloads.map { downloadJSON($0, of: movie) },
            "downloadStatus4k": movie.downloads4k.map { downloadJSON($0, of: movie) },
        ]
        json["requests"] = requests.map { $0.map { ["id": $0.id, "status": $0.status, "is4k": $0.is4k] as [String: Any] } }
        return json
    }

    /// `DownloadingItem`, as Seerr's download tracker keeps one from Radarr's queue.
    private func downloadJSON(_ download: Download, of movie: Movie) -> [String: Any] {
        [
            "mediaType": "movie",
            "externalId": movie.id,
            "size": download.size,
            "sizeLeft": download.sizeLeft,
            "status": "downloading",
            "timeLeft": "00:10:00",
            "estimatedCompletionTime": "2026-12-01T10:10:00.000Z",
            "title": "\(movie.title).2160p.mkv",
            "downloadId": "download-\(movie.id)",
        ]
    }

    /// `GET /person/{id}/combined_credits`, as Seerr answers it: the movies whose casts have the person
    /// `personID` in them, then those they directed, each with Seerr's record of it, leaving out adult
    /// ones, as Seerr does.
    private func combinedCreditsJSON(_ personID: Int) -> [String: Any] {
        let movies = movies.filter { !$0.adult }
        let cast = movies.flatMap { movie in
            movie.cast.enumerated().filter { Self.personID(named: $0.element) == personID }.map { index, _ in
                var json = resultJSON(movie)
                json["character"] = "Role \(index + 1)"
                json["creditId"] = "cast-\(movie.id)-\(index)"
                return json
            }
        }
        let crew = movies.filter { $0.director.map(Self.personID) == personID }.map { movie in
            var json = resultJSON(movie)
            json["job"] = "Director"
            json["department"] = "Directing"
            json["creditId"] = "crew-\(movie.id)"
            return json
        }
        return ["id": personID, "cast": cast, "crew": crew]
    }

    /// `MovieDetails`, with its media's requests, as Seerr sends them.
    /// One of a title's videos, as Seerr lists it (`RelatedVideo`).
    public struct Video: Sendable {
        /// Its ID on its site.
        public var key: String
        /// "Trailer", "Teaser", "Clip" and the like.
        public var type: String
        public var site: String

        public init(key: String, type: String = "Trailer", site: String = "YouTube") {
            self.key = key
            self.type = type
            self.site = site
        }

        var json: [String: Any] {
            [
                "url": site == "YouTube" ? "https://www.youtube.com/watch?v=\(key)" : "https://example.com/\(key)",
                "key": key, "name": "\(type) \(key)", "size": 1080, "type": type, "site": site,
            ]
        }
    }

    private func detailsJSON(_ movie: Movie) -> [String: Any] {
        var json = resultJSON(movie)
        json["relatedVideos"] = movie.videos.map(\.json)
        json["runtime"] = movie.runtime ?? 0
        json["genres"] = movie.genres.enumerated().map { ["id": $0 + 1, "name": $1] }
        json["tagline"] = ""
        json["releases"] = releasesJSON(movie)
        json["credits"] = [
            "cast": movie.cast.enumerated().map {
                ["id": Self.personID(named: $1), "name": $1, "character": "Role \($0 + 1)", "order": $0, "profilePath": "/person\($0).jpg"]
            },
            "crew": movie.director.map {
                [["id": Self.personID(named: $0), "name": $0, "job": "Director", "department": "Directing", "profilePath": NSNull()]]
            } ?? [],
        ]
        json["productionCompanies"] = [["id": 1, "name": "Studio"]]
        json["productionCountries"] = [["iso_3166_1": "US", "name": "United States of America"]]
        json["originalLanguage"] = movie.originalLanguage
        json["spokenLanguages"] = movie.spokenLanguages.map { ["iso_639_1": $0, "name": $0, "englishName": $0] }
        json["budget"] = movie.budget
        json["revenue"] = movie.revenue
        json["collection"] = collectionJSON(of: movie)
        let requests = movieRequests.filter { $0.tmdbID == movie.id }
        if movie.mediaStatus != nil || movie.mediaStatus4k != nil || !requests.isEmpty {
            json["mediaInfo"] = mediaInfoJSON(movie, requests: requests)
        }
        return json
    }

    func requestJSON(_ request: MovieRequest) -> [String: Any] {
        // A movie's media is Seerr's record of it, with what's downloading for it; a show's, with its seasons.
        let movie = request.mediaType == "movie" ? movies.first { $0.id == request.tmdbID } : nil
        let show = request.mediaType == "tv" ? shows.first { $0.id == request.tmdbID } : nil
        var media = movie.map { mediaInfoJSON($0) } ?? show.map { showMediaInfoJSON($0) } ?? ["id": request.tmdbID, "tmdbId": request.tmdbID, "status": 1]
        media["mediaType"] = request.mediaType
        let createdAt = request.createdAt.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        var json: [String: Any] = [
            "id": request.id,
            "status": request.status,
            "is4k": request.is4k,
            "type": request.mediaType,
            "media": media,
            "seasons": request.seasons.map { ["id": $0, "seasonNumber": $0, "status": request.status] },
            "seasonCount": request.seasons.count,
            "requestedBy": userJSON(request.requestedBy),
            "createdAt": createdAt,
            "updatedAt": createdAt,
        ]
        json["modifiedBy"] = request.modifiedBy.map(userJSON) ?? NSNull()
        json["serverId"] = request.serverID ?? NSNull()
        json["profileId"] = request.profileID ?? NSNull()
        json["rootFolder"] = request.rootFolder ?? NSNull()
        json["languageProfileId"] = request.languageProfileID ?? NSNull()
        json["tags"] = request.tags ?? NSNull()
        return json
    }

    // MARK: Routing

    /// Weak, so a server unregisters itself when the test that made it is done.
    fileprivate struct WeakServer: Sendable {
        weak var server: MockSeerrServer?
    }

    /// Servers by the scheme, host and port they listen on.
    fileprivate static let registry = Mutex<[String: WeakServer]>([:])

    fileprivate static func origin(of url: URL) -> String {
        "\(url.scheme ?? "")://\(url.host ?? ""):\(url.port.map(String.init) ?? "")"
    }
}

/// Delivers each request to the `MockSeerrServer` listening at its scheme, host and port, after its
/// `responseDelay`. Nothing listening there fails like a closed port.
private final class MockSeerrURLProtocol: URLProtocol, @unchecked Sendable {
    /// Set once the request is given up on, so a delayed answer isn't delivered.
    private let isStopped = Mutex(false)

    /// Only what goes to a Seerr listening, or to nothing at all: what goes to a Jellyfin server goes to its
    /// protocol, next.
    override class func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url else { return true }
        return MockSeerrServer.registry.withLock { $0[MockSeerrServer.origin(of: url)]?.server != nil } || !MockJellyfinServer.isListening(at: url)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func stopLoading() {
        isStopped.withLock { $0 = true }
    }

    override func startLoading() {
        guard let url = request.url,
            let server = MockSeerrServer.registry.withLock({ $0[MockSeerrServer.origin(of: url)]?.server }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let delay = server.responseDelay
        guard delay > .zero else {
            answer(from: server, at: url)
            return
        }
        let seconds = Double(delay.components.seconds) + Double(delay.components.attoseconds) / 1e18
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { [self] in
            guard !isStopped.withLock({ $0 }) else { return }
            answer(from: server, at: url)
        }
    }

    private func answer(from server: MockSeerrServer, at url: URL) {
        do {
            let response = try server.respond(to: request)
            var headers: [String: String] = [:]
            let body: Data
            if let json = response.json {
                body = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
                headers["Content-Type"] = "application/json; charset=utf-8"
            } else {
                body = Data((response.html ?? "").utf8)
                headers["Content-Type"] = "text/html"
            }
            if !response.cookies.isEmpty {
                headers["Set-Cookie"] = response.cookies.joined(separator: ", ")
            }
            let http = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}
