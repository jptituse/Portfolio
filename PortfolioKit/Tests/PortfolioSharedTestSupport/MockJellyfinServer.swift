import Foundation
import Synchronization

/// An in-process stand-in for a Jellyfin server, for unit tests.
///
/// It answers the endpoints the client uses with responses shaped like a real server's, checks
/// credentials against its accounts, tracks the access tokens it issued, and records every request.
/// Requests never leave the process: `MockJellyfinServer.sessionConfiguration` routes each one to the
/// server listening at its scheme, host and port. Each instance gets its own host unless it's given
/// a URL, so tests can run in parallel.
public final class MockJellyfinServer: Sendable {
    public struct Account: Sendable {
        public var name: String
        public var password: String
        /// Hidden from the server's sign-in screen, so it isn't in `/Users/Public`.
        public var isHidden: Bool
        /// The account's picture, if it has one.
        public var imageTag: String?
        /// The languages it prefers to play audio and subtitles in, by ISO 639-2 code.
        public var audioLanguage: String?
        public var subtitleLanguage: String?
        /// Whether it may have the server find and download subtitles (`Policy.EnableSubtitleManagement`),
        /// which Jellyfin's dashboard leaves off unless an admin turns it on.
        public var managesSubtitles = false
        public var id = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")

        public init(name: String, password: String, isHidden: Bool = false, imageTag: String? = nil) {
            self.name = name
            self.password = password
            self.isHidden = isHidden
            self.imageTag = imageTag
        }
    }

    /// An item in the server's libraries.
    public struct Item: Sendable {
        public var name: String
        /// The Jellyfin item type, such as `Movie` or `Series`.
        public var type: String
        /// The tags of the item's images by Jellyfin image type, such as `Primary` or `Thumb`.
        public var imageTags: [String: String]
        public var backdropTags: [String]
        /// The shape of its primary image, width over height.
        public var primaryImageAspectRatio: Double?
        /// The library it's in, if any.
        public var libraryID: String?
        /// The collections it's in (`BoxSet` items), by their identifiers: each lists it among its items,
        /// as a library does (`parentId`).
        public var collectionIDs: [String] = []
        /// What it's about, sent where `fields` asks for `Overview`, as Jellyfin does.
        public var overview: String?
        public var genres: [String]
        public var runtimeMinutes: Int?
        /// How far the user has watched it, in minutes. Anything above zero puts it among the items to
        /// resume.
        public var watchedMinutes = 0
        /// When the user last started playing it.
        public var lastPlayed: Date?
        /// Whether the user has watched it to the end.
        public var isPlayed = false
        /// How many times the user has played it.
        public var playCount = 0
        /// Whether the user likes it: one of their favorites.
        public var isFavorite = false
        /// Its audience score, out of 10.
        public var communityRating: Double?
        /// Where it is, as Jellyfin says, such as `FileSystem` or `Virtual`, if the server says.
        public var locationType: String?
        /// Whether it's the next episode of a show the user is watching.
        public var isNextUp = false
        public var seriesName: String?
        public var seriesID: String?
        public var seasonNumber: Int?
        public var seasonName: String?
        public var episodeNumber: Int?
        /// Whether the server would send its default version as it is to a client that plays it.
        public var isDirectlyPlayable = true
        /// Why the server won't send it as it is when it isn't directly playable, as Jellyfin names its
        /// reasons.
        public var transcodeReasons = ["ContainerNotSupported"]
        /// Whether the server would make a stream of it for a client, when it can't send it as it is.
        public var isTranscodable = true
        /// Its default version's streams, numbered as Jellyfin numbers them: files beside it first.
        public var streams = Stream.samples
        /// The audio stream the server picks for the user, else the one marked default.
        public var defaultAudioStream: Int?
        /// The subtitles the server picks for the user, if any.
        public var defaultSubtitleStream: Int?
        /// Its default version's bitrate, in bits per second.
        public var bitrate = 20_000_000
        /// Its cast and crew, in order.
        public var people: [Person] = []
        public var studios: [String] = []
        /// The items the server finds like it, by their identifiers, most alike first.
        public var similar: [String] = []
        /// The trickplay pictures the server has made of its default version, at each width.
        public var trickplay: [TrickplaySize] = []
        /// When it came out, or a show first aired, and the year it was made.
        public var premiereDate: Date?
        public var productionYear: Int?
        /// The parts of it the server has marked, such as its intro, in the order it lists them.
        public var segments: [Segment] = []
        /// Its ID on The Movie Database, among its provider IDs, if it has one.
        public var tmdbID: Int?
        /// Its extras, such as its trailers and clips, in the order the server lists them.
        public var extras: [Extra] = []
        /// When it was added to the server (`DateCreated`), and for a show or season, when its newest
        /// episode was (`DateLastMediaAdded`). The latest items are listed in the order of `items`.
        public var dateAdded: Date?
        public var dateLastMediaAdded: Date?
        public var id = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")

        public init(
            name: String,
            type: String = "Movie",
            imageTags: [String: String] = [:],
            backdropTags: [String] = [],
            primaryImageAspectRatio: Double? = nil,
            libraryID: String? = nil,
            genres: [String] = []
        ) {
            self.name = name
            self.type = type
            self.imageTags = imageTags
            self.backdropTags = backdropTags
            self.primaryImageAspectRatio = primaryImageAspectRatio
            self.libraryID = libraryID
            self.genres = genres
        }
    }

    /// One of an item's extras, a video of its own: a trailer, a clip, a featurette and so on, by
    /// Jellyfin's `ExtraType`.
    public struct Extra: Sendable {
        public var name: String
        /// `Trailer`, `Clip`, `Featurette`, `BehindTheScenes` and the like.
        public var extraType: String
        public var id = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        /// The languages of its subtitle files beside it, such as the captions Portfolio's plugin fetches
        /// with a trailer (`Trailer.spa.srt`), each a text subtitle stream of its version, in order, from
        /// index 1 (its picture is 0).
        public var subtitleLanguages: [String] = []

        public init(name: String, extraType: String, subtitleLanguages: [String] = []) {
            self.name = name
            self.extraType = extraType
            self.subtitleLanguages = subtitleLanguages
        }
    }

    /// Portfolio's own plugin on the server, as a test sets it up: whether its admin has trailer streams
    /// on, how far along each trailer it's asked to get ready is, by YouTube video ID ("Preparing"
    /// unless a test says), and the Seerr its admin set up, if any, which it passes the routes Portfolio
    /// asks on to (`/Portfolio/Seerr/api/v1/…`) as each person's own Seerr account, giving them one if
    /// Seerr hasn't, but for those it has none for and can't give one (`usersWithoutSeerrAccounts`, by
    /// username). With a Seerr, it checks titles (`POST /Portfolio/Seerr/Checks`, unless `checksTitles`
    /// says otherwise): every title clean and every movie out at home, but those a test names
    /// (`adultTitles`, `moviesNotOutAtHome`), and nothing said of those it names as unknown
    /// (`uncheckedTitles`).
    public struct PortfolioPlugin: Sendable {
        public var streamsTrailers: Bool
        public var trailerStates: [String: String]
        public var seerr: MockSeerrServer?
        public var usersWithoutSeerrAccounts: Set<String>
        /// Whether it checks titles: whenever it has a Seerr, unless a test says.
        public var checksTitles: Bool?
        public var adultTitles: Set<CheckedTitle>
        /// Movies its checks say aren't out at home, by TMDb ID.
        public var moviesNotOutAtHome: Set<Int>
        public var uncheckedTitles: Set<CheckedTitle>
        /// The rows it ranks and places for Home, in order, the same for everyone; nil if it doesn't
        /// (no `HomeRows` among its features).
        public var homeRows: [HomeRow]?

        public init(
            streamsTrailers: Bool = true,
            trailerStates: [String: String] = [:],
            seerr: MockSeerrServer? = nil,
            usersWithoutSeerrAccounts: Set<String> = [],
            checksTitles: Bool? = nil,
            adultTitles: Set<CheckedTitle> = [],
            moviesNotOutAtHome: Set<Int> = [],
            uncheckedTitles: Set<CheckedTitle> = [],
            homeRows: [HomeRow]? = nil
        ) {
            self.streamsTrailers = streamsTrailers
            self.trailerStates = trailerStates
            self.seerr = seerr
            self.usersWithoutSeerrAccounts = usersWithoutSeerrAccounts
            self.checksTitles = checksTitles
            self.adultTitles = adultTitles
            self.moviesNotOutAtHome = moviesNotOutAtHome
            self.uncheckedTitles = uncheckedTitles
            self.homeRows = homeRows
        }

        /// One of Home's rows as the plugin sends it (`GET /Portfolio/Home/Rows`): its kind and what it's
        /// named for as the plugin's `HomeRowKind` and `HomeRowReason` name them, the collection it's of,
        /// by its item's ID, and its titles, the server's by their items' IDs and Seerr's as Seerr lists
        /// them.
        public struct HomeRow: Sendable {
            public enum Title: Sendable {
                case item(String)
                /// A show listed among the latest for a season just added to it.
                case newSeason(String)
                /// A movie or show beyond the server, by its TMDb ID and title.
                case seerrMovie(tmdbID: Int, title: String)
                case seerrShow(tmdbID: Int, name: String)
            }

            public var id: String
            public var kind: String
            public var name: String?
            public var reason: String?
            public var collectionID: String?
            public var titles: [Title]

            public init(id: String, kind: String, name: String? = nil, reason: String? = nil, collectionID: String? = nil, titles: [Title]) {
                self.id = id
                self.kind = kind
                self.name = name
                self.reason = reason
                self.collectionID = collectionID
                self.titles = titles
            }
        }

        /// Whether it checks titles.
        var offersTitleChecks: Bool { checksTitles ?? (seerr != nil) }

        /// A title its checks are asked about, by kind ("Movie" or "Show") and TMDb ID.
        public struct CheckedTitle: Hashable, Sendable {
            public let kind: String
            public let tmdbID: Int

            public static func movie(_ id: Int) -> CheckedTitle { CheckedTitle(kind: "Movie", tmdbID: id) }
            public static func show(_ id: Int) -> CheckedTitle { CheckedTitle(kind: "Show", tmdbID: id) }
        }

        /// Whether the plugin passes `method` of Seerr's route `path` on, as it does only those Portfolio
        /// asks: none of signing in or out, Seerr's settings but its public ones, or its users.
        static func passesOn(_ method: String, _ path: String) -> Bool {
            let first = path.split(separator: "/").first.map(String.init) ?? ""
            switch method {
            case "GET": return !["user", "settings", "auth"].contains(first) || ["settings/public", "auth/me"].contains(path)
            case "POST": return path == "request" || path == "issue" || path.hasSuffix("/approve") || path.hasSuffix("/decline")
            case "PUT": return first == "request" && path != "request"
            default: return false
            }
        }
    }

    /// Whether a mock server listens at `url`'s scheme, host and port.
    static func isListening(at url: URL) -> Bool {
        registry.withLock { $0[origin(of: url)]?.server != nil }
    }

    /// Trickplay pictures of an item at one width, as Jellyfin describes them: each picture's size, how
    /// many across and down each tile, how many in all, and how many milliseconds apart.
    public struct TrickplaySize: Sendable {
        public var width: Int
        public var height: Int
        public var tileWidth = 10
        public var tileHeight = 10
        public var count: Int
        public var interval = 10_000

        public init(width: Int, height: Int, count: Int) {
            self.width = width
            self.height = height
            self.count = count
        }
    }

    /// A part of an item the server has marked, as Jellyfin lists it: its type, such as `Intro` or
    /// `Outro`, and where it starts and ends, in seconds.
    public struct Segment: Sendable {
        public var type: String
        public var start: Double
        public var end: Double

        public init(type: String, start: Double, end: Double) {
            self.type = type
            self.start = start
            self.end = end
        }
    }

    /// Someone credited on an item.
    public struct Person: Sendable {
        public var name: String
        /// The Jellyfin person type, such as `Actor` or `Director`.
        public var type: String
        /// The character an actor plays, or a crew member's job.
        public var role: String?
        public var imageTag: String?
        /// What their own item (`/Items/{id}`) says of them: their biography, when they were born and
        /// died, and where they were born.
        public var overview: String?
        public var birthDate: Date?
        public var deathDate: Date?
        public var birthplace: String?
        /// Their TMDb ID, among their `ProviderIds`, if the server knows it.
        public var tmdbID: Int?
        public var id = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")

        public init(name: String, type: String = "Actor", role: String? = nil, imageTag: String? = nil) {
            self.name = name
            self.type = type
            self.role = role
            self.imageTag = imageTag
        }
    }

    /// One of an item's streams.
    public struct Stream: Sendable {
        public enum Kind: String, Sendable {
            case video = "Video"
            case audio = "Audio"
            case subtitle = "Subtitle"
        }

        public var index: Int
        public var kind: Kind
        public var title: String
        public var language: String?
        public var codec: String
        public var isDefault: Bool
        /// In a file of its own, beside the media.
        public var isExternal: Bool
        /// Subtitles drawn as text, rather than pictures.
        public var isText: Bool
        /// Where a file of its own is, on the server.
        public var path: String?

        public init(index: Int, kind: Kind, title: String, language: String? = nil, codec: String, isDefault: Bool = false, isExternal: Bool = false, isText: Bool = true, path: String? = nil) {
            self.index = index
            self.kind = kind
            self.title = title
            self.language = language
            self.codec = codec
            self.isDefault = isDefault
            self.isExternal = isExternal
            self.isText = isText
            self.path = path
        }

        /// A film's streams: subtitles in files of their own (as text, and as pictures), then the file's
        /// own video, two audio tracks and two subtitle tracks (as text, and as pictures).
        public static let samples = [
            Stream(index: 0, kind: .subtitle, title: "English - SDH - SRT - External", language: "eng", codec: "srt", isExternal: true, path: "/media/Film/Film.eng.sdh.srt"),
            Stream(index: 1, kind: .subtitle, title: "French - PGSSUB - External", language: "fre", codec: "PGSSUB", isExternal: true, isText: false, path: "/media/Film/Film.fre.sup"),
            Stream(index: 2, kind: .video, title: "4K HEVC Dolby Vision", codec: "hevc"),
            Stream(index: 3, kind: .audio, title: "English - Dolby Digital+ - 5.1 - Default", language: "eng", codec: "eac3", isDefault: true),
            Stream(index: 4, kind: .audio, title: "Spanish - AAC - Stereo", language: "spa", codec: "aac"),
            Stream(index: 5, kind: .subtitle, title: "English - SUBRIP", language: "eng", codec: "subrip"),
            Stream(index: 6, kind: .subtitle, title: "Spanish - PGSSUB", language: "spa", codec: "PGSSUB", isText: false),
        ]
    }

    /// One of the user's libraries.
    public struct Library: Sendable {
        public var name: String
        /// The Jellyfin collection type, such as `movies` or `tvshows`, or nil for a mixed library.
        public var collectionType: String?
        public var id = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")

        public init(name: String, collectionType: String?) {
            self.name = name
            self.collectionType = collectionType
        }
    }

    /// How the server responds.
    public enum Behavior: Sendable {
        /// Behaves like a working Jellyfin server.
        case jellyfin
        /// Nothing is listening: every request fails to connect.
        case offline
        /// Some other web server: every request gets this status and an HTML page.
        case otherWebServer(status: Int)
        /// A Jellyfin server that fails every request with this status.
        case failing(status: Int)
    }

    /// Where the server listens. Its scheme, host and port are all it answers on.
    public let url: URL
    public let id: String
    public let name: String
    public let version: String
    public let productName: String
    public let accounts: [Account]
    public let behavior: Behavior
    /// The branding the admin set: a sign-in message, and whether the splash image is on.
    public let loginDisclaimer: String?
    public let splashscreenEnabled: Bool
    /// Whether the server hosts its web client, whose manifest lists the server's icons.
    public let hostsWebClient: Bool
    /// The user's libraries, in order.
    public let libraries: [Library]
    /// The items in its libraries, most recently added first. A test can change them, as if someone
    /// added something.
    public var items: [Item] {
        get { itemStore.withLock { $0 } }
        set { itemStore.withLock { $0 = newValue } }
    }
    /// What it sends for any image it has. A real PNG unless a test says otherwise.
    public let imageData: Data
    /// The libraries the user has left out of their latest items.
    public let librariesLeftOutOfLatest: [String]
    /// Whether the dashboard has Quick Connect on, as it is unless an admin turns it off.
    public let isQuickConnectEnabled: Bool

    private let recorded = Mutex<[URLRequest]>([])
    private let playedMarks = Mutex<[(item: String, isWatched: Bool)]>([])
    /// The items marked watched or not, in order (`/UserPlayedItems`).
    public var marksWatched: [(item: String, isWatched: Bool)] {
        playedMarks.withLock { $0 }
    }
    /// Quick Connect sign-ins under way, by their secret: each one's code, and the account that
    /// authorized it, once one has.
    private let quickConnects = Mutex<[String: (code: String, account: Account?)]>([:])
    private let playbackInfoBodies = Mutex<[Data]>([])
    private let reports = Mutex<[PlaybackReport]>([])
    private let playSessions = Mutex(0)
    private let stoppedSessions = Mutex<[String]>([])
    private let capabilityReports = Mutex<[Data]>([])
    private let plugin = Mutex<PortfolioPlugin?>(nil)
    private let trailerPreparations = Mutex<[String]>([])
    private let titleCheckAsks = Mutex<[[PortfolioPlugin.CheckedTitle]]>([])
    private let itemStore: Mutex<[Item]>
    /// What the server's subtitle providers find, and what's been downloaded (`MockJellyfinServer+Subtitles.swift`).
    let subtitleStore = Mutex(SubtitleStore())
    /// Names and picture tags accounts were given, by account ID: a removed picture's tag is nil.
    private let renamed = Mutex<[String: String]>([:])
    private let pictures = Mutex<[String: String?]>([:])
    /// The pictures sent, as the server received them: base64-encoded.
    public var uploadedPictures: [Data] { uploads.withLock { $0 } }
    private let uploads = Mutex<[Data]>([])
    /// The users sent to be saved, as JSON.
    public var savedUsers: [Data] { userUpdates.withLock { $0 } }
    private let userUpdates = Mutex<[Data]>([])
    /// Access tokens the server currently accepts, and whose they are.
    private let sessions = Mutex<[String: Account]>([:])
    /// The answers to requests held, by path and what their query must contain, until they're let go.
    private let held = Mutex<[HeldRequests: [@Sendable () -> Void]]>([:])

    /// Which requests are held: those for a path, or only those of them whose query contains something.
    private struct HeldRequests: Hashable {
        let path: String
        let query: String?

        func matches(_ url: URL) -> Bool {
            url.path == path && query.map { url.query?.contains($0) == true } ?? true
        }
    }

    public init(
        url: URL = MockJellyfinServer.uniqueURL(),
        name: String = "Living Room",
        version: String = "10.11.2",
        productName: String = "Jellyfin Server",
        accounts: [Account] = [Account(name: "alex", password: "hunter2")],
        loginDisclaimer: String? = nil,
        splashscreenEnabled: Bool = false,
        hostsWebClient: Bool = true,
        libraries: [Library] = [],
        items: [Item] = [],
        librariesLeftOutOfLatest: [String] = [],
        imageData: Data = MockJellyfinServer.samplePNG,
        isQuickConnectEnabled: Bool = true,
        behavior: Behavior = .jellyfin
    ) {
        self.isQuickConnectEnabled = isQuickConnectEnabled
        self.url = url
        self.id = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        self.name = name
        self.version = version
        self.productName = productName
        self.accounts = accounts
        self.loginDisclaimer = loginDisclaimer
        self.splashscreenEnabled = splashscreenEnabled
        self.hostsWebClient = hostsWebClient
        self.libraries = libraries
        itemStore = Mutex(items)
        self.librariesLeftOutOfLatest = librariesLeftOutOfLatest
        self.imageData = imageData
        self.behavior = behavior
        Self.registry.withLock { $0[Self.origin(of: url)] = WeakServer(server: self) }
    }

    deinit {
        let origin = Self.origin(of: url)
        Self.registry.withLock { _ = $0.removeValue(forKey: origin) }
    }

    /// A URL on a host no other mock uses, HTTPS unless told otherwise.
    public static func uniqueURL(scheme: String = "https", port: Int? = nil) -> URL {
        let host = "mock-\(UUID().uuidString.lowercased()).jellyfin.test"
        return URL(string: "\(scheme)://\(host)\(port.map { ":\($0)" } ?? "")")!
    }

    /// Every request the server received, in order.
    public var requests: [URLRequest] { recorded.withLock { $0 } }

    /// The bodies of the `PlaybackInfo` requests it got, in order: what each client said it can play.
    public var playbackInfoRequests: [Data] { playbackInfoBodies.withLock { $0 } }

    /// A client telling it playback started, where it is, or that it stopped.
    public struct PlaybackReport: Sendable {
        public enum Kind: Sendable { case started, progress, stopped }
        public let kind: Kind
        /// The report, as JSON.
        public let body: Data
    }

    /// The playback reports it got, in order.
    public var playbackReports: [PlaybackReport] { reports.withLock { $0 } }

    /// The play sessions whose streams a client asked it to stop making, in order.
    public var stoppedTranscodes: [String] { stoppedSessions.withLock { $0 } }

    /// The capabilities clients posted in full, as JSON, in order: what each said it plays and can be
    /// asked to do.
    public var capabilities: [Data] { capabilityReports.withLock { $0 } }
    /// Portfolio's plugin, if the server has it.
    public var portfolioPlugin: PortfolioPlugin? {
        get { plugin.withLock { $0 } }
        set { plugin.withLock { $0 = newValue } }
    }
    /// The YouTube videos the plugin was asked to get ready, in order.
    public var preparedTrailers: [String] { trailerPreparations.withLock { $0 } }
    /// The titles the plugin's checks were asked about, each ask's in its order.
    public var titleChecksAsked: [[PortfolioPlugin.CheckedTitle]] { titleCheckAsks.withLock { $0 } }

    /// Access tokens the server currently accepts.
    public var activeTokens: Set<String> { sessions.withLock { Set($0.keys) } }

    /// Revokes every session, like removing the device in the Jellyfin dashboard.
    public func revokeAllSessions() {
        sessions.withLock { $0.removeAll() }
    }

    /// Holds the answers to requests for `path`, only those whose query contains `query` if it's given,
    /// until `release(_:query:)`, as a slow server keeps them: what asked waits meanwhile. A held request
    /// is recorded (`requests`), and answered from what the server has, only as it's let go.
    public func hold(_ path: String, query: String? = nil) {
        let key = HeldRequests(path: path, query: query)
        held.withLock { $0[key] = $0[key] ?? [] }
    }

    /// How many requests held as `hold(_:query:)` held them are waiting for `release(_:query:)`.
    public func heldRequests(for path: String, query: String? = nil) -> Int {
        held.withLock { $0[HeldRequests(path: path, query: query)]?.count ?? 0 }
    }

    /// Answers the requests held as `hold(_:query:)` held them so far, and those to come at once.
    public func release(_ path: String, query: String? = nil) {
        let answers = held.withLock { $0.removeValue(forKey: HeldRequests(path: path, query: query)) } ?? []
        answers.forEach { $0() }
    }

    /// Keeps `answer` for later if requests for `url` are held, and says whether it did.
    fileprivate func hold(_ url: URL, answer: @escaping @Sendable () -> Void) -> Bool {
        held.withLock { held in
            guard let key = held.keys.first(where: { $0.matches(url) }) else { return false }
            held[key]?.append(answer)
            return true
        }
    }

    /// Starts a Quick Connect sign-in, as `POST /QuickConnect/Initiate` does for another app, such as
    /// Seerr: the code someone signed in authorizes (`/QuickConnect/Authorize`), and the secret the app
    /// signs in with once they have. Nil while Quick Connect is off.
    public func startQuickConnect() -> (code: String, secret: String)? {
        guard isQuickConnectEnabled else { return nil }
        let code = String(format: "%06d", Int.random(in: 0..<1_000_000))
        let secret = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        quickConnects.withLock { $0[secret] = (code, nil) }
        return (code, secret)
    }

    /// The account that authorized the Quick Connect sign-in with `secret`, as
    /// `/Users/AuthenticateWithQuickConnect` signs it in, if one has.
    public func quickConnectAccount(secret: String) -> Account? {
        quickConnects.withLock { $0[secret]?.account }
    }

    /// Hand this to the client under test so its requests reach mock servers.
    public static var sessionConfiguration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return configuration
    }

    // MARK: Responses

    struct Response {
        var status: Int
        var json: Any?
        var html: String?
        var image: Data?
    }

    fileprivate func respond(to request: URLRequest) throws(URLError) -> Response {
        recorded.withLock { $0.append(request) }

        switch behavior {
        case .offline:
            throw URLError(.cannotConnectToHost)
        case .otherWebServer(let status):
            return Response(status: status, html: "<html><body>Router login</body></html>")
        case .failing(let status):
            return Response(status: status, json: ["Message": "Internal server error"])
        case .jellyfin:
            break
        }

        switch (request.httpMethod ?? "GET", request.url?.path ?? "") {
        case ("GET", "/System/Info/Public"):
            return Response(status: 200, json: publicSystemInfo)
        case ("GET", "/Users/Public"):
            return Response(status: 200, json: accounts.filter { !$0.isHidden }.map(userJSON))
        case ("GET", "/web/manifest.json") where hostsWebClient:
            // As Jellyfin's web client lists them, smallest first.
            return Response(status: 200, json: ["icons": [
                ["src": "favicons/touchicon72.png", "sizes": "72x72", "type": "image/png"],
                ["src": "favicons/touchicon512.png", "sizes": "512x512", "type": "image/png"],
                ["src": "favicons/touchicon144.png", "sizes": "144x144", "type": "image/png"],
            ]])
        case ("GET", "/Branding/Configuration"):
            return Response(status: 200, json: [
                "LoginDisclaimer": loginDisclaimer ?? "",
                "CustomCss": "",
                "SplashscreenEnabled": splashscreenEnabled,
            ])
        case ("POST", "/Users/AuthenticateByName"):
            return authenticate(request)
        case ("GET", "/Users/Me"):
            guard let account = account(for: request) else { return Response(status: 401) }
            return Response(status: 200, json: userJSON(account))
        case ("POST", "/Users"):
            guard let account = account(for: request) else { return Response(status: 401) }
            guard let body = request.bodyData, let user = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                let name = user["Name"] as? String else {
                return Response(status: 400)
            }
            renamed.withLock { $0[account.id] = name }
            userUpdates.withLock { $0.append(body) }
            return Response(status: 204)
        case ("POST", "/UserImage"):
            guard let account = account(for: request) else { return Response(status: 401) }
            uploads.withLock { $0.append(request.bodyData ?? Data()) }
            pictures.withLock { $0[account.id] = UUID().uuidString.prefix(8).lowercased() }
            return Response(status: 204)
        case ("DELETE", "/UserImage"):
            guard let account = account(for: request) else { return Response(status: 401) }
            pictures.withLock { $0[account.id] = .some(nil) }
            return Response(status: 204)
        case ("GET", "/Localization/Cultures"):
            guard account(for: request) != nil else { return Response(status: 401) }
            return Response(status: 200, json: Self.cultures)
        case ("GET", "/System/Ping"):
            return Response(status: 200, html: productName)
        case ("GET", "/Playback/BitrateTest"):
            guard account(for: request) != nil else { return Response(status: 401) }
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems
            let size = query?.first { $0.name == "size" }?.value.flatMap(Int.init) ?? 102_400
            return Response(status: 200, image: Data(count: size))
        case ("POST", "/QuickConnect/Authorize"):
            // As Jellyfin answers: the user signed in authorizes a code; 401 while Quick Connect is
            // off, and 404 for a code it didn't make.
            guard let account = account(for: request), isQuickConnectEnabled else { return Response(status: 401) }
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems
            let code = query?.first { $0.name == "code" }?.value
            let authorized = quickConnects.withLock { pending in
                guard let secret = pending.first(where: { $0.value.code == code })?.key else { return false }
                pending[secret]?.account = account
                return true
            }
            return authorized ? Response(status: 200, html: "true") : Response(status: 404)
        case ("POST", "/Sessions/Logout"):
            guard let token = token(in: request), account(for: request) != nil else { return Response(status: 401) }
            sessions.withLock { _ = $0.removeValue(forKey: token) }
            return Response(status: 204)
        case ("GET", "/Items/Latest"):
            guard account(for: request) != nil else { return Response(status: 401) }
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems
            let limit = query?.first { $0.name == "limit" }?.value.flatMap(Int.init)
            let parent = query?.first { $0.name == "parentId" }?.value
            let latest = items.filter { item in
                parent.map { item.libraryID == $0 } ?? !librariesLeftOutOfLatest.contains { item.libraryID == $0 }
            }
            return Response(status: 200, json: latest.prefix(limit ?? latest.count).map(itemJSON))
        case ("GET", "/UserItems/Resume"):
            guard account(for: request) != nil else { return Response(status: 401) }
            let resume = items.filter { $0.watchedMinutes > 0 }
            return Response(status: 200, json: ["Items": resume.map(itemJSON), "TotalRecordCount": resume.count])
        case ("GET", "/Shows/NextUp"):
            guard account(for: request) != nil else { return Response(status: 401) }
            let nextUp = items.filter(\.isNextUp)
            return Response(status: 200, json: ["Items": nextUp.map(itemJSON), "TotalRecordCount": nextUp.count])
        case ("GET", "/UserViews"):
            guard account(for: request) != nil else { return Response(status: 401) }
            return Response(status: 200, json: ["Items": libraries.map(libraryJSON), "TotalRecordCount": libraries.count])
        case ("GET", "/Items"):
            guard account(for: request) != nil else { return Response(status: 401) }
            return Response(status: 200, json: itemsResponse(for: request))
        case ("GET", "/Persons"):
            guard account(for: request) != nil else { return Response(status: 401) }
            return Response(status: 200, json: personsResponse(for: request))
        case ("GET", let path) where path.hasPrefix("/Persons/"):
            // Someone by their name exactly, as their own item, all of whose fields Jellyfin sends.
            guard account(for: request) != nil else { return Response(status: 401) }
            let name = String(path.dropFirst("/Persons/".count))
            guard let person = items.lazy.flatMap(\.people).first(where: { $0.name == name }) else { return Response(status: 404) }
            return Response(status: 200, json: personJSON(person))
        case ("GET", "/Movies/Recommendations"):
            guard account(for: request) != nil else { return Response(status: 401) }
            return Response(status: 200, json: movieRecommendations(for: request))
        case ("GET", "/Genres"):
            guard account(for: request) != nil else { return Response(status: 401) }
            let names = Set(matchingItems(for: request).flatMap(\.genres)).sorted()
            return Response(status: 200, json: ["Items": names.map { ["Id": Self.genreID($0), "Name": $0] }, "TotalRecordCount": names.count])
        case ("POST", "/Sessions/Playing"), ("POST", "/Sessions/Playing/Progress"), ("POST", "/Sessions/Playing/Stopped"):
            guard account(for: request) != nil else { return Response(status: 401) }
            let kind: PlaybackReport.Kind = switch request.url?.path {
            case "/Sessions/Playing": .started
            case "/Sessions/Playing/Progress": .progress
            default: .stopped
            }
            reports.withLock { $0.append(PlaybackReport(kind: kind, body: request.bodyData ?? Data())) }
            return Response(status: 204)
        case ("POST", "/Sessions/Capabilities/Full"):
            guard account(for: request) != nil else { return Response(status: 401) }
            capabilityReports.withLock { $0.append(request.bodyData ?? Data()) }
            return Response(status: 204)
        // Marking watched or not, as Jellyfin does (`BaseItem.MarkPlayed`, `MarkUnplayed`): a show's or a
        // season's episodes along with it, and unwatched, nothing to resume and no date played.
        case (let method, let path) where (method == "POST" || method == "DELETE") && path.hasPrefix("/UserPlayedItems/"):
            guard account(for: request) != nil else { return Response(status: 401) }
            let itemID = String(path.split(separator: "/")[1])
            guard items.contains(where: { $0.id == itemID }) else { return Response(status: 404) }
            let isWatched = method == "POST"
            itemStore.withLock { items in
                for index in items.indices where items[index].id == itemID || items[index].seriesID == itemID {
                    items[index].isPlayed = isWatched
                    items[index].watchedMinutes = 0
                    items[index].isNextUp = false
                    if isWatched {
                        items[index].playCount = max(1, items[index].playCount)
                        items[index].lastPlayed = .now
                    } else {
                        items[index].playCount = 0
                        items[index].lastPlayed = nil
                    }
                }
            }
            playedMarks.withLock { $0.append((itemID, isWatched)) }
            return Response(status: 200, json: userDataJSON(items.first { $0.id == itemID }!))
        case ("GET", let path) where path.hasPrefix("/UserItems/") && path.hasSuffix("/UserData"):
            guard account(for: request) != nil else { return Response(status: 401) }
            let itemID = path.split(separator: "/")[1]
            guard let item = items.first(where: { $0.id == itemID }) else { return Response(status: 404) }
            return Response(status: 200, json: userDataJSON(item))
        case ("POST", let path) where path.hasPrefix("/Items/") && path.hasSuffix("/PlaybackInfo"):
            guard account(for: request) != nil else { return Response(status: 401) }
            if let body = request.bodyData { playbackInfoBodies.withLock { $0.append(body) } }
            let itemID = path.split(separator: "/")[1]
            guard let item = items.first(where: { $0.id == itemID }) else { return Response(status: 404) }
            let body = request.bodyData.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            return Response(status: 200, json: playbackInfo(for: item, asked: body, token: token(in: request) ?? ""))
        case ("DELETE", "/Videos/ActiveEncodings"):
            guard account(for: request) != nil else { return Response(status: 401) }
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems
            if let session = query?.first(where: { $0.name == "playSessionId" })?.value {
                stoppedSessions.withLock { $0.append(session) }
            }
            return Response(status: 204)
        case ("GET", "/Libraries/AvailableOptions"):
            guard account(for: request) != nil else { return Response(status: 401) }
            return Response(status: 200, json: availableOptionsJSON())
        case (let method, let path) where path.hasPrefix("/Items/") && path.contains("/RemoteSearch/Subtitles/"):
            return remoteSubtitlesResponse(method, path, request)
        case ("GET", let path) where path.hasPrefix("/Items/") && path.split(separator: "/").count == 2:
            guard account(for: request) != nil else { return Response(status: 401) }
            let id = path.split(separator: "/")[1]
            listDownloadedSubtitles(of: String(id))
            // A person is an item of their own too.
            if let person = items.lazy.flatMap(\.people).first(where: { $0.id == id }) { return Response(status: 200, json: personJSON(person)) }
            guard let item = items.first(where: { $0.id == id }) else { return Response(status: 404) }
            return Response(status: 200, json: detailsJSON(item))
        case ("GET", let path) where path.hasPrefix("/Items/") && (path.hasSuffix("/LocalTrailers") || path.hasSuffix("/SpecialFeatures")):
            guard account(for: request) != nil else { return Response(status: 401) }
            guard let item = items.first(where: { $0.id == path.split(separator: "/")[1] }) else { return Response(status: 404) }
            // Its trailers, or the extras Jellyfin shows as special features: not its trailers.
            let extras = path.hasSuffix("/LocalTrailers")
                ? item.extras.filter { $0.extraType == "Trailer" }
                : item.extras.filter { Self.specialFeatureTypes.contains($0.extraType) }
            return Response(status: 200, json: extras.map { extra in
                [
                    "Id": extra.id, "Name": extra.name, "Type": "Trailer", "ExtraType": extra.extraType,
                    "MediaSources": [[
                        "Id": extra.id, "Container": "mp4",
                        "MediaStreams": [["Type": "Video", "Index": 0, "Codec": "h264"] as [String: Any]]
                            + extra.subtitleLanguages.enumerated().map { place, language in
                                [
                                    "Type": "Subtitle", "Index": place + 1, "Codec": "srt", "Language": language,
                                    "DisplayTitle": language, "IsExternal": true, "IsTextSubtitleStream": true,
                                ] as [String: Any]
                            },
                    ] as [String: Any]],
                ] as [String: Any]
            })
        case ("GET", "/Portfolio/Info"):
            guard account(for: request) != nil else { return Response(status: 401) }
            guard let plugin = portfolioPlugin else { return Response(status: 404) }
            let features = (plugin.streamsTrailers ? ["TrailerStreams"] : []) + (plugin.seerr == nil ? [] : ["Seerr"])
                + (plugin.offersTitleChecks ? ["TitleChecks"] : []) + (plugin.homeRows == nil ? [] : ["HomeRows"])
            return Response(status: 200, json: ["Version": "1.0.0.0", "Features": features] as [String: Any])
        case ("GET", "/Portfolio/Home/Rows"):
            guard account(for: request) != nil else { return Response(status: 401) }
            guard let rows = portfolioPlugin?.homeRows else { return Response(status: 404) }
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
            let start = query.first { $0.name == "startIndex" }?.value.flatMap(Int.init) ?? 0
            let limit = query.first { $0.name == "limit" }?.value.flatMap(Int.init) ?? rows.count
            let withSeerr = query.first { $0.name == "seerr" }?.value == "true"
            let page = rows.dropFirst(start).prefix(limit)
            return Response(status: 200, json: [
                "Rows": page.map { homeRowJSON($0, withSeerr: withSeerr) },
                "HasMore": start + page.count < rows.count,
            ] as [String: Any])
        case ("POST", "/Portfolio/Seerr/Checks"):
            guard account(for: request) != nil else { return Response(status: 401) }
            guard let plugin = portfolioPlugin, plugin.offersTitleChecks else { return Response(status: 404) }
            guard let body = request.bodyData, let asked = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                let titles = asked["Titles"] as? [[String: Any]] else { return Response(status: 400) }
            let checked = titles.compactMap { title -> PortfolioPlugin.CheckedTitle? in
                guard let kind = title["Kind"] as? String, let id = title["TmdbId"] as? Int else { return nil }
                return PortfolioPlugin.CheckedTitle(kind: kind, tmdbID: id)
            }
            titleCheckAsks.withLock { $0.append(checked) }
            let answers: [[String: Any]] = checked.map { title in
                var answer: [String: Any] = ["Kind": title.kind, "TmdbId": title.tmdbID]
                if plugin.uncheckedTitles.contains(title) {
                    answer["IsAdultContent"] = NSNull()
                    answer["IsOutAtHome"] = NSNull()
                } else {
                    answer["IsAdultContent"] = plugin.adultTitles.contains(title)
                    answer["IsOutAtHome"] = title.kind == "Movie" ? !plugin.moviesNotOutAtHome.contains(title.tmdbID) : NSNull()
                }
                return answer
            }
            return Response(status: 200, json: ["Titles": answers] as [String: Any])
        case (let method, let path) where path.hasPrefix("/Portfolio/Seerr/api/v1/"):
            guard let account = account(for: request) else { return Response(status: 401) }
            let route = String(path.dropFirst("/Portfolio/Seerr/api/v1/".count))
            guard let plugin = portfolioPlugin, let seerr = plugin.seerr, PortfolioPlugin.passesOn(method, route) else { return Response(status: 404) }
            guard !plugin.usersWithoutSeerrAccounts.contains(account.name) else {
                return Response(status: 403, json: ["error": "NoSeerrAccount"])
            }
            let answer = seerr.answerThroughPlugin(request, path: route, as: account.name)
            return Response(status: answer.status, json: answer.json)
        case ("POST", let path) where path.hasPrefix("/Portfolio/Trailers/") && path.hasSuffix("/Prepare"):
            guard account(for: request) != nil else { return Response(status: 401) }
            // Without the plugin, or with its streams off, there's no such route.
            guard let plugin = portfolioPlugin, plugin.streamsTrailers else { return Response(status: 404) }
            let video = String(path.split(separator: "/")[2])
            trailerPreparations.withLock { $0.append(video) }
            return Response(status: 200, json: ["State": plugin.trailerStates[video] ?? "Preparing", "DurationSeconds": 120] as [String: Any])
        case ("GET", let path) where path.hasPrefix("/Items/") && path.hasSuffix("/Similar"):
            guard account(for: request) != nil else { return Response(status: 401) }
            guard let item = items.first(where: { $0.id == path.split(separator: "/")[1] }) else { return Response(status: 404) }
            let similar = item.similar.compactMap { id in items.first { $0.id == id } }
            return Response(status: 200, json: ["Items": similar.map(itemJSON), "TotalRecordCount": similar.count] as [String: Any])
        case ("GET", let path) where path.hasPrefix("/Shows/") && path.hasSuffix("/Episodes"):
            guard account(for: request) != nil else { return Response(status: 401) }
            let show = path.split(separator: "/")[1]
            // Season by season, as the server orders them.
            let episodes = items.filter { $0.type == "Episode" && $0.seriesID == String(show) }
                .sorted { ($0.seasonNumber ?? 0, $0.episodeNumber ?? 0) < ($1.seasonNumber ?? 0, $1.episodeNumber ?? 0) }
            // With their files, as asked.
            return Response(status: 200, json: ["Items": episodes.map(detailsJSON), "TotalRecordCount": episodes.count] as [String: Any])
        case ("GET", let path) where path.hasPrefix("/MediaSegments/"):
            guard account(for: request) != nil else { return Response(status: 401) }
            guard let item = items.first(where: { $0.id == path.split(separator: "/")[1] }) else { return Response(status: 404) }
            // Only the types asked for, as the server sends them, when any are asked for.
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
            let types = query.filter { $0.name == "includeSegmentTypes" }.compactMap(\.value)
            let segments = item.segments.filter { types.isEmpty || types.contains($0.type) }.map { segment in
                [
                    "Id": UUID().uuidString.lowercased(), "ItemId": item.id, "Type": segment.type,
                    "StartTicks": Int(segment.start * 10_000_000), "EndTicks": Int(segment.end * 10_000_000),
                ] as [String: Any]
            }
            return Response(status: 200, json: ["Items": segments, "TotalRecordCount": segments.count, "StartIndex": 0] as [String: Any])
        case ("GET", let path) where path.hasPrefix("/Videos/") && path.contains("/Trickplay/"):
            // Trickplay tiles need the user signed in, unlike images.
            guard account(for: request) != nil else { return Response(status: 401) }
            return hasTrickplayTile(at: path) ? Response(status: 200, image: imageData) : Response(status: 404)
        case ("GET", let path) where path.hasPrefix("/Items/"):
            // Images need no sign-in, as on a real server.
            return hasImage(at: path) ? Response(status: 200, image: imageData) : Response(status: 404)
        default:
            return Response(status: 404)
        }
    }

    /// The item's versions, its default first, as `PlaybackInfo` lists them: its own, and another the
    /// app should never pick. Its own plays as it is if the item does, unless the client asks for less
    /// than its bitrate, or for audio or subtitles only a transcode carries (a file of its own, or
    /// subtitles drawn as pictures in a file of their own); otherwise it's a transcode, whose address
    /// names why, as Jellyfin's does. Each answer is a new play session.
    private func playbackInfo(for item: Item, asked body: [String: Any], token: String) -> [String: Any] {
        let playSession = "play-session-\(playSessions.withLock { count in count += 1; return count })"
        let audio = body["AudioStreamIndex"] as? Int
            ?? item.defaultAudioStream
            ?? item.streams.first { $0.kind == .audio && $0.isDefault }?.index
        let subtitles = body["SubtitleStreamIndex"] as? Int ?? item.defaultSubtitleStream ?? -1
        let maxBitrate = body["MaxStreamingBitrate"] as? Int ?? .max
        let chosen = item.streams.filter { $0.index == audio || $0.index == subtitles }
        let directPlay = item.isDirectlyPlayable && maxBitrate >= item.bitrate && !chosen.contains { $0.isExternal && (!$0.isText || $0.kind == .audio) }
        let streams: [[String: Any]] = item.streams.map { stream in
            var json: [String: Any] = [
                "Index": stream.index, "Type": stream.kind.rawValue, "DisplayTitle": stream.title, "Codec": stream.codec,
                "IsDefault": stream.isDefault, "IsExternal": stream.isExternal, "IsForced": false,
            ]
            json["Language"] = stream.language
            json["Path"] = stream.path
            guard stream.kind == .subtitle else { return json }
            json["IsTextSubtitleStream"] = stream.isText
            if directPlay && !stream.isExternal {
                json["DeliveryMethod"] = "Embed"
            } else if stream.isText {
                json["DeliveryMethod"] = "External"
                json["DeliveryUrl"] = "/Videos/\(item.id)/\(item.id)/Subtitles/\(stream.index)/0/Stream.srt?ApiKey=\(token)"
            } else {
                json["DeliveryMethod"] = "Encode"
            }
            return json
        }
        var version: [String: Any] = [
            "Id": item.id, "Container": "mkv", "Protocol": "File", "SupportsDirectPlay": directPlay,
            "SupportsDirectStream": directPlay, "SupportsTranscoding": true, "MediaStreams": streams,
            "Bitrate": item.bitrate, "DefaultSubtitleStreamIndex": subtitles,
        ]
        version["DefaultAudioStreamIndex"] = audio
        if !directPlay && item.isTranscodable {
            let bitrate = min(maxBitrate, item.bitrate)
            // As Jellyfin lists them, a comma and a space apart.
            var reasons = item.isDirectlyPlayable ? [] : item.transcodeReasons
            if maxBitrate < item.bitrate { reasons.append("ContainerBitrateExceedsLimit") }
            if chosen.contains(where: { $0.isExternal && $0.kind == .audio }) { reasons.append("AudioIsExternal") }
            if chosen.contains(where: { $0.isExternal && $0.kind == .subtitle && !$0.isText }) { reasons.append("SubtitleCodecNotSupported") }
            let listed = reasons.joined(separator: ", ").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            version["TranscodingUrl"] = "/videos/\(item.id)/master.m3u8?MediaSourceId=\(item.id)&PlaySessionId=\(playSession)"
                + "&AudioStreamIndex=\(audio ?? -1)&SubtitleStreamIndex=\(subtitles)&VideoBitrate=\(bitrate)&AudioBitrate=\(Self.streamAudioBitrate)"
                + "&ApiKey=\(token)&TranscodeReasons=\(listed)"
            version["TranscodingSubProtocol"] = "hls"
            version["TranscodingContainer"] = "mp4"
        }
        let other: [String: Any] = [
            "Id": "\(item.id)-other", "Container": "mp4", "Protocol": "File", "SupportsDirectPlay": true,
            "SupportsDirectStream": true, "SupportsTranscoding": true,
        ]
        return ["MediaSources": [version, other], "PlaySessionId": playSession]
    }

    /// The play session the first `PlaybackInfo` answer names. Each after it names the next: "play-session-2",
    /// and so on.
    public static let playSessionID = "play-session-1"

    /// The most a stream the server makes sends its sound at, in bits per second.
    public static let streamAudioBitrate = 384_000

    private func libraryJSON(_ library: Library) -> [String: Any] {
        var json: [String: Any] = ["Id": library.id, "Name": library.name, "Type": "CollectionFolder", "ServerId": id]
        json["CollectionType"] = library.collectionType
        return json
    }

    /// A genre's ID: its name, so tests can find it.
    public static func genreID(_ name: String) -> String {
        "genre-\(name)"
    }

    /// The items a `/Items` or `/Genres` request asks about: in its library (`ParentId`), of its types
    /// (`IncludeItemTypes`), in any of its genres (`GenreIds`, or by name, `Genres`), crediting any of its
    /// people (`PersonIds`), credited as any of its types if it has any (`PersonTypes`), watched or not
    /// (`IsPlayed`), whose names contain its search term (`SearchTerm`, ignoring case).
    private func matchingItems(for request: URLRequest) -> [Item] {
        let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
        let parent = query.first { $0.name == "parentId" }?.value
        let types = query.filter { $0.name == "includeItemTypes" }.compactMap(\.value)
        let genres = query.filter { $0.name == "genreIds" }.compactMap(\.value)
        // Jellyfin takes genre names a pipe apart, or one to a query item.
        let genreNames = query.filter { $0.name == "genres" }.compactMap(\.value).flatMap { $0.split(separator: "|").map(String.init) }
        let ids = query.filter { $0.name == "ids" }.compactMap(\.value).flatMap { $0.split(separator: ",").map(String.init) }
        let term = query.first { $0.name == "searchTerm" }?.value
        let people = query.filter { $0.name == "personIds" }.compactMap(\.value).flatMap { $0.split(separator: ",").map(String.init) }
        let personTypes = query.filter { $0.name == "personTypes" }.compactMap(\.value).flatMap { $0.split(separator: ",").map(String.init) }
        let isPlayed = query.first { $0.name == "isPlayed" }?.value.map { $0 == "true" }
        let isFavorite = query.first { $0.name == "isFavorite" }?.value.map { $0 == "true" }
        let hasTmdbID = query.first { $0.name == "hasTmdbId" }?.value == "true"
        return items.filter { item in
            (ids.isEmpty || ids.contains(item.id))
                && (!hasTmdbID || item.tmdbID != nil)
                && (people.isEmpty || item.people.contains { people.contains($0.id) && (personTypes.isEmpty || personTypes.contains($0.type)) })
                && (parent.map { item.libraryID == $0 || item.collectionIDs.contains($0) } ?? true)
                && (types.isEmpty || types.contains(item.type))
                && (genres.isEmpty || item.genres.contains { genres.contains(Self.genreID($0)) })
                && (genreNames.isEmpty || item.genres.contains { genreNames.contains($0) })
                && (isPlayed.map { item.isPlayed == $0 } ?? true)
                && (isFavorite.map { item.isFavorite == $0 } ?? true)
                && (term.map { item.name.localizedCaseInsensitiveContains($0) } ?? true)
        }
    }

    /// `/Movies/Recommendations`, as Jellyfin makes them for the user, each of up to `ItemLimit` movies:
    /// movies like each of the seven played most recently, and like each they like (their favorites but
    /// those), as the server finds them (`similar`); then movies by each director, and with each of the
    /// first three actors, of the six played most recently. It takes them in turn (two like movies played
    /// recently, two like liked ones, a director's, an actor's) until it has `CategoryLimit`, and lists
    /// them in that order of kind.
    private func movieRecommendations(for request: URLRequest) -> [[String: Any]] {
        let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
        let categoryLimit = query.first { $0.name == "categoryLimit" }?.value.flatMap(Int.init) ?? 5
        let itemLimit = query.first { $0.name == "itemLimit" }?.value.flatMap(Int.init) ?? 8
        let movies = items.filter { $0.type == "Movie" }
        let recent = Array(movies.filter(\.isPlayed).sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }.prefix(7))
        let liked = movies.filter { movie in movie.isFavorite && !recent.contains { $0.id == movie.id } }.prefix(10)
        func similar(to baseline: Item, kind: String) -> [String: Any]? {
            let found = baseline.similar.compactMap { id in items.first { $0.id == id } }.prefix(itemLimit)
            guard !found.isEmpty else { return nil }
            return ["BaselineItemName": baseline.name, "CategoryId": baseline.id, "RecommendationType": kind, "Items": found.map(itemJSON)]
        }
        func credited(_ name: String, as personType: String, kind: String) -> [String: Any]? {
            let found = movies.filter { $0.people.contains { $0.name == name && $0.type == personType } }.prefix(itemLimit)
            guard !found.isEmpty else { return nil }
            return ["BaselineItemName": name, "CategoryId": "\(personType)-\(name)", "RecommendationType": kind, "Items": found.map(itemJSON)]
        }
        var directors: [String] = []
        var actors: [String] = []
        for movie in recent.prefix(6) {
            for person in movie.people where person.type == "Director" && !directors.contains(person.name) {
                directors.append(person.name)
            }
            for person in movie.people.filter({ $0.type == "Actor" }).prefix(3) where !actors.contains(person.name) {
                actors.append(person.name)
            }
        }
        let kinds = ["SimilarToRecentlyPlayed", "SimilarToLikedItem", "HasDirectorFromRecentlyPlayed", "HasActorFromRecentlyPlayed"]
        let available = [
            recent.compactMap { similar(to: $0, kind: kinds[0]) },
            liked.compactMap { similar(to: $0, kind: kinds[1]) },
            directors.compactMap { credited($0, as: "Director", kind: kinds[2]) },
            actors.compactMap { credited($0, as: "Actor", kind: kinds[3]) },
        ]
        var taken = Array(repeating: 0, count: kinds.count)
        var categories: [(kind: Int, category: [String: Any])] = []
        taking: while categories.count < categoryLimit {
            var tookAny = false
            for kind in [0, 0, 1, 1, 2, 3] where taken[kind] < available[kind].count {
                categories.append((kind, available[kind][taken[kind]]))
                taken[kind] += 1
                tookAny = true
                if categories.count >= categoryLimit { break taking }
            }
            if !tookAny { break }
        }
        return categories.enumerated()
            .sorted { ($0.element.kind, $0.offset) < ($1.element.kind, $1.offset) }
            .map(\.element.category)
    }

    /// `/Persons`, as Jellyfin answers it: everyone credited on its items, once each, by name, whose
    /// names contain the search term (`SearchTerm`, ignoring case), up to its limit.
    private func personsResponse(for request: URLRequest) -> [String: Any] {
        let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
        let term = query.first { $0.name == "searchTerm" }?.value
        var seen: Set<String> = []
        let people = items.flatMap(\.people)
            .filter { seen.insert($0.id).inserted }
            .filter { person in term.map { person.name.localizedCaseInsensitiveContains($0) } ?? true }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
        let limit = query.first { $0.name == "limit" }?.value.flatMap(Int.init) ?? people.count
        let page = people.prefix(limit).map { person in
            var json: [String: Any] = ["Id": person.id, "Name": person.name, "Type": "Person", "ServerId": id]
            json["ImageTags"] = person.imageTag.map { ["Primary": $0] } ?? [:]
            return json
        }
        return ["Items": page, "TotalRecordCount": people.count, "StartIndex": 0]
    }

    /// A page of `/Items`: sorted by name, by when the user last played each (`DatePlayed`, most recent
    /// first, then by name), by audience score (`CommunityRating`, highest first, then by name), by when
    /// each came out (`PremiereDate`, earliest first, those without one first, as SQLite sorts nothing
    /// first, then by year and name), or with `DateCreated` (or `DateLastContentAdded`) first, in the order
    /// items were added, most recent first. With the people, studios and files of each, and each genre's
    /// identifier (`GenreItems`), if its fields ask for them.
    private func itemsResponse(for request: URLRequest) -> [String: Any] {
        let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
        var matching = matchingItems(for: request)
        let sortBy = query.first { $0.name == "sortBy" }?.value
        switch sortBy {
        case "SortName":
            matching.sort { $0.name < $1.name }
        case "DatePlayed":
            matching.sort { ($0.lastPlayed ?? .distantPast, $1.name) > ($1.lastPlayed ?? .distantPast, $0.name) }
        case "CommunityRating":
            matching.sort { ($0.communityRating ?? -1, $1.name) > ($1.communityRating ?? -1, $0.name) }
        case "PremiereDate":
            matching.sort { first, second in
                let firstDate = first.premiereDate ?? .distantPast
                let secondDate = second.premiereDate ?? .distantPast
                if firstDate != secondDate { return firstDate < secondDate }
                return (first.productionYear ?? 0, first.name) < (second.productionYear ?? 0, second.name)
            }
        default:
            break
        }
        let start = query.first { $0.name == "startIndex" }?.value.flatMap(Int.init) ?? 0
        let limit = query.first { $0.name == "limit" }?.value.flatMap(Int.init) ?? matching.count
        let page = matching.dropFirst(start).prefix(limit)
        let fields = Set(query.filter { $0.name == "fields" }.compactMap(\.value))
        let json = page.map { item in
            var json = itemJSON(item)
            if fields.contains("People") { json["People"] = peopleJSON(item) }
            if fields.contains("Studios") { json["Studios"] = studiosJSON(item) }
            if fields.contains("MediaSources") { json["MediaSources"] = mediaSourcesJSON(item) }
            if fields.contains("Genres") { json["GenreItems"] = item.genres.map { ["Name": $0, "Id": Self.genreID($0)] } }
            if fields.contains("Overview") { json["Overview"] = item.overview }
            return json
        }
        return ["Items": json, "TotalRecordCount": matching.count, "StartIndex": start]
    }

    private func itemJSON(_ item: Item) -> [String: Any] {
        var json: [String: Any] = [
            "Id": item.id,
            "Name": item.name,
            "Type": item.type,
            "ServerId": id,
            "ImageTags": item.imageTags,
            "Genres": item.genres,
            "BackdropImageTags": item.backdropTags,
        ]
        json["PrimaryImageAspectRatio"] = item.primaryImageAspectRatio
        json["RunTimeTicks"] = item.runtimeMinutes.map { $0 * Self.ticksPerMinute }
        json["UserData"] = userDataJSON(item)
        json["SeriesName"] = item.seriesName
        json["SeriesId"] = item.seriesID
        json["ParentIndexNumber"] = item.seasonNumber
        json["SeasonName"] = item.seasonName
        json["LocationType"] = item.locationType
        json["IndexNumber"] = item.episodeNumber
        json["PremiereDate"] = item.premiereDate.map { $0.formatted(.iso8601) }
        json["ProductionYear"] = item.productionYear
        json["CommunityRating"] = item.communityRating
        json["ProviderIds"] = item.tmdbID.map { ["Tmdb": String($0), "Imdb": "tt\($0)"] }
        json["DateCreated"] = item.dateAdded.map { $0.formatted(.iso8601) }
        json["DateLastMediaAdded"] = item.dateLastMediaAdded.map { $0.formatted(.iso8601) }
        return json
    }

    /// A person as their own item (`/Items/{id}`) has them, as Jellyfin keeps them: their birth as its
    /// premiere date, their death as its end date, and their birthplace as its production location.
    private func personJSON(_ person: Person) -> [String: Any] {
        var json: [String: Any] = [
            "Id": person.id,
            "Name": person.name,
            "Type": "Person",
            "ServerId": id,
            "ImageTags": person.imageTag.map { ["Primary": $0] } ?? [:],
            "ProductionLocations": person.birthplace.map { [$0] } ?? [],
        ]
        json["Overview"] = person.overview
        json["PremiereDate"] = person.birthDate.map { $0.formatted(.iso8601) }
        json["EndDate"] = person.deathDate.map { $0.formatted(.iso8601) }
        json["ProviderIds"] = person.tmdbID.map { ["Tmdb": String($0)] } ?? [:]
        return json
    }

    /// The item as `/Items/{id}` sends it: everything a card has, with its people, studios and first
    /// version's file.
    private func detailsJSON(_ item: Item) -> [String: Any] {
        var json = itemJSON(item)
        json["People"] = peopleJSON(item)
        json["Studios"] = studiosJSON(item)
        if !item.trickplay.isEmpty {
            json["Trickplay"] = [item.id: Dictionary(uniqueKeysWithValues: item.trickplay.map { size in
                ("\(size.width)", [
                    "Width": size.width, "Height": size.height, "TileWidth": size.tileWidth, "TileHeight": size.tileHeight,
                    "ThumbnailCount": size.count, "Interval": size.interval, "Bandwidth": 0,
                ] as [String: Any])
            })]
        }
        json["MediaSources"] = mediaSourcesJSON(item)
        return json
    }

    /// The item's cast and crew, as its `People` field lists them.
    private func peopleJSON(_ item: Item) -> [[String: Any]] {
        item.people.map { person in
            var json: [String: Any] = ["Name": person.name, "Id": person.id, "Type": person.type]
            json["Role"] = person.role
            json["PrimaryImageTag"] = person.imageTag
            return json
        }
    }

    private func studiosJSON(_ item: Item) -> [[String: Any]] {
        item.studios.enumerated().map { ["Name": $1, "Id": "studio-\($0)"] }
    }

    /// The item's default version's file, as its `MediaSources` field lists it.
    private func mediaSourcesJSON(_ item: Item) -> [[String: Any]] {
        [[
            "Id": item.id, "Container": "mkv", "Bitrate": item.bitrate,
            "MediaStreams": item.streams.map { stream in
                var json: [String: Any] = [
                    "Index": stream.index, "Type": stream.kind.rawValue, "DisplayTitle": stream.title, "Codec": stream.codec,
                    "IsDefault": stream.isDefault, "IsExternal": stream.isExternal,
                ]
                json["Language"] = stream.language
                json["Path"] = stream.path
                if stream.kind == .subtitle { json["IsTextSubtitleStream"] = stream.isText }
                return json
            },
        ] as [String: Any]]
    }

    private func userDataJSON(_ item: Item) -> [String: Any] {
        var json: [String: Any] = [
            "PlaybackPositionTicks": item.watchedMinutes * Self.ticksPerMinute,
            "Played": item.isPlayed,
            "PlayCount": item.playCount,
            "IsFavorite": item.isFavorite,
            "Key": item.id,
            "ItemId": item.id,
        ]
        json["LastPlayedDate"] = item.lastPlayed.map { $0.formatted(.iso8601) }
        return json
    }

    /// Jellyfin measures time in ticks of 100 nanoseconds.
    static let ticksPerMinute = 600_000_000

    /// Whether `/Items/{id}/Images/{type}` or `/Items/{id}/Images/Backdrop/{index}` is an image the
    /// server has.
    /// `row` as the plugin sends it, Seerr's titles only `withSeerr`, each as Seerr's lists describe it, in
    /// JSON of its own.
    private func homeRowJSON(_ row: PortfolioPlugin.HomeRow, withSeerr: Bool) -> [String: Any] {
        let entries: [[String: Any]] = row.titles.compactMap { title in
            switch title {
            case .item(let id):
                return items.first { $0.id == id }.map { ["Item": itemJSON($0)] }
            case .newSeason(let id):
                return items.first { $0.id == id }.map { ["Item": itemJSON($0), "HasNewSeason": true] }
            case .seerrMovie(let tmdbID, let name):
                guard withSeerr else { return nil }
                let movie: [String: Any] = ["id": tmdbID, "mediaType": "movie", "title": name, "posterPath": "/\(tmdbID).jpg"]
                return ["Seerr": String(decoding: try! JSONSerialization.data(withJSONObject: movie), as: UTF8.self), "SeerrKind": "Movie"]
            case .seerrShow(let tmdbID, let name):
                guard withSeerr else { return nil }
                let show: [String: Any] = ["id": tmdbID, "mediaType": "tv", "name": name, "posterPath": "/\(tmdbID).jpg"]
                return ["Seerr": String(decoding: try! JSONSerialization.data(withJSONObject: show), as: UTF8.self), "SeerrKind": "Show"]
            }
        }
        var json: [String: Any] = ["Id": row.id, "Kind": row.kind, "Items": entries]
        json["Name"] = row.name
        json["Reason"] = row.reason
        json["Collection"] = row.collectionID.flatMap { id in items.first { $0.id == id } }.map(itemJSON)
        return json
    }

    /// The extras Jellyfin lists as an item's special features (`BaseItem.DisplayExtraTypes`): all but
    /// its trailers, theme songs and theme videos.
    private static let specialFeatureTypes: Set = [
        "Unknown", "BehindTheScenes", "Clip", "DeletedScene", "Interview", "Sample", "Scene", "Featurette", "Short",
    ]

    /// Whether `/Videos/{id}/Trickplay/{width}/{index}.jpg` is a tile the item has.
    private func hasTrickplayTile(at path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count == 5, let item = items.first(where: { $0.id == parts[1] }),
            let size = item.trickplay.first(where: { "\($0.width)" == parts[3] }),
            let index = Int(parts[4].replacingOccurrences(of: ".jpg", with: "")) else {
            return false
        }
        let onEachTile = size.tileWidth * size.tileHeight
        return index >= 0 && index * onEachTile < size.count
    }

    private func hasImage(at path: String) -> Bool {
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count >= 4, parts[2] == "Images", let item = items.first(where: { $0.id == parts[1] }) else {
            return false
        }
        if parts[3] == "Backdrop" {
            let index = parts.count > 4 ? Int(parts[4]) ?? -1 : 0
            return item.backdropTags.indices.contains(index)
        }
        return item.imageTags[parts[3]] != nil
    }

    private var publicSystemInfo: [String: Any] {
        [
            "LocalAddress": url.absoluteString,
            "ServerName": name,
            "Version": version,
            "ProductName": productName,
            "OperatingSystem": "",
            "Id": id,
            "StartupWizardCompleted": true,
        ]
    }

    private func authenticate(_ request: URLRequest) -> Response {
        guard
            let body = request.bodyData,
            let credentials = try? JSONSerialization.jsonObject(with: body) as? [String: String],
            let account = accounts.first(where: {
                $0.name.caseInsensitiveCompare(credentials["Username"] ?? "") == .orderedSame
            }),
            account.password == credentials["Pw"] else {
            return Response(status: 401)
        }
        let token = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        sessions.withLock { $0[token] = account }
        return Response(status: 200, json: [
            "User": userJSON(account),
            "AccessToken": token,
            "ServerId": id,
        ])
    }

    private func userJSON(_ account: Account) -> [String: Any] {
        var json: [String: Any] = [
            "Name": renamed.withLock { $0[account.id] } ?? account.name,
            "ServerId": id,
            "Id": account.id,
            "HasPassword": !account.password.isEmpty,
            "HasConfiguredPassword": !account.password.isEmpty,
        ]
        json["PrimaryImageTag"] = pictures.withLock { $0[account.id] } ?? account.imageTag
        var configuration: [String: Any] = ["LatestItemsExcludes": librariesLeftOutOfLatest]
        configuration["AudioLanguagePreference"] = account.audioLanguage
        configuration["SubtitleLanguagePreference"] = account.subtitleLanguage
        json["Configuration"] = configuration
        json["Policy"] = [
            "EnableSubtitleManagement": account.managesSubtitles,
            "AuthenticationProviderId": "Jellyfin.Server.Implementations.Users.DefaultAuthenticationProvider",
            "PasswordResetProviderId": "Jellyfin.Server.Implementations.Users.DefaultPasswordResetProvider",
        ] as [String: Any]
        return json
    }

    /// The cultures the server knows, as Jellyfin lists them: unsorted, and some languages more than
    /// once, under another name.
    static var cultures: [[String: Any]] {
        [
            ["Name": "French", "DisplayName": "French", "TwoLetterISOLanguageName": "fr", "ThreeLetterISOLanguageName": "fre"],
            ["Name": "English", "DisplayName": "English", "TwoLetterISOLanguageName": "en", "ThreeLetterISOLanguageName": "eng"],
            ["Name": "English (United Kingdom)", "DisplayName": "English (United Kingdom)", "TwoLetterISOLanguageName": "en", "ThreeLetterISOLanguageName": "eng"],
            ["Name": "Spanish", "DisplayName": "Spanish", "TwoLetterISOLanguageName": "es", "ThreeLetterISOLanguageName": "spa"],
        ]
    }

    /// The account behind the request's access token, if the server still accepts it.
    func account(for request: URLRequest) -> Account? {
        guard let token = token(in: request) else { return nil }
        return sessions.withLock { $0[token] }
    }

    /// Reads `Token=…` from the `Authorization: MediaBrowser …` header.
    private func token(in request: URLRequest) -> String? {
        guard let header = request.value(forHTTPHeaderField: "Authorization"), header.hasPrefix("MediaBrowser ") else {
            return nil
        }
        return header.dropFirst("MediaBrowser ".count)
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix("Token=") }
            .map { String($0.dropFirst("Token=".count)) }
    }

    // MARK: Routing

    /// Weak, so a server unregisters itself when the test that made it is done.
    fileprivate struct WeakServer: Sendable {
        weak var server: MockJellyfinServer?
    }

    /// Servers by the scheme, host and port they listen on.
    fileprivate static let registry = Mutex<[String: WeakServer]>([:])

    fileprivate static func origin(of url: URL) -> String {
        "\(url.scheme ?? "")://\(url.host ?? ""):\(url.port.map(String.init) ?? "")"
    }
}

/// Delivers each request to the `MockJellyfinServer` listening at its scheme, host and port, once it
/// lets the request go if it holds it. Nothing listening there fails like a closed port.
private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    /// Set once the request is given up on, so a held answer isn't delivered.
    private let isStopped = Mutex(false)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func stopLoading() {
        isStopped.withLock { $0 = true }
    }

    override func startLoading() {
        guard let url = request.url,
            let server = MockJellyfinServer.registry.withLock({ $0[MockJellyfinServer.origin(of: url)]?.server }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let isHeld = server.hold(url) { [self, weak server] in
            guard let server, !isStopped.withLock({ $0 }) else { return }
            answer(from: server)
        }
        if !isHeld { answer(from: server) }
    }

    private func answer(from server: MockJellyfinServer) {
        do {
            let response = try server.respond(to: request)
            let body: Data
            let contentType: String
            if let image = response.image {
                body = image
                contentType = "image/png"
            } else if let json = response.json {
                body = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
                contentType = "application/json"
            } else {
                body = Data((response.html ?? "").utf8)
                contentType = "text/html"
            }
            let http = HTTPURLResponse(
                url: request.url!,
                statusCode: response.status,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": contentType]
            )!
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}

extension URLRequest {
    /// URLSession hands protocols the body as a stream, not as `httpBody`.
    var bodyData: Data? {
        if let httpBody { return httpBody }
        guard let stream = httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
