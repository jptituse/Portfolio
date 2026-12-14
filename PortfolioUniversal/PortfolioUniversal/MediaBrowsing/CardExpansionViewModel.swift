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
/// The page scrolling, a page opening over it, or the page going takes the card back at once
/// (`collapseAtOnce()`).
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
    }

    /// The open profile's trailers, which a card plays its item's in once it has widened.
    @ObservationIgnored var trailers: TrailerPreviews?
    /// Asks ahead for a card's details and where its item plays from, as it widens.
    @ObservationIgnored var prepare: (MediaCardViewModel) -> Void = { _ in }
    /// Whether the pointer widens nothing and narrows nothing back: while Request's choices are open from
    /// a poster's plus or a widened card's Request (#100), whose popover the pointer moves into.
    @ObservationIgnored var isPaused = false {
        didSet {
            guard isPaused else { return }
            pending?.task.cancel()
            pending = nil
        }
    }

    @ObservationIgnored private var pending: Pending?
    @ObservationIgnored private let expandDelay: Duration
    @ObservationIgnored private let prefetchDelay: Duration
    @ObservationIgnored private let trailerDelay: Duration

    /// A poster the pointer rests on, about to widen.
    private struct Pending {
        let card: MediaCardViewModel
        let playsTrailer: Bool
        let task: Task<Void, Never>
    }

    /// - Parameters:
    ///   - expandDelay: how long the pointer rests on a poster before it widens.
    ///   - prefetchDelay: how long it rests before the card's landscape art starts loading, so it's there
    ///     as the card widens, without loading every poster's the pointer passes over.
    ///   - trailerDelay: how long after a card has widened its trailer starts.
    init(
        expandDelay: Duration = Metrics.expandDelay,
        prefetchDelay: Duration = Metrics.prefetchDelay,
        trailerDelay: Duration = Metrics.trailerDelay
    ) {
        self.expandDelay = expandDelay
        self.prefetchDelay = prefetchDelay
        self.trailerDelay = trailerDelay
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
    /// its landscape art loading meanwhile. Back onto a card narrowing back, it widens again at once.
    ///
    /// - Parameter playsTrailer: whether the card plays its trailer once it has widened.
    func pointerEntered(_ card: MediaCardViewModel, playsTrailer: Bool) {
        guard !isPaused else { return }
        if let expanded, expanded.card === card {
            if !expanded.isGrown { grow() }
            return
        }
        pending?.task.cancel()
        let task = Task { [weak self, prefetchDelay, expandDelay] in
            try? await Task.sleep(for: prefetchDelay)
            guard !Task.isCancelled else { return }
            self?.prefetchArtwork(of: card)
            try? await Task.sleep(for: expandDelay - prefetchDelay)
            guard !Task.isCancelled else { return }
            self?.expandPending()
        }
        pending = Pending(card: card, playsTrailer: playsTrailer, task: task)
    }

    /// The pointer left `card`'s poster: one about to widen doesn't, and one widened narrows back.
    func pointerLeft(_ card: MediaCardViewModel) {
        guard !isPaused else { return }
        if let pending, pending.card === card {
            pending.task.cancel()
            self.pending = nil
        }
        if expanded?.card === card { collapse() }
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
        } completion: { [weak self] in
            guard let self, self.expanded?.id == id, self.expanded?.isGrown == false else { return }
            self.expanded = nil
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
        guard let id = expanded?.id else { return }
        expanded?.card.isWarm = true
        withAnimation(Metrics.grow, completionCriteria: .removed) {
            expanded?.isGrown = true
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
        expanded = Expansion(card: pending.card, playsTrailer: pending.playsTrailer)
    }

    private func removeExpanded() {
        guard let expanded else { return }
        stopTrailer(in: expanded.card)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { self.expanded = nil }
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
        /// How long the pointer rests on a poster before it widens: long enough that passing over a
        /// shelf widens nothing. Mine.
        static let expandDelay = Duration.milliseconds(600)
        /// How long it rests before the card's art starts loading. Mine.
        static let prefetchDelay = Duration.milliseconds(200)
        /// How long after a card has widened its trailer starts, as long as the TV's platter waits. Mine.
        static let trailerDelay = Duration.seconds(1)
        /// How a poster widens, and narrows back: curves that stop at their end, since the card goes once
        /// it has narrowed (`.removed`), as the TV's card motion does. Mine.
        static let grow = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: growDuration / .seconds(1))
        static let growDuration = Duration.milliseconds(320)
        static let shrink = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.24)
    }
}
