import PortfolioSharedPlaybackEngine
import Testing

struct DisplayModeTests {
    @Test(arguments: [
        (1_001.0 / 24_000, 23.976),
        (1.0 / 24, 24.0),
        (1.0 / 50, 50.0),
        (1_001.0 / 60_000, 59.94),
        (1.0 / 60, 60.0),
    ] as [(Double, Double)])
    func measuresTheRefreshRateFromAFramesLength(_ seconds: Double, _ rate: Double) {
        #expect(DisplayMode.refreshRate(forFramesLasting: seconds) == rate)
    }

    @Test func hasNoRefreshRateForAFrameWithNoLength() {
        #expect(DisplayMode.refreshRate(forFramesLasting: 0) == nil)
        #expect(DisplayMode.refreshRate(forFramesLasting: -1) == nil)
        #expect(DisplayMode.refreshRate(forFramesLasting: .infinity) == nil)
    }

    @Test func showsAnHDRModeOnlyWithHeadroomAboveSDRsWhite() {
        #expect(DisplayMode(headroom: 4.9).isHDR)
        #expect(!DisplayMode(headroom: 1).isHDR)
    }
}

#if os(tvOS)
@MainActor
struct DisplayModeObserverTests {
    /// Waits for `condition`, for up to a second.
    func eventually(_ condition: () -> Bool) async {
        for _ in 0 ..< 100 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func readsOnlyWhileSomethingObservesIt() async {
        let observer = DisplayModeObserver(window: { nil })
        #expect(!observer.isObserving)

        let observing = Task { await observer.observe() }
        await eventually { observer.isObserving }
        #expect(observer.isObserving)

        observing.cancel()
        await eventually { !observer.isObserving }
        #expect(!observer.isObserving)
    }

    @Test func keepsReadingUntilTheLastObserverStops() async {
        let observer = DisplayModeObserver(window: { nil })
        let first = Task { await observer.observe() }
        let second = Task { await observer.observe() }
        await eventually { observer.isObserving }

        first.cancel()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(observer.isObserving)

        second.cancel()
        await eventually { !observer.isObserving }
        #expect(!observer.isObserving)
    }
}
#endif
