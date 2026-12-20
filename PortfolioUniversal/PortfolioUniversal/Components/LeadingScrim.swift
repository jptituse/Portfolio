import SwiftUI

/// The darkening at the leading side of a page's art, where its details are, for art that reaches under
/// the safe area there, such as under a sidebar: as dark under the safe area as at its edge, then clearing
/// toward the middle of what's inside it, so the details read as they would over art that stopped at the
/// safe area's edge, whether or not the sidebar is open.
struct LeadingScrim: View {
    /// How dark it is at the safe area's leading edge.
    let opacity: Double

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let leading = min(proxy.safeAreaInsets.leading / width, 1)
            let inside = max(width - proxy.safeAreaInsets.leading - proxy.safeAreaInsets.trailing, 0) / width
            LinearGradient(stops: [
                .init(color: .black.opacity(opacity), location: 0),
                .init(color: .black.opacity(opacity), location: leading),
                .init(color: .clear, location: min(leading + inside / 2, 1)),
            ], startPoint: .leading, endPoint: .trailing)
        }
        .allowsHitTesting(false)
    }
}
