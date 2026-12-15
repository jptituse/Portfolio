import PortfolioShared
import PortfolioSharedUI
import PortfolioSharedPlaybackEngine
import SwiftUI

/// A poster widened in place under the pointer (`CardExpansionViewModel`), or as the preview of its
/// context menu: its landscape art, where its trailer plays, and over the art's bottom, on a scrim, its
/// logo or title, a short line of details and its actions: Play or Resume and Mark as Watched, the card
/// itself opening its page; for a title beyond the server, none, as Request is the plus its poster keeps
/// in its corner (`PosterView`; the owner's ask: "let's not make the expanded poster have a button for
/// requests and keep the button as the plus in the top corner"). All of it is inside the art, with nothing
/// under it (the owner's ask: hover "should not have the bottom additional footer but include that
/// content inside of the expanded poster"). As a context menu's preview, whose menu has the actions, it
/// shows the start of the overview in their place. While its trailer plays, a button at its bottom
/// trailing corner mutes and unmutes it (the owner's asks), which is Settings' Mute Previews, so trailers
/// that play next follow it too (mine).
///
/// It widens out of its poster: on it (`isGrown` false), it shows the poster's art; widened, its landscape
/// art fades in over the poster's as it widens, and its details with it. It fills the frame it's given,
/// which its poster widens (`ExpandedCardLayout`).
struct ExpandedCardView: View {
    let card: MediaCardViewModel
    /// Its size once it has widened, which its logo is sized for.
    let artSize: CGSize
    /// Whether it has grown out of its poster.
    var isGrown = true
    /// Whether its poster shows its landscape art already, as a wide card's does.
    var isWide = false
    /// Whether it shows its actions: not as a context menu's preview, whose menu has them, where it shows
    /// what the item's about instead.
    var showsActions = true
    /// Opens Request's choices from its poster's plus, for its context menu's Request.
    var request: (() -> Void)?

    @Environment(\.openPage) private var openPage
    @Environment(\.playItem) private var playItem
    @Environment(\.markWatched) private var markWatched
    @Environment(\.hidesSpoilers) private var hidesSpoilers
    @Environment(\.cardExpansion) private var expansion

    var body: some View {
        if showsActions {
            content
                .contextMenu { MediaCardMenu(card: card, request: request) }
        } else {
            content
        }
    }

    private var content: some View {
        ZStack(alignment: .bottomLeading) {
            Button {
                openPage(growingOutOf: card)
            } label: {
                art
            }
            .buttonStyle(.plain)
            details
                .opacity(isGrown ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
        .clipShape(.rect(cornerRadius: PosterView.cornerRadius(forHeight: artSize.height), style: .continuous))
    }

    // MARK: Art

    private var art: some View {
        ZStack(alignment: .bottomLeading) {
            image(isWide ? card.landscapeArtworkURL : card.posterArtworkURL)
            if !isWide {
                // Over the poster's art, which shows until it has come: a placeholder there would fade in
                // over a poster already showing as the card widens, then give way to the art.
                image(card.landscapeArtworkURL, priority: .high, showsPlaceholder: false)
                    .opacity(isGrown ? 1 : 0)
            }
            if let trailer = card.trailerSurface {
                // Unseen until it plays, then over the art, filling the same frame; it fades on the
                // trailer's own timing (`TrailerPreviews`), and goes at once.
                trailer
                    .opacity(card.showsTrailer ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            LinearGradient(stops: [
                .init(color: .clear, location: Metrics.scrimStart),
                .init(color: .black.opacity(Metrics.scrimOpacity), location: 1),
            ], startPoint: .top, endPoint: .bottom)
                .opacity(isGrown ? 1 : 0)
            if let subtitles = card.trailerSubtitles {
                subtitles
                    .environment(\.subtitlesPlacement, .cardTrailer)
                    .opacity(card.showsTrailer && isGrown ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.posterLabel)
        .accessibilityAddTraits(.isButton)
    }

    private func image(_ url: URL?, priority: ImagePriority = .normal, showsPlaceholder: Bool = true) -> some View {
        RemoteImageView(url: url, priority: priority) { image in
            image
                .resizable()
                .scaledToFill()
                .blur(radius: card.isSpoiler(hidingSpoilers: hidesSpoilers) ? Metrics.spoilerBlur : 0, opaque: true)
        } placeholder: {
            if showsPlaceholder { ImagePlaceholderView() }
        }
    }

    @ViewBuilder private var title: some View {
        let logoSize = ExpandedCardLayout.logoSize(forArt: artSize)
        Group {
            if let logoURL = card.detailInfo.logoURL {
                RemoteImageView(url: logoURL, alignment: .bottomLeading, priority: .high) { image in
                    image
                        .resizable()
                        .scaledToFit()
                } placeholder: {
                    Color.clear
                }
                .frame(maxWidth: logoSize.width, maxHeight: logoSize.height, alignment: .bottomLeading)
            } else {
                Text(card.detailInfo.title)
                    .font(.app(.headline))
                    .lineLimit(2)
                    .frame(maxWidth: logoSize.width, alignment: .leading)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(Metrics.titleShadowOpacity), radius: Metrics.titleShadowRadius)
    }

    // MARK: Details

    /// Over the art's bottom: its title, a line of details, then its actions, or as a preview, the start
    /// of its overview, with the trailer's mute button at the trailing end of the last of them (the
    /// owner's ask: "We should move the mute button to trailing bottom position", where at the top it
    /// covered a title beyond the server's plus). Only the buttons take clicks, so the rest opens the
    /// page as the art does.
    private var details: some View {
        HStack(alignment: .bottom, spacing: Metrics.actionSpacing) {
            detailLines
            if showsActions {
                TrailerMuteButton(card: card, isShown: isGrown)
                    .fixedSize()
            }
        }
        .padding(Metrics.padding)
        // Light over the art, whatever the page's appearance.
        .environment(\.colorScheme, .dark)
    }

    private var detailLines: some View {
        VStack(alignment: .leading, spacing: Metrics.detailSpacing) {
            title
                .allowsHitTesting(false)
            Text(card.expandedDetails)
                .font(.app(.caption))
                .foregroundStyle(.white.opacity(Metrics.secondaryOpacity))
                .lineLimit(1)
                .allowsHitTesting(false)
            if showsActions {
                if !card.isRequestable {
                    actions
                        .padding(.top, Metrics.actionsTopPadding)
                }
            } else if let overview = card.detailInfo.overview(hidingSpoilers: hidesSpoilers) {
                Text(overview)
                    .font(.app(.caption))
                    .foregroundStyle(.white)
                    .lineLimit(Metrics.previewOverviewLines)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: Metrics.actionSpacing) {
            Button {
                // The player comes up over it: it goes at once rather than stay expanded underneath.
                expansion?.collapseAtOnce()
                playItem(card.item, from: card.playStart)
            } label: {
                Label(card.playLabel, systemImage: "play.fill")
            }
            .buttonStyle(.glassProminent)
            // No "i" to open its page (the owner's ask: "let's remove the "i" button in the universal
            // app"): the card itself opens it.
            if card.canMarkWatched {
                WatchedButton(card: card) {
                    Task { await markWatched(!card.isWatched, card.item) }
                }
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }
}

extension ExpandedCardView {
    struct Metrics {
        static let padding: CGFloat = 14
        static let detailSpacing: CGFloat = 6
        static let actionSpacing: CGFloat = 8
        static let actionsTopPadding: CGFloat = 4
        /// Where the scrim starts darkening, down the art, and how dark it is at the bottom: darker than
        /// a poster's, for the details and actions over it.
        static let scrimStart: CGFloat = 0.3
        static let scrimOpacity = 0.85
        static let secondaryOpacity = 0.75
        static let titleShadowOpacity = 0.5
        static let titleShadowRadius: CGFloat = 6
        static let spoilerBlur: CGFloat = 30
        static let previewOverviewLines = 2
    }
}
