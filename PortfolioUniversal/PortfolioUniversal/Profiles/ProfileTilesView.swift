import SwiftUI

/// A heading over profiles' or servers' tiles, wrapping onto as many lines as the window needs, and
/// what goes under them, such as why something failed: all centered in the window together, scrolling
/// once they're taller than it.
struct ProfileTilesView<Heading: View, Content: View, Footer: View>: View {
    private let heading: Heading
    private let content: Content
    private let footer: Footer

    init(@ViewBuilder heading: () -> Heading, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.heading = heading()
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Metrics.spacing) {
                heading
                    .multilineTextAlignment(.center)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Metrics.tileWidth, maximum: Metrics.tileWidth), spacing: Metrics.spacing)], spacing: Metrics.spacing) {
                    content
                }
                footer
            }
            .padding(Metrics.padding)
            .frame(maxWidth: Metrics.maximumWidth)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment)
    }
}

extension ProfileTilesView where Footer == EmptyView {
    init(@ViewBuilder heading: () -> Heading, @ViewBuilder content: () -> Content) {
        self.init(heading: heading, content: content, footer: { EmptyView() })
    }
}

extension ProfileTilesView {
    struct Metrics {
        static var tileWidth: CGFloat { ProfileTileView<EmptyView>.Metrics.width }
        static var spacing: CGFloat { 32 }
        static var padding: CGFloat { 24 }
        static var maximumWidth: CGFloat { 900 }
    }
}
