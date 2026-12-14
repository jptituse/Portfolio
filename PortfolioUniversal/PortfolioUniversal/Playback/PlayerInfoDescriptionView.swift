import PortfolioSharedUI
import SwiftUI

/// The info panel's Info tab, as the TV's description card: the item's artwork; its heading, its genre,
/// year and length, its rating and format boxed, and what happens in it cut off after three lines, with
/// More to read all of it; and its action at the card's trailing end, or under its details where the
/// card is narrow. On a short screen, as an iPhone's on its side, its details share a line and what
/// happens in it is cut off after two, so it fits the shorter card (mine). The Up Next tab describes the
/// next episode the same way, with its still and Play.
struct PlayerInfoDescriptionView: View {
    let description: PlayerInfoViewModel.Description
    /// Where its artwork is, covering a size in pixels.
    let artworkURL: (CGSize) -> URL?
    /// Whether its artwork is blurred, for Spoiler Protection.
    var blursArtwork = false
    let action: Action

    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var showsWholeOverview = false

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: Metrics.spacing) {
                artwork
                VStack(alignment: .leading, spacing: isShort ? Metrics.shortLineSpacing : Metrics.lineSpacing) {
                    Text(description.heading)
                        .font(.app(.headline))
                        .lineLimit(isShort ? 1 : 2)
                    if isShort {
                        // The details whole, the badges scrolling in what's left.
                        HStack(spacing: Metrics.detailsSpacing) {
                            metadata
                                .layoutPriority(1)
                            badges
                        }
                    } else {
                        metadata
                        badges
                    }
                    overview
                    if isNarrow {
                        actionButton
                            .padding(.top, Metrics.actionTop)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !isNarrow {
                    actionButton
                }
            }
            .padding(isShort ? Metrics.shortPadding : Metrics.padding)
        }
        .scrollIndicators(.hidden)
    }

    /// Whether the screen is short, as an iPhone's on its side.
    private var isShort: Bool { verticalSizeClass == .compact }

    @ViewBuilder private var metadata: some View {
        if let metadata = description.metadata {
            Text(metadata)
                .font(.app(.subheadline))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// Whether the action goes under the details: on an iPhone held upright.
    private var isNarrow: Bool {
        horizontalSizeClass == .compact && verticalSizeClass != .compact
    }

    private var actionButton: some View {
        Button(action.title, systemImage: action.systemImage, action: action.perform)
            .labelStyle(.titleAndIcon)
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
    }

    @ViewBuilder private var overview: some View {
        if let overview = description.overview {
            VStack(alignment: .leading, spacing: isShort ? Metrics.shortLineSpacing : Metrics.lineSpacing) {
                Text(overview)
                    .font(.app(.callout))
                    .foregroundStyle(.secondary)
                    .lineLimit(isShort ? Metrics.shortOverviewLines : Metrics.overviewLines)
                Button("More") { showsWholeOverview = true }
                    .font(.app(.callout).bold())
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows all of what happens in it")
            }
            .padding(.top, Metrics.overviewTop)
            .popover(isPresented: $showsWholeOverview) {
                ScrollView {
                    Text(overview)
                        .font(.app(.body))
                        .textSelection(.enabled)
                        .padding(Metrics.padding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(idealWidth: Metrics.overviewWidth, idealHeight: Metrics.overviewHeight)
                .presentationCompactAdaptation(.sheet)
                .presentationDetents([.medium])
            }
        }
    }

    private var artworkSize: CGSize {
        let ratio = description.artworkAspectRatio
        let height = verticalSizeClass == .compact ? Metrics.compactArtworkHeight : Metrics.artworkHeight
        return CGSize(width: height * ratio, height: height)
    }

    private var artwork: some View {
        let size = artworkSize
        return RemoteImageView(url: artworkURL(CGSize(width: size.width * displayScale, height: size.height * displayScale))) { image in
            image
                .resizable()
                .scaledToFill()
                .blur(radius: blursArtwork ? Metrics.spoilerBlur : 0, opaque: true)
        } placeholder: {
            ImagePlaceholderView()
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: Metrics.artworkCornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    /// Its rating, then its file's format, boxed.
    @ViewBuilder private var badges: some View {
        let badges = (description.contentRating.map { [$0] } ?? []) + description.badges
        if !badges.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: Metrics.badgeSpacing) {
                    ForEach(badges, id: \.self) { badge in
                        Text(badge)
                            .font(.app(.caption2).weight(.semibold))
                            .padding(.horizontal, Metrics.badgePadding)
                            .overlay(RoundedRectangle(cornerRadius: Metrics.badgeCornerRadius).stroke(lineWidth: Metrics.badgeLineWidth))
                            .fixedSize()
                    }
                }
                .padding(Metrics.badgeLineWidth)
            }
            .scrollIndicators(.hidden)
            .foregroundStyle(.secondary)
        }
    }
}

extension PlayerInfoDescriptionView {
    /// What the tab's button does: Start Over for what's playing, Play for the next episode.
    struct Action {
        let title: LocalizedStringKey
        let systemImage: String
        let perform: () -> Void
    }

    struct Metrics {
        static let padding: CGFloat = 20
        static let shortPadding: CGFloat = 14
        static let spacing: CGFloat = 18
        static let lineSpacing: CGFloat = 6
        static let shortLineSpacing: CGFloat = 4
        static let detailsSpacing: CGFloat = 10
        static let actionTop: CGFloat = 6
        static let overviewTop: CGFloat = 2
        /// Cut off after three lines, as the TV's is.
        static let overviewLines = 3
        static let shortOverviewLines = 2
        static let overviewWidth: CGFloat = 480
        static let overviewHeight: CGFloat = 360
        /// About as tall as the TV's artwork is of its card. Mine.
        static let artworkHeight: CGFloat = 160
        static let compactArtworkHeight: CGFloat = 100
        static let artworkCornerRadius: CGFloat = 10
        /// Spoiler Protection's blur, scaled to these small pictures from the cards' 40 at TV sizes.
        static let spoilerBlur: CGFloat = 12
        static let badgeSpacing: CGFloat = 6
        static let badgePadding: CGFloat = 4
        static let badgeCornerRadius: CGFloat = 3
        static let badgeLineWidth: CGFloat = 1
    }
}
