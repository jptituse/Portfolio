import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A poster widened in place under the pointer (`CardExpansionViewModel`), or as the preview of its
/// context menu: its landscape art, where its trailer plays, and over the art's bottom, on a scrim, its
/// logo or title, a short line of details and its actions: Play or Resume, its page and Mark as Watched,
/// or for a title beyond the server, Request and its page. All of it is inside the art, with nothing
/// under it (the owner's ask: hover "should not have the bottom additional footer but include that
/// content inside of the expanded poster"). As a context menu's preview, whose menu has the actions, it
/// shows the start of the overview in their place. While its trailer plays, a button at its top trailing
/// corner mutes and unmutes it (the owner's ask), which is Settings' Mute Previews, so trailers that play
/// next follow it too (mine).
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

    @Environment(\.openPage) private var openPage
    @Environment(\.playItem) private var playItem
    @Environment(\.markWatched) private var markWatched
    @Environment(\.requestsServerName) private var serverName
    @Environment(\.hidesSpoilers) private var hidesSpoilers
    @Environment(\.cardExpansion) private var expansion
    @Environment(\.makeRequest) private var makeRequest
    /// Request from the card, while there's anything to show of it.
    @State private var requesting: CardRequestViewModel?

    var body: some View {
        if showsActions {
            content
                .contextMenu { MediaCardMenu(card: card, request: startRequest) }
        } else {
            content
        }
    }

    private var content: some View {
        ZStack(alignment: .bottomLeading) {
            Button {
                openPage(card)
            } label: {
                art
            }
            .buttonStyle(.plain)
            details
                .opacity(isGrown ? 1 : 0)
        }
        .overlay(alignment: .topTrailing) {
            if showsActions {
                TrailerMuteButton(card: card, isShown: isGrown)
                    .padding(Metrics.padding)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
        .clipShape(.rect(cornerRadius: PosterView.Metrics.cornerRadius, style: .continuous))
    }

    // MARK: Art

    private var art: some View {
        ZStack(alignment: .bottomLeading) {
            image(isWide ? card.landscapeArtworkURL : card.posterArtworkURL)
            if !isWide {
                image(card.landscapeArtworkURL, priority: .high)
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.posterLabel)
        .accessibilityAddTraits(.isButton)
    }

    private func image(_ url: URL?, priority: ImagePriority = .normal) -> some View {
        RemoteImageView(url: url, priority: priority) { image in
            image
                .resizable()
                .scaledToFill()
                .blur(radius: card.isSpoiler(hidingSpoilers: hidesSpoilers) ? Metrics.spoilerBlur : 0, opaque: true)
        } placeholder: {
            ImagePlaceholderView()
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
    /// of its overview. Only the actions take clicks, so the rest opens the page as the art does.
    private var details: some View {
        VStack(alignment: .leading, spacing: Metrics.detailSpacing) {
            title
                .allowsHitTesting(false)
            Text(card.expandedDetails)
                .font(.app(.caption))
                .foregroundStyle(.white.opacity(Metrics.secondaryOpacity))
                .lineLimit(1)
                .allowsHitTesting(false)
            if showsActions {
                actions
                    .padding(.top, Metrics.actionsTopPadding)
            } else if let overview = card.detailInfo.overview(hidingSpoilers: hidesSpoilers) {
                Text(overview)
                    .font(.app(.caption))
                    .foregroundStyle(.white)
                    .lineLimit(Metrics.previewOverviewLines)
                    .allowsHitTesting(false)
            }
        }
        .padding(Metrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Light over the art, whatever the page's appearance.
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: Metrics.actionSpacing) {
            if card.isRequestable {
                requestButton
            } else {
                Button {
                    // The player comes up over it: it goes at once rather than stay expanded underneath.
                    expansion?.collapseAtOnce()
                    playItem(card.item, from: card.playStart)
                } label: {
                    Label(card.playLabel, systemImage: "play.fill")
                }
                .buttonStyle(.glassProminent)
            }
            iconButton(card.pageActionTitle, systemImage: "info.circle") { openPage(card) }
            if card.canMarkWatched {
                WatchedButton(card: card) {
                    Task { await markWatched(!card.isWatched, card.item) }
                }
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }

    /// Request, which opens its choices from it (#100), as the poster's plus does.
    private var requestButton: some View {
        let actions = card.requestActions(serverName: serverName)
        let isAsking = requesting?.isAsking == true
        return Button(action: startRequest) {
            Label {
                Text(isAsking ? String(localized: "Requesting…") : actions.title)
            } icon: {
                if isAsking {
                    ProgressView()
                        .controlSize(.small)
                } else if let indicator = actions.indicator {
                    MediaRequestIndicatorView(indicator)
                } else {
                    Image(systemName: actions.symbol)
                }
            }
        }
        .buttonStyle(.glassProminent)
        .disabled(!actions.isEnabled || isAsking)
        .cardRequest(requesting)
        // The card stays while its choices are open, as the pointer moves into them.
        .onChange(of: requesting?.isActive ?? false) { _, isActive in
            expansion?.isPaused = isActive
            if !isActive { requesting = nil }
        }
        .onDisappear {
            if requesting != nil { expansion?.isPaused = false }
        }
    }

    /// Opens Request's choices from the card.
    private func startRequest() {
        let request = requesting ?? CardRequestViewModel(card: card)
        requesting = request
        request.start { makeRequest($0) }
        if !request.isActive { requesting = nil }
    }

    private func iconButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .help(title)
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
