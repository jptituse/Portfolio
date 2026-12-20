import Foundation
import Observation
import PortfolioShared

/// An item's page, below its full-screen card, as the TV app's: a show's seasons and episodes, its cast
/// and crew, items like it, what it's about, and a block of facts at the end (information, languages,
/// accessibility and its file).
/// The page's top is the item's full-screen card, the very same card (`card`), so it shows what the card
/// shows.
///
/// What it shows comes from whoever makes it (`loadDetails`, `loadSimilar`, `loadEpisodes`,
/// `loadCollectionItems`, `images`): the profile's server for an item on it, or Seerr for a movie beyond it
/// (`MovieRequestViewModel.page`), whose people aren't on the server, so they open nothing (`opensPeople`),
/// or a collection of movies beyond it (`MovieRequests.collectionPage(for:userDataUpdates:)`).
@MainActor
@Observable
public final class MediaDetailViewModel: Identifiable {
    /// The card the page grew out of, whose details and actions are the page's top.
    public let card: MediaCardViewModel
    public let id = UUID()

    /// What the server said about the item beyond its card, once it has.
    public private(set) var details: MediaItemDetails?
    /// Cards of items like it, most alike first, once the server has said which.
    public private(set) var similar: [MediaCardViewModel] = []
    /// Cards of every episode of its show, season by season, on a show's page or an episode's, once the
    /// server has said which.
    public private(set) var episodes: [MediaCardViewModel] = []
    /// Cards of the movies in a collection, in release order, on the collection's page, once its source
    /// has said which: the server's own where the profile can see them there, else a request service's.
    /// A collection on the server lists whatever the server holds in it, shows too.
    public private(set) var collectionItems: [MediaCardViewModel] = []

    /// The title of the row of a collection's items: "Movies in the Collection", else, where a collection
    /// on the server holds more than movies, "In the Collection" (mine).
    public var collectionItemsTitle: String {
        holdsOnlyMovies ? String(localized: "Movies in the Collection") : String(localized: "In the Collection")
    }

    private var holdsOnlyMovies: Bool {
        collectionItems.allSatisfy { $0.item.kind == .movie }
    }
    /// The card of the collection a movie is part of, where its details say, on its page: its poster opens
    /// the collection's card.
    public private(set) var collection: MediaCardViewModel?
    /// Why its details couldn't be loaded, if they couldn't.
    public private(set) var failure: String?

    @ObservationIgnored private let loadDetails: @MainActor () async throws -> MediaItemDetails
    @ObservationIgnored private let loadSimilar: @MainActor () async throws -> [MediaItem]
    @ObservationIgnored private let loadEpisodes: (@MainActor () async throws -> [MediaItem])?
    @ObservationIgnored private let loadCollectionItems: (@MainActor () async throws -> [MediaItem])?
    @ObservationIgnored private let images: (any MediaImageResolver)?
    @ObservationIgnored private let userDataUpdates: UserDataUpdates?
    @ObservationIgnored private let requestUpdates: MediaRequestUpdates?
    @ObservationIgnored private let describe: ((any Error) -> String)?
    @ObservationIgnored private var loading: Task<Void, Never>?

    /// - Parameters:
    ///   - card: the card it grows out of.
    ///   - loadDetails: finds what the item's page shows beyond its card, such as by asking its server.
    ///   - loadSimilar: finds items like it.
    ///   - loadEpisodes: finds its show's episodes, for a show or an episode.
    ///   - loadCollectionItems: finds the movies in it, for a collection.
    ///   - images: where people's pictures and similar items' artwork are.
    ///   - userDataUpdates: where the user got to in what they've played here, for similar items' cards.
    ///   - requestUpdates: where asking for similar movies beyond the server has got to, for their cards.
    ///   - describe: why its details couldn't be loaded, in words. Without it, that they couldn't.
    ///   - details: the item's details, if they're known already, so it opens on them.
    ///   - similar: items like it, if they're known already.
    ///   - episodes: its show's episodes, if they're known already.
    public init(
        card: MediaCardViewModel,
        loadDetails: @escaping @MainActor () async throws -> MediaItemDetails,
        loadSimilar: @escaping @MainActor () async throws -> [MediaItem] = { [] },
        loadEpisodes: (@MainActor () async throws -> [MediaItem])? = nil,
        loadCollectionItems: (@MainActor () async throws -> [MediaItem])? = nil,
        images: (any MediaImageResolver)? = nil,
        userDataUpdates: UserDataUpdates? = nil,
        requestUpdates: MediaRequestUpdates? = nil,
        describe: ((any Error) -> String)? = nil,
        details: MediaItemDetails? = nil,
        similar: [MediaItem]? = nil,
        episodes: [MediaItem]? = nil
    ) {
        self.card = card
        self.loadDetails = loadDetails
        self.loadSimilar = loadSimilar
        self.loadEpisodes = loadEpisodes
        self.loadCollectionItems = loadCollectionItems
        self.images = images
        self.userDataUpdates = userDataUpdates
        self.requestUpdates = requestUpdates
        self.describe = describe
        self.details = details
        if let details { card.detailInfo.update(with: details) }
        self.similar = (similar ?? []).map { MediaCardViewModel(item: $0, images: images, userDataUpdates: userDataUpdates, requestUpdates: requestUpdates) }
        self.episodes = (episodes ?? []).map { MediaCardViewModel(item: $0, images: images, userDataUpdates: userDataUpdates) }
        showNextEpisode()
        // All known: nothing to load.
        if details != nil, similar != nil, loadEpisodes == nil || episodes != nil, loadCollectionItems == nil { loading = Task {} }
    }

    /// The show whose episodes `item`'s page lists: its own, for a show, or an episode's.
    public static func showID(of item: MediaItem) -> String? {
        switch item.kind {
        case .series: item.id
        case .episode: item.episode?.seriesID
        default: nil
        }
    }

    public var item: MediaItem { card.item }

    /// The sizes similar items' artwork is fetched at: posters as the row draws them, landscape art and
    /// logos as their full-screen cards do. Episodes' stills are fetched as their row draws them.
    @ObservationIgnored private var artworkSizes: (poster: CGSize, screen: CGSize, logo: CGSize, still: CGSize)?

    /// Sets the sizes, in points, similar items' artwork and episodes' stills are drawn at on a `scale`
    /// screen.
    public func setArtworkSizes(poster: CGSize, screen: CGSize, logo: CGSize, still: CGSize, scale: CGFloat) {
        artworkSizes = (
            RemoteImageViewModel.requestSize(for: poster, scale: scale),
            RemoteImageViewModel.requestSize(for: screen, scale: scale),
            RemoteImageViewModel.requestSize(for: logo, scale: scale),
            RemoteImageViewModel.requestSize(for: still, scale: scale)
        )
        similar.forEach(setArtworkSizes)
        episodes.forEach(setStillSize)
        collectionItems.forEach(setArtworkSizes)
        if let collection { setArtworkSizes(of: collection) }
    }

    /// An episode's still, else its show's landscape art, at the size the row draws it.
    private func setStillSize(of card: MediaCardViewModel) {
        guard let artworkSizes else { return }
        card.posterArtworkSize = artworkSizes.still
        card.landscapeArtworkSize = artworkSizes.still
    }

    private func setArtworkSizes(of card: MediaCardViewModel) {
        guard let artworkSizes else { return }
        card.posterArtworkSize = artworkSizes.poster
        card.landscapeArtworkSize = artworkSizes.screen
        card.logoArtworkSize = artworkSizes.logo
    }

    /// Loads the item's details, items like it, its show's episodes and a collection's movies, once; the
    /// card shows its badges and credits as soon as the details are in. It belongs to the page, not to the
    /// view's task, which SwiftUI can cancel.
    public func load() async {
        if loading == nil {
            loading = Task { [weak self, loadDetails, loadSimilar, loadEpisodes, loadCollectionItems] in
                let similar = Task { (try? await loadSimilar()) ?? [] }
                let episodes = Task { (try? await loadEpisodes?()) ?? [] }
                let collectionItems = Task { (try? await loadCollectionItems?()) ?? [] }
                let found: MediaItemDetails?
                var error: (any Error)?
                do {
                    found = try await loadDetails()
                } catch let failure {
                    found = nil
                    error = failure
                }
                let alike = await similar.value
                let shown = await episodes.value
                let collected = await collectionItems.value
                guard let self else { return }
                if let found {
                    details = found
                    card.detailInfo.update(with: found)
                    collection = found.collection.map { MediaCardViewModel(item: $0, images: images, requestUpdates: requestUpdates) }
                    if let collection { setArtworkSizes(of: collection) }
                } else {
                    failure = error.flatMap { describe?($0) } ?? "Couldn't load more about \(item.name)."
                }
                self.similar = alike.map { MediaCardViewModel(item: $0, images: images, userDataUpdates: userDataUpdates, requestUpdates: requestUpdates) }
                self.similar.forEach(setArtworkSizes)
                self.episodes = shown.map { MediaCardViewModel(item: $0, images: images, userDataUpdates: userDataUpdates) }
                self.episodes.forEach(setStillSize)
                self.collectionItems = collected.map { MediaCardViewModel(item: $0, images: images, userDataUpdates: userDataUpdates, requestUpdates: requestUpdates) }
                self.collectionItems.forEach(setArtworkSizes)
                showNextEpisode()
            }
        }
        await loading?.value
    }

    // MARK: Seasons and episodes

    /// A season of the show, as its tab above the episodes names it.
    public struct Season: Identifiable, Hashable {
        /// Its number, 0 for specials, or -1 for episodes in none.
        public let id: Int
        public let name: String
        /// Where it starts in the row of episodes.
        public let firstEpisodeID: MediaItem.ID
    }

    /// The show's seasons, in the order their episodes come.
    public var seasons: [Season] {
        var seasons: [Season] = []
        for card in episodes {
            let number = Self.seasonNumber(of: card.item)
            guard !seasons.contains(where: { $0.id == number }) else { continue }
            let name = card.item.episode?.seasonName ?? (number == 0 ? "Specials" : number < 0 ? "Episodes" : "Season \(number)")
            seasons.append(Season(id: number, name: name, firstEpisodeID: card.item.id))
        }
        return seasons
    }

    /// The season `item` is in, for its tab.
    public static func seasonNumber(of item: MediaItem) -> Int {
        item.episode?.seasonNumber ?? -1
    }

    /// The episode the row starts on: an episode's page's own; on a show's, where the user is in it
    /// (`startingEpisode(of:in:userData:)`), with what they've played here since.
    public var startingEpisodeID: MediaItem.ID? {
        let userData = Dictionary(episodes.map { ($0.item.id, $0.userData) }) { first, _ in first }
        return Self.startingEpisode(of: item, in: episodes.map(\.item)) { userData[$0.id] ?? $0.userData }?.id
    }

    /// On a show's page, its card describes the episode its row starts on, which Play plays.
    private func showNextEpisode() {
        guard item.kind == .series, let id = startingEpisodeID, let next = episodes.first(where: { $0.item.id == id }) else { return }
        card.show(nextEpisode: next.item)
    }

    /// The card of `episode`'s own page, opened from its row: its art fetched at the sizes a
    /// full-screen card's is, not the still's. The same each time, so the page built ahead for it is the
    /// one that opens.
    public func pageCard(for episode: MediaCardViewModel) -> MediaCardViewModel {
        if let card = pageCards[episode.item.id] { return card }
        let card = MediaCardViewModel(item: episode.item, images: images, userDataUpdates: userDataUpdates)
        setArtworkSizes(of: card)
        pageCards[episode.item.id] = card
        return card
    }

    /// The card of the page of the episode `id` in the show's row, if it's there.
    public func pageCard(forEpisode id: MediaItem.ID) -> MediaCardViewModel? {
        episodes.first { $0.item.id == id }.map(pageCard(for:))
    }

    @ObservationIgnored private var pageCards: [MediaItem.ID: MediaCardViewModel] = [:]

    /// Where the user is in a show, among its `episodes`, as the TV app has it, and so where its row of
    /// episodes starts and what Play on the show plays: the episode played last while it's partway
    /// through, else the one after it, else the first outside the specials. On an episode's page, that
    /// episode.
    ///
    /// - Parameter userData: where the user got to in an episode, newer than what it was loaded with if
    ///   it's been played here since.
    public static func startingEpisode(of item: MediaItem, in episodes: [MediaItem], userData: (MediaItem) -> UserData) -> MediaItem? {
        if item.kind == .episode, let own = episodes.first(where: { $0.id == item.id }) { return own }
        let played = episodes.indices.compactMap { index in userData(episodes[index]).lastPlayed.map { (index, $0) } }
        // Ties go to the later episode: marking a show watched stamps every episode alike.
        if let (last, _) = played.max(by: { ($0.1, $0.0) < ($1.1, $1.0) }) {
            if !userData(episodes[last]).isPlayed { return episodes[last] }
            if last + 1 < episodes.count { return episodes[last + 1] }
        }
        return episodes.first { seasonNumber(of: $0) != 0 } ?? episodes.first
    }

    // MARK: Seasons to request

    /// One of the seasons of a show beyond the server, as its page lists them: its name, how many episodes
    /// and when it first aired, and where asking for it has got to.
    public struct RequestSeason: Identifiable, Hashable {
        /// Its number, 0 for specials.
        public let id: Int
        /// "Season 2", or "Specials".
        public let name: String
        /// "10 Episodes · 2008".
        public let detail: String
        public let status: MediaRequest.Status

        /// Where asking for it has got to, in Seerr's words: "Not Requested", "Pending", "Approved",
        /// "Downloading · 40%", "Partially Available", "Available".
        public var statusName: String {
            status.seasonStatusName
        }

        /// What its tile draws beside where asking for it has got to, as a poster's corner does, while
        /// that's on its way: binoculars waiting for approval, then the ring. Nil otherwise.
        public var indicator: MediaRequestIndicator? {
            status.isUnderway ? MediaRequestIndicator(status, kind: .season) : nil
        }

        /// Whether all of it is there, or some.
        public var isThere: Bool {
            status == .available || status == .partiallyAvailable
        }
    }

    /// The seasons of a show beyond the server with episodes, the specials last, with where asking for
    /// each has got to, as Seerr last said (`MediaRequestUpdates`), its standard version's, else its 4K
    /// one's: none for anything else, or until Seerr has described it.
    public var requestSeasons: [RequestSeason] {
        guard !item.isOnServer, item.kind == .series, let seasons = details?.seasons else { return [] }
        let statuses = requestUpdates?.seasons(for: item)
        let listed = seasons.filter { $0.episodeCount > 0 }
        return (listed.filter { !$0.isSpecials } + listed.filter(\.isSpecials)).map { season in
            // A day, as midnight in UTC.
            let year = season.airDate.map { $0.formatted(Date.FormatStyle(timeZone: .gmt).year()) }
            return RequestSeason(
                id: season.number,
                name: MovieRequestOptionsViewModel.name(of: season),
                detail: [MovieRequestOptionsViewModel.episodes(season.episodeCount), year].compactMap { $0 }.joined(separator: " · "),
                status: statuses?.shownStatus(of: season.number) ?? .notRequested
            )
        }
    }

    // MARK: Cast and crew

    /// Whether selecting someone in Cast & Crew opens their page: only on an item on the server, where
    /// they are too. A movie beyond it, which Seerr suggested, credits people the server may not have.
    public var opensPeople: Bool {
        item.isOnServer
    }

    /// Someone in the cast and crew row: their picture, name, and character or job.
    public struct Person: Identifiable, Hashable {
        public let id: String
        public let name: String
        /// The character an actor plays, else a crew member's part: "Director", "Screenplay".
        public let role: String?
        public let credit: Credit
    }

    /// The cast, then the crew, in the server's order, each person once.
    public var people: [Person] {
        var seen: Set<String> = []
        return (details?.credits ?? []).compactMap { credit in
            guard seen.insert(credit.personID).inserted else { return nil }
            return Person(id: credit.personID, name: credit.name, role: Self.role(of: credit), credit: credit)
        }
    }

    /// Where `person`'s picture is, covering `pixelSize`, or nil without one.
    public func pictureURL(of person: Person, pixelSize: CGSize) -> URL? {
        images?.url(for: person.credit, pixelSize: pixelSize)
    }

    private static func role(of credit: Credit) -> String? {
        switch credit.kind {
        case .actor, .guestStar: credit.role
        case .director: "Director"
        case .writer: credit.role ?? "Writer"
        case .producer: credit.role ?? "Producer"
        case .composer: "Composer"
        case .creator: "Creator"
        case .other(let kind): credit.role ?? kind
        }
    }

    // MARK: About

    /// "Drama, Science Fiction", under the title on the About tile.
    public var genres: String? {
        item.genres.isEmpty ? nil : item.genres.joined(separator: ", ")
    }

    /// The overview, the tagline over it where there's one.
    public var overview: String? {
        item.overview
    }

    public var tagline: String? {
        details?.tagline
    }

    /// A score, as an About tile shows it: "94%" and "Critics".
    public struct Rating: Identifiable, Hashable {
        public let value: String
        public let label: String
        public var id: String { label }
    }

    /// The scores About shows beside the overview: the community's, out of 10, and critics', out of 100.
    public var ratings: [Rating] {
        var ratings: [Rating] = []
        if let community = item.communityRating {
            ratings.append(Rating(value: community.formatted(.number.precision(.fractionLength(1))), label: "Community Rating"))
        }
        if let critics = details?.criticRating {
            ratings.append(Rating(value: "\(Int(critics.rounded()))%", label: "Critics"))
        }
        return ratings
    }

    // MARK: Facts

    /// A column of facts at the page's end, such as Information: a title, and labeled values.
    public struct Column: Identifiable, Hashable {
        public let title: String
        public let facts: [Fact]
        public var id: String { title }
    }

    /// One fact in a column: "Released" and "November 10, 2016".
    public struct Fact: Identifiable, Hashable {
        public let label: String
        public let value: String
        public var id: String { label }
    }

    /// The block at the page's end: Information, Languages, Accessibility and the file, each only with
    /// something to say.
    public var columns: [Column] {
        [information, languages, accessibility, file].compactMap { $0 }.filter { !$0.facts.isEmpty }
    }

    private var information: Column? {
        var facts = collectionFacts
        if let studios = details?.studios, !studios.isEmpty {
            facts.append(Fact(label: studios.count == 1 ? "Studio" : "Studios", value: studios.joined(separator: ", ")))
        }
        if let networks = details?.networks, !networks.isEmpty {
            facts.append(Fact(label: networks.count == 1 ? "Network" : "Networks", value: networks.joined(separator: ", ")))
        }
        // A show's first episode, else a movie's release.
        let released = item.kind == .series ? "First Aired" : "Released"
        if let date = details?.releaseDate {
            // A day, which the server gives as midnight in UTC.
            facts.append(Fact(label: released, value: date.formatted(Date.FormatStyle(date: .long, time: .omitted, timeZone: .gmt))))
        } else if let year = item.productionYear {
            facts.append(Fact(label: released, value: String(year)))
        }
        if let status = details?.showStatus { facts.append(Fact(label: "Status", value: Self.name(of: status))) }
        let seasons = (details?.seasons ?? []).filter { !$0.isSpecials && $0.episodeCount > 0 }
        if !seasons.isEmpty {
            let episodes = seasons.map(\.episodeCount).reduce(0, +)
            facts.append(Fact(label: "Seasons", value: "\(seasons.count) · \(MovieRequestOptionsViewModel.episodes(episodes))"))
        }
        if let runtime = item.runtime {
            facts.append(Fact(label: "Run Time", value: runtime.formatted(.units(allowed: [.hours, .minutes], width: .narrow))))
        }
        if let rating = item.officialRating { facts.append(Fact(label: "Rated", value: rating)) }
        if let genres { facts.append(Fact(label: "Genres", value: genres)) }
        if let countries = details?.countries, !countries.isEmpty {
            facts.append(Fact(label: "Region of Origin", value: countries.joined(separator: ", ")))
        }
        if let budget = details?.budget { facts.append(Fact(label: "Budget", value: Self.dollars(budget))) }
        if let revenue = details?.revenue { facts.append(Fact(label: "Box Office", value: Self.dollars(revenue))) }
        return Column(title: "Information", facts: facts)
    }

    /// Where a show is in its run, as TMDb words it.
    private static func name(of status: ShowStatus) -> String {
        switch status {
        case .returning: "Returning Series"
        case .ended: "Ended"
        case .canceled: "Canceled"
        case .inProduction: "In Production"
        case .planned: "Planned"
        case .pilot: "Pilot"
        }
    }

    /// A collection's: how many movies it has (titles, where it holds more than movies), and the years
    /// they came out in, "2005–2012".
    private var collectionFacts: [Fact] {
        guard !collectionItems.isEmpty else { return [] }
        var facts = [Fact(label: holdsOnlyMovies ? "Movies" : "Titles", value: collectionItems.count.formatted())]
        let years = collectionItems.compactMap { $0.item.productionYear }
        if let first = years.min(), let last = years.max() {
            facts.append(Fact(label: "Released", value: first == last ? String(first) : "\(first)–\(last)"))
        }
        return facts
    }

    /// "$165M", or "$1.2B": a budget or box office, in US dollars.
    private static func dollars(_ amount: Int) -> String {
        amount.formatted(.currency(code: "USD").notation(.compactName).precision(.significantDigits(1...3)))
    }

    /// The language it was made in and those spoken in it, where its source says, then the audio tracks
    /// and subtitles, by language: "English (Dolby TrueHD · Dolby Atmos · 7.1)".
    private var languages: Column? {
        var facts: [Fact] = []
        if let original = languageName(details?.originalLanguage) {
            facts.append(Fact(label: "Original Language", value: original))
        }
        let spoken = (details?.spokenLanguages ?? []).compactMap { languageName($0) }
        if !spoken.isEmpty {
            facts.append(Fact(label: spoken.count == 1 ? "Spoken Language" : "Spoken Languages", value: spoken.joined(separator: ", ")))
        }
        guard let version = details?.version else { return Column(title: "Languages", facts: facts) }
        let audio = version.audio.map { track in
            let format = [track.formatName, track.spatialAudio == .dolbyAtmos ? "Dolby Atmos" : track.spatialAudio == .dtsX ? "DTS:X" : nil, track.surroundName]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
            let name = languageName(track.language) ?? track.title
            return format.isEmpty ? name : "\(name) (\(format))"
        }
        if !audio.isEmpty { facts.append(Fact(label: "Audio", value: audio.joined(separator: ", "))) }
        let subtitles = version.subtitles.map { track in
            let kinds = [track.isForHearingImpaired ? "SDH" : nil, track.isForced ? "Forced" : nil].compactMap { $0 }
            let name = languageName(track.language) ?? track.title
            return kinds.isEmpty ? name : "\(name) (\(kinds.joined(separator: ", ")))"
        }
        if !subtitles.isEmpty { facts.append(Fact(label: "Subtitles", value: subtitles.joined(separator: ", "))) }
        return Column(title: "Languages", facts: facts)
    }

    /// What the badges mean, as the TV app explains them, for those the item has.
    private var accessibility: Column? {
        guard let subtitles = details?.version?.subtitles else { return nil }
        var facts: [Fact] = []
        if subtitles.contains(where: \.isForHearingImpaired) {
            facts.append(Fact(
                label: "SDH",
                value: "Subtitles for the deaf and hard of hearing (SDH) refer to subtitles in the original language with the addition of relevant non-dialogue information."
            ))
        } else if subtitles.contains(where: { !$0.isForced }) {
            facts.append(Fact(
                label: "CC",
                value: "Closed captions refer to subtitles in the available language with the addition of relevant non-dialogue information."
            ))
        }
        return Column(title: "Accessibility", facts: facts)
    }

    /// The file Play plays: its picture, dynamic range, main audio, and how it's stored.
    private var file: Column? {
        guard let version = details?.version else { return nil }
        var facts: [Fact] = []
        if let video = version.video {
            facts.append(Fact(label: "Video", value: video.description))
            if video.dynamicRange != .sdr { facts.append(Fact(label: "Dynamic Range", value: video.dynamicRange.description)) }
            if let bitrate = MediaVersion.bitrateName(video.bitrate) { facts.append(Fact(label: "Video Bitrate", value: bitrate)) }
        }
        if let audio = version.mainAudio {
            facts.append(Fact(label: "Audio", value: [languageName(audio.language), audio.description].compactMap { $0 }.joined(separator: " · ")))
        }
        let stored = [version.containerName, version.sizeName, MediaVersion.bitrateName(version.bitrate)].compactMap { $0 }
        if !stored.isEmpty { facts.append(Fact(label: "File", value: stored.joined(separator: " · "))) }
        return Column(title: "File", facts: facts)
    }
}
