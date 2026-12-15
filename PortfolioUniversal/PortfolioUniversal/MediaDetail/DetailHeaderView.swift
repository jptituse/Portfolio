import PortfolioShared
import PortfolioSharedUI
import PortfolioSharedPlaybackEngine
import SwiftUI

/// A page's top, the TV's full-screen card sized for the window, as Apple's TV app lays out a product
/// page: the item's landscape art, its trailer playing over it after a moment, then its details (an
/// event, its logo or title, scores, kind, genres and rating, its overview, when it's from, how long it
/// is and its file's format, Starring and Director) and its actions, laid out by `DetailSummaryView`, as
/// Home's featured item's are, so they're in the same place on both.
///
/// On a wide window the details sit over the art's bottom, light over a scrim, the actions under them and
/// the credits at the trailing side where there's room for them beside the details, the art as tall as most of the window and reaching under the safe areas at
/// its sides, under the sidebar too, so it stays where it is as the sidebar opens or closes (the owner's
/// ask: "we should be extending beyond", rather than the system's extension of it there,
/// `backgroundExtensionEffect`, which held the art to the safe area). On an iPhone, or a window as narrow,
/// the art is as tall as Home's featured item and reaches under the safe areas at its sides too (the owner
/// saw it stop short of an iPhone Duo's controls down its side, closed), and the details sit over its
/// bottom as the featured item's do, in the same order and from the same edge, without the overview where
/// they wouldn't fit, and without Starring and Director, which Cast & Crew lists (the owner's ask, of an
/// iPhone Duo closed: "We should also have the description stack in the backdrop like on the home
/// banner"; they stacked under it, as Apple's TV app has them on an iPhone). Its bottom is a clear edge,
/// never faded into the page.
///
/// What follows the art, `below` it (the page's sections), slides up over the art as the page scrolls,
/// the art and its trailer staying in place (the owner's ask), over a background that blurs the art at its
/// top and fades into the page's (`FrostedPageBackground`). The trailer plays `trailerDelay` after the page
/// shows, and stops once what follows has covered half of the art (the owner's ask: "stop the video once it
/// gets occluded by the scroll"; half, mine), playing again once it's back. While it plays, a button mutes
/// it (`TrailerMuteButton`): at the end of the details' row on a wide window, above the details' trailing
/// side on a narrow one, where the featured item has it.
///
/// Come in over the art it was opened from (`pageArrival`), as from Home's banner, which shows the very
/// art in the very place under the very scrim, its art is there from the first frame, its details move
/// down from where the banner's were to their own place (`ArrivingDetails`, `Metrics.arrivalMove`; the
/// owner's ask: "animate the description block moving down instead of fading the same block in/out"),
/// and all else fades in over it (`Metrics.arrival`), Starring and Director too, which the banner hasn't,
/// so the art stays where it is and the details are never gone. Where the banner's weren't measured, the
/// details fade in with the rest. Back goes back as it came (`pageIsLeaving`): its trailer stops, all but
/// its art fades out (`Metrics.departure`) and its details move back up to where the banner's are
/// (`Metrics.departureMove`), wherever the page had scrolled to.
struct DetailHeaderView<Actions: View, Below: View>: View {
    let card: MediaCardViewModel
    @ViewBuilder let actions: Actions
    /// What follows its top: the page's sections.
    @ViewBuilder let below: Below

    @Environment(\.displayScale) private var displayScale
    @Environment(\.hidesSpoilers) private var hidesSpoilers
    @Environment(\.trailerPreviews) private var trailerPreviews
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.pageSpace) private var pageSpace
    @Environment(\.pageArrival) private var arrival
    @Environment(\.pageIsLeaving) private var isLeaving
    /// Whether all but its art has faded in, come in over the art it was opened from.
    @State private var hasArrived = false
    /// How wide the page is inside the safe area, once it's measured.
    @State private var width: CGFloat?
    /// How wide the window is across the page, under the safe areas at its sides too, such as the
    /// sidebar's, once it's measured.
    @State private var wholeWidth: CGFloat?
    /// How tall its art is, which what follows fades over.
    @State private var artHeight: CGFloat = 0
    /// Whether what follows leaves at least half of the art uncovered.
    @State private var showsArt = false

    var body: some View {
        Group {
            if isCompact {
                compact
            } else {
                wide
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGSize.self) { proxy in
            CGSize(width: proxy.size.width, height: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing)
        } action: { widths in
            width = widths.width
            wholeWidth = widths.height
        }
        .onAppear {
            card.logoArtworkSize = CGSize(width: DetailTitleView.Metrics.logoSize.width * displayScale, height: DetailTitleView.Metrics.logoSize.height * displayScale)
            if arrival != nil, !hasArrived {
                withAnimation(Metrics.arrival) { hasArrived = true }
            }
        }
        .onChange(of: showsArt) { _, showsArt in
            if showsArt {
                trailerPreviews?.play(in: card, after: Metrics.trailerDelay)
            } else {
                trailerPreviews?.stop(in: card)
            }
        }
        .onPageDisappear { trailerPreviews?.stop(in: card) }
        .onChange(of: isLeaving) { _, isLeaving in
            guard isLeaving, arrival != nil else { return }
            trailerPreviews?.stop(in: card)
            withAnimation(Metrics.departure) { hasArrived = false }
        }
    }

    /// Follows how tall the part of the page the art fills is, and how much of it shows: it scrolls on
    /// as the art stays, so what shows of it is what's left uncovered.
    private func tracksArt(_ view: some View) -> some View {
        view
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { artHeight = $0 }
            .pageArtHeight(artHeight)
            .onScrollVisibilityChange(threshold: Metrics.trailerVisibleShare) { showsArt = $0 }
    }

    /// What follows the art, over its blurred background, which starts `inset` below its top.
    private func followingArt(_ view: some View, inset: CGFloat = 0) -> some View {
        view
            .frame(maxWidth: .infinity, alignment: .leading)
            .frostedOverPageArt(fadeLength: artHeight, inset: inset)
            .opacity(arrivalOpacity)
    }

    /// All but its art, come in over the art it was opened from: nothing until it fades in.
    private var arrivalOpacity: Double {
        arrival != nil && !hasArrived ? 0 : 1
    }

    /// Its details, which move to their place from where the details over the art were rather than
    /// fading in, where that's known.
    private func arriving(_ details: some View) -> some View {
        let origin = arrival?.detailsFrame
        return details
            .modifier(ArrivingDetails(origin: origin, animation: Metrics.arrivalMove, departure: Metrics.departureMove, isLeaving: isLeaving))
            .opacity(origin == nil ? arrivalOpacity : 1)
    }

    /// Starring and Director, which fade in with the rest as the details move.
    private var creditsOpacity: Double {
        arrival?.detailsFrame == nil ? 1 : arrivalOpacity
    }

    /// Whether it stacks, as on an iPhone: by the window's width across the page once it's known, safe
    /// areas and all, else by the size class. By the page's own width, an iPhone Duo on its side stacked
    /// it as the sidebar opened, its art no wider than what the sidebar left (the owner saw it shrink).
    private var isCompact: Bool {
        wholeWidth.map { $0 < Metrics.compactWidth } ?? (horizontalSizeClass == .compact)
    }

    private var info: MediaDetailInfoViewModel { card.detailInfo }

    /// An episode's own page is titled by the episode, under its show, as on the TV.
    private var titlesEpisode: Bool { card.item.kind == .episode }

    // MARK: Wide

    /// The art behind it all, at least as tall as most of the window, and taller if the details need it,
    /// then what follows.
    private var wide: some View {
        VStack(spacing: 0) {
            tracksArt(wideTop)
            followingArt(below.padding(.top, Metrics.belowSpacing))
        }
    }

    /// Whether Starring and Director fit beside the details with the details at their full width. Where
    /// they don't, as on an iPad held upright, they're left out, Cast & Crew below listing them, rather
    /// than squeezing the details and their actions (the owner's ask).
    private var showsCreditsBeside: Bool {
        guard let width else { return false }
        return width - 2 * Summary.Metrics.widePadding >= Summary.Metrics.detailsWidth + Summary.Metrics.creditsSpacing + Summary.Metrics.creditsWidth
    }

    /// Its details and actions, laid out as Home's featured item's are.
    private typealias Summary = DetailSummaryView<Actions>

    private var wideTop: some View {
        ZStack(alignment: .bottom) {
            wideArtSpace
            arriving(
                Summary(card: card, isCompact: false, titlesEpisode: titlesEpisode, showsCredits: showsCreditsBeside, creditsOpacity: creditsOpacity) {
                    actions
                }
            )
            .padding(.top, Metrics.topRoom)
        }
        .background {
            artwork
                .overlay { scrim }
                .ignoresSafeArea(.container, edges: .horizontal)
                .staysInPlaceWhileScrolling(growsWhenPulledDown: true)
                .allowsHitTesting(false)
        }
        // Light over the art, whatever the page's appearance.
        .environment(\.colorScheme, .dark)
    }

    /// The art's room: as tall as Home's featured item, or most of the page's height if that's taller
    /// (`PageSpace.backdropHeight`), held through a bar coming and going as the sidebar opens or closes on
    /// an iPhone Duo; else most of the scroll view's height.
    @ViewBuilder private var wideArtSpace: some View {
        if let pageSpace {
            Color.clear
                .frame(height: pageSpace.backdropHeight)
        } else {
            Color.clear
                .containerRelativeFrame(.vertical) { length, _ in max(Metrics.minimumWideHeight, length * Metrics.wideHeightShare) }
        }
    }

    /// Darker toward the bottom and the leading side, where the details are.
    private var scrim: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: .clear, location: Metrics.scrimStart),
                .init(color: .black.opacity(Metrics.scrimOpacity), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            LeadingScrim(opacity: Metrics.leadingScrimOpacity)
        }
        .allowsHitTesting(false)
    }

    // MARK: Compact

    /// The art, as tall as Home's featured item, with the details over its bottom as the featured item has
    /// them, then what follows, which slides up over it.
    private var compact: some View {
        VStack(spacing: 0) {
            tracksArt(compactTop)
            followingArt(below.padding(.top, Metrics.belowSpacing))
        }
    }

    private var compactTop: some View {
        compactArtSpace
            .overlay(alignment: .bottom) {
                arriving(compactSummary)
                    .padding(.top, Metrics.topRoom)
                    .padding(.bottom, Metrics.compactBottomPadding)
            }
            .background {
                artwork
                    .overlay { compactScrim }
                    .ignoresSafeArea(.container, edges: .horizontal)
                    .staysInPlaceWhileScrolling(growsWhenPulledDown: true)
                    .allowsHitTesting(false)
            }
            // Light over the art, whatever the page's appearance.
            .environment(\.colorScheme, .dark)
    }

    /// The art's room: as tall as Home's featured item, or as the art at 4:3 if that's taller
    /// (`PageSpace.backdropHeight`); else the art at 4:3.
    @ViewBuilder private var compactArtSpace: some View {
        if let pageSpace {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: pageSpace.backdropHeight)
        } else {
            Color.clear
                .aspectRatio(Metrics.compactArtworkAspectRatio, contentMode: .fit)
        }
    }

    /// Its details, with the overview where they fit over the art below `topRoom`, else without it, an
    /// episode's number and name too (the owner's ask, of an iPhone Duo closed: "we can even remove the
    /// description even from episodes if we have limited space"): About, below, has it whole. The mute
    /// button sits above their trailing side.
    private var compactSummary: some View {
        ViewThatFits(in: .vertical) {
            Summary(card: card, isCompact: true, titlesEpisode: titlesEpisode, showsCredits: false) { actions }
            Summary(card: card, isCompact: true, titlesEpisode: titlesEpisode, showsOverview: false, showsCredits: false) { actions }
        }
        .overlay(alignment: .topTrailing) {
            let spacing = Metrics.compactMuteSpacing
            TrailerMuteButton(card: card)
                .padding(.trailing, Metrics.compactPadding)
                .alignmentGuide(.top) { $0[.bottom] + spacing }
        }
    }

    /// Darker toward the bottom, where the details are, as the featured item's.
    private var compactScrim: some View {
        LinearGradient(stops: [
            .init(color: .clear, location: Metrics.scrimStart),
            .init(color: .black.opacity(Metrics.scrimOpacity), location: 1),
        ], startPoint: .top, endPoint: .bottom)
        .allowsHitTesting(false)
    }

    // MARK: Parts

    /// The landscape art, blurred for an episode not watched yet while Spoiler Protection is on, with the
    /// trailer's picture over it once it plays.
    private var artwork: some View {
        let isSpoiler = card.isSpoiler(hidingSpoilers: hidesSpoilers)
        return RemoteImageView(url: card.landscapeArtworkURL, priority: .high) { image in
            image
                .resizable()
                .scaledToFill()
                .blur(radius: isSpoiler ? Metrics.spoilerBlur : 0, opaque: true)
        } placeholder: {
            ImagePlaceholderView()
        }
        .overlay { trailer }
        .clipped()
        .onGeometryChange(for: CGSize.self, of: \.size) { sizeArtwork(toCover: $0) }
        .accessibilityHidden(true)
    }

    /// The trailer's picture, unseen until it plays, then fading in over the art, and out at its end, on
    /// the trailer's own timing (`TrailerPreviews`).
    @ViewBuilder private var trailer: some View {
        if let surface = card.trailerSurface {
            surface
                .opacity(card.showsTrailer ? 1 : 0)
                .allowsHitTesting(false)
                .transition(.identity)
        }
        if let subtitles = card.trailerSubtitles {
            subtitles
                .environment(\.subtitlesPlacement, .cardTrailer)
                .opacity(card.showsTrailer ? 1 : 0)
                .transition(.identity)
        }
    }

    /// Fetches the landscape art at the smallest 16:9 size that covers what shows it, only ever larger,
    /// so a window being resized doesn't fetch it again at every step.
    private func sizeArtwork(toCover size: CGSize) {
        let width = max(size.width, size.height * Metrics.artworkAspectRatio)
        guard width > 0 else { return }
        let pixels = CGSize(width: width * displayScale, height: width / Metrics.artworkAspectRatio * displayScale)
        if pixels.width > card.landscapeArtworkSize?.width ?? 0 { card.landscapeArtworkSize = pixels }
    }
}

extension DetailHeaderView {
    // Computed: a generic type can't have stored static properties.
    struct Metrics {
        /// Narrower than this, it stacks, as on an iPhone.
        static var compactWidth: CGFloat { PageSpace.Backdrop.compactWidth }
        /// How much of the window the art takes on a wide one, as Apple's TV app's does, and at least.
        static var wideHeightShare: CGFloat { PageSpace.Backdrop.wideHeightShare }
        static var minimumWideHeight: CGFloat { PageSpace.Backdrop.minimumWideHeight }
        /// Room above the details for the art, however tall they are, and the toolbar: inside the page's
        /// scroll view, which reaches under the toolbar, the safe area's top reads 0 (logged in the
        /// simulator on an iPhone Duo closed).
        static var topRoom: CGFloat { 120 }
        /// As its details have them (`DetailSummaryView`).
        static var compactPadding: CGFloat { Summary.Metrics.compactPadding }
        /// Under a narrow page's details, and between them and the mute button: as the featured item's.
        static var compactBottomPadding: CGFloat { HomeFeatureView.Metrics.compactBottomPadding }
        static var compactMuteSpacing: CGFloat { HomeFeatureView.Metrics.compactMuteSpacing }
        static var scrimStart: Double { 0.3 }
        static var scrimOpacity: Double { 0.85 }
        static var leadingScrimOpacity: Double { 0.45 }
        /// Taller than the art's 16:9, as Apple's TV app has it on an iPhone: its top is under the
        /// navigation bar.
        static var compactArtworkAspectRatio: CGFloat { PageSpace.Backdrop.compactAspectRatio }
        static var artworkAspectRatio: CGFloat { 16 / 9 }
        static var spoilerBlur: CGFloat { 40 }
        /// How long the page rests before its trailer plays (mine).
        static var trailerDelay: Duration { .seconds(2) }
        /// How much of the art what follows leaves uncovered while its trailer plays. Mine.
        static var trailerVisibleShare: Double { 0.5 }
        /// From its top to what follows.
        static var belowSpacing: CGFloat { 40 }
        /// How all but its art fades in, come in over the art it was opened from (mine).
        static var arrival: Animation { .easeOut(duration: 0.35) }
        /// How its details move to their place from where the details over that art were. Mine.
        static var arrivalMove: Animation { .smooth(duration: 0.4) }
        /// How all but its art fades out going back to that art: the arrival's fade backwards. Mine.
        static var departure: Animation { .easeIn(duration: 0.35) }
        /// How its details move back up to where the details over that art are: on a curve that ends when
        /// it says, as the page goes then (`PageArrival.departure`), where the arrival's spring was still
        /// short of its end. Mine.
        static var departureMove: Animation { .easeInOut(duration: 0.4) }
    }
}

/// Details come in over the art they were opened from, from where the same details over that art were
/// (`origin`, on the window), as Home's banner's: drawn there, their bottom leading corner on that one's,
/// then moved to their own place in `animation`. The move starts once they're
/// laid out on the window: a page pushed is laid out first in a container of no size, off the window,
/// where it appears, so started as it appeared, the move had ended before they were first drawn, and
/// they showed at their place from the first frame (seen in iOS 27.2's simulator). Where they are is read
/// as they're drawn (`visualEffect`), so they're there from their first frame, with nothing laid out
/// again.
private struct ArrivingDetails: ViewModifier {
    let origin: CGRect?
    let animation: Animation
    /// How they move back up to `origin` as the page goes back to the art (`isLeaving`).
    let departure: Animation
    let isLeaving: Bool
    /// How far they've moved, from where the details over the art were at 0 to their own place at 1.
    @State private var progress = 0.0

    func body(content: Content) -> some View {
        content
            .modifier(Moving(origin: origin, progress: origin == nil ? 1 : progress))
            .onGeometryChange(for: Bool.self) { Self.isOnWindow($0.frame(in: .global)) } action: { isOnWindow in
                guard isOnWindow, progress == 0, !isLeaving else { return }
                withAnimation(animation) { progress = 1 }
            }
            .onChange(of: isLeaving) { _, isLeaving in
                guard isLeaving else { return }
                withAnimation(departure) { progress = 0 }
            }
    }

    /// Whether they're laid out where they show, not where a page about to be pushed is laid out first.
    nonisolated static func isOnWindow(_ frame: CGRect) -> Bool {
        frame.width > 0 && frame.minX >= 0 && frame.minY >= 0
    }

    /// The details `progress` of the way from `origin` to their own place, which the animation that
    /// changes it moves them through (`Animatable`).
    struct Moving: ViewModifier, Animatable {
        let origin: CGRect?
        var progress: Double

        var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        func body(content: Content) -> some View {
            content.visualEffect { [origin, progress] content, proxy in
                content.offset(ArrivingDetails.offset(from: origin, to: proxy.frame(in: .global), progress: progress))
            }
        }
    }

    nonisolated static func offset(from origin: CGRect?, to frame: CGRect, progress: Double) -> CGSize {
        guard let origin else { return .zero }
        let left = 1 - progress
        return CGSize(width: (origin.minX - frame.minX) * left, height: (origin.maxY - frame.maxY) * left)
    }
}
