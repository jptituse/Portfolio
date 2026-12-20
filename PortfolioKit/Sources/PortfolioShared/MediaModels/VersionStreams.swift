import Foundation

/// A version's streams as its server lists them, to follow a track as the server numbers them anew.
///
/// Jellyfin numbers a version's streams with the files beside the media first, so a file added there,
/// such as subtitles downloaded, moves the rest along: a track's number (`MediaTrack.ID`) from before
/// isn't its number after. A file of its own is the same file by its path, and a stream in the media is the
/// same stream at the same place among the media's own, which keep the file's order.
public struct VersionStreams: Hashable, Sendable {
    public struct Stream: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case video, audio, subtitle, other
        }

        /// Its number among the version's streams, as its server numbers them.
        public let index: Int
        public let kind: Kind
        /// In a file of its own, beside the media or among the server's own files for it.
        public let isExternal: Bool
        /// Where a file of its own is, on the server.
        public let path: String?
        /// Its language, as a language code, if known.
        public let language: String?

        public init(index: Int, kind: Kind, isExternal: Bool = false, path: String? = nil, language: String? = nil) {
            self.index = index
            self.kind = kind
            self.isExternal = isExternal
            self.path = path
            self.language = language
        }
    }

    /// In the server's order.
    public let streams: [Stream]

    public init(streams: [Stream]) {
        self.streams = streams.sorted { $0.index < $1.index }
    }

    /// The number here of what `earlier` numbered `index`, or nil if it's gone.
    public func index(of index: Int, in earlier: VersionStreams) -> Int? {
        guard let stream = earlier.streams.first(where: { $0.index == index }) else { return nil }
        if stream.isExternal {
            guard let path = stream.path else { return nil }
            return streams.first { $0.isExternal && $0.path == path }?.index
        }
        guard let place = earlier.ownStreams.firstIndex(of: stream) else { return nil }
        let own = ownStreams
        return place < own.count ? own[place].index : nil
    }

    /// Subtitles in files of their own here that `earlier` hadn't.
    public func subtitleFilesAdded(since earlier: VersionStreams) -> [Stream] {
        let paths = Set(earlier.streams.compactMap { $0.isExternal ? $0.path : nil })
        return streams.filter { $0.kind == .subtitle && $0.isExternal && $0.path.map { !paths.contains($0) } ?? false }
    }

    /// The media's own streams, in its order.
    private var ownStreams: [Stream] {
        streams.filter { !$0.isExternal }
    }
}
