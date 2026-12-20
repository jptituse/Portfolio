import Observation
import SwiftUI

/// The pointer fading out on an iPad, which ends every view's hover under it as if the pointer had left
/// (the owner's ask: "As we wait for the expansion and the cursor disapears the poster looses its pop out
/// / grown state", then of every poster, "keep them lifted too"). An iPad fades its pointer once it has
/// rested a few seconds. A view's own hover can't tell that from the pointer moving off it, nor
/// a still pointer from one whose view scrolled away under it, so the window's hover tells it: it
/// follows the pointer anywhere in the window (`MainNavigationView`), and its hover ending with the
/// pointer still for `rest` is the pointer fading, where leaving the window comes straight after a move.
/// A view whose own hover ended at that moment was under it (`faded(withHoverEndedAt:)`), and stays
/// lifted (`PointerLift`) until the pointer shows again anywhere, which ends the fade. The lifts that read
/// it are drawn again only as the pointer fades and shows again, never as it moves.
@MainActor
@Observable
final class PointerFade {
    /// The app's window's, as there's one pointer.
    static let shared = PointerFade()

    /// When the pointer faded out, while it's still out of sight.
    private(set) var fadedAt: ContinuousClock.Instant?
    /// When the pointer last moved in the window.
    @ObservationIgnored private var lastMove: ContinuousClock.Instant?
    @ObservationIgnored private let rest: Duration

    /// - Parameter rest: how long the pointer must have been still for the window's hover ending to read
    ///   as it fading out.
    init(rest: Duration = Metrics.rest) {
        self.rest = rest
    }

    /// The pointer moved in the window, so it shows.
    func pointerMoved(at now: ContinuousClock.Instant = .now) {
        lastMove = now
        if fadedAt != nil { fadedAt = nil }
    }

    /// The window's hover ended: the pointer faded out, if it had been still for `rest`, or left.
    func hoverEnded(at now: ContinuousClock.Instant = .now) {
        guard fadedAt == nil, let lastMove, now - lastMove >= rest else { return }
        fadedAt = now
    }

    /// Whether a view whose own hover ended at `end` was under the pointer as it faded out: its hover
    /// ended with the window's, as the same fade ends both.
    func faded(withHoverEndedAt end: ContinuousClock.Instant?) -> Bool {
        guard let fadedAt, let end else { return false }
        let gap = end < fadedAt ? fadedAt - end : end - fadedAt
        return gap <= Metrics.together
    }
}

extension PointerFade {
    struct Metrics {
        /// How long the pointer must have been still for its hover ending to read as it fading out: less
        /// than the few seconds an iPad's pointer rests before it fades, and far longer than between the
        /// moves of one leaving. Mine.
        static let rest = Duration.seconds(1)
        /// How far apart a view's hover and the window's may end and still be the same fade: both come
        /// from the one event, a run loop pass apart at most (mine).
        static let together = Duration.milliseconds(100)
    }
}
