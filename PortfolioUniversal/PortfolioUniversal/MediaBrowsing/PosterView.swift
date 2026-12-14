import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A card's poster: its artwork in its own shape, with where the user got to, its place in a ranking,
/// and for a title beyond the server, where asking for it has got to. Clicking or tapping it opens its
/// page.
struct PosterView: View {
    let card: MediaCardViewModel
    let height: CGFloat
    /// Whether it shows its landscape art and logo rather than its poster, as Continue Watching does.
    var isWide = false

    @Environment(\.openPage) private var openPage
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Button {
            openPage(card)
        } label: {
            artwork
                .frame(width: width, height: height)
                .clipShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
                .overlay(alignment: .bottomLeading) { progress }
                .overlay(alignment: .topLeading) { rank }
                .overlay(alignment: .topTrailing) { requestIndicator }
                .pointerLift(in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(card.posterLabel)
        .accessibilityValue(card.requestLabel ?? "")
        .onAppear(perform: sizeArtwork)
        .onChange(of: height) { sizeArtwork() }
    }

    private var width: CGFloat {
        isWide ? height * Metrics.wideAspectRatio : height * card.posterAspectRatio
    }

    @ViewBuilder private var artwork: some View {
        RemoteImageView(url: isWide ? card.landscapeArtworkURL : card.posterArtworkURL) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            ImagePlaceholderView()
                .overlay {
                    Text(card.item.name)
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(Metrics.titlePadding)
                }
        }
        .overlay(alignment: .bottomLeading) {
            if isWide { wideTitle }
        }
    }

    @ViewBuilder private var wideTitle: some View {
        Group {
            if let logoURL = card.logoArtworkURL {
                RemoteImageView(url: logoURL, alignment: .bottomLeading) { image in
                    image
                        .resizable()
                        .scaledToFit()
                } placeholder: {
                    Color.clear
                }
                .frame(maxWidth: width * Metrics.logoWidthShare, maxHeight: height * Metrics.logoHeightShare, alignment: .bottomLeading)
            } else {
                Text(card.item.name)
                    .font(.headline)
                    .lineLimit(2)
            }
        }
        .padding(Metrics.overlayPadding)
        .padding(.bottom, card.showsProgress ? Metrics.progressRoom : 0)
        .shadow(color: .black.opacity(Metrics.shadowOpacity), radius: Metrics.shadowRadius)
    }

    @ViewBuilder private var progress: some View {
        if card.showsProgress, let progress = card.progress {
            HStack(spacing: Metrics.progressSpacing) {
                Capsule()
                    .fill(.white.opacity(Metrics.trackOpacity))
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(.white)
                                .frame(width: proxy.size.width * progress)
                        }
                    }
                    .frame(height: Metrics.barHeight)
                if let timeLeft = card.timeLeftLabel {
                    Text(timeLeft)
                        .font(.caption2)
                        .bold()
                }
            }
            .foregroundStyle(.white)
            .padding(Metrics.overlayPadding)
            .background(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(Metrics.scrimOpacity)], startPoint: .top, endPoint: .bottom)
            }
            .clipShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
        }
    }

    @ViewBuilder private var rank: some View {
        if let rank = card.rank {
            Text(rank, format: .number)
                .font(.system(size: height * Metrics.rankShare, weight: .heavy))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(Metrics.shadowOpacity), radius: Metrics.shadowRadius)
                .padding(.leading, Metrics.overlayPadding)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var requestIndicator: some View {
        if card.marksRequestStatus, let indicator = card.requestIndicator {
            // FIXME: Clicking or tapping the plus opens Request's choices from the poster (#100).
            MediaRequestIndicatorView(indicator)
                .frame(width: Metrics.indicatorSize, height: Metrics.indicatorSize)
                .padding(Metrics.overlayPadding)
                .accessibilityHidden(true)
        }
    }

    private func sizeArtwork() {
        let pixels = CGSize(width: width * displayScale, height: height * displayScale)
        card.posterArtworkSize = pixels
        card.landscapeArtworkSize = isWide ? pixels : CGSize(width: height * Metrics.wideAspectRatio * displayScale, height: height * displayScale)
        card.logoArtworkSize = CGSize(width: width * Metrics.logoWidthShare * displayScale, height: height * Metrics.logoHeightShare * displayScale)
    }
}

extension PosterView {
    struct Metrics {
        static let cornerRadius: CGFloat = 12
        static let wideAspectRatio: CGFloat = 16 / 9
        static let titlePadding: CGFloat = 8
        static let overlayPadding: CGFloat = 10
        static let progressRoom: CGFloat = 14
        static let progressSpacing: CGFloat = 8
        static let barHeight: CGFloat = 4
        static let trackOpacity = 0.35
        static let scrimOpacity = 0.6
        static let shadowOpacity = 0.5
        static let shadowRadius: CGFloat = 6
        static let logoWidthShare: CGFloat = 0.5
        static let logoHeightShare: CGFloat = 0.3
        static let rankShare: CGFloat = 0.28
        static let indicatorSize: CGFloat = 26
    }
}
