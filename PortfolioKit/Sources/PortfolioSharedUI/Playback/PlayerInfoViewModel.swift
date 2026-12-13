import Foundation
import Observation
import PortfolioShared
import PortfolioSharedPlaybackEngine

/// What the player's info panel shows of what's playing, as the system player's does, in tabs: Info
/// (its artwork, title, what happens in it, and its genre, length, rating and format), Cast (everyone
/// in it, as the TV app's InSight shows who's in a scene: the server knows only the whole cast), Stats
/// (what's playing and how, from the player's engine, `follow(_:)`) and, once the player has found the
/// episode after this one, Up Next (that episode, described as Info describes what's playing, which it
/// plays). Which tab is chosen is kept for as long as the player is open, so the panel opens on it
/// again.
///
/// Focus resting on a tab chooses it, after `tabDwell`, as the system's does, so passing over the tabs
/// doesn't swap what's under them; selecting one chooses it at once. The item's details (its cast, and
/// its file's format) are asked once playback has started (`load()`), so they never hold it up.
@MainActor
@Observable
public final class PlayerInfoViewModel {
    /// A tab of the panel, in order.
    public enum Tab: String, CaseIterable, Identifiable, Hashable, Sendable {
        case info
        case upNext
        case cast
        case stats

        public var id: Self { self }

        public var title: String {
            switch self {
            case .info: String(localized: "Info")
            case .cast: String(localized: "Cast")
            case .stats: String(localized: "Stats")
            case .upNext: String(localized: "Up Next")
            }
        }
    }

    /// What the Info tab says of what's playing, and the Up Next tab of the next episode: its heading,
    /// what happens in it, and its genre, year, length, rating and format.
    public struct Description: Hashable {
        /// A movie's title, or an episode's number and name, "S1, E5 · The Bridge".
        public let heading: String
        public let overview: String?
        /// Its genre, year and length: "Drama • 2016 • 1 hr, 56 min".
        public let metadata: String?
        /// Its content rating, boxed after the metadata: "PG-13".
        public let contentRating: String?
        /// Its file's format, boxed small after the rating: "4K", "Dolby Vision", "Dolby Atmos".
        public let badges: [String]
        /// Its artwork's shape, width over height: a movie's poster is 2:3, an episode's still 16:9.
        public let artworkAspectRatio: Double
    }

    /// Someone in the cast: their name, and the character they play.
    public struct Person: Identifiable, Hashable {
        public let id: String
        public let name: String
        public let role: String?
        let credit: Credit
    }

    /// A column of the Stats tab: what it's about, and its rows.
    public struct StatsColumn: Identifiable, Hashable {
        public let title: String
        public let rows: [StatsRow]
        public var id: String { title }
    }

    /// A row of the Stats tab: what it is, and its value, as words.
    public struct StatsRow: Identifiable, Hashable {
        public let label: String
        public let value: String
        public var id: String { label }
    }

    /// The tab chosen, whose content shows under the tabs.
    public private(set) var selectedTab = Tab.info
    /// Which way the last choice moved along the tabs: 1 toward the end, -1 back toward the start. The
    /// tab arriving slides in from that side.
    public private(set) var tabDirection = 1

    /// The heading over what happens in it: a movie's title, or an episode's number and name, "S1, E5 ·
    /// The Bridge", since the controls show its show's name and its own.
    public let heading: String
    public let overview: String?
    /// Its genre, year and length: "Drama • 2016 • 1 hr, 56 min".
    public let metadata: String?
    /// Its content rating, boxed after the metadata: "PG-13".
    public let contentRating: String?
    /// Its file's format, boxed small after the rating: "4K", "Dolby Vision", "Dolby Atmos". None until
    /// the item's details are in.
    public private(set) var badges: [String] = []
    /// Its artwork's shape, width over height: a movie's poster is 2:3, an episode's still 16:9.
    public let artworkAspectRatio: Double
    /// Everyone in the cast, in the server's order, each once: nil until the item's details are in.
    public private(set) var cast: [Person]?
    /// The episode after this one, which the Up Next tab describes and plays, once the player has found
    /// it: only while Settings' Credits offers it.
    public private(set) var nextEpisode: MediaItem?

    @ObservationIgnored private let item: MediaItem
    @ObservationIgnored private let images: (any MediaImageResolver)?
    @ObservationIgnored private let loadDetails: (() async -> MediaItemDetails?)?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private let tabDwell: Duration
    @ObservationIgnored private var choosingTab: Task<Void, Never>?
    /// What's playing and how, and how playback is keeping up, from the player's engine.
    @ObservationIgnored private var statistics: @MainActor () -> PlaybackStatistics = { .none }
    @ObservationIgnored private var liveStatistics: @MainActor () -> PlaybackStatistics.Live? = { nil }

    /// - Parameters:
    ///   - item: what's playing.
    ///   - images: where its artwork and the cast's pictures are.
    ///   - details: its details, if they're known already.
    ///   - loadDetails: asks for its details, once playback has started, unless they're known.
    ///   - tabDwell: how long focus rests on a tab before it's chosen.
    public init(
        item: MediaItem,
        images: (any MediaImageResolver)?,
        details: MediaItemDetails? = nil,
        loadDetails: (() async -> MediaItemDetails?)? = nil,
        tabDwell: Duration = PlayerInfoViewModel.tabDwell
    ) {
        self.item = item
        self.images = images
        self.loadDetails = loadDetails
        self.tabDwell = tabDwell
        heading = Self.heading(of: item)
        overview = item.overview.flatMap { $0.isEmpty ? nil : $0 }
        metadata = Self.metadata(of: item)
        contentRating = item.officialRating
        artworkAspectRatio = item.primaryImageAspectRatio ?? (item.episode == nil ? 2.0 / 3 : 16.0 / 9)
        if let details { update(with: details) }
    }

    /// How long focus rests on a tab before it's chosen: the system's, about a quarter of a second after
    /// focus has moved there.
    public nonisolated static let tabDwell = Duration.milliseconds(260)

    /// The tabs, in order: Up Next, second (the owner's call), only once there's a next episode.
    public var tabs: [Tab] {
        nextEpisode == nil ? [.info, .cast, .stats] : Tab.allCases
    }

    /// What the Info tab says of what's playing.
    public var itemDescription: Description {
        Description(
            heading: heading,
            overview: overview,
            metadata: metadata,
            contentRating: contentRating,
            badges: badges,
            artworkAspectRatio: artworkAspectRatio
        )
    }

    // MARK: Up Next

    /// The player has found the episode after this one: the Up Next tab shows it.
    func offer(nextEpisode episode: MediaItem) {
        nextEpisode = episode
    }

    /// What the Up Next tab says of the next episode, if there is one. Spoiler Protection leaves out
    /// what happens in it while it hasn't been watched.
    public func nextEpisodeDescription(hidingSpoilers: Bool) -> Description? {
        guard let episode = nextEpisode else { return nil }
        return Description(
            heading: Self.heading(of: episode),
            overview: nextEpisodeIsSpoiler(hidingSpoilers: hidingSpoilers) ? nil : episode.overview.flatMap { $0.isEmpty ? nil : $0 },
            metadata: Self.metadata(of: episode),
            contentRating: episode.officialRating,
            badges: episode.version?.badges ?? [],
            artworkAspectRatio: 16.0 / 9
        )
    }

    /// Where the next episode's still is, covering `pixelSize`, as its thumbnail shows it.
    public func nextEpisodeStillURL(pixelSize: CGSize) -> URL? {
        guard let episode = nextEpisode else { return nil }
        return images?.url(for: episode, episode.hasImage(.primary) ? .primary : .thumb, pixelSize: pixelSize)
    }

    /// Whether the next episode's still is blurred, for Spoiler Protection: while it hasn't been watched.
    public func nextEpisodeIsSpoiler(hidingSpoilers: Bool) -> Bool {
        hidingSpoilers && nextEpisode?.userData.isPlayed == false
    }

    // MARK: Stats

    /// Shows `engine`'s statistics on the Stats tab, following them as they change.
    func follow(_ engine: any PlaybackEngine) {
        statistics = { [weak engine] in engine?.statistics ?? .none }
        liveStatistics = { [weak engine] in engine?.liveStatistics }
    }

    /// The Stats tab's Stream, Video and Audio columns, as the engine has what's playing: each leaves out
    /// what isn't known, and an empty one goes. They change as the stream or its route does, not each
    /// second.
    public var statsColumns: [StatsColumn] {
        let statistics = statistics()
        return [
            StatsColumn(title: String(localized: "Stream"), rows: PlaybackStatisticsFormat.streamRows(statistics)),
            StatsColumn(title: String(localized: "Video"), rows: PlaybackStatisticsFormat.videoRows(statistics.video)),
            StatsColumn(title: String(localized: "Audio"), rows: PlaybackStatisticsFormat.audioRows(statistics.audio, stream: statistics.stream)),
        ].filter { !$0.rows.isEmpty }
    }

    /// Whether the engine is opening what's playing again, so the Stats are the last known.
    public var isUpdatingStatistics: Bool {
        statistics().isUpdating
    }

    /// The Stats tab's Playback column's title.
    public var playbackColumnTitle: String {
        String(localized: "Playback")
    }

    /// The Stats tab's Playback rows: how playback is keeping up, about once a second, and the TV's
    /// `display` mode. Only what shows them should read them, as they change each second.
    public func playbackRows(display: DisplayMode?) -> [StatsRow] {
        PlaybackStatisticsFormat.playbackRows(liveStatistics(), display: display)
    }

    /// Asks for the item's details, once, unless they're known: playback has started, so it doesn't
    /// wait for them.
    public func load() {
        guard cast == nil, loading == nil, let loadDetails else { return }
        loading = Task { [weak self] in
            guard let details = await loadDetails() else {
                self?.loading = nil
                return
            }
            self?.update(with: details)
        }
    }

    /// Where its artwork is, covering `pixelSize`.
    public func artworkURL(pixelSize: CGSize) -> URL? {
        images?.url(for: item, .primary, pixelSize: pixelSize)
    }

    /// Where `person`'s picture is, covering `pixelSize`, or nil without one.
    public func pictureURL(of person: Person, pixelSize: CGSize) -> URL? {
        images?.url(for: person.credit, pixelSize: pixelSize)
    }

    /// Focus moved onto `tab`, or off the tabs (nil): it's chosen once focus has rested there for
    /// `tabDwell`.
    public func tabFocused(_ tab: Tab?) {
        choosingTab?.cancel()
        guard let tab, tab != selectedTab else { return }
        choosingTab = Task { [weak self, tabDwell] in
            try? await Task.sleep(for: tabDwell)
            guard !Task.isCancelled else { return }
            self?.select(tab)
        }
    }

    /// Chooses `tab` at once, as selecting it does.
    public func select(_ tab: Tab) {
        choosingTab?.cancel()
        guard tab != selectedTab else { return }
        let all = Tab.allCases
        tabDirection = (all.firstIndex(of: tab) ?? 0) > (all.firstIndex(of: selectedTab) ?? 0) ? 1 : -1
        selectedTab = tab
    }

    private func update(with details: MediaItemDetails) {
        badges = details.version?.badges ?? []
        var seen: Set<String> = []
        cast = details.credits.compactMap { credit in
            guard credit.kind == .actor || credit.kind == .guestStar, seen.insert(credit.personID).inserted else { return nil }
            return Person(id: credit.personID, name: credit.name, role: credit.role.flatMap { $0.isEmpty ? nil : $0 }, credit: credit)
        }
    }

    private static func heading(of item: MediaItem) -> String {
        guard let episode = item.episode else { return item.name }
        let parts = [episode.longLabel, item.name.isEmpty ? nil : item.name].compactMap { $0 }
        return parts.isEmpty ? item.name : parts.joined(separator: " · ")
    }

    /// "Drama • 2016 • 1 hr, 56 min", as the system's: the first genre, the year and how long it is, if
    /// it's known and a minute or more ("0 min" said nothing).
    private static func metadata(of item: MediaItem) -> String? {
        let runtime = item.runtime.flatMap { $0 >= .seconds(60) ? $0.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) : nil }
        let parts = [item.genres.first, item.productionYear.map(String.init), runtime].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }
}
