import SwiftUI

/// Where asking for something beyond the server has got to (`MediaRequestIndicator`): `plus.circle`
/// while it can be asked for, `binoculars.circle` while it waits for approval, and once it's approved, a
/// ring as the App Store draws a download, with nothing in its middle (the owner's call), filling
/// clockwise from the top over a faint track as it downloads, and empty until it starts.
///
/// It fills the square it's given, the symbols' circles as wide as the ring, and the ring's line as heavy
/// as theirs, so they're one family, in the foreground style: white at the top trailing corner of a
/// poster (`MediaCardView`), and the button's own color on a Request button. It's left out of
/// accessibility: whoever draws it says the same in words.
///
/// **The ring is a line, never a filled shape.** Inside a glass button,
/// which draws its label in vibrant colors, a filled shape takes a fill's vibrancy, far fainter than the
/// title's, while a line takes the title's: filled, the whole indicator showed light gray beside a black
/// title on a focused Request. The symbols are outlines for the same reason.
public struct MediaRequestIndicatorView: View {
    let indicator: MediaRequestIndicator

    public init(_ indicator: MediaRequestIndicator) {
        self.indicator = indicator
    }

    public var body: some View {
        GeometryReader { proxy in
            let width = min(proxy.size.width, proxy.size.height)
            let line = StrokeStyle(lineWidth: width * Metrics.lineWidth, lineCap: .round, lineJoin: .round)
            ZStack {
                if let symbol = indicator.symbolName {
                    Self.symbol(symbol)
                } else if case .approved(let progress) = indicator {
                    Ring().stroke(style: line)
                        .opacity(Metrics.trackOpacity)
                    Ring(progress: progress).stroke(style: line)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// `name`, a symbol of something in a ring, drawn as the indicator draws its own: filling the square
    /// it's given, its circle as wide as the ring and its line as heavy, such as the checkmark Request
    /// shows once a movie is on the server.
    public static func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
            .fontWeight(Metrics.symbolWeight)
            .accessibilityHidden(true)
    }

    /// As a poster's top trailing corner draws it: white, at its size, over a faint dark disc reaching a
    /// little past the ring and a soft shadow, so it reads over bright artwork, inset from the corner.
    func overArtwork() -> some View {
        foregroundStyle(.white)
            .frame(width: Metrics.posterDiameter, height: Metrics.posterDiameter)
            .background {
                Circle()
                    .fill(.black.opacity(Metrics.posterBackingOpacity))
                    .padding(-Metrics.posterBackingOutset)
            }
            .shadow(color: .black.opacity(Metrics.posterShadowOpacity), radius: Metrics.posterShadowRadius)
            .padding(Metrics.posterInset)
    }
}

extension MediaRequestIndicatorView {
    struct Metrics {
        /// The ring's line, as a share of the indicator's width, and the symbols' weight, whose circle's
        /// line is as heavy: 0.083 of its width at a regular weight, measured, against 0.097 at medium
        /// and 0.109 at semibold.
        static let lineWidth = 0.085
        static let symbolWeight = Font.Weight.regular
        /// The track the ring fills along as it downloads.
        static let trackOpacity = 0.3
        /// How big the poster's indicator is, and how far it sits from its top and trailing edges, clear
        /// of its rounded corner: 14 points from a 36-point one's, kept in proportion.
        static let posterDiameter: CGFloat = 30
        static let posterInset: CGFloat = 14 * posterDiameter / 36
        /// A dark disc behind it on a poster, reaching a little past the ring (3 points past a 36-point
        /// one, kept in proportion), and a soft shadow around it, so it reads over bright artwork.
        static let posterBackingOpacity = 0.3
        static let posterBackingOutset: CGFloat = 3 * posterDiameter / 36
        static let posterShadowOpacity = 0.35
        static let posterShadowRadius: CGFloat = 4
    }

    /// The middle of the ring's line, just inside the edge: whole, or clockwise from the top as far as
    /// `progress` reaches, which animates.
    nonisolated struct Ring: Shape {
        var progress = 1.0

        var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        func path(in rect: CGRect) -> Path {
            let reach = min(max(progress, 0), 1)
            guard reach > 0 else { return Path() }
            var path = Path()
            // Angles grow clockwise on the screen, whose y grows downward.
            path.addArc(
                center: CGPoint(x: rect.midX, y: rect.midY),
                radius: Self.radius(width: min(rect.width, rect.height)),
                startAngle: .degrees(-90),
                endAngle: .degrees(-90 + 360 * reach),
                clockwise: false
            )
            return path
        }

        static func radius(width: CGFloat) -> CGFloat {
            (width - width * Metrics.lineWidth) / 2
        }
    }
}

#if DEBUG
#Preview {
    let indicators: [MediaRequestIndicator] = [.requestable, .requested, .approved(progress: 0), .approved(progress: 0.4)]
    VStack(spacing: 60) {
        HStack(spacing: 60) {
            ForEach(indicators, id: \.self) { indicator in
                MediaRequestIndicatorView(indicator)
                    .frame(width: 120, height: 120)
            }
        }
        .foregroundStyle(.white)
        // As a poster's top trailing corner draws them.
        HStack(spacing: 60) {
            ForEach(indicators, id: \.self) { indicator in
                LinearGradient(colors: [.orange, .yellow], startPoint: .top, endPoint: .bottom)
                    .frame(width: 250, height: 375)
                    .overlay(alignment: .topTrailing) { MediaRequestIndicatorView(indicator).overArtwork() }
                    .clipShape(.rect(cornerRadius: 16))
            }
        }
    }
    .padding(60)
    .background(.black)
}
#endif
