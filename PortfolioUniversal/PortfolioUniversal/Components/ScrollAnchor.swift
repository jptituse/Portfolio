import SwiftUI

extension View {
    /// Keeps what's at the top of this vertical scroll view there as the scroll view changes size, as a
    /// device turns or an iPhone Duo opens up (the owner's ask: "preserve state and not … scroll off"):
    /// the row at its top (`scrollAnchor(_:in:)`), as far into it as it was for its height, and the very
    /// top kept at the top. Left to itself, the scroll view kept its offset as its content grew or shrank with the
    /// window, so Home ended up rows away from where it was (seen in the simulator: an iPhone turned on
    /// its side and back left Home 360 points higher), and `scrollPosition(id:anchor:)` didn't keep its
    /// row at the top either. Its content's outermost view is `scrollAnchorContent(_:)`.
    func keepsScrollAnchor(_ keeper: ScrollAnchorKeeper) -> some View {
        modifier(KeepsScrollAnchor(keeper: keeper))
    }

    /// The outermost view of the content of the scroll view `keeper` keeps the top of, which its rows
    /// are measured in, wherever it's scrolled to.
    func scrollAnchorContent(_ keeper: ScrollAnchorKeeper) -> some View {
        coordinateSpace(.named(keeper.contentSpace))
    }

    /// One of the rows of the scroll view `keeper` keeps the top of, which can be the row it keeps at
    /// the top.
    func scrollAnchor(_ id: some Hashable, in keeper: ScrollAnchorKeeper) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named(keeper.contentSpace)) } action: { frame in
            keeper.row(id, movedTo: frame)
        }
        .onDisappear { keeper.rowLeft(id) }
    }
}

/// What's at the top of a vertical scroll view, which it keeps there as the scroll view changes size
/// (`keepsScrollAnchor(_:)`). Nothing in it is observed, so following the scroll draws nothing again.
///
/// Its rows are measured in the content's own coordinates (`scrollAnchorContent(_:)`), which don't move
/// as it scrolls, so where each is doesn't depend on when the scroll was last heard: measured on the
/// scroll view, a row's place and the scroll's came at different moments as it turned, and it was put
/// back 150 points off.
@MainActor
final class ScrollAnchorKeeper {
    /// Where the scroll view is, as last heard.
    struct Place: Equatable {
        /// As the scroll's geometry gives it: the content's top is this far above the scroll view's.
        var offset: CGFloat
        var topInset: CGFloat
        var size: CGSize

        /// Where on the content the top of what shows is, below the insets.
        var shownTop: CGFloat { offset + topInset }
    }

    /// What's kept at the top: a row, or nil for the very top. A row partly scrolled past is kept as far
    /// into it as it was, as a share of its height, since rows grow and shrink with the window (at 40%
    /// of its height, a ranking's posters are less than half as tall on an iPhone on its side): kept
    /// as far in points, the top of what shows ended up past its end. One below the top of what shows,
    /// as Home's first row is while its banner shows, is kept as far below it.
    private struct Anchor {
        var id: AnyHashable?
        var shareScrolledPast: CGFloat = 0
        var distanceBelow: CGFloat = 0

        /// Where on the content the top of what shows goes, with its row at `frame`.
        func shownTop(withRowAt frame: CGRect) -> CGFloat {
            frame.minY - distanceBelow + shareScrolledPast * frame.height
        }
    }

    /// The name of the content's coordinate space.
    let contentSpace = UUID()
    private var place: Place?
    /// Where each row a lazy stack holds is on the content: heard of as it moves, so always where it
    /// is, unlike one the stack has let go of, which isn't laid out anew.
    private var rows: [AnyHashable: CGRect] = [:]
    /// Where the row at the top was last laid out, should the stack let go of it.
    private var anchorFrame: CGRect?
    private var anchor: Anchor?
    private var resizedAt: ContinuousClock.Instant?
    private var settling: Task<Void, Never>?
    /// Scrolls to a scroll position's offset.
    fileprivate var scroll: ((CGFloat) -> Void)?
    /// The offset last asked for.
    private var asked: CGFloat?

    fileprivate func scrolled(to place: Place) {
        let previous = self.place
        self.place = place
        guard let previous else { return }
        // Its insets are heard apart from its size, as the toolbar moves.
        let resizes = previous.size != place.size || (isResizing && previous.topInset != place.topInset)
        guard resizes else {
            followAnchor()
            return
        }
        // Changed size, through several sizes as a device turns: what was at the top before it started
        // goes back there at each, and again as its row is laid out anew, until the change is over.
        resizedAt = .now
        restore()
        Task { @MainActor [weak self] in self?.restore() }
        // Once it's over, what's at the top is followed again, whether or not it scrolls meanwhile.
        settling?.cancel()
        settling = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Metrics.resizeSpan)
            guard !Task.isCancelled else { return }
            self?.followAnchor()
        }
    }

    fileprivate func row(_ id: some Hashable, movedTo frame: CGRect) {
        let key = AnyHashable(id)
        rows[key] = frame
        if isResizing {
            if anchor?.id == key {
                anchorFrame = frame
                restore()
            }
        } else {
            followAnchor()
        }
    }

    fileprivate func rowLeft(_ id: some Hashable) {
        rows[AnyHashable(id)] = nil
    }

    /// Whether the scroll view changed size moments ago, as when a device has just turned: the scroll
    /// meanwhile is the change's and the anchor's being put back, not someone's.
    private var isResizing: Bool {
        resizedAt.map { .now - $0 < Metrics.resizeSpan } ?? false
    }

    /// What's at the top now: the first row reaching below the top of what shows, unless it's at its
    /// very top.
    private func followAnchor() {
        guard !isResizing, let place else { return }
        guard place.offset > -place.topInset + Metrics.topTolerance else {
            anchor = Anchor(id: nil)
            return
        }
        let first = rows
            .filter { $0.value.maxY > place.shownTop }
            .min { $0.value.minY < $1.value.minY }
        anchor = first.map { id, frame in
            frame.minY >= place.shownTop
                ? Anchor(id: id, distanceBelow: frame.minY - place.shownTop)
                : Anchor(id: id, shareScrolledPast: (place.shownTop - frame.minY) / max(frame.height, 1))
        }
        anchorFrame = first?.value
    }

    /// Puts the anchor back at the top, its row where it was last laid out, and again each time it's laid
    /// out anew until the change of size is over.
    private func restore() {
        guard let anchor else { return }
        guard let id = anchor.id else {
            ask(0)
            return
        }
        // Where it was last laid out, should the stack have let go of it: scrolled there, it's laid out
        // anew, and put back again.
        guard let frame = rows[id] ?? anchorFrame else { return }
        // As a scroll position counts it, from the content's top at the top of what shows. Asked for
        // even where it's there already, unless it's the last one asked for: one asked for earlier, as
        // the size changed, is put back as the view updates (seen in the simulator), so the last one
        // asked for is this.
        ask(anchor.shownTop(withRowAt: frame))
    }

    /// Scrolls to `top`, unless it's there and it's what was last asked for: each scroll asked for
    /// updates the whole page in the layout pass it's asked in, several times a turn.
    private func ask(_ top: CGFloat) {
        if let asked, abs(asked - top) < Metrics.sameOffset, let place, abs(place.shownTop - top) < Metrics.sameOffset {
            return
        }
        asked = top
        scroll?(top)
    }
}

extension ScrollAnchorKeeper {
    enum Metrics {
        /// How long after the scroll view last changed size it's still changing, as a device turns
        /// (mine: a turn takes about half a second).
        static let resizeSpan = Duration.seconds(1)
        /// How near its very top the scroll view counts as at it.
        static let topTolerance: CGFloat = 1
        /// How near two offsets count as the same.
        static let sameOffset: CGFloat = 0.5
    }
}

private struct KeepsScrollAnchor: ViewModifier {
    let keeper: ScrollAnchorKeeper
    @State private var position = ScrollPosition()

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: ScrollAnchorKeeper.Place.self) { geometry in
                ScrollAnchorKeeper.Place(offset: geometry.contentOffset.y, topInset: geometry.contentInsets.top, size: geometry.containerSize)
            } action: { _, place in
                keeper.scrolled(to: place)
            }
            .onAppear {
                keeper.scroll = { [binding = $position] y in binding.wrappedValue.scrollTo(y: y) }
            }
    }
}
