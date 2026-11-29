/// Where playing an item starts.
public enum PlaybackStart: Hashable, Sendable {
    /// From the beginning.
    case beginning
    /// From where the user left off, wherever they played it last: the server's position when Play is
    /// pressed.
    case resuming
    /// From a position someone named, such as another app asking to play the item here.
    case at(Duration)

    /// The position it names, if it names one.
    public var position: Duration? {
        if case .at(let position) = self { position } else { nil }
    }
}
