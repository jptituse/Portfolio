import SwiftUI

/// A page's size inside the safe area, and how far the safe area reaches in from each edge: the toolbar at
/// its top, a tab bar at its bottom. Home's featured item and an item's page size their art from it.
nonisolated struct PageSpace: Equatable, Sendable {
    var size = CGSize.zero
    var insets = EdgeInsets()

    /// The space `measured`, but with the top and bottom insets it has while the page's whole height, its
    /// safe areas and all, stays the same, so art sized from it holds still. On an iPhone Duo's open
    /// screen, upright, opening the sidebar over Home shrank the featured item by 32 points, its art and
    /// everything below it with it, and closing it put them back half a second after it had gone (the
    /// owner's recording): 65% of a 49-point change in the height Home measured, as from a bar coming and
    /// going, though which wasn't found, as the simulator can't open a Duo. An item's page's art jumped
    /// the same way (the owner saw it once Home's held still). A change in the page's height, such as
    /// turning the screen, measures it afresh.
    func updated(to measured: PageSpace) -> PageSpace {
        let height = size.height + insets.top + insets.bottom
        let measuredHeight = measured.size.height + measured.insets.top + measured.insets.bottom
        guard size != .zero, measuredHeight == height else { return measured }
        var held = measured
        held.size.height = size.height
        held.insets.top = insets.top
        held.insets.bottom = insets.bottom
        return held
    }
}

extension PageSpace {
    /// How wide the window is across the page, under the safe areas at its sides too.
    var wholeWidth: CGFloat { size.width + insets.leading + insets.trailing }

    /// How tall the window is across the page, under the bars at its top and bottom too: the same on Home
    /// and on an item's page, whatever bars each of them measures. Home and a page pushed over it measure
    /// their space differently: in an iPad Air's window, 1180 points tall, Home measured 958 points under
    /// 202 at its top and 20 at its bottom, and the page all 1180 under none (in the simulator).
    var wholeHeight: CGFloat { size.height + insets.top + insets.bottom }

    /// How tall the art at the top of Home and of an item's page is, the same on both, from the window's
    /// top (the owner's ask: "make the banner in all modes match the height of the detail page backdrop
    /// … pick the largest of the two"): the taller of Home's featured item's height
    /// (`HomeFeatureView.Metrics.height(forWidth:viewHeight:)`) and the page's (`Backdrop.pageHeight`),
    /// both from the window's whole size (`wholeWidth`, `wholeHeight`), which both measure alike. From the
    /// height each measured inside its bars, Home's art came out 754 points tall in that iPad's window and
    /// the page's 920 (the owner saw them differ on an iPad). On a screen too short for the page's least
    /// height, 460 points, such as an iPhone on its side, that's taller than the screen, so Home's next
    /// row doesn't peek in under it and the details at its bottom start partly below the screen (the
    /// owner's call: "let's try 460", over keeping Home's peek).
    var backdropHeight: CGFloat {
        max(
            HomeFeatureView.Metrics.height(forWidth: wholeWidth, viewHeight: wholeHeight),
            Backdrop.pageHeight(width: wholeWidth, height: wholeHeight)
        )
    }

    /// An item's page's own art heights.
    enum Backdrop {
        /// Narrower than this, a page stacks, as on an iPhone, its art first.
        static let compactWidth: CGFloat = 640
        /// How much of the window the art takes on a wide page, as Apple's TV app's does, and at least.
        static let wideHeightShare: CGFloat = 0.78
        static let minimumWideHeight: CGFloat = 460
        /// A stacked page's art is taller than the art's 16:9, as Apple's TV app has it on an iPhone: its
        /// top is under the navigation bar.
        static let compactAspectRatio: CGFloat = 4 / 3

        /// How tall a page's art is on a window `width` wide and `height` tall.
        static func pageHeight(width: CGFloat, height: CGFloat) -> CGFloat {
            width < compactWidth ? width / compactAspectRatio : max(minimumWideHeight, height * wideHeightShare)
        }
    }
}
