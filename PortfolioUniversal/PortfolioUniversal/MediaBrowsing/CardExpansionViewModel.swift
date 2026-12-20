import Foundation
import Observation
import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Posters widening under the pointer (#99, the owner's asks: "hover for playing trailers and expanding a
/// card", then "on hover can you actually just expand the poster card in place like the tvOS version
/// does?"), as the TV widens a poster focus rests on: resting on a poster for `expandDelay` widens it in
/// its shelf, at its height, to its landscape art (`ExpandedCardLayout`), pushing the posters after it
/// along, with its logo, details and actions inside it (`ExpandedCardView`), and once it has widened, its
/// trailer plays in it after `trailerDelay`. The pointer leaving it narrows it back to its poster and
/// stops the trailer at once. One poster at a time. A wide card, which shows its landscape art already,
/// doesn't widen, as Continue Watching's don't on the TV.
///
/// **Scrolling goes by where the pointer is, not by its hover** (the owner's ask: "Scrolling should also
/// not make hovering dismiss as long as the mouse is on top of the card. we should also take the mouse
/// position at the end of a scroll to chose if a card expands"): while the page or a shelf scrolls by
/// hand (`scrollPhaseChanged(of:to:)`), coasting included, a card widened stays widened and nothing starts
/// widening; once every scroll has stopped, the card narrows back if it's no longer under the pointer
/// (the card's own place on the window, `expandedCardMoved(_:to:)`, against the pointer's, which the page
/// follows, `pointerMoved(to:)`), and the poster under the pointer starts widening, as if the pointer had
/// just come onto it, found from where each shelf's posters are (`registerShelf(_:cardAt:moves:)`). The
/// hover's own word is left out meanwhile: a Mac's doesn't follow what scrolls under a still pointer until
/// it moves, so a scroll took the card away, and left a poster under the pointer unwidened. **A card
/// narrowed back as soon as it left the pointer mid-scroll moved its row mid-scroll** (the owner's report:
/// "when you scroll a section with an expanded poster it kinda snaps in place multiple times"): the
/// narrowing scrolls its row, once it has settled, to where it was when the narrowing started, which
/// stopped a row coasting and threw it back, and the row then snapped to a poster's edge again. A page
/// opening over it, or the page going, takes the card back at once (`collapseAtOnce()`).
///
/// **The pointer fading out over a card doesn't narrow it back** (the owner's ask: "after the card
/// expands a few seconds without moving the mouse the cursor fades out of view and the hover ends
/// incorectly"): an iPad fades its pointer once it has rested a few seconds, and the card's hover ends
/// with it. A hover ending with the pointer last seen over the card, and still for `pointerFadeRest`,
/// is read as the pointer fading, where moving off the card comes straight after a move: the card stays
/// widened, its trailer playing, until the pointer shows again off it (`pointerMoved(to:)`), or its hover
/// begins over it again. So does a poster about to widen, as the pointer rests on it longer than the iPad
/// shows the pointer: it widens all the same. Each stays lifted meanwhile, as every poster does under a
/// pointer that has faded (`PointerFade`).
@MainActor
@Observable
final class CardExpansionViewModel {
    /// The poster widened, widening or narrowing back, if any.
    private(set) var expanded: Expansion?

    /// A poster widened under the pointer, or on its way.
    struct Expansion: Identifiable {
        let id = UUID()
        let card: MediaCardViewModel
        /// Whether it plays its trailer once it has widened.
        let playsTrailer: Bool
        /// Whether it has widened, or is widening: false as it starts, on its poster, and as it narrows
        /// back.
        var isGrown = false
        /// Whether the pointer faded out over it rather than leaving it, which keeps it widened until the
        /// pointer shows again.
        var pointerFaded = false
    }

    /// The open profile's trailers, which a card plays its item's in once it has widened.
    @ObservationIgnored var trailers: TrailerPreviews?
    /// Asks ahead for a card's details and where its item plays from, as it widens.
    @ObservationIgnored var prepare: (MediaCardViewModel) -> Void = { _ in }
    /// Whether the pointer widens nothing and narrows nothing back: while Request's choices are open from
    /// a poster's plus, widened or not (#100), whose popover the pointer moves into.
    @ObservationIgnored var isPaused = false {
        didSet {
            guard isPaused else { return }
            pending?.task.cancel()
            pending = nil
        }
    }

    @ObservationIgnored private var pending: Pending?
    /// Where the pointer is on the window while it's over the page, which stays where it is as what's
    /// under it scrolls.
    @ObservationIgnored private var pointer: CGPoint?
    /// Where the pointer was last seen on the window, and when it got there, which stays as it fades out
    /// or leaves the page.
    @ObservationIgnored private var lastPointer: (location: CGPoint, time: ContinuousClock.Instant)?
    /// What's being scrolled by hand: the page, or a shelf.
    @ObservationIgnored private var scrolling: Set<AnyHashable> = []
    /// Each shelf's poster at a point on the window, if any.
    @ObservationIgnored private var shelves: [AnyHashable: (CGPoint) -> PointedCard?] = [:]
    /// Each shelf's own motion as a poster widens (true) or narrows back (false), in the very animation
    /// that widens or narrows it.
    @ObservationIgnored private var shelfMotions: [AnyHashable: (MediaCardViewModel, Bool) -> Void] = [:]
    /// Where the card widened is on the window, as it last said.
    @ObservationIgnored private var expandedFrame: CGRect?
    @ObservationIgnored private let expandDelay: Duration
    @ObservationIgnored private let prefetchDelay: Duration
    @ObservationIgnored private let trailerDelay: Duration
    @ObservationIgnored private let pointerFadeRest: Duration

    /// A poster under a point on the window, as a shelf finds it.
    struct PointedCard {
        let card: MediaCardViewModel
        /// Whether it plays its trailer once it has widened.
        let playsTrailer: Bool
    }

    /// A poster the pointer rests on, about to widen.
    private struct Pending {
        let card: MediaCardViewModel
        let playsTrailer: Bool
        let task: Task<Void, Never>
        /// Whether the pointer faded out over it, which the card widened then starts as.
        var pointerFaded = false
    }

    /// - Parameters:
    ///   - expandDelay: how long the pointer rests on a poster before it widens.
    ///   - prefetchDelay: how long it rests before the card's landscape art starts loading, so it's there
    ///     as the card widens, without loading every poster's the pointer passes over.
    ///   - trailerDelay: how long after a card has widened its trailer starts.
    ///   - pointerFadeRest: how long the pointer must have been still for its hover ending over a card
    ///     widened to read as it fading out rather than leaving.
    init(
        expandDelay: Duration = Metrics.expandDelay,
        prefetchDelay: Duration = Metrics.prefetchDelay,
        trailerDelay: Duration = Metrics.trailerDelay,
        pointerFadeRest: Duration = Metrics.pointerFadeRest
    ) {
        self.expandDelay = expandDelay
        self.prefetchDelay = prefetchDelay
        self.trailerDelay = trailerDelay
        self.pointerFadeRest = pointerFadeRest
    }

    /// Whether what the page shows must stay as it is: while a card is widened or on its way back, which
    /// a row loaded again would move from under it, as on the TV.
    var holdsRows: Bool {
        expanded != nil
    }

    /// Whether a card is widened, or about to be.
    var isActive: Bool {
        expanded != nil || pending != nil
    }

    /// `card`'s widening, if it's the one widened or on its way back.
    func expansion(of card: MediaCardViewModel) -> Expansion? {
        expanded?.card === card ? expanded : nil
    }

    // MARK: The pointer

    /// The pointer came onto `card`'s poster: it widens once the pointer has rested there `expandDelay`,
    /// its landscape art loading, and where its trailer plays from being found, meanwhile. Back onto a
    /// card narrowing back, it widens again at once.
    ///
    /// - Parameter playsTrailer: whether the card plays its trailer once it has widened.
    /// Left out while the page scrolls, as what's under the pointer is found once it stops.
    func pointerEntered(_ card: MediaCardViewModel, playsTrailer: Bool) {
        guard !isPaused, !isScrolling else { return }
        if let expanded, expanded.card === card {
            if expanded.pointerFaded { self.expanded?.pointerFaded = false }
            if !expanded.isGrown { grow() }
            return
        }
        // Already on its way, as when the pointer's hover comes after a scroll has found it, or comes back
        // as the pointer shows again.
        if pending?.card === card {
            pending?.pointerFaded = false
            return
        }
        pending?.task.cancel()
        let task = Task { [weak self, prefetchDelay, expandDelay] in
            try? await Task.sleep(for: prefetchDelay)
            guard !Task.isCancelled else { return }
            self?.prefetchArtwork(of: card)
            if playsTrailer { self?.trailers?.prepare(card.item) }
            try? await Task.sleep(for: expandDelay - prefetchDelay)
            guard !Task.isCancelled else { return }
            self?.expandPending()
        }
        pending = Pending(card: card, playsTrailer: playsTrailer, task: task)
    }

    /// The pointer left `card`'s poster: one about to widen doesn't, and one widened narrows back, unless
    /// the pointer faded out over it (`pointerFadedOut`, `pointerFaded(over:)`). Left out while the page
    /// scrolls, which goes by where the card is (`expandedCardMoved(_:to:)`).
    func pointerLeft(_ card: MediaCardViewModel) {
        guard !isPaused, !isScrolling else { return }
        if let pending, pending.card === card {
            if pointerFaded(over: card) {
                self.pending?.pointerFaded = true
            } else {
                pending.task.cancel()
                self.pending = nil
            }
        }
        guard expanded?.card === card else { return }
        if pointerFadedOut {
            expanded?.pointerFaded = true
        } else {
            collapse()
        }
    }

    /// Whether the pointer, last seen over the card widened and still since for `pointerFadeRest`, faded
    /// out over it, as an iPad's does once it has rested a few seconds, rather than leaving it, which
    /// comes straight after a move.
    private var pointerFadedOut: Bool {
        guard let lastPointer, let expandedFrame, expandedFrame.contains(lastPointer.location) else { return false }
        return ContinuousClock.now - lastPointer.time >= pointerFadeRest
    }

    /// Whether the pointer, last seen over `card`'s poster and still since for `pointerFadeRest`, faded out
    /// over it rather than leaving it.
    private func pointerFaded(over card: MediaCardViewModel) -> Bool {
        guard let lastPointer, ContinuousClock.now - lastPointer.time >= pointerFadeRest else { return false }
        return shelves.values.lazy.compactMap { $0(lastPointer.location) }.first?.card === card
    }

    // MARK: Scrolling

    /// Whether the page or a shelf is being scrolled by hand.
    var isScrolling: Bool {
        !scrolling.isEmpty
    }

    /// The pointer moved to `location` on the window, or left the page or faded out (nil). Showing again
    /// off a card it faded out over, it narrows the card back.
    func pointerMoved(to location: CGPoint?) {
        pointer = location
        guard let location else { return }
        lastPointer = (location, .now)
        // Seen again off what it faded out over; while a scroll goes on, as it stops.
        if let pending, pending.pointerFaded, shelves.values.lazy.compactMap({ $0(location) }).first?.card !== pending.card {
            pending.task.cancel()
            self.pending = nil
        }
        guard !isScrolling else { return }
        if expanded?.pointerFaded == true, let expandedFrame, !expandedFrame.contains(location) { collapse() }
    }

    /// The page or a shelf, `source`, changed how it's scrolling. Scrolled by hand, nothing starts
    /// widening; once everything has stopped, the poster under the pointer starts widening. A scroll the
    /// app makes itself, such as a shelf's to show all of a card widened, isn't the pointer's, and one by
    /// hand carries on through it.
    func scrollPhaseChanged(of source: AnyHashable, to phase: ScrollPhase) {
        if phase == .idle {
            guard scrolling.remove(source) != nil, scrolling.isEmpty else { return }
            pointerSettled()
        } else if phase != .animating {
            guard scrolling.insert(source).inserted, scrolling.count == 1 else { return }
            pending?.task.cancel()
            pending = nil
        }
    }

    /// The card widened, `card`, is at `frame` on the window, which says, once a scroll stops, whether it's
    /// still under the pointer.
    func expandedCardMoved(_ card: MediaCardViewModel, to frame: CGRect) {
        guard expanded?.card === card else { return }
        expandedFrame = frame
    }

    /// Finds which of a shelf's posters is under a point on the window, if any, as a scroll stops, and
    /// moves the shelf as one of its posters widens or narrows back (`moves`), in the very animation, so
    /// the shelf moves from the same frame as the card: told a frame later, from the view's `onChange`,
    /// its push started a frame behind the card's widening, which starts fast, and the posters past the
    /// card went out 37 points too far and back (seen in the simulator).
    func registerShelf(
        _ id: AnyHashable,
        cardAt: @escaping (CGPoint) -> PointedCard?,
        moves: @escaping (MediaCardViewModel, _ widens: Bool) -> Void = { _, _ in }
    ) {
        shelves[id] = cardAt
        shelfMotions[id] = moves
    }

    func unregisterShelf(_ id: AnyHashable) {
        shelves[id] = nil
        shelfMotions[id] = nil
    }

    /// Narrows the card widened back once the pointer is off it, or has left the page.
    private func keepOnlyUnderPointer() {
        guard let expanded, expanded.isGrown else { return }
        guard let pointer else {
            collapse()
            return
        }
        // Where it is isn't known yet: as it was.
        guard let expandedFrame, !expandedFrame.contains(pointer) else { return }
        collapse()
    }

    /// The page has stopped scrolling: the poster under the pointer starts widening, as if the pointer
    /// had just come onto it.
    private func pointerSettled() {
        keepOnlyUnderPointer()
        guard !isPaused, let pointer else { return }
        guard let found = shelves.values.lazy.compactMap({ $0(pointer) }).first else { return }
        pointerEntered(found.card, playsTrailer: found.playsTrailer)
    }

    // MARK: Widening

    /// The widened card has appeared on its poster: it widens, and once it has, plays its trailer.
    func cardAppeared() {
        guard expanded?.isGrown == false else { return }
        grow()
    }

    /// The widened card has settled: its trailer plays in it, after `trailerDelay`.
    func cardSettled() {
        guard let expanded, expanded.isGrown, expanded.playsTrailer else { return }
        trailers?.play(in: expanded.card, after: trailerDelay)
    }

    /// Narrows the widened card back to its poster, its trailer stopping at once, and takes it away once
    /// it's there.
    func collapse() {
        guard let expanded, expanded.isGrown else { return }
        let id = expanded.id
        stopTrailer(in: expanded.card)
        withAnimation(Metrics.shrink, completionCriteria: .removed) {
            self.expanded?.isGrown = false
            self.expanded?.pointerFaded = false
            for move in shelfMotions.values { move(expanded.card, false) }
        } completion: { [weak self] in
            guard let self, self.expanded?.id == id, self.expanded?.isGrown == false else { return }
            self.expanded = nil
            self.expandedFrame = nil
        }
    }

    /// Takes the widened card back at once, and forgets one about to widen: as the page scrolls, a page
    /// opens over it, or the page goes.
    func collapseAtOnce() {
        pending?.task.cancel()
        pending = nil
        removeExpanded()
    }

    private func grow() {
        guard let id = expanded?.id, let card = expanded?.card else { return }
        card.isWarm = true
        withAnimation(Metrics.grow, completionCriteria: .removed) {
            expanded?.isGrown = true
            for move in shelfMotions.values { move(card, true) }
        } completion: { [weak self] in
            guard self?.expanded?.id == id else { return }
            self?.cardSettled()
        }
    }

    private func expandPending() {
        guard let pending else { return }
        self.pending = nil
        removeExpanded()
        pending.card.isWarm = true
        prepare(pending.card)
        if pending.playsTrailer { trailers?.prepare(pending.card.item) }
        expandedFrame = nil
        expanded = Expansion(card: pending.card, playsTrailer: pending.playsTrailer, pointerFaded: pending.pointerFaded)
    }

    private func removeExpanded() {
        guard let expanded else { return }
        stopTrailer(in: expanded.card)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { self.expanded = nil }
        expandedFrame = nil
    }

    private func stopTrailer(in card: MediaCardViewModel) {
        trailers?.stop(in: card)
        card.isWarm = false
    }

    /// Starts loading the landscape art a card widens into, so it's in memory as it does.
    private func prefetchArtwork(of card: MediaCardViewModel) {
        guard let url = card.landscapeArtworkURL else { return }
        Task { _ = try? await ImagePipeline.shared.image(for: url, priority: .high) }
    }
}

extension CardExpansionViewModel {
    struct Metrics {
        /// How long the pointer rests on a poster before it widens, as long as focus rests on the TV's
        /// (the owner's ask: "We should increase the hover time before expanding a poster to be at least
        /// 5 seconds"; it was 0.6 s, mine).
        static let expandDelay = Duration.seconds(5)
        /// How long it rests before the card's art starts loading, and where its trailer plays from is
        /// found, as the TV finds a poster's once focus has rested on it 3 s, so the server has 2 s to get
        /// a stream ready. Mine, after the TV's.
        static let prefetchDelay = Duration.seconds(3)
        /// How long after a card has widened its trailer starts, as long as the TV's platter waits. Mine.
        static let trailerDelay = Duration.seconds(1)
        /// How long the pointer must have been still for its hover ending over a card widened to read as
        /// it fading out, as for a lift (mine).
        static let pointerFadeRest = PointerFade.Metrics.rest
        /// How a poster widens, and narrows back: curves that stop at their end, since the card goes once
        /// it has narrowed (`.removed`), as the TV's card motion does. Mine.
        static let grow = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: growDuration / .seconds(1))
        static let growDuration = Duration.milliseconds(320)
        static let shrink = Animation.timingCurve(0.4, 0, 0.2, 1, duration: shrinkDuration / .seconds(1))
        static let shrinkDuration = Duration.milliseconds(240)
    }
}
