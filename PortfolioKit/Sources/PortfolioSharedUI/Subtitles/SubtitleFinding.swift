import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient

/// Finding subtitles for what's on the profile's server, or, for someone who can't, reporting them
/// missing or wrong through Seerr (#75): whether the profile may do either, the server's languages, and a
/// search for each item (`makeSearch(for:)`).
///
/// Finding them is the server's: its subtitle providers, such as OpenSubtitles' plugin, search for an
/// item's file and download what's chosen beside it. Jellyfin lets only an account with subtitle
/// management do that (`Policy.EnableSubtitleManagement`, which an admin's account has only if it's
/// turned on, as any other's: `UserPermissionHandler` checks the permission alone), and only with a
/// provider (`/Libraries/AvailableOptions`' `SubtitleFetchers`). Anyone else, with Seerr available and
/// Create Issues or Manage Issues there, can report them instead.
@MainActor
public final class SubtitleFinding {
    private let client: JellyfinServerClient
    private let sessionManager: SessionManager
    let movieRequests: MovieRequests
    private let preferences: ProfilePreferences?
    /// How often the server is asked whether subtitles downloaded are listed yet, and for how long.
    let pollInterval: Duration
    let pollLimit: Duration
    /// Whether the profile may have the server find subtitles, asked once per sign-in.
    private var finding: (signIn: String, asking: Task<Bool, Never>)?
    /// The server's languages, asked once per sign-in.
    private var languages: (signIn: String, asking: Task<[Language], Never>)?

    init(
        client: JellyfinServerClient,
        sessionManager: SessionManager,
        movieRequests: MovieRequests,
        preferences: ProfilePreferences?,
        pollInterval: Duration = .seconds(2),
        pollLimit: Duration = .seconds(60)
    ) {
        self.client = client
        self.sessionManager = sessionManager
        self.movieRequests = movieRequests
        self.preferences = preferences
        self.pollInterval = pollInterval
        self.pollLimit = pollLimit
    }

    /// A search for `item`'s subtitles, or a report of them through Seerr, whichever the profile may do,
    /// as it's found out (`SubtitleSearchViewModel.prepare()`). Nil for what neither could be for: only a
    /// movie or an episode on the server has a file the server's providers search for, as Jellyfin's
    /// `SubtitleManager` takes only those.
    public func makeSearch(for item: MediaItem, versionID: String? = nil) -> SubtitleSearchViewModel? {
        guard Self.isOffered(for: item) else { return nil }
        return SubtitleSearchViewModel(item: item, versionID: versionID, finding: self)
    }

    /// Whether subtitles could be found or reported for `item`, without asking.
    nonisolated static func isOffered(for item: MediaItem) -> Bool {
        item.isOnServer && (item.kind == .movie || item.kind == .episode)
    }

    /// What the profile may do for `item`: find subtitles on the server if it lets them, else report them
    /// through Seerr, else nothing.
    func offer(for item: MediaItem) async -> SubtitleSearchViewModel.Offer? {
        if await canFind() { return .find }
        if MovieRequests.mightReportSubtitles(of: item), await movieRequests.canReportSubtitles() { return .report }
        return nil
    }

    /// Whether the server lets the profile find subtitles, and has a provider to find them with. One it
    /// couldn't say is asked again next time.
    private func canFind() async -> Bool {
        guard let session = sessionManager.state.session else { return false }
        let signIn = Self.signIn(of: session)
        if let finding, finding.signIn == signIn { return await finding.asking.value }
        let asking = Task { [weak self, client] () -> Bool in
            do {
                return try await client.canFindSubtitles(session: session)
            } catch {
                if self?.finding?.signIn == signIn { self?.finding = nil }
                return false
            }
        }
        finding = (signIn, asking)
        return await asking.value
    }

    /// The languages to find or report subtitles in: those the profile would want first (Settings'
    /// subtitle language, else this device's, then English), then every language the server knows, by
    /// name, each once.
    func languages() async -> (suggested: [Language], all: [Language]) {
        guard let session = sessionManager.state.session else { return ([], []) }
        let signIn = Self.signIn(of: session)
        let asking: Task<[Language], Never>
        if let languages, languages.signIn == signIn {
            asking = languages.asking
        } else {
            asking = Task { [weak self, client] () -> [Language] in
                guard let found = try? await client.languages(for: session), !found.isEmpty else {
                    if self?.languages?.signIn == signIn { self?.languages = nil }
                    return []
                }
                return found
            }
            languages = (signIn, asking)
        }
        return Self.ordered(await asking.value, preferring: preferences?.subtitleLanguage, device: Locale.current.language.languageCode?.identifier)
    }

    /// `languages` each once, by name, those wanted first: `preferred` (an ISO 639-2 code), the language
    /// `device` (its ISO 639-1 code) speaks, and English.
    nonisolated static func ordered(_ languages: [Language], preferring preferred: String?, device: String?) -> (suggested: [Language], all: [Language]) {
        var seen: Set<String> = []
        let all = languages
            .filter { seen.insert($0.code.lowercased()).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let wanted: [Language?] = [
            preferred.flatMap { code in all.first { $0.code.caseInsensitiveCompare(code) == .orderedSame } },
            device.flatMap { code in all.first { $0.twoLetterCode?.caseInsensitiveCompare(code) == .orderedSame } },
            all.first { $0.code.caseInsensitiveCompare("eng") == .orderedSame },
        ]
        var suggested: [Language] = []
        for language in wanted.compactMap({ $0 }) where !suggested.contains(language) {
            suggested.append(language)
        }
        return (suggested, all)
    }

    // MARK: Asking the server

    func search(_ itemID: String, in language: String) async throws -> [FoundSubtitle] {
        try await client.findSubtitles(for: itemID, in: language, session: try session())
    }

    func download(_ subtitleID: FoundSubtitle.ID, for itemID: String) async throws {
        try await client.downloadSubtitles(subtitleID, for: itemID, session: try session())
    }

    func streams(of item: MediaItem, version: String?) async throws -> VersionStreams {
        try await client.streams(of: item, version: version, session: try session())
    }

    /// The name of the profile's server, for what's said when it can't answer.
    var serverName: String {
        sessionManager.state.session?.server.name ?? String(localized: "The server")
    }

    private func session() throws -> UserSession {
        guard let session = sessionManager.state.session else { throw JellyfinError.unauthorized }
        return session
    }

    private nonisolated static func signIn(of session: UserSession) -> String {
        "\(session.user.id)@\(session.server.id):\(session.accessToken)"
    }
}
