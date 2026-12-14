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

    @Environment(\.openPage) private var openPage
    @Environment(\.playItem) private var playItem
    @Environment(\.cardExpansion) private var expansion
    @Environment(\.makeRequest) private var makeRequest
    /// Request from its plus, while there's anything to show of it.
    @State private var requesting: CardRequestViewModel?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let widening = isWide ? nil : expansion?.expansion(of: card)
        Group {
            if let widening {
                ExpandedCardView(card: card, artSize: expandedSize, isGrown: widening.isGrown, isWide: isWide)
                    .onAppear { expansion?.cardAppeared() }
            } else {
                Button(action: select) {
                    artwork
                        .frame(width: width, height: height)
                        .clipShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
                        .overlay(alignment: .topLeading) { rank }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(card.posterLabel)
                .accessibilityValue(card.requestLabel ?? "")
                .overlay(alignment: .topTrailing) { requestIndicator }
            }
        }
        .frame(width: widening?.isGrown == true ? expandedSize.width : width, height: height)
        .pointerLift(in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
        .contextMenu {
            MediaCardMenu(card: card, request: startRequest)
        } preview: {
            ContextMenuPreview(card: card, size: expandedSize, isWide: isWide, playsTrailer: playsTrailer)
        }
        .modifier(ExpansionTracking(expansion: isWide ? nil : expansion, card: card, playsTrailer: playsTrailer))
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

    /// Its size widened under the pointer, and as its context menu's preview.
    private var expandedSize: CGSize {
        ExpandedCardLayout.size(forPoster: CGSize(width: width, height: height))
    }

    private func select() {
        if playsOnSelect, card.canPlay {
            playItem(card.item, from: card.playStart)
        } else {
            openPage(card)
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
        }
    }

    /// Where asking for it has got to, in its corner: while it can be asked for, a plus that opens
    /// Request's choices from it (#100), with a spinner in its place while Seerr says what there is to
    /// choose or it asks.
    @ViewBuilder private var requestIndicator: some View {
        if card.marksRequestStatus, let indicator = card.requestIndicator {
            if indicator == .requestable || requesting?.isActive == true {
                Button(action: startRequest) {
                    Group {
                        if requesting?.isAsking == true {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            MediaRequestIndicatorView(indicator)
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
                // Resting on the plus doesn't expand the poster under it, so it can be pressed.
                .onHover { isOver in
                    if isOver { expansion?.pointerLeft(card) }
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
                MediaRequestIndicatorView(indicator)
                    .foregroundStyle(.white)
                    .frame(width: Metrics.indicatorSize, height: Metrics.indicatorSize)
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
    struct ExpansionTracking: ViewModifier {
        let expansion: CardExpansionViewModel?
        let card: MediaCardViewModel
        let playsTrailer: Bool

        func body(content: Content) -> some View {
            if let expansion {
                content
                    .onHover { isOver in
                        if isOver {
                            expansion.pointerEntered(card, playsTrailer: playsTrailer)
                        } else {
                            expansion.pointerLeft(card)
                        }
                    }
            } else {
                content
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
        static let cornerRadius: CGFloat = 12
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
        static let indicatorSize: CGFloat = 26
    }
}
