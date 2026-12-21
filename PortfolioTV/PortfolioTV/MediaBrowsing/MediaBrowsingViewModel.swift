import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// The groups being browsed, which one's row is open and which layer the browsing view is in, and the
/// order things happen as cards move between layers. Opening puts the cards exactly on top of their
/// posters (which hide underneath) and then enters `.preview`; closing returns to `.root`, shrinking
/// the cards back onto the posters before showing them again. Setting the previewed card to `.root`
/// expands it to fill the screen.
///
/// Focus never moves while cards are moving: a tvOS focus update at the start of an animation stalls
/// its first frames. It moves to the cards once they've grown, and back to the posters once they've
/// shrunk. `@FocusState` can only live in a view, so the view passes in its binding.
///
/// Labels stay out of the motion: as a row opens or closes, the labels on show fade out at once, and
/// the ones for the new layer fade in only after the cards have stopped.
@MainActor
@Observable
final class MediaBrowsingViewModel {
    typealias Focus = FocusState<BrowsingFocus?>.Binding

    /// The groups browsed, a view model each. Rows added after them keep each one's (`setGroups(_:)`).
    private(set) var groups: [RelatedMediaGroupViewModel] = []
    /// The layer the browsing view is in. Every view inside it inherits it.
    private(set) var viewState: ViewState = .root
    /// The group whose row is open as a carousel.
    private(set) var openGroup: RelatedMediaGroupViewModel?
    /// The poster focus left in the row it was in before, where it lands going back to that row,
    /// rather than on whichever poster is nearest: going down from the end of a long row to a short one
    /// and back up returns to where it was. Focus moving on from the next row too forgets it.
    private(set) var posterLeftBehind: BrowsingFocus?

    @ObservationIgnored private var focusedGroup: RelatedMediaGroupViewModel?
    @ObservationIgnored private var closingGroup: RelatedMediaGroupViewModel?
    /// Set while focus returns from the cards to a poster, when it's briefly on nothing at all.
    @ObservationIgnored private var isReturningFocusToPoster = false
    /// Set when Back comes while the cards are still growing: they close once they've grown. Turning
    /// round partway, a row of wide cards' pictures would jump, since they move one way opening and
    /// another closing.
    @ObservationIgnored private var closesOnceGrown = false
    /// Set while the open row opened straight onto a full-screen card (`openOnFullScreenCard`): Back from
    /// it shrinks it straight back onto its poster, as it came, rather than stepping back to its platter.
    @ObservationIgnored private var closesStraightToPoster = false
    /// Set while the open row opens straight onto a full-screen card as the player closes over it
    /// (`openOnFullScreenCard`): the card is at full screen at once, with no motion.
    @ObservationIgnored private var opensAtOnce = false
    /// Whether the page is at its top, showing the whole header, as it starts and as focus comes back up
    /// into the header, until focus comes down into the first row.
    @ObservationIgnored private var isAtTop = true

    @ObservationIgnored private let onPlay: PlayAction?
    @ObservationIgnored private let images: (any MediaImageResolver)?
    @ObservationIgnored private let userDataUpdates: UserDataUpdates?
    @ObservationIgnored private let requestUpdates: MediaRequestUpdates?
    @ObservationIgnored private let trailers: TrailerPreviews?
    /// The screen's scale and size, which each group's artwork is fetched for, rows added later included.
    @ObservationIgnored private var screen: (scale: CGFloat, size: CGSize)?

    /// - Parameters:
    ///   - images: where the items' artwork comes from.
    ///   - userDataUpdates: where the user got to in what they've played since the items loaded.
    ///   - requestUpdates: where asking for movies beyond the server has got to since they loaded.
    ///   - trailers: where the items' trailers play: in a poster once it has widened, and in the open
    ///     card. Without it, none do.
    ///   - onPlay: plays an item, from the beginning or resuming. Without it, nothing plays.
    init(
        groups: [RelatedMediaGroup],
        images: (any MediaImageResolver)? = nil,
        userDataUpdates: UserDataUpdates? = nil,
        requestUpdates: MediaRequestUpdates? = nil,
        trailers: TrailerPreviews? = nil,
        onPlay: PlayAction? = nil
    ) {
        self.images = images
        self.userDataUpdates = userDataUpdates
        self.requestUpdates = requestUpdates
        self.trailers = trailers
        self.onPlay = onPlay
        self.groups = groups.map { makeViewModel(for: $0) }
    }

    /// Takes `groups` in place of the groups it has, as rows are added after them: each group it has
    /// already keeps its view model, and with it its row's state (the card it's on, the posters drawn,
    /// the cards themselves), and the rest get new ones. Home holds new rows while one is open, so the
    /// open row is never one replaced.
    func setGroups(_ groups: [RelatedMediaGroup]) {
        guard groups != self.groups.map(\.group) else { return }
        let kept = Dictionary(self.groups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.groups = groups.map { group in
            // A row showing is brought up to date in place, so it keeps its place, its posters and focus.
            if let viewModel = kept[group.id] {
                viewModel.update(to: group)
                return viewModel
            }
            return makeViewModel(for: group)
        }
    }

    private func makeViewModel(for group: RelatedMediaGroup) -> RelatedMediaGroupViewModel {
        let viewModel = RelatedMediaGroupViewModel(
            group: group,
            images: images,
            userDataUpdates: userDataUpdates,
            requestUpdates: requestUpdates,
            trailers: trailers
        )
        if let screen { viewModel.setScreen(scale: screen.scale, size: screen.size) }
        return viewModel
    }

    /// The row focus came into, moving from `old` to `new`: a poster's, from anywhere but that row. Nil
    /// within a row, and on the open cards.
    func rowEntered(from old: BrowsingFocus?, to new: BrowsingFocus?) -> RelatedMediaGroup.ID? {
        guard case .poster(_, let row) = new else { return nil }
        if case .poster(_, let previous) = old, previous == row { return nil }
        return row
    }

    /// Plays an item as a card's actions ask, if anything plays. The card's detail view is behind the
    /// player already.
    var playsFromCards: ((MediaItem, PlaybackStart) -> Void)? {
        onPlay.map { play in { play($0, $1, nil) } }
    }

    /// Sets the screen the cards' artwork is fetched for: its scale, and its size in points, which is the
    /// size of a platter's artwork.
    func setScreen(scale: CGFloat, size: CGSize) {
        screen = (scale, size)
        groups.forEach { $0.setScreen(scale: scale, size: size) }
    }

    func isOpen(_ group: RelatedMediaGroupViewModel) -> Bool {
        openGroup === group
    }

    /// Whether the open cards hold focus, so the posters behind them mustn't take it.
    var cardsHoldFocus: Bool {
        openGroup?.focusIsOnCards == true
    }

    /// Where focus lands coming into `group`'s row from elsewhere: the poster it left there, if it has
    /// just come from that row, and otherwise wherever tvOS puts it.
    func posterToComeBack(to group: RelatedMediaGroupViewModel) -> BrowsingFocus? {
        guard case .poster(_, let groupID) = posterLeftBehind, groupID == group.id else { return nil }
        return posterLeftBehind
    }

    /// Where focus falls back to once the cards give it up: the poster they closed on.
    var posterToReturnTo: BrowsingFocus? {
        guard let openGroup, let item = openGroup.highlightedItem else { return nil }
        return .poster(item, group: openGroup.id)
    }

    /// The item a focused poster plays when it's selected, rather than opening its row: in a row of
    /// what's in progress, such as Continue Watching, if anything plays.
    func itemPlayedOnSelect(at focus: BrowsingFocus?) -> MediaItem? {
        guard onPlay != nil, case .poster(let item, let groupID) = focus,
              let group = groups.first(where: { $0.id == groupID }), group.isInProgress else { return nil }
        return group.group.items.first { $0.id == item && $0.isOnServer }
    }

    /// The card of the poster or platter at `focus`, once focus has moved there: its row's highlighted
    /// card. Nil for anything else, such as a full-screen card's actions.
    func card(at focus: BrowsingFocus?) -> MediaCardViewModel? {
        switch focus {
        case .poster(_, let groupID): groups.first { $0.id == groupID }?.highlightedCard
        case .platter: openGroup?.highlightedCard
        case .detail, nil: nil
        }
    }

    /// Where focus belongs while the open card fills the screen and its actions hold focus: on them.
    var fullScreenActions: BrowsingFocus? {
        guard let openGroup, openGroup.focusIsOnCards, openGroup.highlightedCard?.viewState == .root,
              let item = openGroup.highlightedItem else { return nil }
        return .detail(item)
    }

    /// Whether Menu steps back through the open row. Otherwise it does what it always does.
    var canStepBack: Bool {
        openGroup != nil
    }

    /// A poster was selected: its row opens on it, a movie beyond the server, which Seerr suggested,
    /// too, whose platter shows Request. In a row of what's in progress, such as Continue Watching,
    /// what's on the server plays instead, from where it was left, and the row opens on its full-screen
    /// card behind the player as it closes.
    func select(_ item: MediaItem, in group: RelatedMediaGroupViewModel) {
        guard openGroup == nil else { return }
        if group.isInProgress, item.isOnServer, let onPlay {
            onPlay(item, .resuming) { [weak self, weak group] in
                guard let self, let group else { return }
                self.openOnFullScreenCard(item.id, in: group)
            }
            return
        }
        group.willOpen(on: item.id)
        openGroup = group
    }

    /// Opens `group`'s row straight onto `item`'s full-screen card, skipping the platter, as the player
    /// closes over it. The card's own `viewState` is set to `.root` while it's still a poster, which
    /// changes nothing at the `.root` layer; entering `.preview` then takes it straight to full screen,
    /// at once, so it's there as the player fades (the owner's ask: grown from its poster, it showed
    /// growing under a player closed as it opened). Back shrinks it straight back onto its poster (the
    /// owner's ask: its platters were a step nobody asked for).
    func openOnFullScreenCard(_ item: MediaItem.ID, in group: RelatedMediaGroupViewModel) {
        guard openGroup == nil else { return }
        group.willOpen(on: item)
        group.highlightedCard?.viewState = .root
        openGroup = group
        closesStraightToPoster = true
        opensAtOnce = true
    }

    /// Runs once the cards are on screen on top of their posters: grows them into the preview, or puts
    /// them there at once, opening as the player closes.
    func growIntoPreview(focus: Focus) {
        guard let group = openGroup else { return }
        if opensAtOnce {
            opensAtOnce = false
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { viewState = .preview }
            grown(group, focus: focus, animatesLabels: false)
            return
        }
        withAnimation(MediaCardView.Metrics.labelFadeOut) { group.setLabelsShowing(false) }
        withAnimation(RelatedMediaGroupCarouselView.Metrics.layerChange, completionCriteria: .logicallyComplete) {
            viewState = .preview
        } completion: { [self] in
            grown(group, focus: focus, animatesLabels: true)
        }
    }

    /// The cards have grown into the preview.
    private func grown(_ group: RelatedMediaGroupViewModel, focus: Focus, animatesLabels: Bool) {
        guard let item = group.highlightedItem, viewState == .preview else { return }
        // Back came while they grew: they go straight back, onto the poster, which still has focus and so
        // is still lifted.
        if closesOnceGrown {
            closesOnceGrown = false
            close(group, on: item, focus: focus)
            return
        }
        // From here on the poster frame means the resting one: closing shrinks back to it, and the poster
        // lifts again on its own when it gets focus back. Not before: the cards are placed from it on
        // every frame, and they'd start from the smaller, resting poster.
        group.startsLifted = false
        // The cards have grown: now focus can move to the open one, and the details can appear. Only now
        // does the poster under the open card widen, so closing lands on a wide poster, if it fits where
        // it is. Widening it first would switch the card to its landscape art at once, with no fade.
        group.extendHighlightedPosterInPlace()
        group.focusIsOnCards = true
        // A card that went straight to full screen gives focus to its actions.
        moveFocus(focus, to: group.highlightedCard?.viewState == .root ? .detail(item) : .platter(item))
        withAnimation(animatesLabels ? MediaCardView.Metrics.labelFadeIn : nil) { group.setLabelsShowing(true) }
        // The open card plays its trailer, or plays on with the one its poster played. Not opening as
        // the player closes, onto what just played.
        if animatesLabels { playTrailer(in: group) }
    }

    /// How long focus rests on a platter before its trailer plays, so sliding along the row asks for
    /// none on the way: mine.
    static let platterTrailerDelay: Duration = .seconds(1)

    /// Plays the open card's trailer once focus has rested on it for a moment, unless it plays already.
    private func playTrailer(in group: RelatedMediaGroupViewModel) {
        guard group.playsTrailers, let card = group.highlightedCard else { return }
        group.trailers?.play(in: card, after: Self.platterTrailerDelay)
    }

    /// The special section (a Top 10 or a collection's row, `RelatedMediaGroup.Style.isSpecialSection`)
    /// focus moving from `old` to `new` comes into from another row or from outside the rows, whose
    /// posters the page scrolls to the screen's middle (the owner's ask: "when you select a special
    /// section like a collection we scroll the posters to the center"), so a collection's section fills
    /// the screen (#107; "they should occupy the entire height of the window"): tvOS's own focus scroll
    /// only brings the poster into view, leaving a Top 10's posters low and part of a collection's
    /// section off the screen. Not as cards close back onto a poster, nor moving along the row.
    func specialSectionEntered(from old: BrowsingFocus?, to new: BrowsingFocus?) -> RelatedMediaGroup.ID? {
        guard !isReturningFocusToPoster, openGroup == nil, let row = rowEntered(from: old, to: new),
              groups.first(where: { $0.id == row })?.group.style.isSpecialSection == true else { return nil }
        switch old {
        case nil, .poster: return row
        case .platter, .detail: return nil
        }
    }

    /// The page is scrolling back to its top, as focus comes up into the header.
    func scrolledToTop() {
        isAtTop = true
    }

    /// Whether focus moving from `old` to `new` comes into the first row so that the page scrolls it to
    /// where it rests (`MediaBrowsingView`'s `firstRowTop`), the same both ways (the owner's call): down
    /// from the header, the page at its top (from outside the rows, such as Home's banner), or up from
    /// another row, where tvOS's own scroll left the row's title near the screen's top. Not as cards
    /// close back onto a poster, nor coming back into the row from the sidebar once the page has left
    /// its top. Coming down, the page has left its top.
    func scrollsToFirstRow(from old: BrowsingFocus?, to new: BrowsingFocus?) -> Bool {
        guard !isReturningFocusToPoster, openGroup == nil,
              case .poster(_, let groupID) = new, groupID == groups.first?.id else { return false }
        switch old {
        case nil:
            guard isAtTop else { return false }
            isAtTop = false
            return true
        case .poster(_, let previousGroup):
            return previousGroup != groupID
        case .platter, .detail:
            return false
        }
    }

    func focusMoved(to newValue: BrowsingFocus?) {
        switch newValue {
        case .poster(let item, let groupID):
            guard openGroup == nil, let group = groups.first(where: { $0.id == groupID }) else { return }
            isReturningFocusToPoster = false
            if focusedGroup !== group {
                leavePosters()
            }
            focusedGroup = group
            group.posterFocused(item)
        case .platter(let item):
            // Moving between platters makes the newly focused one the open card; the row slides.
            guard let group = openGroup, viewState == .preview, group.highlightedCard?.viewState == .preview, item != group.highlightedItem else { return }
            withAnimation(RelatedMediaGroupCarouselView.Metrics.platterSlide) { group.highlightPlatter(item) }
            playTrailer(in: group)
        case .detail:
            break
        case nil:
            guard openGroup == nil, !isReturningFocusToPoster else { return }
            leavePosters()
            focusedGroup = nil
        }
    }

    /// Focus left the row it was in, for another row or for something else, such as Home's banner: it
    /// remembers the poster it was on there.
    private func leavePosters() {
        guard let group = focusedGroup else { return }
        if let item = group.highlightedItem {
            posterLeftBehind = .poster(item, group: group.id)
        }
        group.focusLeft()
    }

    /// A platter was selected, or Down pressed on it: it grows to fill the screen, its actions taking
    /// focus. A movie beyond the server, which Seerr suggested, too, whose actions are Request and
    /// Information.
    func expand(_ item: MediaItem.ID, focus: Focus) {
        // The open card keeps focus while it shrinks back, but it can't expand from there.
        guard let group = openGroup, viewState == .preview, group.highlightedCard?.viewState == .preview else { return }
        group.highlightPlatter(item)
        withAnimation(RelatedMediaGroupCarouselView.Metrics.layerChange) { group.highlightedCard?.viewState = .root }
        // The platter that had focus can't keep it, so focus moves to the full-screen actions.
        moveFocus(focus, to: .detail(item))
    }

    func stepBack(focus: Focus) {
        guard let group = openGroup, let item = group.highlightedItem, viewState == .preview else { return }
        // Still growing: they close once they've grown.
        guard group.focusIsOnCards else {
            closesOnceGrown = true
            return
        }
        if group.highlightedCard?.viewState == .root, closesStraightToPoster {
            // Straight back onto the poster: the card's own state goes back to `.preview` in the same
            // motion as the row closes, which at `.root` is a poster either way. Focus goes to the card
            // as it shrinks, as closing from a platter leaves it there, since its actions go.
            moveFocus(focus, to: .platter(item))
            close(group, on: item, focus: focus, fromFullScreen: true)
        } else if group.highlightedCard?.viewState == .root {
            withAnimation(RelatedMediaGroupCarouselView.Metrics.layerChange) { group.highlightedCard?.viewState = .preview }
            moveFocus(focus, to: .platter(item))
        } else {
            close(group, on: item, focus: focus)
        }
    }

    /// Closes the open row at once, with nothing moving, as another section is chosen: coming back shows
    /// the rows at rest, not the row, its full-screen card or the page that was over it. Focus is in the
    /// section chosen, so nothing hands it to the poster; the row remembers it, where focus coming back
    /// into the row lands. A motion still running finds the row closed and leaves it be.
    func closeAtOnce() {
        guard let group = openGroup else { return }
        if let card = group.highlightedCard { trailers?.stop(in: card) }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            group.highlightedCard?.viewState = .preview
            group.focusIsOnCards = false
            group.startsLifted = false
            group.setLabelsShowing(true)
            viewState = .root
            openGroup = nil
        }
        closesOnceGrown = false
        closesStraightToPoster = false
        closingGroup = nil
        isReturningFocusToPoster = false
        focusedGroup = group
        leavePosters()
        focusedGroup = nil
    }

    /// Runs once the posters are back on screen: they've landed, so their titles can fade in.
    func groupDidClose() {
        withAnimation(MediaCardView.Metrics.labelFadeIn) { closingGroup?.setLabelsShowing(true) }
        closingGroup = nil
    }

    private func close(_ group: RelatedMediaGroupViewModel, on item: MediaItem.ID, focus: Focus, fromFullScreen: Bool = false) {
        // A trailer playing in the open card plays on in the poster it closes onto (the owner's call),
        // which widens at once to show it if it's narrow (`RelatedMediaGroupViewModel.posterFocused`).
        closingGroup = group
        isReturningFocusToPoster = true
        closesStraightToPoster = false
        withAnimation(MediaCardView.Metrics.labelFadeOut) { group.setLabelsShowing(false) }
        // Only once the cards are on their posters: removing them while they're still moving makes them
        // jump onto the posters.
        withAnimation(RelatedMediaGroupCarouselView.Metrics.layerChange, completionCriteria: .removed) {
            if fromFullScreen { group.highlightedCard?.viewState = .preview }
            viewState = .root
        } completion: { [self] in
            // The cards are back on their posters. The chosen poster gets focus before the cards
            // go: removing them first lets tvOS pick a poster itself, lighting up the row's first
            // one for a moment.
            group.focusIsOnCards = false
            Task { @MainActor in
                focus.wrappedValue = .poster(item, group: group.id)
                openGroup = nil
            }
        }
    }

    /// Focus can only move to a view once it's on screen and enabled, so this waits for the next update.
    private func moveFocus(_ focus: Focus, to target: BrowsingFocus) {
        Task { @MainActor in focus.wrappedValue = target }
    }
}
