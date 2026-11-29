/// The bits a second arriving, over about the last `window`, from a count of the bytes read that grows
/// while a session lasts: AetherEngine counts the bytes, but publishes no rate of them.
struct ReceivedBitrate {
    private var samples: [(bytes: Int64, time: ContinuousClock.Instant)] = []

    /// Takes the count of bytes read so far at `time`, giving the rate since the oldest sample within the
    /// window, or nil until there are two. A count that went down is another session's, so it starts
    /// again from there.
    mutating func add(_ bytes: Int64, at time: ContinuousClock.Instant) -> Int? {
        if let last = samples.last, bytes < last.bytes || time < last.time { samples.removeAll() }
        samples.append((bytes, time))
        // The oldest that still covers the whole window.
        while samples.count > 2, time - samples[1].time >= Self.window { samples.removeFirst() }
        guard let first = samples.first, time > first.time else { return nil }
        let seconds = (time - first.time) / .seconds(1)
        return Int((Double(bytes - first.bytes) * 8 / seconds).rounded())
    }

    /// Forgets what it was counting, for a count of something else.
    mutating func reset() {
        samples.removeAll()
    }

    /// How far back it measures: as far as AetherEngine's own rates do.
    static let window = Duration.seconds(10)
}
