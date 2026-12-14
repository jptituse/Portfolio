import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A page's top, the TV's full-screen card sized for the window, as Apple's TV app lays out a product
/// page: the item's landscape art, its trailer playing over it after a moment, then its details (an
/// event, its logo or title, scores, kind, genres and rating, its overview, when it's from, how long it
/// is and its file's format, Starring and Director) and its actions.
///
/// On a wide window the details sit over the art's bottom, light over a scrim, the actions under them and
/// the credits at the trailing side where there's room for them beside the details, the art as tall as most of the window and reaching under the sidebar
/// (`backgroundExtensionEffect`). On an iPhone, or a window as narrow, the art comes first, fading into
/// the page, and the details stack under it, centered as Music's album pages are, with the overview and
/// credits after the actions. Its bottom is a clear edge on a wide window, never faded into the page.
///
/// What follows the art, `below` it (the page's sections, and on an iPhone its details too), slides up
/// over the art as the page scrolls, the art and its trailer staying in place (the owner's ask), over a
/// background that blurs the art at its top and fades into the page's (`FrostedPageBackground`). The
/// trailer plays `trailerDelay` after the page shows, and stops once what follows has covered half of
/// the art (the owner's ask: "stop the video once it gets occluded by the scroll"; half, mine), playing
/// again once it's back. While it plays, a button mutes it (`TrailerMuteButton`): at the end of the details'
/// row on a wide window, over the art's trailing corner on a narrow one.
struct DetailHeaderView<Actions: View, Below: View>: View {
    let card: MediaCardViewModel
    @ViewBuilder let actions: Actions
    /// What follows its top: the page's sections.
    @ViewBuilder let below: Below

    @Environment(\.displayScale) private var displayScale
    @Environment(\.hidesSpoilers) private var hidesSpoilers
    @Environment(\.trailerPreviews) private var trailerPreviews
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// How wide the page is, once it's measured.
    @State private var width: CGFloat?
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
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .onAppear {
            card.logoArtworkSize = CGSize(width: DetailTitleView.Metrics.logoSize.width * displayScale, height: DetailTitleView.Metrics.logoSize.height * displayScale)
        }
        .onChange(of: showsArt) { _, showsArt in
            if showsArt {
                trailerPreviews?.play(in: card, after: Metrics.trailerDelay)
            } else {
                trailerPreviews?.stop(in: card)
            }
        }
        .onDisappear { trailerPreviews?.stop(in: card) }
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
    }

    /// Whether it stacks, as on an iPhone: by the page's width once it's known, else by the size class.
    private var isCompact: Bool {
        width.map { $0 < Metrics.compactWidth } ?? (horizontalSizeClass == .compact)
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
        return width - 2 * Metrics.widePadding >= Metrics.detailsWidth + Metrics.creditsSpacing + Metrics.creditsWidth
    }

    private var wideTop: some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .containerRelativeFrame(.vertical) { length, _ in max(Metrics.minimumWideHeight, length * Metrics.wideHeightShare) }
            HStack(alignment: .bottom, spacing: Metrics.creditsSpacing) {
                VStack(alignment: .leading, spacing: Metrics.spacing) {
                    DetailTitleView(info: info, titlesEpisode: titlesEpisode, alignment: .leading)
                    DetailClassificationView(info: info)
                    description(lineLimit: Metrics.wideOverviewLines)
                    DetailInfoLineView(card: card)
                    if !info.requestLines.isEmpty {
                        DetailCreditLinesView(lines: info.requestLines)
                    }
                    actions
                        .padding(.top, Metrics.actionsSpacing)
                }
                .frame(maxWidth: Metrics.detailsWidth, alignment: .leading)
                Spacer(minLength: 0)
                if !info.credits.isEmpty && showsCreditsBeside {
                    DetailCreditLinesView(lines: info.credits)
                        .frame(maxWidth: Metrics.creditsWidth, alignment: .leading)
                }
                TrailerMuteButton(card: card)
                    .controlSize(.actions)
            }
            .padding(.horizontal, Metrics.widePadding)
            .padding(.top, Metrics.wideTopRoom)
            .padding(.bottom, Metrics.widePadding)
        }
        .background {
            artwork
                .overlay { scrim }
                .backgroundExtensionEffect()
                .staysInPlaceWhileScrolling()
                .allowsHitTesting(false)
        }
        // Light over the art, whatever the page's appearance.
        .environment(\.colorScheme, .dark)
    }

    /// Darker toward the bottom and the leading side, where the details are.
    private var scrim: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: .clear, location: Metrics.scrimStart),
                .init(color: .black.opacity(Metrics.scrimOpacity), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [.black.opacity(Metrics.leadingScrimOpacity), .clear], startPoint: .leading, endPoint: .center)
        }
        .allowsHitTesting(false)
    }

    // MARK: Compact

    /// The art first, fading into the page, then the details under it, the title over the art's fade,
    /// and what follows: all but the art slide up over it.
    private var compact: some View {
        VStack(spacing: 0) {
            tracksArt(
                Color.clear
                    .aspectRatio(Metrics.compactArtworkAspectRatio, contentMode: .fit)
                    .overlay { artwork }
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .black, location: Metrics.compactFadeStart),
                            .init(color: .clear, location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                    }
                    .staysInPlaceWhileScrolling()
                    .allowsHitTesting(false)
            )
            // Over the art's trailing corner, clear of the title reaching up over its fade.
            .overlay(alignment: .bottomTrailing) {
                TrailerMuteButton(card: card)
                    .padding(.trailing, Metrics.compactPadding)
                    .padding(.bottom, Metrics.compactTitleOverlap + Metrics.spacing)
            }
            // The title reaches up over the art's fade, and its background starts where the art ends.
            followingArt(compactDetails, inset: Metrics.compactTitleOverlap - Metrics.compactSpacing)
                .padding(.top, Metrics.compactSpacing - Metrics.compactTitleOverlap)
        }
    }

    private var compactDetails: some View {
        VStack(spacing: Metrics.compactSpacing) {
            VStack(spacing: Metrics.spacing) {
                DetailTitleView(info: info, titlesEpisode: titlesEpisode, alignment: .center)
                DetailClassificationView(info: info)
                DetailInfoLineView(card: card)
            }
            .padding(.horizontal, Metrics.compactPadding)
            actions
                .padding(.horizontal, Metrics.compactPadding)
            VStack(alignment: .leading, spacing: Metrics.spacing) {
                description(lineLimit: Metrics.compactOverviewLines)
                if !info.credits.isEmpty {
                    DetailCreditLinesView(lines: info.credits)
                }
                if !info.requestLines.isEmpty {
                    DetailCreditLinesView(lines: info.requestLines)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Metrics.compactPadding)
            below
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Metrics.belowSpacing - Metrics.compactSpacing)
        }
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
    }

    /// The overview, an episode's number and name leading it in bold (on a show's page, its next
    /// episode's; on an episode's own, titled by its name, just its number), cut short with More.
    @ViewBuilder private func description(lineLimit: Int) -> some View {
        let overview = info.overview(hidingSpoilers: hidesSpoilers)
        let lead = titlesEpisode && info.episodeTitle != nil ? info.episodeNumber : info.episodeLead
        if lead != nil || overview != nil {
            ExpandableTextView(
                text: Self.descriptionText(lead: lead, overview: overview),
                lineLimit: lineLimit,
                panel: MediaDetailPanel(title: titlesEpisode ? info.episodeTitle ?? info.title : info.title, subtitle: lead, text: overview)
            )
            .font(.app(.callout))
        }
    }

    private static func descriptionText(lead: String?, overview: String?) -> Text {
        switch (lead, overview) {
        case (let lead?, let overview?): Text("\(Text("\(lead):").bold()) \(overview)")
        case (let lead?, nil): Text(lead).bold()
        case (nil, let overview?): Text(overview)
        case (nil, nil): Text(verbatim: "")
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
        static var compactWidth: CGFloat { 640 }
        /// How much of the window the art takes on a wide one, as Apple's TV app's does, and at least.
        static var wideHeightShare: CGFloat { 0.78 }
        static var minimumWideHeight: CGFloat { 460 }
        static var widePadding: CGFloat {
            #if os(macOS)
            40
            #else
            32
            #endif
        }
        /// Room above the details for the art, however tall they are.
        static var wideTopRoom: CGFloat { 120 }
        static var detailsWidth: CGFloat { 560 }
        static var creditsWidth: CGFloat { 320 }
        static var creditsSpacing: CGFloat { 40 }
        static var spacing: CGFloat { 10 }
        static var actionsSpacing: CGFloat { 8 }
        static var wideOverviewLines: Int { 3 }
        static var compactOverviewLines: Int { 4 }
        static var scrimStart: Double { 0.3 }
        static var scrimOpacity: Double { 0.85 }
        static var leadingScrimOpacity: Double { 0.45 }
        /// Taller than the art's 16:9, as Apple's TV app has it on an iPhone: its top is under the
        /// navigation bar.
        static var compactArtworkAspectRatio: CGFloat { 4 / 3 }
        static var compactFadeStart: Double { 0.6 }
        /// How far the title reaches up over the art's fade.
        static var compactTitleOverlap: CGFloat { 56 }
        static var compactSpacing: CGFloat { 16 }
        static var compactPadding: CGFloat { ShelfView.Metrics.margin }
        static var artworkAspectRatio: CGFloat { 16 / 9 }
        static var spoilerBlur: CGFloat { 40 }
        /// How long the page rests before its trailer plays (mine).
        static var trailerDelay: Duration { .seconds(2) }
        /// How much of the art what follows leaves uncovered while its trailer plays. Mine.
        static var trailerVisibleShare: Double { 0.5 }
        /// From its top to what follows.
        static var belowSpacing: CGFloat { 40 }
    }
}
