import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// What Search shows before anything's typed, as Music's Search shows categories to browse under its
/// field (the owner's ask: "a quick way to browse collections … similar to what the apple music app
/// does"): the profile's collections as tiles of their art, each opening its page, then the genres of
/// their movies and shows as tiles of color, each opening the genre's movies and shows. Grids that fill
/// the width, two tiles to a row on an iPhone. Each kind shows only once there's any of it.
struct SearchBrowseView: View {
    let viewModel: SearchBrowseViewModel
    let openGenre: (Genre) -> Void

    @Environment(\.openPage) private var openPage

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
            if !viewModel.collections.isEmpty {
                section("Collections") {
                    ForEach(viewModel.collections, id: \.item.id) { card in
                        CollectionTile(card: card) { openPage(card) }
                    }
                }
            }
            if !viewModel.genres.isEmpty {
                section("Genres") {
                    ForEach(viewModel.genres) { genre in
                        GenreTile(genre: genre) { openGenre(genre) }
                    }
                }
            }
        }
        .padding(.horizontal, ShelfView.Metrics.margin)
        .padding(.vertical, Metrics.verticalPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section(_ title: LocalizedStringKey, @ViewBuilder tiles: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Metrics.titleSpacing) {
            Text(title)
                .font(.app(.title2))
                .bold()
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: Metrics.tileMinimumWidth), spacing: Metrics.tileSpacing)],
                alignment: .leading,
                spacing: Metrics.tileSpacing
            ) {
                tiles()
            }
        }
    }
}

extension SearchBrowseView {
    /// A collection's tile: its landscape art, else its poster, cropped to the tile, its name over the
    /// art's bottom, as Music's category tiles have theirs.
    struct CollectionTile: View {
        let card: MediaCardViewModel
        let action: () -> Void

        @Environment(\.displayScale) private var displayScale

        var body: some View {
            Button(action: action) {
                Color.clear
                    .aspectRatio(Metrics.tileAspectRatio, contentMode: .fit)
                    .background {
                        RemoteImageView(url: card.landscapeArtworkURL ?? card.posterArtworkURL) { image in
                            image
                                .resizable()
                                .scaledToFill()
                        } placeholder: {
                            ImagePlaceholderView()
                        }
                    }
                    .overlay {
                        LinearGradient(colors: [.clear, .black.opacity(Metrics.scrimOpacity)], startPoint: .center, endPoint: .bottom)
                    }
                    .overlay(alignment: .bottomLeading) {
                        Text(card.item.name)
                            .font(.app(.headline))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .padding(Metrics.textPadding)
                    }
                    .clipShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
                    .contentShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .pointerLift(in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
            .accessibilityLabel(card.item.name)
            .accessibilityIdentifier("search.browse.collection")
            .onGeometryChange(for: CGSize.self, of: \.size) { size in
                let pixels = RemoteImageViewModel.requestSize(for: size, scale: displayScale)
                card.landscapeArtworkSize = pixels
                card.posterArtworkSize = pixels
            }
        }
    }

    /// A genre's tile: a color of its own, the same each time, its name over it, as Music's category
    /// tiles are.
    struct GenreTile: View {
        let genre: Genre
        let action: () -> Void

        var body: some View {
            Button(action: action) {
                Color.clear
                    .aspectRatio(Metrics.tileAspectRatio, contentMode: .fit)
                    .background {
                        let color = Self.color(of: genre.name)
                        LinearGradient(colors: [color, color.mix(with: .black, by: Metrics.gradientDarkening)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                    .overlay(alignment: .bottomLeading) {
                        Text(genre.name)
                            .font(.app(.headline))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .padding(Metrics.textPadding)
                    }
                    .clipShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
                    .contentShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .pointerLift(in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
            .accessibilityLabel(genre.name)
            .accessibilityIdentifier("search.browse.genre")
        }

        /// The genre's color, from its name, so it's the same each time and across devices.
        static func color(of name: String) -> Color {
            let sum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
            return Metrics.palette[sum % Metrics.palette.count]
        }
    }

    struct Metrics {
        static let sectionSpacing: CGFloat = 32
        static let titleSpacing: CGFloat = 12
        static let verticalPadding: CGFloat = 12
        /// The least a tile is wide, so an iPhone has two to a row, more on a wider window. Mine.
        static var tileMinimumWidth: CGFloat {
            #if os(macOS)
            240
            #else
            150
            #endif
        }
        static let tileSpacing: CGFloat = 16
        /// Wider than tall, as Music's category tiles are. Mine.
        static let tileAspectRatio: CGFloat = 16 / 10
        static let cornerRadius: CGFloat = 12
        static let textPadding: CGFloat = 12
        static let scrimOpacity = 0.7
        static let gradientDarkening = 0.35
        /// The genres' colors, Music's kind of bright. Mine.
        static let palette: [Color] = [.pink, .purple, .indigo, .blue, .teal, .green, .orange, .red, .mint, .cyan, .brown]
    }
}
