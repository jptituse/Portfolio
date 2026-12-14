import PortfolioSharedUI
import SwiftUI

/// What a page's top is titled by: "New Season" or "Recently Added" in a glass capsule, over the item's
/// logo, else its title. An episode's own page is titled by the episode, under its show's name
/// (`titlesEpisode`), as on the TV.
struct DetailTitleView: View {
    let info: MediaDetailInfoViewModel
    let titlesEpisode: Bool
    /// Where the logo sits in its box, and the text lines up: leading over the art on a wide window,
    /// centered under it on an iPhone.
    let alignment: HorizontalAlignment

    var body: some View {
        VStack(alignment: alignment, spacing: Metrics.eventSpacing) {
            if let event = info.event {
                Text(event)
                    .font(.app(.caption).weight(.semibold))
                    .padding(.horizontal, Metrics.eventHorizontalPadding)
                    .padding(.vertical, Metrics.eventVerticalPadding)
                    .glassEffect(.regular, in: .capsule)
            }
            title
        }
    }

    @ViewBuilder private var title: some View {
        if titlesEpisode, let episode = info.episodeTitle {
            VStack(alignment: alignment, spacing: Metrics.episodeTitleSpacing) {
                Text(info.title)
                    .font(.app(.headline))
                    .foregroundStyle(.secondary)
                Text(episode)
                    .font(.app(.largeTitle))
                    .bold()
            }
            .multilineTextAlignment(textAlignment)
            .lineLimit(2)
        } else if let logoURL = info.logoURL {
            RemoteImageView(url: logoURL, alignment: Alignment(horizontal: alignment, vertical: .bottom), priority: .high) { image in
                image
                    .resizable()
                    .scaledToFit()
            } placeholder: {
                Color.clear
            }
            .frame(width: Metrics.logoSize.width, height: Metrics.logoSize.height)
            .accessibilityElement()
            .accessibilityLabel(info.title)
            .accessibilityAddTraits(.isHeader)
        } else {
            Text(info.title)
                .font(.app(.largeTitle))
                .bold()
                .multilineTextAlignment(textAlignment)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var textAlignment: TextAlignment {
        alignment == .center ? .center : .leading
    }
}

extension DetailTitleView {
    struct Metrics {
        /// The box a logo is fitted in, which it's fetched for too.
        static let logoSize = CGSize(width: 340, height: 120)
        static let eventSpacing: CGFloat = 10
        static let eventHorizontalPadding: CGFloat = 10
        static let eventVerticalPadding: CGFloat = 4
        static let episodeTitleSpacing: CGFloat = 2
    }
}
