@testable import PortfolioUniversal
import Testing

/// Telling an iPad's pointer fading out over a view from it leaving the view, which keeps what it lifted
/// lifted.
@MainActor
struct PointerFadeTests {
    let start = ContinuousClock.now

    func fade() -> PointerFade {
        PointerFade(rest: .seconds(1))
    }

    @Test func theWindowsHoverEndingWithThePointerStillIsAFade() {
        let fade = fade()
        fade.pointerMoved(at: start)

        fade.hoverEnded(at: start + .seconds(3))

        #expect(fade.fadedAt == start + .seconds(3))
    }

    @Test func theWindowsHoverEndingRightAfterAMoveIsThePointerLeaving() {
        let fade = fade()
        fade.pointerMoved(at: start)

        fade.hoverEnded(at: start + .milliseconds(50))

        #expect(fade.fadedAt == nil)
        #expect(!fade.faded(withHoverEndedAt: start + .milliseconds(50)))
    }

    @Test func theViewUnderThePointerAsItFadesStaysLifted() {
        let fade = fade()
        fade.pointerMoved(at: start)
        let fadedAt = start + .seconds(3)

        fade.hoverEnded(at: fadedAt)

        // Its own hover ended with the window's, a little before or after it.
        #expect(fade.faded(withHoverEndedAt: fadedAt - .milliseconds(5)))
        #expect(fade.faded(withHoverEndedAt: fadedAt + .milliseconds(5)))
    }

    @Test func aViewWhoseHoverEndedEarlierDoesnt() {
        let fade = fade()
        fade.pointerMoved(at: start)

        // Scrolled away from under the still pointer, then the pointer faded over another.
        fade.hoverEnded(at: start + .seconds(3))

        #expect(!fade.faded(withHoverEndedAt: start + .seconds(2)))
        #expect(!fade.faded(withHoverEndedAt: nil))
    }

    @Test func thePointerShowingAgainLetsItDown() {
        let fade = fade()
        fade.pointerMoved(at: start)
        let fadedAt = start + .seconds(3)
        fade.hoverEnded(at: fadedAt)

        fade.pointerMoved(at: start + .seconds(10))

        #expect(fade.fadedAt == nil)
        #expect(!fade.faded(withHoverEndedAt: fadedAt))
    }

    @Test func theFadeIsWhenTheHoverFirstEnded() {
        let fade = fade()
        fade.pointerMoved(at: start)
        let fadedAt = start + .seconds(3)
        fade.hoverEnded(at: fadedAt)

        fade.hoverEnded(at: start + .seconds(5))

        #expect(fade.fadedAt == fadedAt)
    }
}
