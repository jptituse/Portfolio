import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A page's top: the item's landscape art across the window, its details over its bottom (its logo or
/// title, scores, kind and genres, overview), and its actions under them.
struct DetailHeaderView<Actions: View>: View {
    let card: MediaCardViewModel
    @ViewBuilder let actions: Actions

    @Environment(\.displayScale) private var displayScale
    @Environment(\.hidesSpoilers) private var hidesSpoilers

    var body: some View {
        RemoteImageView(url: card.landscapeArtworkURL, priority: .high) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            ImagePlaceholderView()
        }
        .frame(maxWidth: .infinity)
        .frame(height: Metrics.height)
        .clipped()
        .overlay {
            LinearGradient(stops: [
                .init(color: .clear, location: Metrics.scrimStart),
                .init(color: .black.opacity(Metrics.scrimOpacity), location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .overlay(alignment: .bottomLeading) {
            details
                .padding(Metrics.padding)
        }
        .onGeometryChange(for: CGSize.self, of: \.size) { size in
            card.landscapeArtworkSize = CGSize(width: size.width * displayScale, height: size.height * displayScale)
            card.logoArtworkSize = CGSize(width: Metrics.logoSize.width * displayScale, height: Metrics.logoSize.height * displayScale)
        }
    }

    private var details: some View {
        let info = card.detailInfo
        return VStack(alignment: .leading, spacing: Metrics.spacing) {
            if let logoURL = info.logoURL {
                RemoteImageView(url: logoURL, alignment: .bottomLeading, priority: .high) { image in
                    image
                        .resizable()
                        .scaledToFit()
                } placeholder: {
                    title(info.title)
                }
                .frame(maxWidth: Metrics.logoSize.width, maxHeight: Metrics.logoSize.height, alignment: .bottomLeading)
            } else {
                title(info.title)
            }
            Text([info.classification, info.contentRating, info.year, info.runtime].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let overview = info.overview(hidingSpoilers: hidesSpoilers) {
                Text(overview)
                    .font(.callout)
                    .lineLimit(Metrics.overviewLines)
                    .frame(maxWidth: Metrics.overviewWidth, alignment: .leading)
            }
            actions
                .padding(.top, Metrics.actionsSpacing)
        }
        .foregroundStyle(.white)
    }

    private func title(_ title: String) -> some View {
        Text(title)
            .font(.largeTitle)
            .bold()
            .lineLimit(2)
    }
}

extension DetailHeaderView {
    struct Metrics {
        static var height: CGFloat {
            #if os(macOS)
            560
            #else
            480
            #endif
        }
        static var padding: CGFloat { 24 }
        static var spacing: CGFloat { 8 }
        static var actionsSpacing: CGFloat { 8 }
        static var scrimStart: Double { 0.35 }
        static var scrimOpacity: Double { 0.85 }
        static var overviewLines: Int { 3 }
        static var overviewWidth: CGFloat { 560 }
        static var logoSize: CGSize { CGSize(width: 360, height: 120) }
    }
}
