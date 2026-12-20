import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Someone's page, in an item's page's language, as the TV's: their picture in a circle, their name,
/// when and where they were born and when they died, and their biography cut short with More, which
/// opens it whole; then shelves of their movies and their shows on the server, newest first. Beside the
/// picture on a wide window, under it on an iPhone. Their name and picture show at once; the rest as the
/// server says.
struct PersonDetailPageView: View {
    let viewModel: PersonDetailViewModel

    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// How wide the page is, once it's measured.
    @State private var width: CGFloat?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.spacing) {
                header
                    .padding(.horizontal, ShelfView.Metrics.margin)
                ForEach(viewModel.rows, id: \.self) { row in
                    ShelfView(title: viewModel.title(of: row), cards: viewModel.cards(in: row))
                }
                if let message = viewModel.message {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, ShelfView.Metrics.margin)
                }
            }
            .padding(.vertical, Metrics.spacing)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        }
        .detailPage(title: viewModel.name, page: nil, extendsUnderToolbar: false)
        .pageTask { await viewModel.load() }
        .onAppear {
            viewModel.setArtworkSizes(
                poster: CGSize(width: PosterStyle.height * DetailPageModifier.Metrics.posterAspectRatio, height: PosterStyle.height),
                screen: CGSize(width: Metrics.screenWidth, height: Metrics.screenWidth * 9 / 16),
                logo: DetailTitleView.Metrics.logoSize,
                scale: displayScale
            )
        }
    }

    /// Whether it stacks, as on an iPhone: by the page's width once it's known, else by the size class.
    private var isCompact: Bool {
        width.map { $0 < Metrics.compactWidth } ?? (horizontalSizeClass == .compact)
    }

    /// Their picture, then who they are: beside it, or under it, centered.
    @ViewBuilder private var header: some View {
        if isCompact {
            VStack(spacing: Metrics.pictureSpacing) {
                picture
                about(alignment: .center)
            }
            .frame(maxWidth: .infinity)
        } else {
            HStack(alignment: .top, spacing: Metrics.pictureSpacing) {
                picture
                about(alignment: .leading)
                    .frame(maxWidth: Metrics.aboutWidth, alignment: .leading)
            }
        }
    }

    private var picture: some View {
        let side = Metrics.pictureSize * displayScale
        return PersonPictureView(name: viewModel.name, url: viewModel.pictureURL(pixelSize: CGSize(width: side, height: side)), priority: .high)
            .frame(width: Metrics.pictureSize, height: Metrics.pictureSize)
    }

    /// Their name, "Born" and "Died", labels dimmer, and their biography, cut short with More.
    private func about(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: Metrics.lineSpacing) {
            Text(viewModel.name)
                .font(.app(.largeTitle))
                .bold()
                .accessibilityAddTraits(.isHeader)
            ForEach(viewModel.facts) { fact in
                Text("\(Text(fact.label).foregroundStyle(.secondary)) \(fact.value)")
                    .font(.app(.subheadline))
            }
            if let biography = viewModel.biography {
                ExpandableTextView(
                    text: Text(biography),
                    lineLimit: Metrics.biographyLines,
                    panel: MediaDetailPanel(title: viewModel.name, subtitle: viewModel.factsLine, text: biography),
                    alignment: alignment
                )
                .font(.app(.callout))
                .padding(.top, Metrics.biographySpacing)
            }
        }
        .multilineTextAlignment(alignment == .center ? .center : .leading)
        .animation(Metrics.detailsFade, value: viewModel.details)
    }
}

extension PersonDetailPageView {
    struct Metrics {
        static let spacing: CGFloat = 28
        /// Narrower than this, it stacks, as on an iPhone.
        static let compactWidth: CGFloat = 640
        static var pictureSize: CGFloat {
            #if os(macOS)
            180
            #else
            150
            #endif
        }
        static let pictureSpacing: CGFloat = 24
        static let aboutWidth: CGFloat = 640
        static let lineSpacing: CGFloat = 6
        static let biographySpacing: CGFloat = 6
        static let biographyLines = 4
        /// The width their titles' full-screen art is fetched at, which their pages fetch again as they
        /// open, at their own size.
        static let screenWidth: CGFloat = 1280
        static var detailsFade: Animation { .easeOut(duration: 0.3) }
    }
}
