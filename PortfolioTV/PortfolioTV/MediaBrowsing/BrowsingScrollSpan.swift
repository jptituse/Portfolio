import SwiftUI

/// Where the browsing view's scroll view is on the screen, for scrolling a special section's posters to
/// the screen's middle.
///
/// Scrolled to with an anchor, a view goes to that point of the scroll view's frame, whatever its
/// content's insets. On Home that frame is inside the safe area and below where the sidebar's pill sits
/// (900 points tall from 120 down at 1080p, measured in the simulator), its content reaching past it to
/// the screen's edges, so `center` left a special section's posters 30 points below the screen's middle,
/// and a collection's section, as tall as the screen, 30 points off its bottom.
struct BrowsingScrollSpan: Equatable {
    /// The scroll view's frame, in the screen's coordinates.
    var frame = CGRect.zero
    var screenHeight: CGFloat = 0

    /// The anchor that scrolls a view of no height to the screen's middle, as far as the scroll view
    /// lets it: the share of the scroll view's frame above the screen's middle. Its middle until both
    /// are known.
    var screenMiddle: UnitPoint {
        guard frame.height > 0, screenHeight > 0 else { return .center }
        return UnitPoint(x: 0.5, y: min(max((screenHeight / 2 - frame.minY) / frame.height, 0), 1))
    }
}
