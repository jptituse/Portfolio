import CoreGraphics

/// How big an item's logo is drawn: as much of the screen as any other logo in the same place, whatever
/// its shape, a share of the screen or window it's on (the owner's asks: "make sure all logos cover the
/// same area on the screen … get a target area and size the logo so that it reaches it within a max width
/// and max height", for banners, detail pages and collection rows, and "the logo area should also be
/// proportional to the available screen space"). Fitted into a box instead, a wide logo came out far
/// smaller than one nearly square: in the TV's 520 by 160, a logo 8 times as wide as it's tall covered
/// a third of what one 3 times as wide did.
///
/// A logo between `tallest` and `widest` in shape covers `area` exactly. One wider is as wide as one of
/// `widest` would be, and one taller as tall as one of `tallest`, so neither runs past what's beside it:
/// such shapes are rare, and covering the area, a logo 12 times as wide as it's tall would be twice as
/// wide as one 3 times as wide.
public struct LogoFit: Equatable, Sendable {
    /// The area each logo covers, in square points, where its shape lets it.
    public var area: CGFloat
    /// The widest shape, width over height, that covers `area` (mine).
    public var widest: CGFloat = 6
    /// The tallest shape that covers it (mine).
    public var tallest: CGFloat = 1.5

    public init(area: CGFloat) {
        self.area = max(area, 0)
    }

    /// `share` of the area of a screen or window `size`.
    public init(share: CGFloat, of size: CGSize) {
        self.init(area: share * max(size.width, 0) * max(size.height, 0))
    }

    /// The most a logo takes across and down, which it's fetched to cover.
    public var maxSize: CGSize {
        CGSize(width: (area * widest).squareRoot(), height: (area / tallest).squareRoot())
    }

    /// The size of a logo of `aspectRatio`, width over height, also within `bounds`, such as the width a
    /// column offers it; of `typicalAspectRatio` while its shape isn't known.
    public func size(forAspectRatio aspectRatio: CGFloat?, within bounds: CGSize = CGSize(width: CGFloat.infinity, height: .infinity)) -> CGSize {
        let ratio = aspectRatio.flatMap { $0 > 0 && $0.isFinite ? $0 : nil } ?? Self.typicalAspectRatio
        guard area > 0 else { return .zero }
        let natural = CGSize(width: (area * ratio).squareRoot(), height: (area / ratio).squareRoot())
        let limit = CGSize(
            width: max(min(maxSize.width, bounds.width), 0),
            height: max(min(maxSize.height, bounds.height), 0)
        )
        let scale = min(1, limit.width / natural.width, limit.height / natural.height)
        return CGSize(width: natural.width * scale, height: natural.height * scale)
    }

    /// The shape taken for a logo not loaded yet, about a film's logo's (mine).
    public static let typicalAspectRatio: CGFloat = 4

    /// A logo over an item's details, on Home's banner, a platter, a full-screen card or the top of an
    /// item's page: 4.2% of the screen or window, so on a TV's 1920 by 1080 points, a logo 4 times as
    /// wide as it's tall is 590 by 148. It was 3% (mine), 499 by 125 there, near the 520 by 130 it was
    /// fitted in the TV's box before, and the owner found them small ("make logos a bit larger in general
    /// for all cases"): two fifths more area, a sixth more across (the amount mine).
    public static func details(on screen: CGSize) -> LogoFit {
        LogoFit(share: detailsShare, of: screen)
    }

    public static let detailsShare: CGFloat = 0.042

    /// A TV's screen, in points.
    public static let tvScreen = CGSize(width: 1920, height: 1080)
}
