import Foundation

extension MediaRequest.Status {
    /// Where asking for a collection of movies has got to, from where asking for each of `movies` has:
    ///
    /// - every movie on the server: `.available`;
    /// - some still to ask for (never asked for, or declined), with some on the server: `.partiallyAvailable`,
    ///   whose rest can be asked for; with none there: `.notRequested`;
    /// - everything not on the server asked for: as far as the least advanced of those has got, so the
    ///   collection is `.requested` while any of them waits for approval, else `.downloading` while any of
    ///   them downloads, with how much of them all has arrived (one approved and not started counting as
    ///   none), else `.approved`.
    ///
    /// A movie counts as on the server when it's `.available`, or `.partiallyAvailable`, which a request
    /// service says of a movie only where it has part of it. A collection with no movies has nothing on the
    /// server, nor anything to ask for: `.notRequested`.
    public init(summing movies: [MediaRequest.Status]) {
        guard !movies.isEmpty else {
            self = .notRequested
            return
        }
        let rest = movies.filter { $0 != .available && $0 != .partiallyAvailable }
        guard !rest.isEmpty else {
            self = .available
            return
        }
        guard rest.allSatisfy(\.isUnderway) else {
            self = rest.count < movies.count ? .partiallyAvailable : .notRequested
            return
        }
        if rest.contains(.requested) {
            self = .requested
            return
        }
        let progress = rest.map { status -> Double? in
            if case .downloading(let progress) = status { progress } else { nil }
        }
        guard progress.contains(where: { $0 != nil }) else {
            self = .approved
            return
        }
        self = .downloading(progress: progress.map { $0 ?? 0 }.reduce(0, +) / Double(rest.count))
    }
}
