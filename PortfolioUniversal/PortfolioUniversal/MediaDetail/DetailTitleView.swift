import PortfolioSharedUI
import SwiftUI

/// What a page's top is titled by: "New Season" or "Recently Added" in a glass capsule, over the item's
/// logo, else its title. An episode's own page is titled by the episode, under its show's name
/// (`titlesEpisode`), as on the TV.
///
/// The logo covers as much of the window as any other logo here, whatever its shape (`LogoFit.details(on:)`,
/// from the window's whole size, `pageSpace`; the owner's asks: "make sure all logos cover the same area
/// on the screen", "the logo area should also be proportional to the available screen space"). It's laid
/// out as big as it's drawn (`FittedLogoView`), so the capsule sits the same distance above
/// whatever its shape (the owner's ask: "Badges in the banner seem to always be at the same height instead
/// of maintaining the same distance to the logo so sometimes it lookes like they are super high"): fitted
/// to the bottom of a box as big as any logo gets, a wide one left the box's room above it, under the
/// capsule, as the TV's did once.
///
/// **The capsule shows with the logo** (`showsEvent`), keeping its place meanwhile. Shown at once, it
/// sat above the logo's room as laid out for a guess at its shape, an empty box until the logo came in,
/// then jumped to sit above the logo itself, 39 points for a logo twice as wide as it's tall (measured
/// on a Mac, Home's banner loading from a stand-in).
struct DetailTitleView: View {
    let info: MediaDetailInfoViewModel
    let titlesEpisode: Bool

    @Environment(\.pageSpace) private var pageSpace
    /// The logo whose shape is known, or whose picture couldn't be had (`FittedLogoView`'s `onSettle`).
    @State private var settledLogo: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.eventSpacing) {
            if let event = info.event {
                let shows = showsEvent
                Text(event)
                    .font(.app(.caption).weight(.semibold))
                    .padding(.horizontal, Metrics.eventHorizontalPadding)
                    .padding(.vertical, Metrics.eventVerticalPadding)
                    .glassEffect(.regular, in: .capsule)
                    // As the logo fades in, and only its opacity, or it would slide from where it sat.
                    .animation(FittedLogoView.Metrics.fadeIn) { $0.opacity(shows ? 1 : 0) }
                    .accessibilityHidden(!shows)
            }
            title
        }
    }

    /// Whether the event's capsule shows: at once over a title, and over a logo once the logo's shape is
    /// known, as the logo shows (`FittedLogoView`), which is at once for one in memory already.
    private var showsEvent: Bool {
        if titlesEpisode, info.episodeTitle != nil { return true }
        guard let logoURL = info.logoURL else { return true }
        return settledLogo == logoURL || ImagePipeline.shared.cachedImage(for: logoURL) != nil
    }

    @ViewBuilder private var title: some View {
        if titlesEpisode, let episode = info.episodeTitle {
            VStack(alignment: .leading, spacing: Metrics.episodeTitleSpacing) {
                Text(info.title)
                    .font(.app(.headline))
                    .foregroundStyle(.secondary)
                Text(episode)
                    .font(.app(.largeTitle))
                    .bold()
            }
            .lineLimit(2)
        } else if let logoURL = info.logoURL {
            let fit = logoFit
            FittedLogoView(url: logoURL, fit: fit, maxSize: fit.maxSize, alignment: .bottomLeading, priority: .high) {
                settledLogo = logoURL
            }
            .accessibilityElement()
            .accessibilityLabel(info.title)
            .accessibilityAddTraits(.isHeader)
        } else {
            Text(info.title)
                .font(.app(.largeTitle))
                .bold()
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// As much of the window as the logos over every item's details, a share of its whole size; before
    /// it's measured, of a middling window's.
    private var logoFit: LogoFit {
        let window = pageSpace.map { CGSize(width: $0.wholeWidth, height: $0.wholeHeight) } ?? Metrics.unmeasuredWindow
        return LogoFit.details(on: window)
    }
}

extension DetailTitleView {
    struct Metrics {
        /// The most a logo takes in the largest window it's laid out for, which it's fetched for: 815 by
        /// 272 (from a box of 340 by 120 it was fitted in), so on a smaller screen it's drawn smaller.
        static let logoSize = LogoFit.details(on: CGSize(width: 2560, height: 1440)).maxSize
        /// A window's size before the page's is measured (mine): an iPad's on its side.
        static let unmeasuredWindow = CGSize(width: 1180, height: 820)
        /// Between the event's capsule and the logo or title: 12, from 10 (the owner's ask: "relax the
        /// spacing on the backdrop and banner description blocks"; the amount mine).
        static let eventSpacing: CGFloat = 12
        static let eventHorizontalPadding: CGFloat = 10
        static let eventVerticalPadding: CGFloat = 4
        static let episodeTitleSpacing: CGFloat = 2
    }
}
