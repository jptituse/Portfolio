import Foundation

/// Each title once across a profile's servers (#29): a movie or show on two of them shows once, as the
/// copy the profile is furthest along in, so Play plays it from the server where they got to.
public enum TitleMerge {
    /// What a title is across servers: its kind and TMDb ID, else its IMDb ID, else only itself on its
    /// server, as it has no ID another server could share.
    public enum Identity: Hashable, Sendable {
        case tmdb(MediaItem.Kind, Int)
        case imdb(MediaItem.Kind, String)
        case item(MediaItem.Key)
    }

    public static func identity(of item: MediaItem) -> Identity {
        if let tmdbID = item.tmdbID { return .tmdb(item.kind, tmdbID) }
        if let imdbID = item.imdbID { return .imdb(item.kind, imdbID) }
        return .item(item.key)
    }

    /// `items`, in their order, with each title once, where it first comes, as the copy to show
    /// (`shows(_:over:)`). Give the profile's lead server's first among equals: it's the one kept when
    /// nothing tells them apart.
    public static func merged(_ items: [MediaItem]) -> [MediaItem] {
        var order: [Identity] = []
        var shown: [Identity: MediaItem] = [:]
        for item in items {
            let identity = identity(of: item)
            if let kept = shown[identity] {
                if shows(item, over: kept) { shown[identity] = item }
            } else {
                order.append(identity)
                shown[identity] = item
            }
        }
        return order.compactMap { shown[$0] }
    }

    /// Whether `copy` shows in place of `kept`, another copy of the same title found before it: the one
    /// played most recently, then one partway through, else the one found first (mine).
    static func shows(_ copy: MediaItem, over kept: MediaItem) -> Bool {
        let played = (copy.userData.lastPlayed ?? .distantPast, kept.userData.lastPlayed ?? .distantPast)
        if played.0 != played.1 { return played.0 > played.1 }
        return copy.userData.canResume && !kept.userData.canResume
    }
}
