import Foundation

/// Talks to Seerr (`/api/v1`): finds it at an address, signs someone in with a Jellyfin account or one of
/// Seerr's own and out again, and, signed in, asks what it suggests and requests movies
/// (`SeerrClient+Movies.swift`).
///
/// Each person signs in with an account of their own, never with Seerr's API key, so whatever they ask
/// for is theirs in Seerr. Seerr keeps them signed in with a session cookie, which each request carries
/// itself: the client keeps no cookies of its own, so profiles' sessions never mix.
public struct SeerrClient: Sendable {
    private let makeSessionConfiguration: @Sendable () -> URLSessionConfiguration

    public init() {
        self.init(sessionConfiguration: { .default })
    }

    /// Lets tests route requests through a stub `URLProtocol`.
    package init(sessionConfiguration: @escaping @Sendable () -> URLSessionConfiguration) {
        makeSessionConfiguration = sessionConfiguration
    }

    /// The port Seerr serves HTTP on unless it's been changed.
    public static let defaultHTTPPort = 5055

    /// How long checking an address waits for an answer, so one that silently drops connections fails
    /// in seconds rather than a minute.
    static let validationTimeout: TimeInterval = 10

    // MARK: Finding Seerr

    /// Finds Seerr at a typed address: as it is, with a scheme, else over HTTPS and then over HTTP, on
    /// port 5055 unless it names one, as Jellyfin's addresses are tried. The first that's Seerr wins.
    ///
    /// - Throws: `SeerrError.notSeerr` if something answered at one of them but none is Seerr, else
    ///   `.unreachable`; `CancellationError` if the task is cancelled.
    public func validateServer(at address: String) async throws -> SeerrServer {
        let candidates = Self.candidates(for: address)
        guard !candidates.isEmpty else { throw SeerrError.unreachable }
        var failure = SeerrError.unreachable
        for url in candidates {
            do {
                return try await validateServer(at: url)
            } catch SeerrError.notSeerr {
                failure = .notSeerr
            } catch SeerrError.unreachable {
                continue
            }
        }
        throw failure
    }

    /// Checks that `url` is Seerr, from its status, which needs no sign-in.
    ///
    /// - Throws: `SeerrError.notSeerr` or `.unreachable`; `CancellationError` if the task is cancelled.
    public func validateServer(at url: URL) async throws -> SeerrServer {
        let (data, response) = try await send(request("status", on: url), on: url, timeout: Self.validationTimeout)
        guard response.statusCode == 200, let status = try? JSONDecoder().decode(SeerrAPI.Status.self, from: data) else {
            throw SeerrError.notSeerr
        }
        return SeerrServer(url: url, version: status.version)
    }

    /// The URLs a typed address could stand for, most likely first: none if it can't be one.
    static func candidates(for address: String) -> [URL] {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return [] }
        if text.contains("://") {
            guard let components = URLComponents(string: text), let scheme = components.scheme?.lowercased(),
                ["http", "https"].contains(scheme) else {
                return []
            }
            return [url(scheme: scheme, port: components.port, from: components)].compactMap { $0 }
        }
        guard let components = URLComponents(string: "https://" + text) else { return [] }
        return [
            url(scheme: "https", port: components.port, from: components),
            url(scheme: "http", port: components.port ?? defaultHTTPPort, from: components),
        ].compactMap { $0 }
    }

    /// Seerr's URL: the typed host and path with `scheme` and `port`, without a query, a fragment or a
    /// trailing slash.
    private static func url(scheme: String, port: Int?, from typed: URLComponents) -> URL? {
        guard let host = typed.host, !host.isEmpty else { return nil }
        var path = typed.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.port = port
        components.path = path
        return components.url
    }

    // MARK: Signing in and out

    /// Signs someone in with their Jellyfin account through Jellyfin's Quick Connect, with no password:
    /// Seerr starts a Quick Connect sign-in on its Jellyfin server and gives its code, `authorize` enters
    /// the code on Jellyfin as them (`JellyfinServerClient.authorizeQuickConnect`), and Seerr then signs
    /// in as whoever authorized it. Seerr has had this since 3.4.
    ///
    /// - Throws: `SeerrError.quickConnectUnavailable` if Seerr can't start one or it isn't authorized,
    ///   such as when Seerr is older, isn't set up with Jellyfin, or goes with another Jellyfin server;
    ///   `.accessDenied` if Seerr doesn't let the account in; `.unreachable` or `.serverError`; what
    ///   `authorize` throws; `CancellationError` if the task is cancelled.
    public func signIn(to server: SeerrServer, authorizingWith authorize: @Sendable (_ code: String) async throws -> Void) async throws -> SeerrSession {
        let (started, startResponse) = try await send(post("auth/jellyfin/quickconnect/initiate", on: server.url), on: server.url)
        switch startResponse.statusCode {
        case 200:
            break
        case 403, 404, 405, 500:
            // No such route before 3.4; 403 when Seerr isn't set up with Jellyfin; 500 when its Jellyfin
            // server has Quick Connect off.
            throw SeerrError.quickConnectUnavailable
        default:
            throw SeerrError.serverError(statusCode: startResponse.statusCode)
        }
        guard let quickConnect = try? JSONDecoder().decode(SeerrAPI.QuickConnect.self, from: started) else {
            throw SeerrError.serverError(statusCode: startResponse.statusCode)
        }
        try await authorize(quickConnect.code)
        let body = try JSONEncoder().encode(["secret": quickConnect.secret])
        let (data, response) = try await send(post("auth/jellyfin/quickconnect/authenticate", on: server.url, body: body), on: server.url)
        switch response.statusCode {
        case 200:
            return try session(on: server, user: data, response: response)
        case 403 where Self.failure(in: data)?.message == SeerrAPI.accessDenied:
            throw SeerrError.accessDenied
        case 401, 403, 500:
            throw SeerrError.quickConnectUnavailable
        default:
            throw SeerrError.serverError(statusCode: response.statusCode)
        }
    }

    /// Signs someone in with their Jellyfin username and password, which go to Seerr once and aren't
    /// kept: for when Quick Connect can't, such as on a Seerr older than 3.4, or for an account that
    /// isn't signed in on this device.
    ///
    /// - Throws: `SeerrError.wrongPassword`, `.accessDenied`, `.jellyfinSignInOff`, `.unreachable` or
    ///   `.serverError`; `CancellationError` if the task is cancelled.
    public func signIn(to server: SeerrServer, username: String, password: String) async throws -> SeerrSession {
        let body = try JSONEncoder().encode(["username": username, "password": password])
        let (data, response) = try await send(post("auth/jellyfin", on: server.url, body: body), on: server.url)
        let failure = Self.failure(in: data)
        switch response.statusCode {
        case 200:
            return try session(on: server, user: data, response: response)
        case 401:
            throw SeerrError.wrongPassword
        case 403:
            throw SeerrError.accessDenied
        case 500 where failure?.error == SeerrAPI.jellyfinSignInOff:
            throw SeerrError.jellyfinSignInOff
        default:
            // A wrong password can come back as Jellyfin's own status, with Seerr's word for it.
            if failure?.message == SeerrAPI.invalidCredentials { throw SeerrError.wrongPassword }
            throw SeerrError.serverError(statusCode: response.statusCode)
        }
    }

    /// Signs someone in with one of Seerr's own accounts, by its email address and password
    /// (`POST /auth/local`), which go to Seerr once and aren't kept. Seerr reads the address in
    /// lowercase, and turns away an address it doesn't know as it does a wrong password.
    ///
    /// - Throws: `SeerrError.wrongPassword`, `.localSignInOff`, `.unreachable` or `.serverError`;
    ///   `CancellationError` if the task is cancelled.
    public func signIn(to server: SeerrServer, email: String, password: String) async throws -> SeerrSession {
        let body = try JSONEncoder().encode(["email": email, "password": password])
        let (data, response) = try await send(post("auth/local", on: server.url, body: body), on: server.url)
        switch response.statusCode {
        case 200:
            return try session(on: server, user: data, response: response)
        case 403:
            throw SeerrError.wrongPassword
        case 500 where Self.failure(in: data)?.error == SeerrAPI.localSignInOff:
            throw SeerrError.localSignInOff
        default:
            throw SeerrError.serverError(statusCode: response.statusCode)
        }
    }

    /// Who's signed in, as Seerr has them now, which checks Seerr still accepts the session.
    ///
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`; `CancellationError` if the
    ///   task is cancelled.
    public func user(of session: SeerrSession) async throws -> SeerrUser {
        let user = try await value(SeerrAPI.User.self, of: request("auth/me", on: session.server.url), session: session)
        return SeerrUser(id: user.id, name: user.name ?? session.user.name)
    }

    /// Ends the session on Seerr. One through the media server has nothing to end.
    ///
    /// - Throws: `SeerrError.unreachable` or `.serverError`; `CancellationError` if the task is
    ///   cancelled.
    public func signOut(_ session: SeerrSession) async throws {
        guard !session.isThroughServer else { return }
        let (_, response) = try await send(post("auth/logout", on: session.server.url), on: session.server.url, session: session)
        guard (200..<300).contains(response.statusCode) else { throw SeerrError.serverError(statusCode: response.statusCode) }
    }

    /// The session Seerr started for a sign-in: who it signed in, which account that is, and its session
    /// cookie.
    private func session(on server: SeerrServer, user data: Data, response: HTTPURLResponse) throws -> SeerrSession {
        guard let user = try? JSONDecoder().decode(SeerrAPI.User.self, from: data),
            let cookie = Self.cookies(in: response)[SeerrAPI.sessionCookie] else {
            throw SeerrError.serverError(statusCode: response.statusCode)
        }
        let account = user.jellyfinUserId.flatMap { $0.isEmpty ? nil : SeerrSession.Account.jellyfin(userID: $0) } ?? .local
        return SeerrSession(server: server, user: SeerrUser(id: user.id, name: user.name ?? ""), account: account, cookie: cookie)
    }

    // MARK: Through the media server

    /// Where a media server at `url` passes Seerr's API on through Portfolio's plugin: under
    /// `/Portfolio/Seerr`, as Seerr itself has it under its own address (`api/v1`).
    public static func throughServerURL(of url: URL) -> URL {
        url.appending(path: "Portfolio/Seerr")
    }

    /// Whether the media server at `url` reaches Seerr for whoever `authorization` signs in to it, through
    /// Portfolio's plugin, and as which Seerr account: their own, which the plugin finds, or gives them
    /// if its admin has it do so. It asks who they are (`/auth/me`), then Seerr's version (`/status`).
    ///
    /// - Parameter authorization: the `Authorization` header Jellyfin reads, with their access token.
    /// - Returns: `.none` from a server without the plugin, or whose admin hasn't set a Seerr up there,
    ///   which answer 404; `.noAccount` if Seerr has no account for them, and gives them none.
    /// - Throws: `SeerrError.signedOut` if the server doesn't take the sign-in; `.unreachable` if the
    ///   server, or Seerr behind it, can't be reached; `.serverError`; `CancellationError` if the task is
    ///   cancelled.
    public func seerr(throughServerAt url: URL, authorization: String) async throws -> SeerrThroughServer {
        let base = Self.throughServerURL(of: url)
        let probe = SeerrSession.throughServer(
            SeerrServerAccount(user: SeerrUser(id: 0, name: ""), version: ""),
            at: url,
            authorization: authorization,
            jellyfinUserID: ""
        )
        let (data, response) = try await send(request("auth/me", on: base), on: base, session: probe)
        switch response.statusCode {
        case 200:
            break
        case 404:
            return .none
        case 401:
            throw SeerrError.signedOut
        case 403 where Self.failure(in: data)?.error == SeerrAPI.noAccountThroughServer:
            return .noAccount
        case 502:
            throw SeerrError.unreachable
        default:
            throw SeerrError.serverError(statusCode: response.statusCode)
        }
        guard let user = try? JSONDecoder().decode(SeerrAPI.User.self, from: data) else {
            throw SeerrError.serverError(statusCode: response.statusCode)
        }
        async let settings = try? value(SeerrAPI.PublicSettings.self, of: request("settings/public", on: base), session: probe)
        let status = try await value(SeerrAPI.Status.self, of: request("status", on: base), session: probe)
        return .account(SeerrServerAccount(
            user: SeerrUser(id: user.id, name: user.name ?? ""),
            version: status.version,
            address: await settings.flatMap { Self.applicationAddress($0.applicationUrl) }
        ))
    }

    /// Seerr's Application URL, as its settings have it, if it's an address: empty unless its admin set
    /// one.
    static func applicationAddress(_ text: String?) -> URL? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty,
              let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host() != nil else { return nil }
        return url
    }

    // MARK: Requests

    /// A GET of `path` under Seerr's API at `url`.
    func request(_ path: String, on url: URL, query: [URLQueryItem] = []) -> URLRequest {
        var endpoint = url.appending(path: "api/v1").appending(path: path)
        if !query.isEmpty { endpoint.append(queryItems: query) }
        var request = URLRequest(url: endpoint)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// A POST of `body`, as JSON, to `path`. Seerr checks each body against its spec, so one that has
    /// none sends none.
    func post(_ path: String, on url: URL, body: Data? = nil) -> URLRequest {
        var request = request(path, on: url)
        request.httpMethod = "POST"
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    /// A PUT of `body`, as JSON, to `path`.
    func put(_ path: String, on url: URL, body: Data) -> URLRequest {
        var request = post(path, on: url, body: body)
        request.httpMethod = "PUT"
        return request
    }

    /// What a signed-in request answers, as `Value`.
    ///
    /// - Throws: `SeerrError.signedOut`, `.notAllowed`, `.unreachable` or `.serverError`;
    ///   `CancellationError` if the task is cancelled.
    func value<Value: Decodable>(_ type: Value.Type, of request: URLRequest, session: SeerrSession) async throws -> Value {
        let answer = try await answer(to: request, session: session)
        return try Self.decoded(Value.self, from: answer)
    }

    /// What a signed-in request answers, as it came, with its status, which says it went well.
    ///
    /// - Throws: `SeerrError.signedOut`, `.notAllowed`, `.unreachable` or `.serverError`;
    ///   `CancellationError` if the task is cancelled.
    func answer(to request: URLRequest, session: SeerrSession) async throws -> (data: Data, status: Int) {
        let (data, response) = try await send(request, on: session.server.url, session: session)
        guard (200..<300).contains(response.statusCode) else { throw Self.failure(status: response.statusCode, data: data) }
        return (data, response.statusCode)
    }

    /// An answer that went well, read as `Value`.
    ///
    /// - Throws: `SeerrError.serverError` if it doesn't read as one.
    static func decoded<Value: Decodable>(_ type: Value.Type, from answer: (data: Data, status: Int)) throws -> Value {
        do {
            return try JSONDecoder().decode(Value.self, from: answer.data)
        } catch {
            throw SeerrError.serverError(statusCode: answer.status)
        }
    }

    /// Why a signed-in request failed. Seerr turns away a request from nobody signed in with 403, as it
    /// does one it doesn't allow, but says so under `error` rather than `message`.
    static func failure(status: Int, data: Data) -> SeerrError {
        let failure = failure(in: data)
        switch status {
        case 401:
            return .signedOut
        case 403 where failure?.message == nil:
            return .signedOut
        case 403:
            return .notAllowed(failure?.message)
        case 409:
            return .alreadyRequested
        case 502 where failure?.error == SeerrAPI.seerrUnavailableThroughServer:
            return .unreachable
        default:
            return .serverError(statusCode: status)
        }
    }

    static func failure(in data: Data) -> SeerrAPI.Failure? {
        try? JSONDecoder().decode(SeerrAPI.Failure.self, from: data)
    }

    /// Sends `request` to Seerr at `server`, signed in as `session` if given. A POST or PUT first asks
    /// Seerr for a CSRF token, which it needs while Seerr's CSRF protection is on (Settings › Network):
    /// Seerr then sets a secret in one cookie and a token in another on every answer, and takes a request
    /// that changes something only if it sends the secret back with the token in a header. Off, as it is
    /// unless someone turns it on, there's none, and the request goes as it is.
    ///
    /// - Throws: `SeerrError.unreachable`; `CancellationError` if the task is cancelled.
    func send(_ request: URLRequest, on server: URL, session: SeerrSession? = nil, timeout: TimeInterval? = nil) async throws -> (Data, HTTPURLResponse) {
        var request = request
        // Through the media server, its own sign-in goes with each request, and the plugin sees to
        // Seerr's cookies and CSRF tokens itself.
        if let authorization = session?.serverAuthorization {
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
            return try await load(request, timeout: timeout)
        }
        var cookies: [String: String] = [:]
        if let session { cookies[SeerrAPI.sessionCookie] = session.cookie }
        // Seerr's CSRF protection covers every request that changes something.
        if let method = request.httpMethod, method != "GET", method != "HEAD" {
            let (_, status) = try await load(self.request("status", on: server), timeout: timeout)
            let csrf = Self.cookies(in: status)
            if let secret = csrf[SeerrAPI.csrfSecretCookie], let token = csrf[SeerrAPI.csrfTokenCookie] {
                cookies[SeerrAPI.csrfSecretCookie] = secret
                request.setValue(token, forHTTPHeaderField: SeerrAPI.csrfHeader)
            }
        }
        if !cookies.isEmpty {
            request.setValue(cookies.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), forHTTPHeaderField: "Cookie")
        }
        return try await load(request, timeout: timeout)
    }

    private func load(_ request: URLRequest, timeout: TimeInterval?) async throws -> (Data, HTTPURLResponse) {
        let configuration = makeSessionConfiguration()
        // Each request carries its own cookies, so no session's leak into another's.
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        if let timeout { configuration.timeoutIntervalForRequest = timeout }
        let urlSession = URLSession(configuration: configuration)
        defer { urlSession.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw SeerrError.serverError(statusCode: nil) }
            return (data, response)
        } catch let error as URLError {
            throw error.code == .cancelled ? CancellationError() : SeerrError.unreachable
        }
    }

    /// The cookies an answer sets, by name.
    static func cookies(in response: HTTPURLResponse) -> [String: String] {
        guard let url = response.url else { return [:] }
        let headers = response.allHeaderFields.reduce(into: [String: String]()) { headers, field in
            if let name = field.key as? String, let value = field.value as? String { headers[name] = value }
        }
        return HTTPCookie.cookies(withResponseHeaderFields: headers, for: url).reduce(into: [:]) { $0[$1.name] = $1.value }
    }
}

extension SeerrAPI {
    /// Seerr's session cookie.
    static let sessionCookie = "connect.sid"
    /// The cookie holding the secret behind Seerr's CSRF tokens, and the one holding a token, which goes
    /// back in the header.
    static let csrfSecretCookie = "_csrf"
    static let csrfTokenCookie = "XSRF-TOKEN"
    static let csrfHeader = "X-XSRF-TOKEN"
    /// What Seerr says when it doesn't let an account sign in, and when Jellyfin turned the password
    /// down (`ApiErrorCode.InvalidCredentials`).
    static let accessDenied = "Access denied."
    static let invalidCredentials = "INVALID_CREDENTIALS"
    /// What Seerr answers, under `error`, while someone who runs it has turned off signing in with
    /// Jellyfin (Settings › Users › Enable Jellyfin Sign-In), and with its own accounts' email addresses
    /// (Enable Local Sign-In).
    static let jellyfinSignInOff = "Jellyfin login is disabled"
    static let localSignInOff = "Password sign-in is disabled."
    /// What Portfolio's plugin answers, under `error`, for someone Seerr has no account for, who wasn't
    /// given one.
    static let noAccountThroughServer = "NoSeerrAccount"
    /// What it answers, under `error`, when it can't reach Seerr.
    static let seerrUnavailableThroughServer = "SeerrUnavailable"
}
