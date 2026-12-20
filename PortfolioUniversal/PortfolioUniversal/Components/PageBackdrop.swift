import SwiftUI

extension View {
    /// Keeps a page's art where it is as the page scrolls on, so what follows slides up over it, its
    /// trailer included (the owner's ask: "the hero banner and the detail page backdrop should remain in
    /// place while scrolling so that the video and everything else sort of parallaxes"): offset by as far
    /// as its top has gone above the scroll view's, on every frame, without building anything again
    /// (`visualEffect`). Pulled down past the page's top, it moves with the page. The art must start at
    /// the page's top: there, in a scroll view reaching under the toolbar, its top rests at the scroll
    /// view's (measured on a Mac), and it must come before what slides over it, which is drawn above it.
    ///
    /// With `growsWhenPulledDown`, for the art at the page's top, pulling the page down past its top grows
    /// it about its bottom, which moves with the page, up to the scroll view's top, so the window's
    /// background never shows above it as the page bounces back (the owner's ask: "the backdrop shouldn't
    /// bounce because it exposes the window background"). Only for what rests at the page's top: what
    /// rests below it would grow at rest.
    func staysInPlaceWhileScrolling(growsWhenPulledDown: Bool = false) -> some View {
        visualEffect { content, proxy in
            let top = proxy.frame(in: .scrollView(axis: .vertical)).minY
            let height = proxy.size.height
            let growth = growsWhenPulledDown && top > 0 && height > 0 ? (height + top) / height : 1
            return content
                .offset(y: max(0, -top))
                .scaleEffect(growth, anchor: .bottom)
        }
    }

    /// Keeps what's drawn at the scroll view's top, wherever it is on the page, as the page scrolls either
    /// way: offset by as far as its top is from the scroll view's, on every frame, without building
    /// anything again (`visualEffect`). What clips it shows it only as it passes, as a collection's
    /// section on Home shows its backdrop.
    func staysAtScrollViewTop(isEnabled: Bool = true) -> some View {
        visualEffect { content, proxy in
            content.offset(y: isEnabled ? -proxy.frame(in: .scrollView(axis: .vertical)).minY : 0)
        }
    }

    /// Puts what follows a page's art over the art blurred, as it slides up over it
    /// (`FrostedPageBackground`), from `inset` below its top: where the art ends, where what follows
    /// reaches up over the art's fade.
    func frostedOverPageArt(fadeLength: CGFloat, inset: CGFloat = 0) -> some View {
        background(alignment: .top) {
            FrostedPageBackground(fadeLength: fadeLength)
                .padding(.top, max(inset, 0))
        }
    }
}

/// The background of what slides up over a page's art as the page scrolls (the owner's ask: "a gradient
/// from the current background material to a blurred transparency similar to the tvOS version"): at its
/// top, the art behind blurred through a thin material, the page's own background coming in over
/// `fadeLength` below that, as the TV's material fades in over an item page's backdrop, then the page's
/// background. With the art held in place, scrolling on covers it a little more at a time. It starts
/// where the art ends, never over it at rest, where the material's tint showed an edge; and it fades
/// only the page's background over it, never the material itself, which masked, or faded, has nothing
/// behind it to blur and shows opaque (seen on a Mac).
///
/// **It stops once its top reaches the top of the scroll view** (`staysInPlaceWhileScrolling()`, the
/// owner's ask: "let's not make it possible to scroll until the background is the material. Instead you
/// should scroll until the top is the transparent blur and the bottom is the dark material"), and what
/// follows scrolls on over it: from then on the screen's top is the art blurred and its bottom the page's
/// background, however far the page goes. Scrolled with what follows, its fade went up off the screen,
/// leaving the page's background alone.
///
/// The page's background comes in late and gently (`backgroundStops`), so the art's colors come through
/// the blur for longer (the owner's ask: "make the blur a bit less dense so more of the color comes
/// through"; the amounts mine). It reaches across the window, into the safe areas at its sides, as the
/// art does (the owner saw it cut off beside an iPhone's controls in landscape).
struct FrostedPageBackground: View {
    let fadeLength: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay {
                    Rectangle()
                        .fill(.background)
                        .mask {
                            LinearGradient(stops: Metrics.backgroundStops, startPoint: .top, endPoint: .bottom)
                        }
                }
                // Never longer than the scroll view is tall, so once it stops, the screen's bottom is the
                // page's background: on an iPhone on its side, the art 460 points tall, its 575-point fade
                // ended below the screen.
                .containerRelativeFrame(.vertical) { length, _ in
                    min(max(fadeLength * Metrics.fadeScale, Metrics.minimumFadeLength), length)
                }
            Rectangle()
                .fill(.background)
        }
        // Offset by as far as its top has gone above the scroll view's, which takes its background down with
        // it: what that leaves above it has scrolled off the screen.
        .staysInPlaceWhileScrolling()
        .ignoresSafeArea(.container, edges: .horizontal)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension FrostedPageBackground {
    struct Metrics {
        /// The least it fades over, before the art's height is known. Mine.
        static let minimumFadeLength: CGFloat = 240
        /// How much longer than the art it fades over. Mine.
        static let fadeScale: CGFloat = 1.25
        /// How much of the page's background is over the material, down the fade: none for its first
        /// third, then easing in. Mine.
        static let backgroundStops: [Gradient.Stop] = [
            .init(color: .clear, location: 0),
            .init(color: .clear, location: 0.3),
            .init(color: .black.opacity(0.35), location: 0.65),
            .init(color: .black, location: 1),
        ]
    }
}
