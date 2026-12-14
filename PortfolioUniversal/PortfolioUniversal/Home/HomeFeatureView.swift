import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// The item featured at Home's top (#99), what was added last or the first of the collection or
/// playlist chosen: its landscape art, where its trailer plays, with its logo or title, a line of
/// details, its overview, and Play or Resume and Info. In place of the TV's banner, which goes through
/// its items, it stays on the first, and the rest follow as a shelf (the owner's call: "no carousels").
///
/// It spans Home from edge to edge and reaches under the toolbar, under the safe area at its trailing
/// side, as beside an iPhone's controls on its side (the owner's ask: the system's extension there
/// "glitches a little bit" as the art changes size with the sidebar opening or closing), and under the
/// sidebar (`backgroundExtensionEffect`), as tall as its art at Home's width, but at least 65% as tall as Home,
/// and never so tall that the next row doesn't peek in under it (the owner's ask); its art fills
/// whatever that leaves, cropped about its middle. Its details sit over the art's bottom, light over a
/// scrim, leaving out the overview where they wouldn't fit. As Home scrolls, its art and trailer stay in
/// place while its details and the rows slide up over them (`staysInPlaceWhileScrolling()`, the owner's
/// ask), the rows over the art blurred (`frostedOverPageArt(fadeLength:)`). Its trailer plays
/// `trailerDelay` after it shows, while `playsTrailer`, as the TV's banner's does, and stops once the
/// rows have covered half of it (the owner's ask: "stop the video once it gets occluded by the scroll";
/// half, mine) or it doesn't. While it plays, a button beside the actions mutes it (`TrailerMuteButton`).
struct HomeFeatureView: View {
    let card: MediaCardViewModel
    /// Home's size: how wide it is, and how tall from the window's top, under the toolbar, to the bottom
    /// of what shows of it, above a tab bar.
    let viewSize: CGSize
    /// How much of its top the toolbar covers, which its details stay below.
    let topInset: CGFloat
    /// How far the safe area reaches in at its trailing side, which its art reaches under.
    var trailingInset: CGFloat = 0
    /// Whether its trailer may play: Home showing, uncovered, with no card expanded over it.
    let playsTrailer: Bool

    @State private var isOnScreen = false

    @Environment(\.openPage) private var openPage
    @Environment(\.playItem) private var playItem
    @Environment(\.markWatched) private var markWatched
    @Environment(\.trailerPreviews) private var trailers
    @Environment(\.prepareDetails) private var prepareDetails
    @Environment(\.preparePlayback) private var preparePlayback
    @Environment(\.hidesSpoilers) private var hidesSpoilers
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background { artwork }
            .pageArtHeight(height)
            .overlay { openButton }
            .overlay(alignment: .bottomLeading) { detailsArea }
            .overlay(alignment: .bottomTrailing) {
                // On a wide window, at the details' end of the screen, level with their actions; on a
                // narrow one, at the end of the actions' own row.
                if isWide {
                    TrailerMuteButton(card: card)
                        .controlSize(.actions)
                        .padding(.horizontal, ShelfView.Metrics.margin)
                        .padding(.vertical, Metrics.padding)
                }
            }
            // Light over the art, whatever Home's appearance.
            .environment(\.colorScheme, .dark)
            .onScrollVisibilityChange(threshold: Metrics.visibleShare) { isOnScreen = $0 }
            .onChange(of: playsTrailer && isOnScreen, initial: true) { _, plays in
                if plays {
                    trailers?.play(in: card, after: Metrics.trailerDelay)
                } else {
                    trailers?.stop(in: card)
                }
            }
            .onChange(of: viewSize, initial: true) { sizeArtwork() }
            .onAppear {
                card.isWarm = true
                prepareDetails(card)
                preparePlayback(card.item)
            }
            .onDisappear {
                trailers?.stop(in: card)
                card.isWarm = false
            }
    }

    private var height: CGFloat {
        Metrics.height(forWidth: viewSize.width, viewHeight: viewSize.height)
    }

    private var isWide: Bool {
        viewSize.width >= Metrics.wideLayoutWidth
    }

    // MARK: Art

    /// The landscape art filling it, cropped about its middle, with the trailer's picture over it once
    /// it plays, and the scrim its details are read over.
    private var artwork: some View {
        ZStack {
            RemoteImageView(url: card.landscapeArtworkURL, priority: .high) { image in
                image
                    .resizable()
                    .scaledToFill()
                    .blur(radius: card.isSpoiler(hidingSpoilers: hidesSpoilers) ? Metrics.spoilerBlur : 0, opaque: true)
            } placeholder: {
                ImagePlaceholderView()
            }
            if let trailer = card.trailerSurface {
                trailer
                    .opacity(card.showsTrailer ? 1 : 0)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .overlay { scrim }
        // The art itself under the safe area at the trailing side, which no sidebar is ever at, and the
        // system's extension of it at the leading side, under the sidebar.
        .ignoresSafeArea(.container, edges: .trailing)
        .backgroundExtensionEffect()
        .staysInPlaceWhileScrolling()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Darker toward the bottom, and on a wide window the leading side, where the details are.
    private var scrim: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: .clear, location: Metrics.scrimStart),
                .init(color: .black.opacity(Metrics.scrimOpacity), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            if isWide {
                LinearGradient(colors: [.black.opacity(Metrics.leadingScrimOpacity), .clear], startPoint: .leading, endPoint: .center)
            }
        }
        .allowsHitTesting(false)
    }

    /// The art opens the item's page.
    private var openButton: some View {
        Button {
            openPage(card)
        } label: {
            Color.clear
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(card.posterLabel)
    }

    // MARK: Details

    /// The details at its bottom, below the toolbar, without the overview where it wouldn't fit.
    private var detailsArea: some View {
        ViewThatFits(in: .vertical) {
            details(showsOverview: true)
            details(showsOverview: false)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: isWide ? Metrics.detailsWidth : .infinity, alignment: .leading)
        // Lined up with the rows' titles below.
        .padding(.horizontal, ShelfView.Metrics.margin)
        .padding(.vertical, isWide ? Metrics.padding : Metrics.compactPadding)
        .padding(.top, topInset)
    }

    private func details(showsOverview: Bool) -> some View {
        VStack(alignment: .leading, spacing: Metrics.detailSpacing) {
            title
            Text(card.expandedDetails)
                .font(.app(.subheadline))
                .foregroundStyle(.white.opacity(Metrics.secondaryOpacity))
            if showsOverview, let overview = card.detailInfo.overview(hidingSpoilers: hidesSpoilers) {
                Text(overview)
                    .font(.app(.callout))
                    .lineLimit(Metrics.overviewLines)
            }
            actions
                .padding(.top, Metrics.actionsTopPadding)
        }
    }

    @ViewBuilder private var title: some View {
        let width = logoWidth
        Group {
            if let logoURL = card.detailInfo.logoURL {
                RemoteImageView(url: logoURL, alignment: .bottomLeading, priority: .high) { image in
                    image
                        .resizable()
                        .scaledToFit()
                } placeholder: {
                    Color.clear
                }
                .frame(maxWidth: width, maxHeight: width * Metrics.logoHeightShare, alignment: .bottomLeading)
                .accessibilityLabel(card.detailInfo.title)
            } else {
                Text(card.detailInfo.title)
                    .font(.app(isWide ? .largeTitle : .title2))
                    .bold()
                    .lineLimit(2)
            }
        }
        .shadow(color: .black.opacity(Metrics.shadowOpacity), radius: Metrics.shadowRadius)
        .accessibilityAddTraits(.isHeader)
    }

    private var actions: some View {
        HStack(spacing: Metrics.actionSpacing) {
            if card.canPlay {
                Button {
                    playItem(card.item, from: card.playStart)
                } label: {
                    Label(playTitle, systemImage: "play.fill")
                }
                .buttonStyle(.glassProminent)
                // What's left to watch is cut short last.
                .layoutPriority(1)
            }
            Button {
                openPage(card)
            } label: {
                Label("Info", systemImage: "info.circle")
            }
            .buttonStyle(.glass)
            if card.canMarkWatched {
                WatchedButton(card: card) {
                    Task { await markWatched(!card.isWatched, card.item) }
                }
            }
            if !isWide {
                Spacer(minLength: 0)
                TrailerMuteButton(card: card)
            }
        }
        .controlSize(.actions)
        .lineLimit(1)
    }

    /// Play, or where the user left off, Resume and how much is left.
    private var playTitle: String {
        guard card.canResume, let timeLeft = card.timeLeftLabel else { return card.playLabel }
        return "\(card.playLabel) · \(timeLeft)"
    }

    /// The most its logo takes up across.
    private var logoWidth: CGFloat {
        isWide ? Metrics.logoWidth : viewSize.width * Metrics.compactLogoShare
    }

    /// Asks for the landscape art at the smallest 16:9 size that covers it, its width rounded up to a
    /// step, so resizing a window doesn't fetch it again at every size, and the logo at the most it
    /// takes up.
    private func sizeArtwork() {
        guard viewSize.width > 0 else { return }
        let step = Metrics.artworkWidthStep
        let coverWidth = max(viewSize.width + trailingInset, height * Metrics.artAspectRatio)
        let artWidth = (coverWidth / step).rounded(.up) * step * displayScale
        card.landscapeArtworkSize = CGSize(width: artWidth, height: artWidth / Metrics.artAspectRatio)
        let logoWidth = logoWidth * displayScale
        card.logoArtworkSize = CGSize(width: logoWidth, height: logoWidth * Metrics.logoHeightShare)
    }
}

extension HomeFeatureView {
    struct Metrics {
        /// From how wide Home is the details are laid out for a wide window, over the art's leading side.
        /// Mine.
        static let wideLayoutWidth: CGFloat = 640
        static let artAspectRatio: CGFloat = 16 / 9
        /// Its details' room above and below.
        static let padding: CGFloat = 36
        static let compactPadding: CGFloat = 20
        static let detailSpacing: CGFloat = 8
        static let actionSpacing: CGFloat = 12
        static let actionsTopPadding: CGFloat = 6
        /// How wide its details get over the art.
        static let detailsWidth: CGFloat = 520
        static let logoWidth: CGFloat = 360
        static let compactLogoShare: CGFloat = 0.55
        static let logoHeightShare: CGFloat = 0.4
        static let overviewLines = 3
        /// Where the scrim starts darkening, down its height, and how dark it is at the bottom.
        static let scrimStart: CGFloat = 0.35
        static let scrimOpacity = 0.85
        static let leadingScrimOpacity = 0.5
        static let secondaryOpacity = 0.75
        static let shadowOpacity = 0.5
        static let shadowRadius: CGFloat = 8
        static let spoilerBlur: CGFloat = 40
        static let artworkWidthStep: CGFloat = 480
        /// How much of it the rows leave uncovered while its trailer plays: its frame scrolls on as the
        /// art stays, so what shows of its frame is what the rows haven't covered.
        static let visibleShare = 0.5
        /// How long after it shows its trailer starts, as the TV's banner's. Mine there.
        static let trailerDelay = Duration.seconds(2)

        /// How tall it is on a view `viewHeight` tall and `width` wide: as tall as its art at that width,
        /// but at least `minimumShare` of the view (the owner's ask), and short enough to leave `peek` for
        /// the next row under it, which wins on a view too short for both.
        static func height(forWidth width: CGFloat, viewHeight: CGFloat) -> CGFloat {
            let natural = width / artAspectRatio
            guard viewHeight > 0 else { return natural }
            return max(min(max(natural, viewHeight * minimumShare), viewHeight - peek), 0)
        }
        /// The least of the view it takes up, the owner's ask (65%, after half).
        static let minimumShare: CGFloat = 0.65
        /// What it leaves of the view for the next row to peek in: its title and the very top of its
        /// cards. Half the 120 it was, the owner's ask.
        static let peek: CGFloat = 60
    }
}
