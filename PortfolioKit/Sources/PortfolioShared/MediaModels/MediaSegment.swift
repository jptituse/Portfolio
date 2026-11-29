import Foundation

/// A part of an episode or film that its server has marked, such as its intro, from `start` until `end`.
public struct MediaSegment: Hashable, Sendable {
    public let kind: MediaSegmentKind
    public let start: Duration
    public let end: Duration

    public init(kind: MediaSegmentKind, start: Duration, end: Duration) {
        self.kind = kind
        self.start = start
        self.end = end
    }

    /// Whether playback at `time` is in it: from its start, until its end.
    public func contains(_ time: Duration) -> Bool {
        start <= time && time < end
    }
}

/// A kind of part of an episode or film that a server can mark, to skip.
public enum MediaSegmentKind: String, Hashable, Sendable, Codable, CaseIterable, CodingKeyRepresentable {
    case intro
    case recap
    /// A preview of the next episode.
    case preview
    case commercial
    /// The credits at the end, which Settings' Credits says what to do at, rather than Skip Buttons.
    case credits

    /// The kinds Settings' Skip Buttons says what to do at: all but the credits.
    public static let skipButtonKinds = allCases.filter { $0 != .credits }
}
