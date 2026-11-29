/// The TV's display mode, as the Apple TV runs it. tvOS has no read-back of the HDMI mode, so the refresh
/// rate is measured from the screen's frames, and the rest is what the system says (`DisplayModeObserver`).
public struct DisplayMode: Hashable, Sendable {
    /// Frames a second the TV runs at, from one frame's length: nil until measured.
    public var refreshRate: Double?
    /// How much brighter than SDR's white the screen can show now. Above 1, the TV is in an HDR mode;
    /// 1 doesn't prove it isn't, since tvOS lowers it while HDR video shows, and some Apple TVs always
    /// say 1.
    public var headroom: Double
    /// Whether Match Content is on, for dynamic range or frame rate.
    public var matchesContent: Bool
    /// Whether the TV is switching modes.
    public var isSwitching: Bool

    public init(refreshRate: Double? = nil, headroom: Double = 1, matchesContent: Bool = false, isSwitching: Bool = false) {
        self.refreshRate = refreshRate
        self.headroom = headroom
        self.matchesContent = matchesContent
        self.isSwitching = isSwitching
    }

    /// Whether `headroom` shows an HDR mode.
    public var isHDR: Bool {
        headroom > 1.001
    }

    /// Frames a second for frames `seconds` long, to the thousandth: 23.976 for 1,001/24,000 of a
    /// second. Nil for a length that isn't one.
    public static func refreshRate(forFramesLasting seconds: Double) -> Double? {
        guard seconds > 0, seconds.isFinite else { return nil }
        return (1 / seconds * 1_000).rounded() / 1_000
    }
}
