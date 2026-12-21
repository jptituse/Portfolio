import PortfolioShared
import PortfolioSharedPlaybackEngine
import SwiftUI

/// An item's card, in any form. Its artwork fills the card, keeping its proportions, unless it's given a
/// frame of its own, such as a platter's artwork as big as the screen; the card shows the part it
/// covers. The artwork is the poster, with the landscape art over it once the card is wider: it fades
/// in or out in whatever animation changes the card's form, so the picture changes as the card moves.
/// Its labels (the poster title, or the details once it's bigger) don't change along with it:
/// whoever moves the card hides them as it starts to move (`Metrics.labelFadeOut`) and shows them once
/// it has stopped (`Metrics.labelFadeIn`). The details keep a fixed width, so they never reflow while a
/// platter grows to full screen.
public struct MediaCardView: View {
    let viewModel: MediaCardViewModel
    let artworkFrame: CGRect?
    let crossfadesWithRow: Bool
    let hostsTrailer: Bool

    @Environment(\.viewState) private var layer
    @Environment(\.hidesSpoilers) private var hidesSpoilers

    /// - Parameter artworkFrame: where the landscape art is, in the card's coordinates. Without one, it
    ///   fills the card. It animates along with the card's own frame, in the same animation, so the two
    ///   never drift apart: computing it afresh on every frame of the motion instead put it a few
    ///   frames ahead of the card on an Apple TV, the poster showing around it.
    ///   - crossfadesWithRow: whether its landscape art crossfades over its poster as its row opens into
    ///     platters, and back as it closes, over most of the motion and through dark
    ///     (`Metrics.landscapeCrossfade`). Otherwise it fades on its own, shorter timing as the card's
    ///     form changes.
    ///   - hostsTrailer: whether it draws the trailer playing in its card, over its landscape art: only
    ///     one view of a card at a time, since a picture can only be drawn in one place, such as a row's
    ///     poster while its row is closed and the open card once it opens.
    public init(viewModel: MediaCardViewModel, artworkFrame: CGRect? = nil, crossfadesWithRow: Bool = false, hostsTrailer: Bool = false) {
        self.viewModel = viewModel
        self.artworkFrame = artworkFrame
        self.crossfadesWithRow = crossfadesWithRow
        self.hostsTrailer = hostsTrailer
    }

    public var body: some View {
        let form = viewModel.form(in: layer)
        let showsDetails = viewModel.showsDetails(in: layer)
        Color.clear
            // The poster fills the card, so it grows and shrinks with it.
            .overlay {
                poster
            }
            // The landscape art has the frame it's given, such as a platter's as big as the screen.
            .overlay(alignment: .topLeading) {
                landscapeArtwork
                    .frame(width: artworkFrame?.width, height: artworkFrame?.height)
                    .offset(x: artworkFrame?.minX ?? 0, y: artworkFrame?.minY ?? 0)
            }
            // Crossfading as its row opens or closes, the pictures dip toward black and back, on the
            // crossfade's own animation, so the two keep in step.
            .animation(crossfadesWithRow ? Metrics.landscapeCrossfade : nil) { content in
                content.modifier(CrossfadeDarkening(
                    landscapeOpacity: viewModel.showsLandscapeArtwork(in: layer) ? 1 : 0,
                    isOn: crossfadesWithRow
                ))
            }
            .overlay {
                Self.detailsScrim
                    .opacity(showsDetails ? 1 : 0)
            }
            .overlay {
                // Keeps the progress readable over bright artwork.
                LinearGradient(colors: [.clear, .black.opacity(Metrics.progressScrimOpacity)], startPoint: .center, endPoint: .bottom)
                    .opacity(viewModel.showsProgressIndicator(in: layer) ? 1 : 0)
            }
            .overlay(alignment: .topLeading) {
                rank
            }
            .overlay(alignment: .topTrailing) {
                requestIndicator
            }
            .overlay(alignment: .bottomLeading) {
                // Drawn ahead of time along with the landscape art, so it's there as the poster widens.
                if viewModel.loadsLandscapeArtwork(in: layer) {
                    let logoSize = viewModel.showsProgress ? Metrics.compactLogoSize
                        : viewModel.hasLargePoster ? Metrics.largePosterLogoSize : Metrics.logoSize
                    VStack(alignment: .leading, spacing: Metrics.progressSpacing) {
                        logo
                            .frame(width: logoSize.width, height: logoSize.height, alignment: .bottomLeading)
                            .opacity(viewModel.showsLogo(in: layer) ? 1 : 0)
                        if viewModel.showsProgress {
                            MediaProgressIndicatorView(
                                progress: viewModel.progress,
                                episodeLabel: viewModel.episodeLabel,
                                timeLeftLabel: viewModel.timeLeftLabel
                            )
                            .opacity(viewModel.showsProgressIndicator(in: layer) ? 1 : 0)
                        }
                    }
                    .padding(viewModel.hasLargePoster ? Metrics.largePosterLogoPadding : Metrics.logoPadding)
                    // The poster already reads as its title. Text appearing and disappearing inside it
                    // took the focused poster out of the accessibility tree's focus.
                    .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                // Who's in it, beside the details, once the card fills the screen.
                if buildsDetails(in: form) {
                    MediaDetailCreditsView(card: viewModel)
                        .padding(.trailing, Metrics.fullScreenDetailsLeadingPadding)
                        .padding(.bottom, Metrics.detailsBottomMargin)
                        .opacity(showsDetails && form == .fullScreen ? 1 : 0)
                        .transition(.identity)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if buildsDetails(in: form) {
                    MediaDetailInfoView(card: viewModel)
                        .frame(width: MediaDetailInfoView.Metrics.width, alignment: .leading)
                        .padding(.leading, Metrics.detailsLeadingPadding(for: form))
                        .padding(.bottom, Metrics.detailsBottomPadding)
                        .opacity(showsDetails ? 1 : 0)
                        .transition(.identity)
                }
            }
            .overlay {
                // Over the card itself, not its landscape art, which can run past it; out of the motion, as
                // its labels are.
                if hostsTrailer, let subtitles = viewModel.trailerSubtitles {
                    subtitles
                        .environment(\.subtitlesPlacement, form == .fullScreen ? Metrics.fullScreenTrailerSubtitles : Metrics.rowTrailerSubtitles)
                        .opacity(showsTrailerSubtitles(in: form, showsDetails: showsDetails) ? 1 : 0)
                }
            }
            .overlay {
                Color.black.opacity(viewModel.isDimmed(in: layer) ? Metrics.dimmedOpacity : 0)
            }
            .clipShape(UnevenRoundedRectangle(cornerRadii: Metrics.cornerRadii(for: form)))
    }

    /// Whether its trailer's subtitles show: while its trailer does, and its labels, so they're never drawn
    /// mid-motion, at a size for one form in a frame of another.
    private func showsTrailerSubtitles(in form: MediaCardForm, showsDetails: Bool) -> Bool {
        guard viewModel.showsTrailer, viewModel.showsLandscapeArtwork(in: layer) else { return false }
        return form == .poster ? viewModel.showsLogo(in: layer) : showsDetails
    }

    /// Whether the details are built: on a platter or full screen, and on a poster only while it's warm,
    /// as the cards that may become platters are, so they're there, hidden, by the time it does. Built on
    /// every poster, each hidden poster's details downloaded its logo ahead of the posters, held it in
    /// memory, laid out its overview and drew its glass, and every one of them was built again whenever
    /// anything played.
    private func buildsDetails(in form: MediaCardForm) -> Bool {
        form != .poster || viewModel.isWarm
    }

    /// In the top trailing corner of the poster of something beyond the server, which Seerr suggested,
    /// where asking for it has got to (`MediaRequestIndicatorView`): a plus, binoculars, or the ring of
    /// an approved download, drawn to read over bright artwork. Like the card's other labels, it stays
    /// out of the motion. The card's button carries its name, and the same in words as its value
    /// (`MediaCardViewModel.requestLabel`), so the indicator itself is left out of accessibility.
    @ViewBuilder private var requestIndicator: some View {
        if let indicator = viewModel.requestIndicator {
            MediaRequestIndicatorView(indicator)
                .overArtwork()
                .opacity(viewModel.showsRequestIndicator(in: layer) ? 1 : 0)
        }
    }

    /// In the top-leading corner of a poster in a ranking, such as today's Top 10, its place in it: big
    /// white numerals, sized with the poster, over a dark corner and a shadow, so they read over bright
    /// art. Like the card's other labels, it stays out of the motion: it's on the poster at rest, and
    /// fades as the card starts growing out of it and once it has landed back on it. The poster's button
    /// says it to accessibility (`MediaCardViewModel.posterLabel`).
    @ViewBuilder private var rank: some View {
        if let rankLabel = viewModel.rankLabel {
            GeometryReader { proxy in
                ZStack(alignment: .topLeading) {
                    RadialGradient(
                        colors: [.black.opacity(Metrics.rankCornerOpacity), .clear],
                        center: .topLeading,
                        startRadius: 0,
                        endRadius: proxy.size.height * Metrics.rankCornerReach
                    )
                    Text(rankLabel)
                        .font(.system(size: proxy.size.height * Metrics.rankHeightShare, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(Metrics.rankShadowOpacity), radius: Metrics.rankShadowRadius)
                        .padding(.leading, proxy.size.height * Metrics.rankInsetShare)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .opacity(viewModel.showsRank(in: layer) ? 1 : 0)
        }
    }

    /// The item's poster, filling the card. It and the landscape art over it are always laid out with the
    /// card, so they move and grow with it; nothing is swapped while it moves.
    private var poster: some View {
        RemoteImageView(url: viewModel.posterArtworkURL) { image in
            image
                .resizable()
                .scaledToFill()
                .blur(radius: spoilerBlur, opaque: true)
        } placeholder: {
            ImagePlaceholderView()
        }
    }

    /// How much to blur the artwork: an episode's still gives away what happens in it.
    private var spoilerBlur: CGFloat {
        viewModel.isSpoiler(hidingSpoilers: hidesSpoilers) ? Metrics.spoilerBlur : 0
    }

    /// The landscape art, over the poster while the card is wider. It's only drawn while it shows or
    /// loads ahead of time.
    @ViewBuilder private var landscapeArtwork: some View {
        ZStack {
            if viewModel.loadsLandscapeArtwork(in: layer) {
                // Until it has loaded, the poster shows through. It's what a card grows into, so it
                // goes ahead of posters waiting to download.
                RemoteImageView(url: viewModel.landscapeArtworkURL, priority: .high) { image in
                    image
                        .resizable()
                        .scaledToFill()
                        .blur(radius: spoilerBlur, opaque: true)
                } placeholder: {
                    Color.clear
                }
                // Its own timing for the fade, opacity alone: the images still move with the card.
                .animation(crossfadesWithRow ? Metrics.landscapeCrossfade : fade(showing: viewModel.showsLandscapeArtwork(in: layer))) { content in
                    content.opacity(viewModel.showsLandscapeArtwork(in: layer) ? 1 : 0)
                }
                // It goes at once: a view fading out keeps its last layout, while the card may be moving.
                .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
            if hostsTrailer, let trailer = viewModel.trailerSurface {
                // Unseen until it plays, then over the landscape art wherever that shows, filling the same
                // frame, so it moves, grows and is clipped with the card as the art is. It fades on the
                // trailer's own timing (`TrailerPreviews`), and goes at once.
                trailer
                    .opacity(viewModel.showsTrailer && viewModel.showsLandscapeArtwork(in: layer) ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.identity)
            }
        }
    }

    /// How the landscape art fades over the poster: over the first two thirds of the motion, starting
    /// slowly, both ways (`Metrics.landscapeFadeIn`). A poster filling a card that's getting wider zooms
    /// in, so the landscape art covers it before the card has finished growing; shrinking back, the
    /// poster shows again before the card lands, and shrinks with it.
    private func fade(showing: Bool) -> Animation {
        showing ? Metrics.landscapeFadeIn : Metrics.landscapeFadeOut
    }

    /// Darkens the bottom of a card showing its details, so they read over any artwork.
    public static var detailsScrim: some View {
        LinearGradient(colors: [.clear, .black.opacity(Metrics.scrimOpacity)], startPoint: .center, endPoint: .bottom)
            .allowsHitTesting(false)
    }

    /// The item's logo, small, or its title if it has none.
    @ViewBuilder private var logo: some View {
        if let logoURL = viewModel.logoArtworkURL {
            RemoteImageView(url: logoURL, alignment: .bottomLeading) { image in
                image
                    .resizable()
                    .scaledToFit()
                    .shadow(color: .black.opacity(Metrics.logoShadowOpacity), radius: Metrics.logoShadowRadius)
            } placeholder: {
                Color.clear
            }
        } else {
            Text(viewModel.title)
                .font(viewModel.hasLargePoster ? .title3 : .caption)
                .bold()
                .lineLimit(Metrics.titleLineLimit)
                .shadow(color: .black.opacity(Metrics.logoShadowOpacity), radius: Metrics.logoShadowRadius)
        }
    }

}

/// Black over a card's pictures as its landscape art crossfades over its poster with its row, from how
/// far the crossfade has got (`landscapeOpacity`, animated on the crossfade's own curve): none at either
/// end, and darkest halfway (`MediaCardView.Metrics.crossfadeDarkening(at:)`).
private struct CrossfadeDarkening: ViewModifier, Animatable {
    var landscapeOpacity: Double
    /// Off, there's no black, however the landscape art fades.
    let isOn: Bool

    /// `nonisolated`, as SwiftUI may animate it on its own render thread.
    nonisolated var animatableData: Double {
        get { landscapeOpacity }
        set { landscapeOpacity = newValue }
    }

    func body(content: Content) -> some View {
        content.overlay {
            Color.black.opacity(isOn ? MediaCardView.Metrics.crossfadeDarkening(at: landscapeOpacity) : 0)
        }
    }
}
