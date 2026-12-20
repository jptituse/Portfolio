import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A card's poster: its artwork in its own shape, with where the user got to, its place in a ranking,
/// and for a title beyond the server, where asking for it has got to. Clicking or tapping it opens its
/// page, or in Continue Watching plays it. Where the page lets it (`expandsCards(_:)`), the pointer
/// resting on it widens it in place to its landscape art, with its details and actions inside it
/// (`ExpandedCardView`), pushing the posters after it along, as the TV widens a poster focus rests on; a
/// wide card, showing its landscape art already, doesn't. A long press, a secondary click or
/// Control-click shows its context menu, whose preview is that card.
struct PosterView: View {
    let card: MediaCardViewModel
    let height: CGFloat
    /// Whether it shows its landscape art and logo rather than its poster, as Continue Watching does.
    var isWide = false
    /// Whether selecting it plays it, resuming, rather than opening its page, as Continue Watching's
    /// cards do on the TV.
    var playsOnSelect = false
    /// Whether its card plays its trailer as it expands, and in its context menu's preview.
    var playsTrailer = true
    /// Whether it widens under the pointer: not where its row can't show it widened.
    var widens = true

    @Environment(\.openPage) private var openPage
    @Environment(\.playItem) private var playItem
    @Environment(\.cardExpansion) private var expansion
    @Environment(\.makeRequest) private var makeRequest
    /// Request from its plus, while there's anything to show of it.
    @State private var requesting: CardRequestViewModel?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let widening = isWide || !widens ? nil : expansion?.expansion(of: card)
        // One view around the poster and the card alike, so what follows stays the same as one gives way
        // to the other: a `Group` hands its modifiers to each, so the poster's hover and lift went
        // with the poster, and under a pointer held still, the card's hover began only once it moved, so it
        // narrowed back as it widened, over and over (the owner saw it on an iPad with a trackpad).
        ZStack {
            if let widening {
                ExpandedCardView(
                    card: card,
                    artSize: expandedSize,
                    isGrown: widening.isGrown,
                    isWide: isWide,
                    request: startRequest
                )
                    .onAppear { expansion?.cardAppeared() }
                    // Where it is on the window, which keeps it widened while the page scrolls only as long as
                    // it's under the pointer: only this card's, as following every poster's would cost every
                    // frame of a scroll.
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        expansion?.expandedCardMoved(card, to: frame)
                    }
            } else {
                Button(action: select) {
                    artwork
                        .frame(width: width, height: height)
                        .clipShape(.rect(cornerRadius: Self.cornerRadius(forHeight: height), style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(card.posterLabel)
                .accessibilityValue(card.requestLabel ?? "")
            }
        }
        .frame(width: widening?.isGrown == true ? expandedSize.width : width, height: height)
        .overlay(alignment: .topLeading) {
            if widening == nil { rank }
        }
        .overlay(alignment: .topTrailing) {
            // In its corner widened too, the very plus, so Request is where it was (the owner's ask: "let's
            // not make the expanded poster have a button for requests and keep the button as the plus in the
            // top corner"); the widened card's mute button is at its bottom (`ExpandedCardView`).
            requestIndicator(onPoster: widening == nil)
        }
        // Its page grows out of it, widened or not.
        .pageZoomSource(card, cornerRadius: Self.cornerRadius(forHeight: height))
        // Lifted under the pointer, and as it fades out over it, widened, about to widen or not.
        .pointerLift(in: .rect(cornerRadius: Self.cornerRadius(forHeight: height), style: .continuous), followsMotion: true)
        .contextMenu {
            MediaCardMenu(card: card, request: startRequest)
        } preview: {
            ContextMenuPreview(card: card, size: expandedSize, isWide: isWide, playsTrailer: playsTrailer)
        }
        .modifier(ExpansionTracking(expansion: isWide || !widens ? nil : expansion, card: card, playsTrailer: playsTrailer))
        .onAppear(perform: sizeArtwork)
        .onChange(of: height) { sizeArtwork() }
    }

    private var width: CGFloat {
        Self.width(of: card, height: height, isWide: isWide)
    }

    /// The width of `card`'s poster at `height`, resting: its own shape, or a wide card's.
    static func width(of card: MediaCardViewModel, height: CGFloat, isWide: Bool) -> CGFloat {
        isWide ? height * Metrics.wideAspectRatio : height * card.posterAspectRatio
    }

    /// How round a poster's corners are at `height`, continuous: a share of its height (the owner's ask:
    /// "make the corner radius of posters be a ratio instead of a fixed value and use continuous
    /// corners"), so a ranking's or a collection's tall posters are as round as a row's, and a poster
    /// widening at its height keeps its corners. 12 points on an iPhone's 230-point poster, as every
    /// poster's were (the share mine).
    static func cornerRadius(forHeight height: CGFloat) -> CGFloat {
        height * Metrics.cornerRatio
    }

    /// Its size widened under the pointer, and as its context menu's preview.
    private var expandedSize: CGSize {
        ExpandedCardLayout.size(forPoster: CGSize(width: width, height: height))
    }

    private func select() {
        if playsOnSelect, card.canPlay {
            playItem(card.item, from: card.playStart)
        } else {
            openPage(growingOutOf: card)
        }
    }

    @ViewBuilder private var artwork: some View {
        RemoteImageView(url: isWide ? card.landscapeArtworkURL : card.posterArtworkURL) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            ImagePlaceholderView()
                .overlay {
                    Text(card.item.name)
                        .font(.app(.caption))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(Metrics.titlePadding)
                }
        }
        .overlay {
            if isWide, card.showsProgress {
                // Keeps the progress readable over bright art, as on the TV.
                LinearGradient(colors: [.clear, .black.opacity(MediaCardView.Metrics.progressScrimOpacity)], startPoint: .center, endPoint: .bottom)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if isWide { wideDetails }
        }
    }

    /// A wide card's logo, or its title, at its bottom-leading corner, and in Continue Watching how far
    /// along it is under a smaller logo, as the TV's card has them: a play icon, a short bar, the episode
    /// and the time left, drawn at the card's size against the TV's.
    private var wideDetails: some View {
        let scale = width / Metrics.tvWideCardWidth
        let logoSize = card.showsProgress
            ? CGSize(width: MediaCardView.Metrics.compactLogoSize.width * scale, height: MediaCardView.Metrics.compactLogoSize.height * scale)
            : CGSize(width: width * Metrics.logoWidthShare, height: height * Metrics.logoHeightShare)
        return VStack(alignment: .leading, spacing: MediaCardView.Metrics.progressSpacing * scale) {
            wideTitle
                .frame(maxWidth: logoSize.width, maxHeight: logoSize.height, alignment: .bottomLeading)
            if card.showsProgress {
                MediaProgressIndicatorView(
                    progress: card.progress,
                    episodeLabel: card.episodeLabel,
                    timeLeftLabel: card.timeLeftLabel,
                    scale: scale
                )
            }
        }
        .padding(card.showsProgress ? MediaCardView.Metrics.logoPadding * scale : Metrics.overlayPadding)
    }

    @ViewBuilder private var wideTitle: some View {
        Group {
            if let logoURL = card.logoArtworkURL {
                RemoteImageView(url: logoURL, alignment: .bottomLeading) { image in
                    image
                        .resizable()
                        .scaledToFit()
                } placeholder: {
                    Color.clear
                }
            } else {
                Text(card.item.name)
                    .font(.app(.headline))
                    .foregroundStyle(.white)
                    .lineLimit(2)
            }
        }
        .shadow(color: .black.opacity(Metrics.shadowOpacity), radius: Metrics.shadowRadius)
    }

    @ViewBuilder private var rank: some View {
        if let rank = card.rank {
            Text(rank, format: .number)
                .font(.system(size: height * Metrics.rankShare, weight: .heavy))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(Metrics.shadowOpacity), radius: Metrics.shadowRadius)
                .padding(.leading, Metrics.overlayPadding)
                .accessibilityHidden(true)
                // Clicks and taps on it go to the poster under it.
                .allowsHitTesting(false)
        }
    }

    /// Whether `card` shows where asking for it has got to in its corner (`requestIndicator(onPoster:)`).
    static func showsRequestIndicator(of card: MediaCardViewModel) -> Bool {
        card.marksRequestStatus && card.requestIndicator != nil
    }

    /// Where asking for it has got to, in its corner, on its poster and widened alike, on a disc of glass
    /// as on the TV (`MediaRequestIndicatorView.onGlass(diameter:isInteractive:)`): while it can be asked for, a
    /// plus that opens Request's choices from it (#100), with a spinner in its place while
    /// Seerr says what there is to choose or it asks. Resting on it `onPoster` doesn't widen the poster,
    /// so the plus stays under the pointer to be pressed.
    @ViewBuilder private func requestIndicator(onPoster: Bool) -> some View {
        if Self.showsRequestIndicator(of: card), let indicator = card.requestIndicator {
            if indicator == .requestable || requesting?.isActive == true {
                Button(action: startRequest) {
                    Group {
                        if requesting?.isAsking == true {
                            ProgressView()
                                .controlSize(.mini)
                                .frame(width: Metrics.indicatorSize, height: Metrics.indicatorSize)
                                .glassEffect(.regular, in: .circle)
                                .fixedSize()
                        } else {
                            // On glass, as on the TV (the owner's ask).
                            MediaRequestIndicatorView(indicator).onGlass(diameter: Metrics.indicatorSize, isInteractive: true)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: Metrics.indicatorSize, height: Metrics.indicatorSize)
                    .padding(Metrics.overlayPadding)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(requesting?.isAsking == true)
                .accessibilityLabel(card.requestLabel ?? String(localized: "Request"))
                .help(card.requestLabel ?? String(localized: "Request"))
                // Resting on the plus doesn't expand the poster under it, so it can be pressed; widened, it's
                // on the card, which stays.
                .onHover { isOver in
                    if isOver, onPoster { expansion?.pointerLeft(card) }
                }
                .cardRequest(requesting)
                .onChange(of: requesting?.isActive ?? false) { _, isActive in
                    expansion?.isPaused = isActive
                    if !isActive { requesting = nil }
                }
                .onDisappear {
                    if requesting != nil { expansion?.isPaused = false }
                }
            } else {
                MediaRequestIndicatorView(indicator).onGlass(diameter: Metrics.indicatorSize)
                    .padding(Metrics.overlayPadding)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Opens Request's choices from its plus.
    private func startRequest() {
        let request = requesting ?? CardRequestViewModel(card: card)
        requesting = request
        request.start { makeRequest($0) }
        if !request.isActive { requesting = nil }
    }

    /// Asks for the artwork at the size it's drawn: the poster's, and the landscape art and logo at the
    /// size its expanded card draws them, which a wide poster shows at its own. Each in the image
    /// pipeline's steps (`RemoteImageViewModel.requestSize(for:scale:)`), as view models ask, so a poster
    /// a library loads ahead is the very image its poster asks for, and one resized by a few points, as a
    /// grid's are with the window, doesn't load again.
    private func sizeArtwork() {
        let poster = RemoteImageViewModel.requestSize(for: CGSize(width: width, height: height), scale: displayScale)
        let art = expandedSize
        let logo = ExpandedCardLayout.logoSize(forArt: art)
        card.posterArtworkSize = poster
        card.landscapeArtworkSize = isWide ? poster : RemoteImageViewModel.requestSize(for: art, scale: displayScale)
        card.logoArtworkSize = RemoteImageViewModel.requestSize(for: logo, scale: displayScale)
    }
}

extension PosterView {
    /// Tells the page's expansion when the pointer rests on the poster, and leaves it, widened or not,
    /// where posters widen.
    ///
    /// It's the same modifier where they don't, doing nothing there: as an `if`, a row's posters starting
    /// or stopping widening, as the row's width crossed what a widened poster needs (an iPhone Duo folding
    /// or unfolding, an iPad turning, a window resized), made every poster in it anew, its picture, glass
    /// and lift with it (seen in the simulator: 20 to 26 of Home's posters' pictures made again on each
    /// fold, in the same main-thread pass that lays Home out at its new size).
    struct ExpansionTracking: ViewModifier {
        let expansion: CardExpansionViewModel?
        let card: MediaCardViewModel
        let playsTrailer: Bool

        func body(content: Content) -> some View {
            content
                .onHover { isOver in
                    guard let expansion else { return }
                    if isOver {
                        expansion.pointerEntered(card, playsTrailer: playsTrailer)
                    } else {
                        expansion.pointerLeft(card)
                    }
                }
        }
    }

    /// The card a context menu shows above its actions, as the pointer widens it, its trailer playing
    /// once it has shown a moment.
    struct ContextMenuPreview: View {
        let card: MediaCardViewModel
        let size: CGSize
        let isWide: Bool
        let playsTrailer: Bool

        @Environment(\.trailerPreviews) private var trailers
        @Environment(\.prepareDetails) private var prepareDetails

        var body: some View {
            ExpandedCardView(card: card, artSize: size, isWide: isWide, showsActions: false)
                .frame(width: size.width, height: size.height)
                .onAppear {
                    card.isWarm = true
                    prepareDetails(card)
                    if playsTrailer { trailers?.play(in: card, after: CardExpansionViewModel.Metrics.trailerDelay) }
                }
                .onDisappear {
                    trailers?.stop(in: card)
                    card.isWarm = false
                }
        }
    }

    struct Metrics {
        static let cornerRatio: CGFloat = 12 / 230
        static let wideAspectRatio: CGFloat = 16 / 9
        static let titlePadding: CGFloat = 8
        static let overlayPadding: CGFloat = 10
        /// How wide the TV's Continue Watching card is, which a wide card here is drawn in proportion to.
        static let tvWideCardWidth: CGFloat = 480
        static let shadowOpacity = 0.5
        static let shadowRadius: CGFloat = 6
        static let logoWidthShare: CGFloat = 0.5
        static let logoHeightShare: CGFloat = 0.3
        static let rankShare: CGFloat = 0.28
        /// The plus, and where asking for a title has got to, in a poster's corner: a bit smaller (the
        /// owner's ask: "make the corner plus button a bit smaller"), from 26 (the size mine).
        static let indicatorSize: CGFloat = 22
    }
}
