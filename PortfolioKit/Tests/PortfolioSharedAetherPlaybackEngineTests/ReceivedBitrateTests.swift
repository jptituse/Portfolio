import Testing

@testable import PortfolioSharedAetherPlaybackEngine

struct ReceivedBitrateTests {
    let start = ContinuousClock.now

    @Test func measuresTheBitsArrivingASecond() {
        var rate = ReceivedBitrate()

        #expect(rate.add(0, at: start) == nil)
        // 2.5 MB a second.
        #expect(rate.add(2_500_000, at: start + .seconds(1)) == 20_000_000)
        #expect(rate.add(5_000_000, at: start + .seconds(2)) == 20_000_000)
    }

    @Test func measuresOverAboutTheLastTenSeconds() {
        var rate = ReceivedBitrate()
        // Fast for 10 seconds, then nothing for 10 as the buffer is full.
        for second in 0 ... 10 { _ = rate.add(Int64(second) * 5_000_000, at: start + .seconds(second)) }
        var last: Int?
        for second in 11 ... 20 { last = rate.add(50_000_000, at: start + .seconds(second)) }

        #expect(last == 0)
    }

    @Test func startsAgainFromAnotherSessionsCount() {
        var rate = ReceivedBitrate()
        _ = rate.add(0, at: start)
        _ = rate.add(90_000_000, at: start + .seconds(1))

        #expect(rate.add(1_000, at: start + .seconds(2)) == nil)
        #expect(rate.add(126_000, at: start + .seconds(3)) == 1_000_000)
    }

    @Test func forgetsWhatItCountedOnceReset() {
        var rate = ReceivedBitrate()
        _ = rate.add(0, at: start)
        _ = rate.add(1_000_000, at: start + .seconds(1))

        rate.reset()

        #expect(rate.add(2_000_000, at: start + .seconds(2)) == nil)
    }
}
