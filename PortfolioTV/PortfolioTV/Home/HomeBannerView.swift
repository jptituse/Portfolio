import PortfolioShared
import PortfolioSharedUI
import PortfolioSharedPlaybackEngine
import SwiftUI

/// Home's banner, filling the screen: the item's backdrop, its details (logo or title, metadata and
/// overview), Play, Info and next buttons, and the system's page indicator. It goes through the newest
/// items, sliding each in over the last (`HomeBannerViewModel`); Left and Right move between them.
/// Continue Watching overlaps its bottom, so its text sits above that. As Home scrolls down from it, its
/// artwork moves up faster than the page (`Parallax`), over the backdrop behind Home, until it ends above
/// the first row's title, and the page indicator moves up with it, staying clear of its end; its details
/// go up until only their last lines are left at the screen's top, and its buttons fade out of the way.
/// Info makes the banner the item's full-screen detail view (`showsDetails`), moving the details and
/// buttons to where a full-screen card has them: its Play and Info are the card's own, and the rest of
/// the actions come in in place of ›.
struct HomeBannerView: View {
    let viewModel: HomeBannerViewModel
    /// The screen's size, which the banner fills.
    let size: CGSize
    /// The screen's safe area, which the text keeps within.
    let safeArea: EdgeInsets
    /// Where the first row's title goes, from the screen's top, as focus comes down into it
    /// (`Metrics.firstRowTop(onScreenOfHeight:isRanked:)`): the artwork moves up out of its way by then.
    let firstRowTop: CGFloat
    var focus: FocusState<HomeFocus?>.Binding
    /// Plays an item, from the beginning or resuming.
    let onPlay: (MediaItem, PlaybackStart) -> Void
    let onInfo: () -> Void
    let onNext: () -> Void

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ZStack(alignment: .topLeading) {
                ForEach(viewModel.layers) { item in
                    ZStack {
                        backdrop(of: item)
                        scrim
                            .opacity(viewModel.showsLabels && !viewModel.showsDetails ? 1 : 0)
                    }
                    // The incoming banner's edge sweeps in from the right (or the left, going back),
                    // uncovering its artwork where it is; the one showing stays whole underneath. Its
                    // bottom is a clear edge, never faded into what's below (the owner's call).
                    .mask(alignment: viewModel.incomingComesFromLeading ? .leading : .trailing) {
                        Rectangle()
                            .frame(width: viewModel.isIncoming(item) && !viewModel.incomingHasSlidIn ? 0 : size.width)
                    }
                }
            }
            // As Home scrolls down from the banner, its artwork moves up faster than the page, until it
            // ends above the first row's title. Only the artwork, the details, the buttons and the page
            // indicator read where the page is, on each frame as it moves, without building anything again.
            .visualEffect { [parallax = parallax] content, proxy in
                content.offset(y: -parallax.offset(forScroll: Self.scroll(of: proxy)))
            }

            // A full-screen card's, while it's the detail view.
            MediaCardView.detailsScrim
                .opacity(viewModel.showsDetails ? 1 : 0)

            if let item = viewModel.current {
                labels(for: item)
                    .padding(.leading, viewModel.showsDetails ? MediaCardView.Metrics.fullScreenDetailsLeadingPadding : safeArea.leading)
                    // A strip as wide as the screen and entirely above the first row, which overlaps
                    // the banner's bottom: Up from anywhere along that row finds it, and lands on the
                    // button focus was on last.
                    .frame(width: size.width, alignment: .leading)
                    .focusSection()
                    .defaultFocus(focus, viewModel.lastButton, priority: .userInitiated)
                    .padding(.bottom, viewModel.showsDetails ? MediaCardView.Metrics.detailsBottomMargin : Metrics.buttonsBottomInset)
            }

            PageIndicatorView(
                count: viewModel.items.count,
                current: viewModel.index,
                isCountingDown: viewModel.isCountingDown,
                countdown: viewModel.countdown,
                interval: viewModel.interval
            )
                .fixedSize()
                .frame(maxWidth: .infinity)
                .padding(.bottom, Metrics.indicatorBottomInset)
                // It moves up with the artwork as Home scrolls, in step with it, enough to stay
                // `indicatorClearance` above its edge rather than end up on the backdrop below.
                .visualEffect { [parallax = parallax, gap = Metrics.indicatorBottomInset, clearance = Metrics.indicatorClearance] content, proxy in
                    content.offset(y: -parallax.offset(forScroll: Self.scroll(of: proxy), keepingAbove: gap, by: clearance))
                }
                .opacity(viewModel.showsDetails ? 0 : 1)
                .accessibilityElement()
                .accessibilityLabel("\(viewModel.index + 1) of \(viewModel.items.count)")
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        // Moves with the page, so a view's place in it changes only as the banner lays it out.
        .coordinateSpace(.named(Self.coordinateSpace))
    }

    /// The banner's own coordinate space, which moves with the page.
    nonisolated static let coordinateSpace = "HomeBanner"

    /// How far Home has scrolled down from the banner, read by a view in it as it's drawn: how far the
    /// banner has gone up the screen, from where the view is in the banner and on the screen. It isn't
    /// thrown by the view's own moves, such as the details going where a full-screen card has them.
    nonisolated static func scroll(of proxy: GeometryProxy) -> CGFloat {
        proxy.frame(in: .named(coordinateSpace)).minY - proxy.frame(in: .global).minY
    }

    private func backdrop(of item: MediaItem) -> some View {
        let card = viewModel.card(for: item)
        return RemoteImageView(url: card.landscapeArtworkURL, priority: .high) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            ImagePlaceholderView()
        }
        .frame(width: size.width, height: size.height)
        // Its trailer, over the artwork once it plays, moving with it.
        .overlay {
            if item.id == viewModel.current?.id, let trailer = card.trailerSurface {
                trailer
                    .opacity(card.showsTrailer ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        // And its subtitles, at the top, as over a full-screen card.
        .overlay {
            if item.id == viewModel.current?.id, let subtitles = card.trailerSubtitles {
                subtitles
                    .environment(\.subtitlesPlacement, MediaCardView.Metrics.fullScreenTrailerSubtitles)
                    .opacity(card.showsTrailer ? 1 : 0)
            }
        }
        .clipped()
    }

    /// Where Left or Right from the buttons lands while there's a banner that way. It doesn't fade with
    /// the buttons, since focus can't move to, or stay on, what's faded out entirely, and for the same
    /// reason it isn't clear, only too faint to see.
    private func edgeCatcher(_ edge: HomeFocus, isActive: Bool) -> some View {
        Color.black.opacity(Metrics.focusableOpacity)
            .frame(width: Metrics.catcherWidth, height: Metrics.catcherHeight)
            // It stays focusable while it holds focus, even once there's nowhere left to go that way,
            // until it lets focus go: focus asked to move off it otherwise stays put.
            .focusable((isActive || focus.wrappedValue == edge) && viewModel.catchesEdges)
            .focusEffectDisabled()
            .focused(focus, equals: edge)
            .accessibilityHidden(true)
    }

    private var parallax: Parallax {
        Self.parallax(onScreenOfHeight: size.height, firstRowTop: firstRowTop)
    }

    /// How far the artwork moves up beyond the page as Home scrolls down from the banner, on a screen
    /// `height` tall: by the time focus is in the first row, its end is `artworkClearance` above the
    /// row's title, which overlaps the banner by `rowOverlap` less the browsing view's row spacing, and
    /// Home has scrolled the title up to `firstRowTop`, by default a row of posters'.
    static func parallax(onScreenOfHeight height: CGFloat, firstRowTop: CGFloat? = nil) -> Parallax {
        let titleOverlap = Metrics.rowOverlap - MediaBrowsingView<EmptyView>.Metrics.rowSpacing
        return Parallax(
            travel: titleOverlap + Metrics.artworkClearance,
            distance: height - titleOverlap - (firstRowTop ?? Metrics.firstRowTop(onScreenOfHeight: height))
        )
    }

    /// How much further than the page the details go by the time Home has scrolled to the first row:
    /// from where they end at the top, so that only their last `detailsShowing` are left on the screen.
    /// Less than the page, should the page take them further than that by itself.
    private var detailsTravel: CGFloat {
        let detailsEnd = size.height - Metrics.buttonsBottomInset - MediaCardView.Metrics.actionsReservedHeight
        return detailsEnd - parallax.distance - Metrics.detailsShowing
    }

    /// Darkens the corner the text sits in, so it reads over any artwork. It moves with the artwork.
    private var scrim: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(Metrics.scrimOpacity), .clear], startPoint: .leading, endPoint: .center)
            LinearGradient(colors: [.clear, .black.opacity(Metrics.scrimOpacity)], startPoint: .center, endPoint: .bottom)
        }
        .allowsHitTesting(false)
    }

    /// The item's details (its logo or title, metadata and overview) and the buttons, which fade out
    /// while banners move. The details are the very block an item's full-screen card shows, and the
    /// buttons are the card's actions: Info moves them to where the card has them, the › giving way to
    /// the rest of the actions, so the Info focus is on is the very button that moves.
    private func labels(for item: MediaItem) -> some View {
        ZStack(alignment: .bottomLeading) {
            MediaDetailInfoView(card: viewModel.card(for: item))
                .frame(width: MediaDetailInfoView.Metrics.width, alignment: .leading)
                // Each item's are its own: the last one's logo doesn't cross-fade into the next one's
                // as the text comes back.
                .id(item.id)
                .padding(.bottom, MediaCardView.Metrics.actionsReservedHeight)
                // As Home scrolls down from the banner, they go up the screen until only their last
                // `detailsShowing` are left at its top, in step with the artwork.
                .visualEffect { [parallax = parallax, travel = detailsTravel] content, proxy in
                    content.offset(y: -parallax.offset(forScroll: Self.scroll(of: proxy), travelling: travel))
                }
                .opacity(viewModel.showsLabels ? 1 : 0)
            buttons(for: item)
                // And the buttons fade out of the way, and back in as Home scrolls back up, as far as
                // `focusableOpacity`, as they do while banners move: focus coming back up lands on the
                // button it left, which it couldn't on one faded out entirely. (A mask fading them instead
                // looked no different, and would put the glass in a pass of its own.)
                .visualEffect { [parallax = parallax, fadeEnd = Metrics.buttonsFadeEnd, least = Metrics.focusableOpacity] content, proxy in
                    content.opacity(parallax.opacity(forScroll: Self.scroll(of: proxy), fadedBy: fadeEnd, atLeast: least))
                }
        }
    }

    /// Play (or Resume, where the user left off), Info and next, which are the item's full-screen
    /// actions' own Play and Information (`MediaDetailActionsView`), the › in the other actions' place
    /// until the banner is the item's detail view. They, and what catches Left and Right, fade only as
    /// far as `focusableOpacity`, too faint to see: focus can't move to, or stay on, something faded out
    /// entirely, and it stays on the button it's on.
    private func buttons(for item: MediaItem) -> some View {
        let opacity: Double = viewModel.showsLabels ? 1 : Metrics.focusableOpacity
        return HStack(spacing: Metrics.buttonSpacing) {
            // Left and Right from the buttons move between banners; Left from the first brings in the
            // sidebar, and Right from the last goes round to the first. Handling the move doesn't stop
            // tvOS moving focus into the sidebar, so while there's a banner either way, something
            // focusable waits on that side to catch the move instead, right beside the buttons.
            edgeCatcher(.bannerLeftEdge, isActive: viewModel.hasPrevious)
                .disabled(!viewModel.buttonsTakeFocus)
            // The banner's item's details are asked for as it shows, so they're in by the time Info opens.
            MediaDetailActionsView(
                card: viewModel.card(for: item),
                focus: focus,
                focusValue: .bannerPlay,
                isActive: viewModel.detailsAreAway,
                onPlay: { onPlay(item, $0) },
                preparesDetails: true,
                // Once the details are there and still: the page built as they ended held up the move.
                buildsPage: viewModel.showsDetails && !viewModel.detailsAreMoving,
                banner: .init(
                    showsActions: viewModel.showsDetails,
                    spacing: Metrics.buttonSpacing,
                    opacity: opacity,
                    informationFocus: .bannerInfo,
                    onInfo: infoAction
                )
            ) {
                HStack(spacing: Metrics.buttonSpacing) {
                    Button(action: onNext) {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!viewModel.hasNext)
                    .focused(focus, equals: .bannerNext)
                    .accessibilityLabel("Next")
                    .accessibilityIdentifier("home.banner.next")
                    .opacity(viewModel.showsDetails ? Metrics.focusableOpacity : opacity)
                    edgeCatcher(.bannerRightEdge, isActive: viewModel.hasNext)
                }
                .disabled(!viewModel.buttonsTakeFocus)
                .accessibilityHidden(viewModel.showsDetails)
            }
        }
        // The left catcher sits in the margin, so Play lines up with the details above it.
        .padding(.leading, -(Metrics.catcherWidth + Metrics.buttonSpacing))
    }

    /// What Info does: makes the banner its item's detail view, and nothing while it's on its way. Nil
    /// once it's there, so Information opens the item's page, as a full-screen card's does.
    private var infoAction: (() -> Void)? {
        guard viewModel.showsDetails else { return onInfo }
        return viewModel.detailsAreMoving ? {} : nil
    }
}

extension HomeBannerView {
    /// How far the banner's artwork moves up beyond the page as Home scrolls down from the banner: none
    /// at the top, then easing in and out, so it starts and ends moving with the page, until it has moved
    /// `travel` further by the time the page has scrolled `distance`, and no further after.
    nonisolated struct Parallax: Equatable, Sendable {
        /// How much further than the page the artwork moves, in all.
        let travel: CGFloat
        /// How far the page scrolls while it does.
        let distance: CGFloat

        /// How much further than the page the artwork has moved once the page has scrolled `scroll` down
        /// from the top.
        func offset(forScroll scroll: CGFloat) -> CGFloat {
            travel * eased(progress(forScroll: scroll))
        }

        /// How much further than the page something else has moved once the page has scrolled `scroll`,
        /// in step with the artwork, the same share of its way, when it moves `otherTravel` further in
        /// all (less, for a negative one).
        func offset(forScroll scroll: CGFloat, travelling otherTravel: CGFloat) -> CGFloat {
            otherTravel * eased(progress(forScroll: scroll))
        }

        /// How much further than the page something `gap` above the artwork's bottom at the top has
        /// moved, once the page has scrolled `scroll`, to stay at least `clearance` above it, in step
        /// with the artwork. Nothing for something far enough above it already.
        func offset(forScroll scroll: CGFloat, keepingAbove gap: CGFloat, by clearance: CGFloat) -> CGFloat {
            offset(forScroll: scroll, travelling: max(0, travel - (gap - clearance)))
        }

        /// How much of something that fades out as the page scrolls shows once it has scrolled `scroll`:
        /// all of it at the top, then less, evenly, until the page has gone `fraction` of `distance`, and
        /// never less than `minimum`.
        func opacity(forScroll scroll: CGFloat, fadedBy fraction: CGFloat, atLeast minimum: Double) -> Double {
            guard fraction > 0 else { return minimum }
            return max(minimum, 1 - Double(progress(forScroll: scroll) / fraction))
        }

        /// How far through `distance` the page has scrolled, from 0 to 1.
        private func progress(forScroll scroll: CGFloat) -> CGFloat {
            guard distance > 0 else { return 0 }
            return min(1, max(0, scroll / distance))
        }

        /// Easing in and out, so what moves starts and ends at the page's pace.
        private func eased(_ progress: CGFloat) -> CGFloat {
            progress * progress * (3 - 2 * progress)
        }
    }

    struct Metrics {
        /// How far the first row overlaps the banner's bottom: the browsing view's row spacing (56) is
        /// added below this, so the row's title sits 204 points above the screen's bottom.
        static let rowOverlap: CGFloat = 260
        /// Room between the artwork's end and the first row's title once Home has scrolled to the row
        /// (the owner's call: 16 crowded Continue Watching).
        static let artworkClearance: CGFloat = 40
        /// Where the first row's title goes as focus comes down into it from the banner, from the
        /// screen's top: a quarter of the way down (the owner's call; a third was too low), 606 points up
        /// at 1080p, where tvOS's own focus scroll took it only 311, leaving it two thirds of the way down.
        /// A ranking's row (today's Top 10s), whose posters are twice as tall, a sixth of the way down
        /// (mine): at a quarter they'd run past the screen's bottom, and at a sixth, at 1080p, they end
        /// about 10 points above the safe area's bottom, and the focused one lifts a little past it.
        static func firstRowTop(onScreenOfHeight height: CGFloat, isRanked: Bool = false) -> CGFloat {
            isRanked ? height / 6 : height / 4
        }
        /// How much of the details is left at the screen's top once Home has scrolled to the first row:
        /// their last two and a half lines, the year and length, the overview's last line and half the
        /// one above it, with the room between them (the owner's call).
        static let detailsShowing: CGFloat = 98
        /// How far through its scroll to the first row Home has gone by the time the buttons have faded
        /// out of the way.
        static let buttonsFadeEnd: CGFloat = 0.5
        /// The page indicator's distance from the screen's bottom: just above the first row's title.
        static let indicatorBottomInset: CGFloat = 218
        /// The least room between the page indicator and the artwork's end as both move up.
        static let indicatorClearance: CGFloat = 32
        /// The buttons' distance from the screen's bottom: clear of the page indicator. The details sit
        /// `actionsReservedHeight` above them, as on the full-screen card.
        static let buttonsBottomInset: CGFloat = indicatorBottomInset + 70
        static let buttonSpacing: CGFloat = 24
        static let scrimOpacity = 0.75
        static let catcherWidth: CGFloat = 2
        static let catcherHeight: CGFloat = 60
        /// The least a view can be seen and still take or keep focus: too faint to see.
        static let focusableOpacity = 0.02
    }
}
