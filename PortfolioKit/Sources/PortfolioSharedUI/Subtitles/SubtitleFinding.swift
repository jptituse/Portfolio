import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient

/// Finding subtitles for what's on the profile's servers, or, for someone who can't, reporting them
/// missing or wrong through Seerr (#75): whether the profile may do either, the server's languages, and a
/// search for each item (`makeSearch(for:)`). Each item's are found on its own server, as the profile's
/// account there. Reporting a title's audio missing or wrong too (`makeAudioReport(for:)`), for anyone who
/// may report through Seerr, as the server can't find audio. The profile's reports are followed until
/// they're marked fixed (`reports`).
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
    /// The profile's reports of audio and subtitles, followed until they're marked fixed.
    let reports: TrackReports
    private let preferences: ProfilePreferences?
    /// How often the server is asked whether subtitles downloaded are listed yet, and for how long.
    let pollInterval: Duration
    let pollLimit: Duration
    /// Whether each of the profile's accounts may have its server find subtitles, asked once per sign-in.
    private var finding: [String: Task<Bool, Never>] = [:]
    /// Each server's languages, asked once per sign-in.
    private var languages: [String: Task<[Language], Never>] = [:]

    init(
        client: JellyfinServerClient,
        sessionManager: SessionManager,
        movieRequests: MovieRequests,
        reports: TrackReports,
        preferences: ProfilePreferences?,
        pollInterval: Duration = .seconds(2),
        pollLimit: Duration = .seconds(60)
    ) {
        self.client = client
        self.sessionManager = sessionManager
        self.movieRequests = movieRequests
        self.reports = reports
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

    /// A report of `item`'s audio through Seerr, offered as it's found out whether the profile may
    /// (`AudioReportViewModel.prepare()`). Nil for what it couldn't be for: a movie or an episode on the
    /// server.
    public func makeAudioReport(for item: MediaItem) -> AudioReportViewModel? {
        guard Self.isOffered(for: item) else { return nil }
        return AudioReportViewModel(item: item, finding: self)
    }

    /// Whether subtitles could be found or reported for `item`, or its audio reported, without asking.
    nonisolated static func isOffered(for item: MediaItem) -> Bool {
        item.isOnServer && (item.kind == .movie || item.kind == .episode)
    }

    /// What the profile may do for `item`: find subtitles on its server if that lets them, else report
    /// them through Seerr, else nothing. Only a title on the server the profile's Seerr goes with, its
    /// first account's, can be reported: Seerr keeps issues for what's on its own media server.
    func offer(for item: MediaItem) async -> SubtitleSearchViewModel.Offer? {
        guard let profile = sessionManager.state.profile, let session = profile.session(for: item) else { return nil }
        if await canFind(as: session) { return .find }
        return await canReport(item) ? .report : nil
    }

    /// Whether the profile may report `item`'s audio or subtitles through Seerr: only a title on the
    /// server the profile's Seerr goes with, its first account's, as Seerr keeps issues for what's on its
    /// own media server, with Create Issues or Manage Issues there.
    func canReport(_ item: MediaItem) async -> Bool {
        guard let profile = sessionManager.state.profile, profile.session(for: item) == profile.session else { return false }
        return MovieRequests.mightReport(item) ? await movieRequests.canReportIssues() : false
    }

    /// Whether `session`'s server lets its account find subtitles, and has a provider to find them with.
    /// One it couldn't say is asked again next time.
    private func canFind(as session: UserSession) async -> Bool {
        let signIn = Self.signIn(of: session)
        if let asking = finding[signIn] { return await asking.value }
        let asking = Task { [weak self, client] () -> Bool in
            do {
                return try await client.canFindSubtitles(session: session)
            } catch {
                self?.finding[signIn] = nil
                return false
            }
        }
        finding[signIn] = asking
        return await asking.value
    }

    /// The languages to find or report `item`'s subtitles in, or report its audio in (`kind`): those the
    /// profile would want first (Settings' subtitle or audio language, else this device's, then English),
    /// then every language its server knows, by name, each once.
    func languages(for item: MediaItem, of kind: TrackReport.Kind = .subtitles) async -> (suggested: [Language], all: [Language]) {
        guard let session = sessionManager.state.profile?.session(for: item) else { return ([], []) }
        let signIn = Self.signIn(of: session)
        let asking: Task<[Language], Never>
        if let known = languages[signIn] {
            asking = known
        } else {
            asking = Task { [weak self, client] () -> [Language] in
                guard let found = try? await client.languages(for: session), !found.isEmpty else {
                    self?.languages[signIn] = nil
                    return []
                }
                return found
            }
            languages[signIn] = asking
        }
        let preferred: String? = switch kind {
        case .subtitles: preferences?.subtitleLanguage
        case .audio:
            if case .language(let code) = preferences?.audioLanguage { code } else { nil }
        }
        return Self.ordered(await asking.value, preferring: preferred, device: Locale.current.language.languageCode?.identifier)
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

    /// Searches for subtitles for `item`'s version `versionID`, else its first, in `language`.
    func search(for item: MediaItem, version versionID: String?, in language: String) async throws -> [FoundSubtitle] {
        try await client.findSubtitles(for: versionID ?? item.id, in: language, session: try session(for: item))
    }

    /// Has `item`'s server download `subtitleID` for its version `versionID`, else its first.
    func download(_ subtitleID: FoundSubtitle.ID, for item: MediaItem, version versionID: String?) async throws {
        try await client.downloadSubtitles(subtitleID, for: versionID ?? item.id, session: try session(for: item))
    }

    func streams(of item: MediaItem, version: String?) async throws -> VersionStreams {
        try await client.streams(of: item, version: version, session: try session(for: item))
    }

    /// The name of `item`'s server, for what's said when it can't answer.
    func serverName(of item: MediaItem) -> String {
        sessionManager.state.profile?.session(for: item)?.server.name ?? String(localized: "The server")
    }

    /// The session `item` is asked about with: its own server's.
    private func session(for item: MediaItem) throws -> UserSession {
        guard let session = sessionManager.state.profile?.session(for: item) else { throw JellyfinError.unauthorized }
        return session
    }

    private nonisolated static func signIn(of session: UserSession) -> String {
        "\(session.user.id)@\(session.server.id):\(session.accessToken)"
    }
}
