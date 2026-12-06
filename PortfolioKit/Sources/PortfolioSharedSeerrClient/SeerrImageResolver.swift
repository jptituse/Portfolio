import Foundation
import PortfolioShared

/// Finds the images of movies from Seerr (`MediaItem.isOnServer` false) and the people in them on The
/// Movie Database's image server, as Seerr's own pages do: Seerr hands out TMDb's paths to them. Each
/// comes at the smallest of TMDb's sizes that covers where it's drawn, else at its original size.
public struct SeerrImageResolver: MediaImageResolver {
    public init() {}

    public func url(for item: MediaItem, _ kind: MediaImageKind, pixelSize: CGSize) -> URL? {
        guard let path = item.images[kind] else { return nil }
        switch kind {
        case .primary:
            return Self.url(path, widths: Self.posterWidths, covering: pixelSize, aspectRatio: 2.0 / 3)
        case .backdrop, .thumb:
            return Self.url(path, widths: Self.backdropWidths, covering: pixelSize, aspectRatio: 16.0 / 9)
        case .logo:
            // Logos come fitting inside the size, so its width is enough.
            return Self.url(path, widths: Self.logoWidths, covering: CGSize(width: pixelSize.width, height: 0), aspectRatio: 1)
        }
    }

    /// Profiles also come 632 pixels tall (`h632`), about 421 wide, which covers a picture in Cast &
    /// Crew's circle at 1080p, where w185 doesn't; larger, they come at their original size.
    public func url(for person: Person, pixelSize: CGSize) -> URL? {
        guard let path = person.imageTag else { return nil }
        let needed = max(pixelSize.width, pixelSize.height * 2 / 3)
        if needed > CGFloat(Self.profileWidths.last ?? 0), needed <= Self.tallProfileWidth {
            let file = path.hasPrefix("/") ? String(path.dropFirst()) : path
            return Self.base.appending(path: "h\(Self.tallProfileHeight)").appending(path: file)
        }
        return Self.url(path, widths: Self.profileWidths, covering: pixelSize, aspectRatio: 2.0 / 3)
    }

    /// TMDb's image server.
    static let base = URL(string: "https://image.tmdb.org/t/p/")!

    /// The widths TMDb offers each kind of image at, in pixels, as its `/configuration` lists them.
    static let posterWidths = [92, 154, 185, 342, 500, 780]
    static let backdropWidths = [300, 780, 1280]
    static let logoWidths = [45, 92, 154, 185, 300, 500]
    static let profileWidths = [45, 185]
    /// TMDb's tallest profile size short of the original, and how wide a 2:3 profile is at it.
    static let tallProfileHeight = 632
    static var tallProfileWidth: CGFloat { CGFloat(tallProfileHeight) * 2 / 3 }

    /// `path` at the smallest of `widths` that covers `pixelSize`, for an image of about `aspectRatio`,
    /// else at its original size.
    private static func url(_ path: String, widths: [Int], covering pixelSize: CGSize, aspectRatio: CGFloat) -> URL? {
        let needed = max(pixelSize.width, pixelSize.height * aspectRatio)
        let size = widths.first { CGFloat($0) >= needed }.map { "w\($0)" } ?? "original"
        let file = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return base.appending(path: size).appending(path: file)
    }
}
