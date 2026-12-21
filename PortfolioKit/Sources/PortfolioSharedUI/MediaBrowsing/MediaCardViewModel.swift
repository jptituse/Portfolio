import Foundation
import Observation
import PortfolioShared
import SwiftUI

/// What a `MediaCardView` shows: its content and the state it's in. The card watches this, so the same
/// card stays on screen while its content and state change.
@MainActor
@Observable
public final class MediaCardViewModel {
    public var item: MediaItem {
        didSet {
            detailInfo.update(with: item)
            detailInfo.logoURL = logoArtworkURL
            // Given the show as loaded again, as Home does as the player closes, its card still describes
            // its next episode: the show's own overview took its place.
            if let nextEpisode { describe(nextEpisode) }
        }
    }
    /// A show's next episode, the one Play plays, once it's known (`show(nextEpisode:)`): its card
    /// describes it, and Play says how far into it the user is and how much is left.
    public private(set) var nextEpisode: MediaItem?
    /// Whether a show's next episode is still being found (`CurrentProfileViewModel.prepareDetails(for:)`),
    /// so what describes it can wait rather than describe the show, then the episode.
    public internal(set) var isFindingNextEpisode = false
    /// The card's own layer while its hierarchy is in `.preview`. Setting a previewed card to `.root`
    /// expands it to fill the screen. A card that's `.root` already while its hierarchy enters
    /// `.preview` goes straight from poster to full screen, skipping the platter.
    public var viewState: ViewState = .preview
    /// Whether this is the highlighted card. In a preview, the cards that aren't are darkened.
    public var isFocused = false
    /// Whether a poster has widened to show its landscape thumbnail.
    public var isExtended = false
    /// The picture of the item's trailer while one plays in the card (`TrailerPreviews`), which the view
    /// hosting it draws over its landscape art: there, unseen, from when it starts opening, so it's laid
    /// out by the time it plays.
    public internal(set) var trailerSurface: AnyView?
    /// The subtitles of the item's trailer while one plays in the card, which the view hosting its picture
    /// draws over the card itself (`subtitlesPlacement`), not over its landscape art, which can run past the
    /// card.
    public internal(set) var trailerSubtitles: AnyView?
    /// Whether the trailer's picture shows: once it plays, until it ends or stops.
    public internal(set) var showsTrailer = false
    /// Whether the labels of the card's current form are showing.
    public var showsLabels = true {
        didSet {
            if showsLabels, !oldValue { showWaitingLogo() }
        }
    }

    /// What the card's details say, drawn by each platform its own way.
    public let detailInfo: MediaDetailInfoViewModel
    /// The sizes the artwork is fetched at, in pixels. The poster comes at the size it's drawn in a
    /// row. Landscape art comes at the screen's size, the most a platter's artwork covers, so a wide
    /// poster, its platter and full screen show the very same image, which grows with the card. The
    /// logo comes at the most it takes up on a wide poster.
    public var posterArtworkSize: CGSize?
    public var landscapeArtworkSize: CGSize?
    public var logoArtworkSize: CGSize? {
        didSet { detailInfo.logoURL = logoArtworkURL }
    }
    /// The size the landscape art is fetched at, in pixels, while the card isn't warm, for a card that
    /// shows it at rest: a wide card in a row of them. Without one, it's always fetched at
    /// `landscapeArtworkSize`. Warm cards, which may grow, fetch it at that size, so a row of wide cards
    /// keeps only a few screen-sized images in memory.
    public var restingLandscapeArtworkSize: CGSize?
    /// Whether the landscape art loads ahead of time, so it's ready for the card to fade into as it
    /// moves: for the highlighted card and those beside it. A card of a movie beyond the server finds
    /// its logo as it warms up (`findLogo()`).
    public var isWarm = false {
        didSet {
            if isWarm, !oldValue { findLogo() }
        }
    }
    /// Whether the card shows how far along the item is, as in Continue Watching.
    public var showsProgress = false
    /// Its place in a ranking, such as today's Top 10, from 1, which its poster shows in its top-leading
    /// corner. Nil outside one.
    public var rank: Int?
    /// Whether its poster is a special section's, a Top 10's or a collection's, twice as tall as a row's,
    /// whose logo is bigger once it has widened (`MediaCardView.Metrics.largePosterLogoSize`).
    public var hasLargePoster = false
    /// The logo TMDb has for an item beyond the server, which the request service's answers leave out:
    /// its path, once it's known and the card isn't moving.
    private var foundLogo: String? {
        didSet { detailInfo.logoURL = logoArtworkURL }
    }

    @ObservationIgnored private let images: (any MediaImageResolver)?
    @ObservationIgnored private let userDataUpdates: UserDataUpdates?
    @ObservationIgnored private let requestUpdates: MediaRequestUpdates?
    /// A logo found while the card's labels were away, as it moved: it shows once they're back.
    @ObservationIgnored private(set) var waitingLogo: String?
    @ObservationIgnored private var findingLogo: Task<Void, Never>?

    /// - Parameters:
    ///   - images: where the item's artwork comes from. Without it, the card shows a color.
    ///   - userDataUpdates: where the user got to in what they've played since the item loaded.
    ///   - requestUpdates: where asking for a movie beyond the server has got to since it loaded.
    public init(
        item: MediaItem,
        images: (any MediaImageResolver)? = nil,
        userDataUpdates: UserDataUpdates? = nil,
        requestUpdates: MediaRequestUpdates? = nil
    ) {
        self.item = item
        self.images = images
        self.userDataUpdates = userDataUpdates
        self.requestUpdates = requestUpdates
        detailInfo = MediaDetailInfoViewModel(item: item)
        // Known already, it shows from the start.
        foundLogo = requestUpdates?.knownLogo(for: item) ?? nil
    }

    isolated deinit {
        findingLogo?.cancel()
    }

    /// The title shown on the poster.
    var title: String { item.name }

    /// What its poster's button says to accessibility: the item's name, after its place in a ranking
    /// ("Number 3, Dune"), which the poster draws.
    public var posterLabel: String {
        guard let rank else { return item.name }
        return String(localized: "Number \(rank), \(item.name)")
    }

    /// Its place in a ranking, as its poster draws it.
    var rankLabel: String? {
        rank.map { $0.formatted() }
    }

    /// Whether its place in a ranking shows: on a poster, while the labels are showing, so it stays out
    /// of the motion as the card grows out of its poster and lands back on it.
    func showsRank(in layer: ViewState) -> Bool {
        rank != nil && form(in: layer) == .poster && showsLabels
    }

    /// The poster's shape, width over height: the item's own, so a 16:9 poster is drawn 16:9, else a
    /// movie poster's. Shapes far from any poster's are kept within reason.
    public var posterAspectRatio: CGFloat {
        item.primaryImageAspectRatio.map { min(max(CGFloat($0), Self.aspectRatioRange.lowerBound), Self.aspectRatioRange.upperBound) }
            ?? Self.moviePosterAspectRatio
    }

    /// Where the item's logo is, or nil if it has none, so the title shows instead, or its size isn't
    /// known yet.
    public var logoArtworkURL: URL? {
        logoArtworkSize.flatMap { images?.url(for: logoItem, .logo, pixelSize: $0) }
    }

    /// The item, with the logo found for it (`foundLogo`) where it came without one.
    private var logoItem: MediaItem {
        guard let foundLogo, !item.hasImage(.logo) else { return item }
        return item.with(.logo, image: foundLogo)
    }

    /// Where the poster is, or nil if the item has none or its size isn't known yet.
    public var posterArtworkURL: URL? {
        posterArtworkSize.flatMap { images?.url(for: item, .primary, pixelSize: $0) }
    }

    /// Where the landscape art is, or nil if the item has none or its size isn't known yet.
    public var landscapeArtworkURL: URL? {
        let size = (isWarm ? nil : restingLandscapeArtworkSize) ?? landscapeArtworkSize
        return size.flatMap { images?.url(for: item, landscapeArtworkKind, pixelSize: $0) }
    }

    /// Its file's format badges, as a full-screen card's ("4K", "Dolby Vision", "Dolby Atmos", "SDH"),
    /// where its file came with it, as in a show's list of episodes; else none.
    public var formatBadges: [String] {
        item.version?.badges ?? []
    }

    /// The languages its audio comes in, as tags ("EN", "JA"), where its file came with it.
    public var audioLanguageTags: [String] {
        item.version?.audioLanguageTags ?? []
    }

    // MARK: Requests

    /// Whether it's a movie beyond the server, which Seerr suggested: at full screen it offers Request
    /// (`MovieRequestViewModel`) in place of a card's actions, and its page comes from Seerr, since
    /// nothing that asks the server about an item, such as playing it, can take it.
    public var isRequestable: Bool {
        !item.isOnServer
    }

    /// Whether it marks where asking for it has got to (`requestStatus`), with its request indicator
    /// and in words as its accessibility value. Off where it's already a request, as on Requests'
    /// posters and cards, which say so in words of their own.
    public var marksRequestStatus = true

    /// Where asking for a movie beyond the server has got to: as Seerr last said, which can be newer
    /// than what it was loaded with once it's been requested here, else not asked for. Nil for an item
    /// on the server, or one that doesn't mark it (`marksRequestStatus`).
    public var requestStatus: MediaRequest.Status? {
        guard isRequestable, marksRequestStatus else { return nil }
        return (requestUpdates?.status(for: item) ?? item.requestStatus) ?? .notRequested
    }

    /// Where asking for something beyond the server has got to, in words, as its poster's and platter's
    /// buttons say it to accessibility after its name, and UI tests read it, for what its indicator draws
    /// (`requestIndicator`): "Request Movie" ("Request Show" for a show, "Request Collection" for a
    /// collection of movies) while no one has asked for it, or a request was turned down, and "Request
    /// Episodes" for a show some of which is on the server ("Request Movies" for a collection); then
    /// "Requested" while it waits for approval, "Approved" until its download starts, "Downloading", and
    /// "Available". Nil for an item on the server.
    public var requestLabel: String? {
        switch requestStatus {
        case nil: nil
        case .notRequested, .declined: Self.requestTitle(for: item.kind)
        case .partiallyAvailable where item.kind == .series: String(localized: "Request Episodes")
        case .partiallyAvailable where item.kind == .boxSet: String(localized: "Request Movies")
        case .requested: String(localized: "Requested")
        case .approved: String(localized: "Approved")
        case .downloading: String(localized: "Downloading")
        // Seerr leaves out of its suggestions what's on its own server, so only a movie added since it
        // was suggested says so.
        case .partiallyAvailable, .available: String(localized: "Available")
        }
    }

    /// What its poster says of something of `kind` that can be asked for.
    private static func requestTitle(for kind: MediaItem.Kind) -> String {
        switch kind {
        case .movie: String(localized: "Request Movie")
        case .series: String(localized: "Request Show")
        case .boxSet: String(localized: "Request Collection")
        default: String(localized: "Request")
        }
    }

    /// What the top trailing corner of its poster draws of asking for something beyond the server
    /// (`MediaRequestIndicatorView`): a plus while it can be asked for, binoculars while it waits for
    /// approval, and once it's approved, a ring filling as it downloads. Nil for an item on the server,
    /// or once it's there.
    public var requestIndicator: MediaRequestIndicator? {
        requestStatus.flatMap { MediaRequestIndicator($0, kind: item.kind) }
    }

    /// What Request says and draws under the details of a platter of a movie beyond the server, as on its
    /// full-screen card, which selecting the platter grows into: where asking for it has got to, for
    /// `serverName`. An item on the server is there already.
    public func requestActions(serverName: String) -> MovieRequestActions {
        MovieRequestActions(status: requestStatus ?? .available, kind: item.kind, serverName: serverName)
    }

    /// Whether its request indicator shows: on a poster, while the labels are showing. A platter, and a
    /// full-screen card's page, such as a suggestion's own, which offers Request, say it otherwise.
    func showsRequestIndicator(in layer: ViewState) -> Bool {
        requestIndicator != nil && form(in: layer) == .poster && showsLabels
    }

    // MARK: Logos

    /// Finds the logo of a movie beyond the server, which the request service's answers leave out, from
    /// TMDb (`MediaRequestUpdates.logo(for:)`): as the card warms up, or its details are prepared, and
    /// only with a TMDb key, so a row of suggestions asks nothing until focus nears one. One known
    /// already shows at once. One that arrives while the card's labels are away, as it moves, waits
    /// until they're back, so nothing changes mid-motion; then its title gives way to it, which fades
    /// in as a server's logo does once its image is in.
    func findLogo() {
        guard foundLogo == nil, waitingLogo == nil, findingLogo == nil, let requestUpdates, !item.hasImage(.logo) else { return }
        if let known = requestUpdates.knownLogo(for: item) {
            if let known { show(known) }
            return
        }
        guard requestUpdates.canFindLogo(for: item) else { return }
        let item = item
        findingLogo = Task { [weak self] in
            let found = await requestUpdates.logo(for: item)
            guard let self, !Task.isCancelled else { return }
            findingLogo = nil
            if let found { show(found) }
        }
    }

    /// Shows a logo found, unless the labels are away: then once they're back.
    private func show(_ logo: String) {
        if showsLabels {
            foundLogo = logo
        } else {
            waitingLogo = logo
        }
    }

    /// Shows the logo found while the labels were away, as they come back: in place before they fade
    /// in, rather than changing with their fade.
    private func showWaitingLogo() {
        guard let waitingLogo else { return }
        self.waitingLogo = nil
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { foundLogo = waitingLogo }
    }

    // MARK: Progress

    /// The user's state for the item: the newest known, which can be newer than the item's own after
    /// playing it here.
    /// Whether its artwork gives away what happens in an episode the profile hasn't watched, to blur it
    /// while `hidingSpoilers`.
    public func isSpoiler(hidingSpoilers: Bool) -> Bool {
        hidingSpoilers && item.episode != nil && !userData.isPlayed
    }

    var userData: UserData {
        userData(of: item)
    }

    /// Whether the profile has watched it: all of a show.
    public var isWatched: Bool {
        userData.isPlayed
    }

    /// Whether it can be marked watched or not (#84): a movie, show, season, episode or music video on
    /// the server.
    public var canMarkWatched: Bool {
        guard item.isOnServer else { return false }
        switch item.kind {
        case .movie, .series, .season, .episode, .musicVideo: return true
        case .boxSet, .folder, .other: return false
        }
    }

    private func userData(of item: MediaItem) -> UserData {
        userDataUpdates?.userData(for: item) ?? item.userData
    }

    /// What Play plays: the item, or a show's next episode, once it's known.
    private var played: MediaItem {
        nextEpisode ?? item
    }

    /// Describes `episode`, its show's next, on a show's card, the one Play plays, and has Play say how far
    /// into it the user is. It stays as the card is given the show again.
    func show(nextEpisode episode: MediaItem) {
        guard item.kind == .series else { return }
        nextEpisode = episode
        describe(episode)
    }

    private func describe(_ nextEpisode: MediaItem) {
        detailInfo.update(nextEpisode: nextEpisode, isWatched: userData(of: nextEpisode).isPlayed)
    }

    /// How far into the item, or a show's next episode, the user is, from 0 to 1, or nil if they haven't
    /// started it.
    public var progress: Double? {
        let played = played
        let userData = userData(of: played)
        guard let runtime = played.runtime, runtime > .zero, userData.canResume else { return nil }
        return min(1, userData.playbackPosition / runtime)
    }

    /// Whether Play resumes where the user left off, in the item or a show's next episode, with a separate
    /// way to start from the beginning.
    public var canResume: Bool {
        userData(of: played).canResume
    }

    /// "Resume" while there's somewhere to resume from, else "Play".
    public var playLabel: String {
        canResume ? String(localized: "Resume") : String(localized: "Play")
    }

    /// Where Play starts: where the server says the user left off as it's pressed, if anywhere, whether
    /// or not the card has anywhere to resume from. The card can be older than that: Home and the
    /// libraries don't load again while they're showing, even coming back to the app hours later, and
    /// the user may have played it on another device since. Going by the card, Play started those from
    /// the beginning.
    public var playStart: PlaybackStart {
        .resuming
    }

    /// "S1E5" for an episode, else nil.
    public var episodeLabel: String? {
        item.episode?.shortLabel
    }

    /// "23m left", or "1h 12m left", or nil if the item's length isn't known.
    public var timeLeftLabel: String? {
        timeRemainingLabel.map { String(localized: "\($0) left") }
    }

    /// "23m", or "1h 12m": the time left on its own, in the item or a show's next episode, as the resume
    /// button shows it, or nil if its length isn't known.
    public var timeRemainingLabel: String? {
        let played = played
        guard let runtime = played.runtime, runtime > .zero else { return nil }
        let left = max(.zero, runtime - userData(of: played).playbackPosition)
        // Rounded up, so nearly done still reads as a minute left rather than none.
        let minutes = Int((left / .seconds(60)).rounded(.up))
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    /// Whether the progress shows: on a poster in a row that shows it, while the labels are showing.
    func showsProgressIndicator(in layer: ViewState) -> Bool {
        showsProgress && form(in: layer) == .poster && showsLabels
    }

    /// Whether the landscape art covers the poster in a hierarchy at `layer`: once the poster widens,
    /// and on a platter and full screen. Changing this inside the animation that moves the card fades
    /// between them as it moves.
    func showsLandscapeArtwork(in layer: ViewState) -> Bool {
        form(in: layer) != .poster || isExtended
    }

    /// Whether the landscape art is drawn at all: while it shows, or while it's loaded ahead of time.
    /// Otherwise it isn't, so only a few screen-sized images are in memory at once.
    func loadsLandscapeArtwork(in layer: ViewState) -> Bool {
        showsLandscapeArtwork(in: layer) || isWarm
    }

    /// The backdrop, which has no title on it, since the card shows the title itself; else the
    /// thumbnail, else the poster.
    var landscapeArtworkKind: MediaImageKind {
        if item.hasImage(.backdrop()) { return .backdrop() }
        if item.hasImage(.thumb) { return .thumb }
        return .primary
    }

    /// The card's form in a hierarchy at `layer`.
    func form(in layer: ViewState) -> MediaCardForm {
        switch (layer, viewState) {
        case (.root, _): .poster
        case (.preview, .preview): .platter
        case (.preview, .root): .fullScreen
        }
    }

    /// Whether the logo shows: on a poster that has widened, and only while the labels are showing.
    /// A poster at rest shows just its artwork.
    func showsLogo(in layer: ViewState) -> Bool {
        form(in: layer) == .poster && isExtended && showsLabels
    }

    /// Whether the details show: only once the card is bigger than a poster, and only while the labels
    /// are showing.
    func showsDetails(in layer: ViewState) -> Bool {
        form(in: layer).showsDetails && showsLabels
    }

    /// How much the card's actions (Play and the like, drawn above it) show: with its details, as darkened
    /// as the card is on a platter that isn't highlighted.
    public func actionsOpacity(in layer: ViewState) -> Double {
        guard showsDetails(in: layer) else { return 0 }
        return isDimmed(in: layer) ? 1 - MediaCardView.Metrics.dimmedOpacity : 1
    }

    /// Whether the card is darkened: in a preview, the platters that aren't highlighted are.
    func isDimmed(in layer: ViewState) -> Bool {
        form(in: layer) == .platter && !isFocused
    }

    static let moviePosterAspectRatio: CGFloat = 2.0 / 3
    static let aspectRatioRange: ClosedRange<CGFloat> = 0.5...2.4
}
