import SwiftUI

extension View {
    /// For a scroll view whose art reaches under the toolbar, such as Home's featured item and an item's
    /// page: the scroll edge effect stays off while the toolbar is over the art, so the art shows clear
    /// under a clear toolbar, and comes on once what slides up over the art reaches the toolbar (the
    /// owner's asks, on a Mac: "transparent toolbar unless content is scrolling underneath", then "when I
    /// scroll up sometimes I get the frosted toolbar and that should disappear when the toolbar is above
    /// the backdrop"). The art stays in place as the page scrolls (`staysInPlaceWhileScrolling()`), so
    /// that's once the page has scrolled the art's height less the toolbar's, which the art tells it
    /// (`pageArtHeight(_:)`); until it has, only at the page's top. Not `isEnabled`, the effect is as it
    /// always is.
    func clearToolbarOverArt(isEnabled: Bool = true) -> some View {
        modifier(ClearToolbarOverArt(isEnabled: isEnabled))
    }

    /// Tells the page's toolbar how tall the art at its top is (`clearToolbarOverArt(isEnabled:)`).
    func pageArtHeight(_ height: CGFloat) -> some View {
        preference(key: PageArtHeight.self, value: height)
    }
}

/// How tall a page's art is, from its top.
struct PageArtHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct ClearToolbarOverArt: ViewModifier {
    let isEnabled: Bool

    @State private var isOverArt = true
    @State private var artHeight: CGFloat = 0
    /// How much of the page's top the toolbar covers.
    @State private var toolbarHeight: CGFloat = 0

    func body(content: Content) -> some View {
        // How far the page scrolls before what follows the art reaches the toolbar.
        let clearFor = max(artHeight - toolbarHeight, 0)
        content
            .onPreferenceChange(PageArtHeight.self) { artHeight = $0 }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { toolbarHeight = $0 }
            // Only whether it's over the art is kept, so scrolling builds nothing again until that changes.
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let offset = geometry.contentOffset.y + geometry.contentInsets.top
                return offset <= 0 || offset < clearFor
            } action: { _, isOverArt in
                self.isOverArt = isOverArt
            }
            .scrollEdgeEffectHidden(isEnabled && isOverArt, for: .top)
    }
}
