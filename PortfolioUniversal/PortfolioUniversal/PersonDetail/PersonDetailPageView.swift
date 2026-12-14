import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Someone's page: their picture, name and biography, then what they're in on the server.
struct PersonDetailPageView: View {
    let viewModel: PersonDetailViewModel

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.spacing) {
                // FIXME: Their whole biography, born and died, laid out for touch and pointer (#101).
                HStack(alignment: .top, spacing: Metrics.spacing) {
                    RemoteImageView(url: viewModel.pictureURL(pixelSize: CGSize(width: Metrics.pictureSize * displayScale, height: Metrics.pictureSize * displayScale))) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        ImagePlaceholderView()
                    }
                    .frame(width: Metrics.pictureSize, height: Metrics.pictureSize)
                    .clipShape(.circle)
                    VStack(alignment: .leading, spacing: Metrics.textSpacing) {
                        Text(viewModel.name)
                            .font(.largeTitle)
                            .bold()
                        if let factsLine = viewModel.factsLine {
                            Text(factsLine)
                                .foregroundStyle(.secondary)
                        }
                        if let biography = viewModel.biography {
                            Text(biography)
                                .lineLimit(Metrics.biographyLines)
                        }
                    }
                }
                .padding(.horizontal, Metrics.margin)
                ForEach(viewModel.rows, id: \.self) { row in
                    ShelfView(title: viewModel.title(of: row), cards: viewModel.cards(in: row))
                }
            }
            .padding(.vertical, Metrics.spacing)
        }
        .navigationTitle(viewModel.name)
        .toolbarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .onAppear {
            let poster = CGSize(width: PosterStyle.height * 2 / 3 * displayScale, height: PosterStyle.height * displayScale)
            viewModel.setArtworkSizes(poster: poster, screen: CGSize(width: 1920, height: 1080), logo: poster, scale: displayScale)
        }
    }
}

extension PersonDetailPageView {
    struct Metrics {
        static let spacing: CGFloat = 24
        static let textSpacing: CGFloat = 8
        static let margin: CGFloat = 20
        static let pictureSize: CGFloat = 160
        static let biographyLines = 6
    }
}
