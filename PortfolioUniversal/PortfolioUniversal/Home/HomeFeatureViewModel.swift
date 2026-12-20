import Observation
import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Goes through Home's banner's items, featuring one at a time at Home's top (`HomeFeatureView`), as the
/// TV's banner goes through its own (the owner's ask: "the recently added row is still its own row and
/// it should be the hero banner source instead"). It pages as a paging scroll view does (the owner's ask:
/// "the home banner … shouldn't be like a swipe then transition, we should scroll together with the swipe
/// and paginate"): the items either side of the one showing wait a page away (`before`, `after`), and
/// the banner follows a drag across it (`dragged(to:)`), its item and the one coming in moving together,
/// then goes on to that one or back as the drag ends (`dragEnded(velocity:)`), at the drag's speed. Moving
/// on by itself, or from the page indicator or a chevron, slides the same way.
///
/// It moves on by itself every `interval`, 30 s, while it `advances` (Home showing, uncovered, its top on
/// screen), counting again as each item settles and stopping at the last, the page indicator's bar filling
/// over it (`countdown`). **An item's trailer plays within its time** (the owner's ask: "give each banner a
/// max time like 15 seconds and when you switch to a new banner it tries to load and plays as much of its
/// trailer as it can for 15 seconds and then it auto goes to the next banner", since 30 s): nothing holds the
/// countdown for it, and moving on stops it. The TV's banner, every 8 s, holds while a trailer plays and
/// moves on as it ends. A drag, the page indicator and, on a Mac, a mouse's wheel scrolling sideways
/// move it either way (`showNext()`, `showPrevious()`, `show(at:)`),
/// going round from the last to the first and back; asked again while it slides, it goes on to where it
/// was asked to once it has stopped.
@MainActor
@Observable
final class HomeFeatureViewModel {
    /// The items to go through, each's card.
    private(set) var cards: [MediaCardViewModel] = []
    /// The item showing.
    private(set) var index = 0
    /// The items waiting a page before and after the one showing, which a drag or a move brings in: the
    /// ones beside it, going round, but with two items, the other waits on the side a drag pulls it from,
    /// else after it; and while it moves to an item further away, that one, on the side it comes from.
    private(set) var beforeIndex: Int?
    private(set) var afterIndex: Int?
    /// How far the item showing has moved toward the leading side, in points, and the one coming in with
    /// it: as far as a drag has taken it, and on its way to a page's width or back as it settles. Only the
    /// items' offsets read it, so following a drag draws nothing else again.
    private(set) var travel: CGFloat = 0
    /// Whether it's being dragged or settling, when the item showing's trailer stops.
    private(set) var isMoving = false
    /// The item the page indicator marks: the one showing, or the one it's on its way to, or that a drag
    /// has brought in more than halfway.
    private(set) var shownIndex = 0
    /// Whether it's counting down to moving on by itself, which the page indicator shows: a trailer
    /// playing counts, as its time is the item's too.
    private(set) var isCountingDown = false
    /// How far through its time the item showing is, which the page indicator's bar draws.
    private(set) var countdown = Countdown()
    /// How long an item shows before the next slides in by itself.
    let interval: Duration
    /// How far apart its items are: as wide as their art, under the safe areas at its sides too. Until it's
    /// known, as outside a view, a move ends as it starts.
    var pageWidth: CGFloat = 0

    @ObservationIgnored private var advances = false
    @ObservationIgnored private var advancing: Task<Void, Never>?
    /// Where to go once it has stopped, asked for meanwhile.
    @ObservationIgnored private var queued: Int?
    /// Where the drag under way was, in the travel it gives, as the banner started following it: a drag
    /// that starts while it settles is followed from where it got to once it has stopped.
    @ObservationIgnored private var dragOrigin: CGFloat?
    @ObservationIgnored private var isSettling = false
    @ObservationIgnored private let pipeline: ImagePipeline

    init(interval: Duration = Metrics.interval, pipeline: ImagePipeline = .shared) {
        self.interval = interval
        self.pipeline = pipeline
    }

    /// The item showing's card.
    var current: MediaCardViewModel? {
        cards.indices.contains(index) ? cards[index] : nil
    }

    /// The items drawn: the one showing and those waiting either side of it.
    var layers: [Layer] {
        [
            beforeIndex.map { Layer(card: cards[$0], page: -1) },
            current.map { Layer(card: $0, page: 0) },
            afterIndex.map { Layer(card: cards[$0], page: 1) },
        ].compactMap(\.self)
    }

    /// An item drawn, and where it waits, in pages toward the trailing side.
    struct Layer: Identifiable {
        let card: MediaCardViewModel
        let page: Int
        var id: ObjectIdentifier { ObjectIdentifier(card) }
    }

    /// The items to go through. It stays on the item it shows if that's still among them, else starts
    /// over from the first.
    func setCards(_ cards: [MediaCardViewModel]) {
        guard cards.map(ObjectIdentifier.init) != self.cards.map(ObjectIdentifier.init) else { return }
        let showing = current
        self.cards = cards
        index = cards.firstIndex { $0 === showing } ?? 0
        queued = nil
        dragOrigin = nil
        isSettling = false
        rest()
        restartCountdown()
        warmNeighbors()
    }

    /// Whether it may move on by itself: while Home shows, uncovered, with its top on screen.
    func setAdvances(_ advances: Bool) {
        guard advances != self.advances else { return }
        self.advances = advances
        restartCountdown()
    }

    /// Moves on to the next item, from the last to the first.
    func showNext() {
        guard cards.count > 1 else { return }
        move(to: (target + 1) % cards.count, forward: true)
    }

    /// Moves back to the item before, from the first to the last.
    func showPrevious() {
        guard cards.count > 1 else { return }
        move(to: (target - 1 + cards.count) % cards.count, forward: false)
    }

    /// Moves to the item at `index`, from the side it's on.
    func show(at index: Int) {
        move(to: index, forward: index > target)
    }

    // MARK: Dragging

    /// A drag across it has moved `translation` points toward the leading side since it began: the item
    /// showing follows it, and the one it pulls in with it, no further than a page.
    func dragged(to translation: CGFloat) {
        guard cards.count > 1, !isSettling else { return }
        if dragOrigin == nil {
            dragOrigin = translation
            queued = nil
            stopCountdown()
            isMoving = true
        }
        let travel = max(min(translation - (dragOrigin ?? 0), pageWidth), -pageWidth)
        // With two items, the other waits on the side the drag pulls it from.
        if cards.count == 2, travel != 0 {
            let other = 1 - index
            let pullsAfter = travel > 0
            if pullsAfter, afterIndex == nil { (beforeIndex, afterIndex) = (nil, other) }
            if !pullsAfter, beforeIndex == nil { (beforeIndex, afterIndex) = (other, nil) }
        }
        self.travel = travel
        let pulled = travel > 0 ? afterIndex : beforeIndex
        let nearest = pageWidth > 0 && abs(travel) > pageWidth / 2 ? pulled ?? index : index
        if shownIndex != nearest { shownIndex = nearest }
    }

    /// The drag has ended, moving at `velocity` points a second toward the leading side: it goes on to the
    /// item it pulled in where that's more than halfway in, or would be at its speed
    /// (`Metrics.flickProjection`), or it was flicked that way faster than `Metrics.flickSpeed`, else back.
    func dragEnded(velocity: CGFloat) {
        guard dragOrigin != nil else { return }
        dragOrigin = nil
        let pulled = travel > 0 ? afterIndex : travel < 0 ? beforeIndex : nil
        guard let pulled, pageWidth > 0 else {
            settle(to: 0, moving: nil, velocity: velocity)
            return
        }
        let direction: CGFloat = travel > 0 ? 1 : -1
        let projected = (travel + velocity * Metrics.flickProjection) * direction
        let movesOn = projected > pageWidth / 2 || velocity * direction > Metrics.flickSpeed
        settle(to: movesOn ? direction * pageWidth : 0, moving: movesOn ? pulled : nil, velocity: velocity)
    }

    /// Gives the items either side of the one showing its art's sizes and loads their art, so it's there
    /// to slide in.
    func warmNeighbors() {
        guard let current, cards.count > 1 else { return }
        let neighbors = Set([(index + 1) % cards.count, (index - 1 + cards.count) % cards.count]).subtracting([index])
        for neighbor in neighbors.sorted() {
            let card = cards[neighbor]
            if let size = current.landscapeArtworkSize, size.width > card.landscapeArtworkSize?.width ?? 0 {
                card.landscapeArtworkSize = size
            }
            if card.logoArtworkSize == nil, let size = current.logoArtworkSize {
                card.logoArtworkSize = size
            }
            for url in [card.landscapeArtworkURL, card.detailInfo.logoURL].compactMap(\.self) {
                Task { [pipeline] in _ = try? await pipeline.image(for: url, priority: .low) }
            }
        }
    }

    // MARK: Moving

    /// Where it's going: where it's on its way to, or asked to go once it's there, else the item showing.
    private var target: Int {
        queued ?? (isSettling ? shownIndex : index)
    }

    private func move(to target: Int, forward: Bool) {
        guard cards.indices.contains(target), dragOrigin == nil else { return }
        guard !isSettling else {
            // On its way: goes on there once it has stopped.
            queued = target == shownIndex ? nil : target
            return
        }
        guard target != index else { return }
        stopCountdown()
        // With two items, the other always comes from after it.
        let forward = cards.count == 2 || forward
        guard pageWidth > 0 else {
            finish(at: target)
            return
        }
        isMoving = true
        isSettling = true
        shownIndex = target
        let waiting = forward ? afterIndex : beforeIndex
        if waiting == target {
            turn(forward: forward, to: target)
            return
        }
        // Further away: it waits a page away first, drawn there before it slides in, as a view new to
        // the screen has nowhere to animate from, and only there, as the last item, going round, waits
        // before the first.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if forward {
                if beforeIndex == target { beforeIndex = nil }
                afterIndex = target
            } else {
                if afterIndex == target { afterIndex = nil }
                beforeIndex = target
            }
        }
        Task { [weak self] in
            try? await Task.sleep(for: Metrics.frame)
            self?.turn(forward: forward, to: target)
        }
    }

    /// Slides the item waiting `forward` or back in.
    private func turn(forward: Bool, to target: Int) {
        withAnimation(Metrics.pageTurn, completionCriteria: .logicallyComplete) {
            travel = forward ? pageWidth : -pageWidth
        } completion: { [self] in
            finish(at: target)
        }
    }

    /// Settles a drag at `travel`, at the drag's `velocity`, `moving` to the item it pulled in, or back.
    private func settle(to travel: CGFloat, moving target: Int?, velocity: CGFloat) {
        guard travel != self.travel else {
            finish(at: target ?? index)
            return
        }
        isSettling = true
        shownIndex = target ?? index
        withAnimation(Metrics.settle(distance: travel - self.travel, velocity: velocity), completionCriteria: .logicallyComplete) {
            self.travel = travel
        } completion: { [self] in
            finish(at: target ?? index)
        }
    }

    /// Stops on the item at `target`, at rest, with those beside it waiting either side.
    private func finish(at target: Int) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            index = target
            rest()
        }
        isSettling = false
        warmNeighbors()
        if let queued {
            self.queued = nil
            show(at: queued)
            return
        }
        restartCountdown()
    }

    /// At rest on the item showing: the items beside it wait either side, a lone other item after it.
    private func rest() {
        travel = 0
        isMoving = false
        shownIndex = index
        switch cards.count {
        case 0, 1:
            (beforeIndex, afterIndex) = (nil, nil)
        case 2:
            (beforeIndex, afterIndex) = (nil, 1 - index)
        default:
            (beforeIndex, afterIndex) = ((index - 1 + cards.count) % cards.count, (index + 1) % cards.count)
        }
    }

    /// Counts the item's whole `interval` down afresh.
    private func restartCountdown() {
        stopCountdown()
        guard advances, !isMoving, index < cards.count - 1 else { return }
        showCountdown(done: .zero, left: interval)
        advancing = Task { [weak self, interval] in
            try? await Task.sleep(for: interval)
            guard !Task.isCancelled, let self else { return }
            isCountingDown = false
            showNext()
        }
    }

    /// Has the page indicator's bar go on from `done` of the item's time, with `left` to go.
    private func showCountdown(done: Duration, left: Duration) {
        let whole = done + left
        let progress = whole > .zero ? done / whole : 0
        countdown = Countdown(id: countdown.id + 1, progress: progress, left: left)
        isCountingDown = true
    }

    private func stopCountdown() {
        advancing?.cancel()
        advancing = nil
        if isCountingDown { isCountingDown = false }
    }

    isolated deinit {
        advancing?.cancel()
    }
}

extension HomeFeatureViewModel {
    /// How far through its time the item showing is, for the page indicator's bar: the share of it gone
    /// (`progress`, from 0 to 1) as it last changed, and how long the rest takes from then (`left`). Each
    /// change has an `id` of its own, which the bar goes on from.
    struct Countdown: Equatable {
        var id = 0
        var progress = 0.0
        var left = Duration.zero
    }
}

extension HomeFeatureViewModel {
    /// Mine but where said.
    struct Metrics {
        /// How long each item shows, its trailer playing within it: the owner's call, 30 s ("let's
        /// increase the banner auto advance to 30 seconds per item"), after 15 ("give each banner a max
        /// time like 15 seconds"), from the TV's 8 s.
        static let interval = Duration.seconds(30)
        /// Sliding to another item by itself, or from the page indicator or a chevron: the TV's banner's
        /// sweep, a little quicker.
        static var pageTurn: Animation { .timingCurve(0.2, 0.15, 0.25, 1, duration: 0.5) }
        /// How long a drag takes to settle once it ends.
        static let settleDuration = 0.35
        /// How far ahead, in seconds of its speed, a drag is taken to come to rest as it ends.
        static let flickProjection: CGFloat = 0.15
        /// How fast a drag flicked toward an item, in points a second, moves on to it however far it went.
        static let flickSpeed: CGFloat = 300
        /// About a frame.
        static let frame = Duration.milliseconds(17)

        /// Settling a drag `distance` further, toward where it stops, starting at its `velocity` there in
        /// points a second, so it goes on as the finger left it, then easing to a stop at its end: a curve
        /// rather than a spring, which ends exactly when it says, so the items swap without a jump. Its
        /// first control point lies on the drag's speed, as the curve's slope at its start.
        static func settle(distance: CGFloat, velocity: CGFloat) -> Animation {
            guard distance != 0 else { return .linear(duration: 0) }
            // Its slope at its start, in its distance over its duration; at least a straight line's.
            let slope = max(velocity / distance * settleDuration, 1)
            let x = min(1.0 / 3, 1 / slope)
            return .timingCurve(x, x * slope, 0.3, 1, duration: settleDuration)
        }
    }
}
