import PortfolioSharedUI
import SwiftUI

extension View {
    /// Makes a scroll view a page's, as Apple's apps lay out a product page: titled in the navigation
    /// bar, which on iPhone and iPad shows the title only once the page's top has scrolled away, with its
    /// top under the toolbar (`extendsUnderToolbar`) so its art reaches the window's top, and its
    /// sections' artwork fetched at the sizes they're drawn at.
    func detailPage(title: String, page: MediaDetailViewModel?, extendsUnderToolbar: Bool = true) -> some View {
        modifier(DetailPageModifier(title: title, page: page, extendsUnderToolbar: extendsUnderToolbar))
    }
}

struct DetailPageModifier: ViewModifier {
    let title: String
    let page: MediaDetailViewModel?
    let extendsUnderToolbar: Bool

    /// Whether the page's top has scrolled away, so the navigation bar shows its title.
    @State private var showsTitle = false
    /// The largest the page has been, which the sections' artwork is fetched for.
    @State private var measuredSize: CGSize = .zero
    /// The page's space, held through a bar coming and going, which its top's art is sized from.
    @State private var space = PageSpace()
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        content
            .environment(\.pageSpace, space.size == .zero ? nil : space)
            .ignoresSafeArea(edges: extendsUnderToolbar ? .top : [])
            .onGeometryChange(for: PageSpace.self) { PageSpace(size: $0.size, insets: $0.safeAreaInsets) } action: {
                space = space.updated(to: $0)
            }
            .clearToolbarOverArt(isEnabled: extendsUnderToolbar)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > geometry.containerSize.height * Metrics.titleShare
            } action: { _, scrolledAway in
                showsTitle = scrolledAway
            }
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
            .hidesToolbarTitleOnMac()
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.app(.headline))
                        .lineLimit(1)
                        .opacity(showsTitle ? 1 : 0)
                        .animation(Metrics.titleFade, value: showsTitle)
                }
                .sharedBackgroundVisibility(.hidden)
            }
            #endif
            .onGeometryChange(for: CGSize.self, of: \.size) { size in
                sizeArtwork(for: size)
            }
    }

    /// Sizes the sections' artwork for a page of `size`, only as it grows, so resizing a window doesn't
    /// fetch it again at every step.
    private func sizeArtwork(for size: CGSize) {
        guard let page, size.width > measuredSize.width || size.height > measuredSize.height else { return }
        measuredSize = CGSize(width: max(size.width, measuredSize.width), height: max(size.height, measuredSize.height))
        page.setArtworkSizes(
            poster: CGSize(width: PosterStyle.height * Metrics.posterAspectRatio, height: PosterStyle.height),
            screen: measuredSize,
            logo: DetailTitleView.Metrics.logoSize,
            still: MediaDetailEpisodeView.Metrics.stillSize,
            scale: displayScale
        )
    }
}

extension DetailPageModifier {
    struct Metrics {
        /// How far down the page, as a share of the window's height, the title shows in the navigation
        /// bar: about where the top's details have gone under it.
        static let titleShare: CGFloat = 0.45
        static var titleFade: Animation { .easeInOut(duration: 0.2) }
        static let posterAspectRatio: CGFloat = 2 / 3
    }
}
