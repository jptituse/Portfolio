import PortfolioShared
import PortfolioSharedUI
import PortfolioSharedPlaybackEngine
import SwiftUI

/// The item featured at Home's top (#99), what was added last or the first of the collection or
/// playlist chosen: its landscape art, where its trailer plays, with the details and actions an item
/// page's top has (the owner's ask: "the home banner also should have the same description text and
/// controls as the detail page"), its event, logo or title, scores, kind, genres and rating, its overview
/// with More, when it's from, how long it is and its file's format, and Play and the page's round buttons
/// (`DetailActionsView`; tapping or clicking its art opens its page), laid out as the page's top lays them out (`DetailSummaryView`), so they're
/// where the page has them (the owner's ask): over the art's bottom, on a wide window at its leading
/// side, on a narrow one across it. Home goes through the
/// banner's items, one of these for each, side by side a page apart (`HomeBannerView`,
/// `HomeFeatureViewModel`).
///
/// It spans Home from edge to edge and reaches under the toolbar, and its art under the safe areas at its
/// sides, under the sidebar and beside an iPhone's controls on its side, so the art stays where it is as
/// the sidebar opens or closes (the owner's ask: "we should be extending beyond"; the system's extension
/// of it there, `backgroundExtensionEffect`, "glitches a little bit" as the art changes size with the
/// sidebar), as tall as its art cropped to 4:3 at Home's width, but at least 70% as tall as Home,
/// and never so tall that the next row doesn't peek in under it (the owner's asks); its art fills
/// whatever that leaves, cropped about its middle. Its details sit over the art's bottom, light over a
/// scrim, leaving out the overview where they wouldn't fit. As Home scrolls, its art and trailer stay in
/// place while its details and the rows slide up over them (`staysInPlaceWhileScrolling()`, the owner's
/// ask), the rows over the art blurred (`frostedOverPageArt(fadeLength:)`). Its trailer plays
/// `trailerDelay` after it shows, while `playsTrailer`, as the TV's banner's does, and stops once the
/// rows have covered half of it (the owner's ask: "stop the video once it gets occluded by the scroll";
/// half, mine) or it doesn't. While it plays, a button mutes it (`TrailerMuteButton`), where the page's
/// is: at the end of the actions' row on a wide window, above the details' trailing side on a narrow one.
struct HomeFeatureView: View {
    let card: MediaCardViewModel
    /// Home's size: how wide the window is across it, under the safe areas at its sides too, and how tall
    /// from the window's top, under the toolbar, to the bottom of what shows of it, above a tab bar.
    let viewSize: CGSize
    /// How far the safe area reaches in from the window's leading edge at rest, which its art starts that
    /// far before.
    let leadingInset: CGFloat
    /// How tall it is, from the window's top: as tall as an item page's art, or more
    /// (`PageSpace.backdropHeight`).
    let height: CGFloat
    /// How much of its top the toolbar covers, which its details stay below.
    let topInset: CGFloat
    /// Whether its trailer may play: Home showing, uncovered, with no card expanded over it, while it's
    /// the banner's item showing, at rest.
    let playsTrailer: Bool
    /// Whether to leave room under its details for the banner's page indicator, on a narrow window.
    var leavesRoomForPages = false
    /// Whether the banner is on screen, half of it at the least, which its trailer waits for. The banner
    /// tells, not the item: an item dragged halfway out would have said Home's top had gone.
    var isOnScreen = true
    /// Whether its art grows as Home is pulled down past its top: only the banner's item showing. Growing
    /// about its middle, the art widens too, so the next item's, a page to the side, came in over the
    /// edge of the one showing (the owner: "whenever I pull to refresh up the next poster in the hero
    /// banner peaks through and it shouldnt").
    var growsWhenPulledDown = true

    /// How wide its art is, under the safe areas at its sides too, once it's measured.
    @State private var artWidth: CGFloat = 0
    /// Where its details are on the window, which its page's move down from as it comes in over the art.
    @State private var detailsFrame = DetailsFrame()

    /// Where its details are on the window, kept out of what's observed, since it changes on every frame
    /// Home scrolls.
    final class DetailsFrame {
        var rect: CGRect?
    }

    @Environment(\.openPage) private var openPage
    @Environment(\.trailerPreviews) private var trailers
    @Environment(\.prepareDetails) private var prepareDetails
    @Environment(\.preparePlayback) private var preparePlayback
    @Environment(\.hidesSpoilers) private var hidesSpoilers
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(alignment: .leading) { artwork }
            .pageArtHeight(height)
            .overlay { openButton }
            .overlay(alignment: .bottom) { detailsArea }
            // Light over the art, whatever Home's appearance.
            .environment(\.colorScheme, .dark)
            .onChange(of: playsTrailer && isOnScreen, initial: true) { _, plays in
                if plays {
                    trailers?.play(in: card, after: Metrics.trailerDelay)
                } else {
                    trailers?.stop(in: card)
                }
            }
            .onChange(of: CGSize(width: artWidth, height: height), initial: true) { sizeArtwork() }
            .onPageAppear {
                card.isWarm = true
                prepareDetails(card)
                preparePlayback(card.item)
            }
            .onPageDisappear {
                trailers?.stop(in: card)
                card.isWarm = false
            }
    }

    /// Whether its details are laid out over the art's leading side, as wherever the page's are.
    private var isWide: Bool {
        viewSize.width >= PageSpace.Backdrop.compactWidth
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
        .frame(width: viewSize.width)
        .frame(maxHeight: .infinity)
        .clipped()
        .overlay { scrim }
        .overlay {
            if let subtitles = card.trailerSubtitles {
                subtitles
                    .environment(\.subtitlesPlacement, .featureTrailer)
                    .opacity(card.showsTrailer ? 1 : 0)
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { artWidth = $0 }
        // The art itself under the safe areas at its sides, under the sidebar too: as wide as the window,
        // from its leading edge, by the insets Home has at rest. Reaching under them by the safe area
        // (`ignoresSafeArea`), it took the insets where it was drawn, which the banner's paging moves:
        // dragged or moving on, an item's trailing inset fell to nothing, so its art stopped at the
        // safe area there, leaving a black gap before the next item's, and snapped back out once it was
        // at rest (the owner's recording, an iPhone Duo on its side, where the status bar is a safe area
        // at the trailing side).
        .staysInPlaceWhileScrolling(growsWhenPulledDown: growsWhenPulledDown)
        .padding(.leading, -leadingInset)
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
                LeadingScrim(opacity: Metrics.leadingScrimOpacity)
            }
        }
        .allowsHitTesting(false)
    }

    /// The art opens the item's page.
    private var openButton: some View {
        Button {
            openPage(card, detailsFrom: detailsFrame.rect)
        } label: {
            Color.clear
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(card.posterLabel)
    }

    // MARK: Details

    /// The details at its bottom, below the toolbar, as the page's top has them, without the overview
    /// where it wouldn't fit, or in a short window (`showsOverview`). On a narrow window, its mute button
    /// sits above them at their trailing side, where the page's sits above its title.
    private var detailsArea: some View {
        ViewThatFits(in: .vertical) {
            if showsOverview {
                details(showsOverview: true)
            }
            details(showsOverview: false)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [detailsFrame] in detailsFrame.rect = $0 }
        .overlay(alignment: .topTrailing) {
            if !isWide {
                let spacing = Metrics.compactMuteSpacing
                TrailerMuteButton(card: card)
                    .padding(.trailing, DetailSummaryView<DetailActionsView>.Metrics.compactPadding)
                    .alignmentGuide(.top) { $0[.bottom] + spacing }
            }
        }
        .padding(.bottom, bottomPadding)
        .padding(.top, topInset)
        // A show's details wait for its next episode, fading in only by their opacity.
        .animation(Metrics.detailsFadeIn) { $0.opacity(waitsForNextEpisode ? 0 : 1) }
        .allowsHitTesting(!waitsForNextEpisode)
        .accessibilityHidden(waitsForNextEpisode)
    }

    /// Whether its details wait for a show's next episode, which they describe once it's known, rather
    /// than show the show's own overview first and then the episode's (the owner's ask: "it looks like the
    /// flash I was seeing was actually a tv show in the hero banner that changes its description from the
    /// tv show description to the episode description. We should load that before displaying the
    /// description block"). Only while the server is asked: a show without episodes, or whose server
    /// can't say, shows its own.
    private var waitsForNextEpisode: Bool {
        card.isFindingNextEpisode
    }

    /// Whether Home is tall enough for the overview (the owner's ask: "remove the description on the hero
    /// banner when the app is too small (i.e closed iPhone Duo)"). It fits there, but crowds the art.
    private var showsOverview: Bool {
        viewSize.height >= Metrics.overviewMinimumHeight
    }

    /// Room under its details, beyond the page's own on a wide window: on a wide window, for the page
    /// indicator under the actions, and on a narrow one, for the indicator under the overview, else a
    /// little.
    private var bottomPadding: CGFloat {
        if isWide {
            leavesRoomForPages ? Metrics.widePagesBand - DetailSummaryView<DetailActionsView>.Metrics.widePadding : 0
        } else {
            leavesRoomForPages ? Metrics.compactPagesBand : Metrics.compactBottomPadding
        }
    }

    /// An item page's details and actions. The art opens the page.
    private func details(showsOverview: Bool) -> some View {
        DetailSummaryView(card: card, isCompact: !isWide, showsOverview: showsOverview, showsCredits: false) {
            DetailActionsView(card: card, offersSubtitles: false)
        }
    }

    /// Asks for the landscape art at the smallest 16:9 size that covers it, its width rounded up to a
    /// step, and never smaller than it has asked, so resizing a window doesn't fetch it again at every
    /// size, and the logo at the most it ever takes up, whatever the window's size. A new size is a new
    /// image, which cross-fades over the last as it comes, and the last keeps the layout it had: asked at
    /// the logo's size for the window, it showed twice, apart, as the sidebar opened or closed (the owner
    /// saw it on an iPhone on its side).
    private func sizeArtwork() {
        // At the page's logo's size, the same image as its page's. It doesn't depend on the window, so
        // it's asked at once: asked once the art's width was known, a frame or more later, the title
        // showed in its place first, then the logo.
        let logo = DetailTitleView.Metrics.logoSize
        let logoSize = CGSize(width: logo.width * displayScale, height: logo.height * displayScale)
        if card.logoArtworkSize != logoSize {
            card.logoArtworkSize = logoSize
        }
        guard artWidth > 0 else { return }
        let step = Metrics.artworkWidthStep
        let coverWidth = max(artWidth, height * Metrics.artAspectRatio)
        let pixels = (coverWidth / step).rounded(.up) * step * displayScale
        if pixels > card.landscapeArtworkSize?.width ?? 0 {
            card.landscapeArtworkSize = CGSize(width: pixels, height: pixels / Metrics.artAspectRatio)
        }
    }
}

extension HomeFeatureView {
    struct Metrics {
        static let artAspectRatio: CGFloat = 16 / 9
        /// On a narrow window, room under its details, and between them and the mute button above them
        /// (mine).
        static let compactBottomPadding: CGFloat = 20
        /// On a narrow window, room under its details for the banner's page indicator: 56, from 36, the
        /// owner's ask ("They are too close now", of the indicator and the banner's bottom edge; the
        /// amount mine).
        static let compactPagesBand: CGFloat = 56
        /// On a wide window, room under its actions for the banner's page indicator, centered in it: 64,
        /// from the page's 32, the owner's ask ("move the banner buttons further up so that they have more
        /// spacing to the page indicator", where the indicator's dots sat 3 points under the actions, on
        /// an iPad on its side in the simulator; the amount mine), so the dots are as far from the
        /// actions as from the banner's bottom edge. Its details sit that much higher than the item
        /// page's then.
        static let widePagesBand: CGFloat = 64
        static let compactMuteSpacing: CGFloat = 12
        /// How tall Home must be, from the window's top to above the tab bar, for the overview (mine): a
        /// closed iPhone Duo's is about 595 points (its screen is 678 tall) and an iPhone SE's about 618,
        /// while an iPhone 13 mini's, the shortest of the rest in portrait, is about 730.
        static let overviewMinimumHeight: CGFloat = 680
        /// Where the scrim starts darkening, down its height, and how dark it is at the bottom and at the
        /// leading side: as an item page's top has it (`DetailHeaderView.Metrics`), so the art doesn't
        /// change as its page comes in over it, from 0.35 and 0.5.
        static let scrimStart: CGFloat = 0.3
        static let scrimOpacity = 0.85
        static let leadingScrimOpacity = 0.45
        static let spoilerBlur: CGFloat = 40
        static let artworkWidthStep: CGFloat = 480
        /// How much of it the rows leave uncovered while its trailer plays: its frame scrolls on as the
        /// art stays, so what shows of its frame is what the rows haven't covered.
        static let visibleShare = 0.5
        /// How long after it shows its trailer starts, as the TV's banner's. Mine there.
        static let trailerDelay = Duration.seconds(2)
        /// How its details fade in once a show's next episode is known (`waitsForNextEpisode`): as a logo
        /// whose shape has just become known does (`FittedLogoView`), mine.
        static let detailsFadeIn = FittedLogoView.Metrics.fadeIn

        /// How tall it is on a view `viewHeight` tall and `width` wide: as tall as its art cropped to
        /// `tallestAspectRatio` at that width, but at least `minimumShare` of the view (the owner's ask),
        /// and short enough to leave `peek` for the next row under it, which wins on a view too short for
        /// both.
        static func height(forWidth width: CGFloat, viewHeight: CGFloat) -> CGFloat {
            let tallest = width / tallestAspectRatio
            guard viewHeight > 0 else { return tallest }
            return max(min(max(tallest, viewHeight * minimumShare), viewHeight - peek), 0)
        }
        /// The tallest shape its art is cropped to, from its 16:9: 4:3, as a stacked page's art is, so on a
        /// screen on its side it reaches down to leave only the peek (the owner's ask, of an iPhone Duo
        /// open on its side: "The spacing bellow the home banner and the bottom of the screen is still too
        /// much"). At 16:9 there, 951 by 669 points, it left 134 under it, and on an iPad on its side,
        /// shaped alike, 162 (the shape mine).
        static let tallestAspectRatio: CGFloat = 4 / 3
        /// The least of the view it takes up, the owner's ask: 70%, after half, then 65% (the owner: "I
        /// think the hero and backdrop can be bigger in portrait modes so I think we can make them occupy
        /// 70 percent of the view height"). Only a view taller than about 15:14 gets it: on any wider one,
        /// the art at 4:3 is taller.
        static let minimumShare: CGFloat = 0.7
        /// What it leaves of the view for the next row to peek in: its title and the very top of its
        /// cards. Half the 120 it was, the owner's ask, then a quarter less again (the owner's ask: "take
        /// off 1/4 of the minimum space between backdrop/banner bottom and the next section").
        static let peek: CGFloat = 45
    }
}
