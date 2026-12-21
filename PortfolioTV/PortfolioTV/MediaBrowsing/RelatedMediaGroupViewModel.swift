import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A related media group as tvOS shows it: a row of posters that opens into a carousel. Both views
/// watch this, so it holds what they share: which card is highlighted, whether the open cards hold
/// focus, one card per item, and where each poster is.
///
/// Focus staying on a poster widens it to show its landscape thumbnail. The highlighted poster stays
/// wide while the row is open, so closing lands on the wide poster. A row of items in progress
/// (Continue Watching) has wide cards from the start, which show how far along each item is, and
/// don't widen. A ranking (today's Top 10s) has bigger posters, further apart, each with its place in
/// the ranking, which widen as a row's do, at their own height. A collection's row has a ranking's
/// posters, without places, starting a third of the way across the screen, after what the collection is
/// (`leadingRoom`, #107).
@MainActor
@Observable
final class RelatedMediaGroupViewModel: Identifiable {
    private(set) var group: RelatedMediaGroup

    /// The card the row is on: its focused poster, or its open platter.
    private(set) var highlightedItem: MediaItem.ID?
    /// True while opening: the open card starts on its focused poster, which tvOS draws lifted.
    var startsLifted = false
    /// Whether the open cards hold focus. The focused poster keeps it while the cards grow; they take
    /// it over once they're in place.
    var focusIsOnCards = false
    /// True for a moment before a poster widens: the row adds room at its end, which the poster then
    /// grows into. A scroll view can't scroll into width that's still animating in, so without it the
    /// last poster would run off the screen instead of pushing the others aside.
    private(set) var isMakingRoomToExtend = false
    /// How many of the row's posters are drawn, from its start: `postersDrawnAhead` past the furthest
    /// one focus has reached. The rest are space of their size, so the row lays out just as it would.
    /// Each poster drawn cost SwiftUI work on every frame Home scrolled, and a Home of rows of 16 kept an
    /// Apple TV's main thread busy for most of a second each time focus moved between rows.
    private(set) var drawnPosterCount = RelatedMediaGroupPosterView.Metrics.postersDrawnAhead
    /// Where a collection's row is, which places its posters, its description and its backdrop: where
    /// the row's view starts on the screen, and how wide the screen is. Nil for any other row, and until
    /// both are known.
    private(set) var collectionPlacement: CollectionPlacement?

    @ObservationIgnored private var cards: [MediaItem.ID: MediaCardViewModel] = [:]
    /// Where each poster is, in global coordinates, so the open cards can start and end exactly on top
    /// of them. Not observed: posters report their frames on every scroll, and that shouldn't redraw
    /// anything. They're read when the row opens or closes.
    @ObservationIgnored private var globalPosterFrames: [MediaItem.ID: CGRect] = [:]
    /// Scrolls the row, at once, so a poster's trailing edge is at the trailing edge of the row's view.
    /// The row's view sets it, as only a view can scroll its scroll view.
    @ObservationIgnored var scrollToPosterEnd: ((MediaItem.ID) -> Void)?
    /// How far the posters are moved toward the leading edge while a poster widening past the row's
    /// trailing edge pushes them along, in the very animation that widens it; once that has settled, the
    /// row scrolls that far instead, with nothing moving (`settleShift(after:)`). The row scrolling as
    /// the poster widened, its scroll and the poster's width kept their own time: a frame apart, at the
    /// widening's fastest, the poster's edge, which should only move out, went 30 points back and forth.
    private(set) var widenShift: CGFloat = 0
    /// How many times a poster has started widening, so a widening that has settled after focus moved
    /// on, and maybe back, leaves the row be.
    @ObservationIgnored private var widenings = 0
    /// How wide the row's view is, inside its insets: what the row shows of its posters.
    @ObservationIgnored private var visibleWidth: CGFloat = 0
    /// Where the part of the row in view starts, in its content, as it last scrolled. Not observed, like
    /// the poster frames.
    @ObservationIgnored private var scrolledTo: CGFloat = 0
    @ObservationIgnored private var idleTimer: Task<Void, Never>?
    @ObservationIgnored private let idleDelay: Duration
    @ObservationIgnored private let images: (any MediaImageResolver)?
    @ObservationIgnored private let userDataUpdates: UserDataUpdates?
    @ObservationIgnored private let requestUpdates: MediaRequestUpdates?
    /// Where the items' trailers play: in a poster once it has widened, and in the open card.
    @ObservationIgnored let trailers: TrailerPreviews?
    /// The screen's scale and size, which the artwork's sizes in pixels follow.
    @ObservationIgnored private var screen: (scale: CGFloat, size: CGSize)?
    /// Where the row's view starts on the screen, which a collection's placement is measured from.
    @ObservationIgnored private var rowMinX: CGFloat?

    /// - Parameters:
    ///   - images: where the items' artwork comes from.
    ///   - userDataUpdates: where the user got to in what they've played since the items loaded.
    ///   - requestUpdates: where asking for movies beyond the server has got to since they loaded.
    ///   - trailers: where the items' trailers play. Without it, none do.
    init(
        group: RelatedMediaGroup,
        images: (any MediaImageResolver)? = nil,
        userDataUpdates: UserDataUpdates? = nil,
        requestUpdates: MediaRequestUpdates? = nil,
        trailers: TrailerPreviews? = nil,
        idleDelay: Duration = RelatedMediaGroupPosterView.Metrics.idleDelay
    ) {
        self.group = group
        self.images = images
        self.userDataUpdates = userDataUpdates
        self.requestUpdates = requestUpdates
        self.trailers = trailers
        self.idleDelay = idleDelay
    }

    var id: RelatedMediaGroup.ID { group.id }

    /// Brings the row up to date with `group`, the same row loaded again, in place, so it keeps its
    /// place, focus and the posters still in it: each card is kept by item and given the item as loaded
    /// (`MediaCardViewModel.item`), a ranking's places follow the new order, and the cards of items gone
    /// go. Home holds what it loads while anything is open over it (`HomeViewModel.holdsRows`), so this
    /// comes at rest.
    func update(to group: RelatedMediaGroup) {
        guard group.id == id, group != self.group else { return }
        self.group = group
        let items = Set(group.items.map(\.id))
        cards = cards.filter { items.contains($0.key) }
        globalPosterFrames = globalPosterFrames.filter { items.contains($0.key) }
        for (index, item) in group.items.enumerated() {
            guard let card = cards[item.id] else { continue }
            if card.item != item { card.item = item }
            if isRanked, card.rank != index + 1 { card.rank = index + 1 }
        }
        // The poster focus was on has gone: it no longer widens, and nothing is pushed along for it.
        if let highlightedItem, !items.contains(highlightedItem) {
            idleTimer?.cancel()
            self.highlightedItem = nil
            if widenShift != 0 { widenShift = 0 }
        }
    }

    /// Whether this is a row of items in progress, whose cards are wide from the start.
    var isInProgress: Bool { group.style == .inProgress }

    /// Whether this is a ranking, such as today's Top 10: its posters twice as big as a row's, and as
    /// far apart again (the owner's ask), each with its place in the ranking.
    var isRanked: Bool { group.style == .ranked }

    /// Whether its posters are a ranking's size and spacing: a ranking's, and a collection's (the
    /// owner's ask: "tall rows with tall posters like top 10").
    var hasLargePosters: Bool { group.style.hasLargePosters }

    /// What a collection's row says of it before its posters, for a collection's row.
    var collection: CollectionRowDescription? { CollectionRowDescription(group) }

    /// Whether a poster widens once focus has stayed on it: in a row of posters or a ranking (the
    /// owner's ask). Cards in progress are wide already.
    private var widens: Bool { group.style != .inProgress }

    /// Whether its items' trailers play: in a row whose posters widen, not one of what's in progress.
    var playsTrailers: Bool { widens }

    /// The space between posters.
    var posterSpacing: CGFloat {
        hasLargePosters ? RelatedMediaGroupPosterView.Metrics.rankedPosterSpacing : RelatedMediaGroupPosterView.Metrics.posterSpacing
    }

    /// The item's card. A poster and the card that grows out of it share one, so they always agree.
    func card(for item: MediaItem) -> MediaCardViewModel {
        if let card = cards[item.id] { return card }
        let card = MediaCardViewModel(item: item, images: images, userDataUpdates: userDataUpdates, requestUpdates: requestUpdates)
        if isInProgress {
            card.isExtended = true
            card.showsProgress = true
        }
        if isRanked, let index = group.items.firstIndex(where: { $0.id == item.id }) {
            card.rank = index + 1
        }
        card.hasLargePoster = hasLargePosters
        cards[item.id] = card
        setArtworkSizes(of: card)
        return card
    }

    /// A poster's size in the row: as wide as its own shape makes it, and once it has widened, at least
    /// as wide as `extendedPosterWidth`. A poster that's wider already keeps its width.
    func posterSize(of card: MediaCardViewModel) -> CGSize {
        typealias Metrics = RelatedMediaGroupPosterView.Metrics
        if isInProgress { return Metrics.inProgressCardSize }
        let resting = restingSize(of: card)
        return CGSize(width: card.isExtended ? max(resting.width, extendedPosterWidth) : resting.width, height: resting.height)
    }

    /// How wide a poster widens to: a 16:9 thumbnail at the row's posters' height, a ranking's too.
    var extendedPosterWidth: CGFloat {
        typealias Metrics = RelatedMediaGroupPosterView.Metrics
        return hasLargePosters ? Metrics.extendedPosterWidth * Metrics.rankedScale : Metrics.extendedPosterWidth
    }

    /// The room a row adds at its end before the highlighted poster widens: as much as it grows.
    var extensionRoom: CGFloat {
        guard widens, let card = highlightedCard else { return 0 }
        return max(0, extendedPosterWidth - restingSize(of: card).width)
    }

    var highlightedCard: MediaCardViewModel? {
        highlightedItem.flatMap { cards[$0] }
    }

    var highlightedIndex: Int {
        group.items.firstIndex { $0.id == highlightedItem } ?? 0
    }

    /// The wide poster, if there is one.
    var extendedItem: MediaItem.ID? {
        highlightedCard?.isExtended == true ? highlightedItem : nil
    }

    func setLabelsShowing(_ isShowing: Bool) {
        for item in group.items {
            let card = card(for: item)
            if card.showsLabels != isShowing { card.showsLabels = isShowing }
        }
    }

    func posterMoved(_ item: MediaItem.ID, to globalFrame: CGRect) {
        globalPosterFrames[item] = globalFrame
    }

    /// The row scrolled, or its content changed size.
    func rowScrolled(_ geometry: ScrollGeometry) {
        scrolledTo = geometry.contentOffset.x + geometry.contentInsets.leading
        // The container: the insets, which tvOS's safe area makes 80 points each side, lie outside it,
        // and the visible rect reaches over them.
        visibleWidth = geometry.containerSize.width
    }

    /// Where the row scrolls when tvOS scrolls it to show `target`, a part of its content.
    ///
    /// tvOS works out where to scroll as focus moves, from the row as it is then. Moving on from the wide
    /// poster to the one after it, the wide poster is still wide: it narrows only once focus has moved.
    /// Everything after it then ends up further back than tvOS aimed, by as much as it narrows, so the
    /// row went that much too far, and onto the last poster, past its end, where it stayed: a scroll on
    /// its way keeps the scroll view from pulling back inside its content as it shrinks. So the row goes
    /// where tvOS would have aimed with the poster narrow, which is usually where it is: the poster focus
    /// moved to comes into view as the wide one narrows, and at the end of the row, the row pulls back
    /// with it, its end staying at the edge. Moving on again while it narrows, tvOS aims from the row
    /// partway there, so the row also never goes past where it ends once it has.
    func scrollTarget(for target: CGRect) -> CGRect {
        // Back to a collection's first poster, the row goes back to its start, its description showing
        // again: tvOS only brings the poster into view, which would leave the posters over it. Not for
        // a first poster too wide to show whole from the start, which widening has scrolled along.
        if leadingRoom > 0, let first = group.items.first, target.minX <= contentMaxX(of: first.id),
           visibleWidth == 0 || target.maxX <= visibleWidth {
            return CGRect(x: 0, y: target.minY, width: target.maxX, height: target.height)
        }
        // Only forward: going back, tvOS aims for a poster that doesn't move. Only a row whose posters
        // widen has one that narrows.
        guard widens, target.minX > scrolledTo else { return target }
        var aimed = target
        // Past the wide poster, not to it, as it widens.
        if let wide = extendedItem, extensionRoom > 0, target.maxX > contentMaxX(of: wide) + 1 {
            // Never back from where the row is: tvOS doesn't scroll to a poster that's in view.
            aimed.origin.x = max(scrolledTo, target.minX - extensionRoom)
        }
        // A point's leeway, as the row's laid out on whole pixels.
        if aimed.maxX > contentWidth + 1 {
            aimed.origin.x = max(scrolledTo, contentWidth - aimed.width)
        }
        return aimed
    }

    /// Whether the poster at `index` is drawn, rather than space of its size.
    func isDrawn(_ index: Int) -> Bool {
        index < drawnPosterCount
    }

    /// Whether the card at `index` is of a movie beyond the server, which Seerr suggested: its platter,
    /// and its full-screen card once selected, have Request and Information under its details in place
    /// of a card's actions.
    func isRequestable(at index: Int) -> Bool {
        !group.items[index].isOnServer
    }

    // MARK: Focus

    /// A poster got focus: it's now the highlighted card, and it widens if focus stays on it, or at once
    /// if its trailer plays already, as when the row closes onto it with its trailer playing on: a
    /// narrow poster shows no landscape art, so it would play unseen.
    func posterFocused(_ item: MediaItem.ID) {
        idleTimer?.cancel()
        drawPosters(beyond: item)
        withAnimation(RelatedMediaGroupPosterView.Metrics.extend) { moveHighlight(to: item) }
        if widens, let card = highlightedCard, !card.isExtended {
            startIdleTimer(for: item, widensAtOnce: trailers?.isPlaying(in: card) == true)
        }
        warmLandscapeArtwork(around: item)
    }

    /// Focus left the row's posters: nothing in it is highlighted any more.
    func focusLeft() {
        idleTimer?.cancel()
        withAnimation(RelatedMediaGroupPosterView.Metrics.extend) { moveHighlight(to: nil) }
        warmLandscapeArtwork(around: nil)
    }

    /// Sets the screen the cards' artwork is fetched for: its scale, and its size in points, which is the
    /// size of a platter's artwork.
    func setScreen(scale: CGFloat, size: CGSize) {
        screen = (scale, size)
        cards.values.forEach(setArtworkSizes)
        updateCollectionPlacement()
    }

    /// The row's view moved to `minX` on the screen, as it's laid out.
    func rowPlaced(atX minX: CGFloat) {
        rowMinX = minX
        updateCollectionPlacement()
    }

    private func updateCollectionPlacement() {
        guard collection != nil, let screen, let rowMinX else { return }
        let placement = CollectionPlacement(rowMinX: rowMinX, screenSize: screen.size)
        if placement != collectionPlacement { collectionPlacement = placement }
    }

    /// How far into the row its first poster starts: in a collection's, a third of the way across the
    /// screen, its description before it, the row's first item; nothing in any other row. Every position
    /// along the row counts it (`contentMaxX(of:)`).
    var leadingRoom: CGFloat { collectionPlacement?.leadingRoom ?? 0 }

    /// Where a collection's backdrop is, covering the row's whole section, which is the screen.
    var collectionBackdropURL: URL? {
        guard let collection, let screen else { return nil }
        return collection.backdropURL(from: images, pixelSize: RemoteImageViewModel.requestSize(for: screen.size, scale: screen.scale))
    }

    /// Where a collection's logo is, fitting inside `size`.
    func collectionLogoURL(fitting size: CGSize) -> URL? {
        guard let collection, let screen else { return nil }
        return collection.logoURL(from: images, pixelSize: RemoteImageViewModel.requestSize(for: size, scale: screen.scale))
    }

    /// The sizes, in pixels, a card's poster is drawn at resting in the row, and its landscape art and
    /// logo at most: the screen, and the details of a platter or full screen.
    private func setArtworkSizes(of card: MediaCardViewModel) {
        guard let screen else { return }
        let posterSize = isInProgress ? RelatedMediaGroupPosterView.Metrics.inProgressCardSize : restingSize(of: card)
        card.posterArtworkSize = RemoteImageViewModel.requestSize(for: posterSize, scale: screen.scale)
        card.landscapeArtworkSize = RemoteImageViewModel.requestSize(for: screen.size, scale: screen.scale)
        // Every card in a row of wide ones shows its landscape art at rest, so it's fetched at the
        // card's size, and at the screen's only for the few near focus, which may grow.
        card.restingLandscapeArtworkSize = isInProgress ? RemoteImageViewModel.requestSize(for: posterSize, scale: screen.scale) : nil
        card.logoArtworkSize = RemoteImageViewModel.requestSize(for: MediaCardView.Metrics.detailsLogoSize, scale: screen.scale)
    }

    /// A poster's size before it widens: as tall as the row's posters (a ranking's twice as tall), and
    /// as wide as its own shape makes it.
    private func restingSize(of card: MediaCardViewModel) -> CGSize {
        typealias Metrics = RelatedMediaGroupPosterView.Metrics
        let height = hasLargePosters ? Metrics.rankedPosterHeight : Metrics.posterSize.height
        return CGSize(width: height * card.posterAspectRatio, height: height)
    }

    // MARK: Opening

    func willOpen(on item: MediaItem.ID) {
        idleTimer?.cancel()
        isMakingRoomToExtend = false
        drawPosters(beyond: item)
        moveHighlight(to: item)
        startsLifted = true
        // Usually warm already, from its poster's focus. Not opening as the player closes, though: focus
        // left the row for the player, which cooled it, and its card filled the screen with the art a
        // card in a row of what's in progress rests with, a quarter of the screen across.
        warmLandscapeArtwork(around: item)
    }

    /// Widens the highlighted poster while it's hidden under its card, so closing lands on it: in a row
    /// whose posters widen.
    func extendHighlightedPoster() {
        guard widens else { return }
        if highlightedCard?.isExtended != true { highlightedCard?.isExtended = true }
    }

    /// Widens the poster the row opened on, hidden under its card, so closing lands on it, as wide as
    /// the card: only if it fits where it is. One reaching past the row's trailing edge would have the
    /// row scroll under the cards, and closing landed on posters moved from where they'd been, the one
    /// before it sliding in from the side and the one after it out. It stays as it was, and widens in
    /// view once focus has rested on it again.
    func extendHighlightedPosterInPlace() {
        guard widens, let item = highlightedItem, highlightedCard?.isExtended != true,
              shift(toShowWidening: item) == 0 else { return }
        highlightedCard?.isExtended = true
    }

    /// Makes another platter the highlighted card, moving the wide poster along with it.
    func highlightPlatter(_ item: MediaItem.ID) {
        // The row closes back onto its poster, and onto the posters in view around it.
        drawPosters(beyond: item)
        moveHighlight(to: item)
        extendHighlightedPoster()
        warmLandscapeArtwork(around: item)
    }

    // MARK: The open carousel

    /// The item at the center of the carousel.
    var openItem: MediaItem { group.items[highlightedIndex] }

    var openCard: MediaCardViewModel { card(for: openItem) }

    /// Whether the open card has grown to fill the screen.
    var openCardIsExpanded: Bool { openCard.viewState == .root }

    /// Where focus lands when it comes into the carousel: the open card, or its actions once it has
    /// expanded.
    var openCardFocus: BrowsingFocus {
        openCardIsExpanded ? .detail(openItem.id) : .platter(openItem.id)
    }

    /// Where each card goes in a carousel at `globalFrame`, while the browsing view is at `layer`.
    func carouselLayout(in globalFrame: CGRect, layer: ViewState) -> MediaItemLayout {
        typealias Metrics = RelatedMediaGroupCarouselView.Metrics
        return MediaItemLayout(
            size: globalFrame.size,
            itemCount: group.items.count,
            currentIndex: highlightedIndex,
            posterFrames: posterFrames(relativeTo: globalFrame.origin),
            liftedIndex: startsLifted ? highlightedIndex : nil,
            // tvOS enlarges a bigger card less, in proportion.
            liftScale: Metrics.liftScale(for: posterSize(of: openCard)),
            layer: layer,
            openCardState: openCard.viewState,
            showsArtworkOnPosters: isInProgress
        )
    }

    // MARK: Private

    /// The poster frames by index in the row, measured from `origin` instead of the global origin.
    private func posterFrames(relativeTo origin: CGPoint) -> [Int: CGRect] {
        var frames: [Int: CGRect] = [:]
        for (index, item) in group.items.enumerated() {
            if let frame = globalPosterFrames[item.id] {
                frames[index] = frame.offsetBy(dx: -origin.x, dy: -origin.y)
            }
        }
        return frames
    }

    /// Loads the landscape art of the highlighted card and those that would sit beside it as platters,
    /// ahead of time, so a poster widening, the row opening or sliding along fades into it as the cards
    /// move. Any other card's goes, so only a few screen-sized images are in memory.
    private func warmLandscapeArtwork(around item: MediaItem.ID?) {
        let reach = RelatedMediaGroupCarouselView.Metrics.neighborsDrawn
        let warm: Set<MediaItem.ID> = item.flatMap { item in
            group.items.firstIndex { $0.id == item }.map { index in
                Set(group.items[max(0, index - reach)...min(group.items.count - 1, index + reach)].map(\.id))
            }
        } ?? []
        // Only those that change: a write tells everything that reads it, whatever it writes.
        for item in group.items where warm.contains(item.id) {
            let card = card(for: item)
            if !card.isWarm { card.isWarm = true }
        }
        for card in cards.values where card.isWarm && !warm.contains(card.item.id) {
            card.isWarm = false
        }
    }

    /// Draws the posters up to `postersDrawnAhead` past `item`, if they aren't already: before the row
    /// can scroll them into view.
    private func drawPosters(beyond item: MediaItem.ID) {
        guard let index = group.items.firstIndex(where: { $0.id == item }) else { return }
        let count = index + 1 + RelatedMediaGroupPosterView.Metrics.postersDrawnAhead
        if count > drawnPosterCount { drawnPosterCount = count }
    }

    /// Where a poster ends in the row's content, which starts at the first poster, once the posters have
    /// the widths they're going to.
    private func contentMaxX(of item: MediaItem.ID) -> CGFloat {
        guard let index = group.items.firstIndex(where: { $0.id == item }) else { return 0 }
        let widths = group.items[...index].map { posterSize(of: card(for: $0)).width }
        return leadingRoom + widths.reduce(0, +) + CGFloat(index) * posterSpacing
    }

    /// How wide the row's content is once the posters have the widths they're going to, with the room
    /// it's making at its end.
    private var contentWidth: CGFloat {
        guard let last = group.items.last else { return 0 }
        return contentMaxX(of: last.id) + (isMakingRoomToExtend ? extensionRoom : 0)
    }

    private func moveHighlight(to item: MediaItem.ID?) {
        guard item != highlightedItem else { return }
        isMakingRoomToExtend = false
        // A poster still widening narrows back, the posters it pushed going back with it, in the same
        // animation.
        if widenShift != 0 { widenShift = 0 }
        // Its trailer stops at once as it narrows, or as another platter becomes the open card.
        if let card = highlightedCard { trailers?.stop(in: card) }
        highlightedCard?.isFocused = false
        if widens { highlightedCard?.isExtended = false }
        highlightedItem = item
        if let item, let target = group.items.first(where: { $0.id == item }) {
            card(for: target).isFocused = true
        }
    }

    private func startIdleTimer(for item: MediaItem.ID, widensAtOnce: Bool = false) {
        idleTimer = Task { [weak self, idleDelay] in
            if !widensAtOnce {
                // Its trailer gets ready a while before the poster widens to play it.
                let preparing = min(RelatedMediaGroupPosterView.Metrics.trailerPrepareDelay, idleDelay)
                try? await Task.sleep(for: preparing)
                guard !Task.isCancelled, let self, self.highlightedItem == item else { return }
                if let card = self.highlightedCard { self.trailers?.prepare(card.item) }
                try? await Task.sleep(for: idleDelay - preparing)
            }
            guard !Task.isCancelled, let self, self.highlightedItem == item else { return }
            self.isMakingRoomToExtend = true
            try? await Task.sleep(for: RelatedMediaGroupPosterView.Metrics.makingRoomDelay)
            guard !Task.isCancelled, self.highlightedItem == item else { return }
            let shift = self.shift(toShowWidening: item)
            self.widenings += 1
            let widening = self.widenings
            // Waits for the spring to be removed, not its nominal end, while it's still a few percent
            // short: the scroll takes over from the shift exactly where the shift ended.
            withAnimation(RelatedMediaGroupPosterView.Metrics.extend, completionCriteria: .removed) {
                self.highlightedCard?.isExtended = true
                self.isMakingRoomToExtend = false
                self.widenShift = shift
            } completion: { [weak self] in
                guard let self else { return }
                settleShift(after: widening)
                // Once it has widened, its trailer plays in it, and plays on as it grows into its platter
                // and on to full screen.
                if widening == widenings, let card = highlightedCard, card.isExtended { trailers?.play(in: card) }
            }
        }
    }

    /// How far the row must move to show `item` once it has widened: as far as it would reach past the
    /// row's trailing edge.
    func shift(toShowWidening item: MediaItem.ID) -> CGFloat {
        guard visibleWidth > 0, let card = group.items.first(where: { $0.id == item }).map(card(for:)) else { return 0 }
        let growth = max(restingSize(of: card).width, extendedPosterWidth) - posterSize(of: card).width
        return max(0, contentMaxX(of: item) + growth - (scrolledTo + visibleWidth))
    }

    /// The poster has widened and settled, pushing the posters along by `widenShift`: the row scrolls
    /// that far instead, with nothing moving, so it's scrolled where its scroll view and tvOS's focus
    /// see it. Unless focus has moved on since, which took the shift back.
    private func settleShift(after widening: Int) {
        guard widening == widenings, widenShift != 0, let item = extendedItem else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            widenShift = 0
            scrollToPosterEnd?(item)
        }
    }
}

extension RelatedMediaGroupViewModel {
    /// Where a collection's row is on the screen.
    struct CollectionPlacement: Equatable {
        /// Where the row's view starts, from the screen's leading edge.
        let rowMinX: CGFloat
        /// The screen's size, which the row's section fills (the owner's ask: "they should occupy the
        /// entire height of the window").
        let screenSize: CGSize

        /// How far into the row its first poster starts: a third of the way across the screen (the
        /// owner's ask), wherever the row's view starts.
        var leadingRoom: CGFloat { max(0, (screenSize.width / 3 - rowMinX).rounded()) }
    }
}
