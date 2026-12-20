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
/// **A poster draws it on glass** (`onGlass(diameter:isInteractive:)`): a plain plus or binoculars, or the ring,
/// white, on a disc of glass (the owner's asks: "not be just the sf symbol and change to be plus without
/// circle and have a glass background", then "give the binoculars and the ring glass too"), where a
/// Request button still draws the symbols in their rings beside its title.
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

    /// As a poster draws it: white, on a disc of glass `diameter` across (the owner's asks), which reacts
    /// to being pressed where it's a button of its own (`isInteractive`): the plain symbol
    /// (`MediaRequestIndicator.posterSymbolName`), or the ring, inside the glass. It's that size whatever
    /// it's offered, so no poster can squash it (the owner saw some do). Their sizes and weight are mine.
    public func onGlass(diameter: CGFloat, isInteractive: Bool = false) -> some View {
        glassContent(width: diameter)
            .foregroundStyle(.white)
            .frame(width: diameter, height: diameter)
            #if os(visionOS)
            .glassBackgroundEffect(in: .circle)
            #else
            .glassEffect(isInteractive ? Glass.regular.interactive() : Glass.regular, in: .circle)
            #endif
            .fixedSize()
            .accessibilityHidden(true)
    }

    /// What the glass holds, for glass `width` across.
    @ViewBuilder private func glassContent(width: CGFloat) -> some View {
        if let symbol = indicator.posterSymbolName {
            Image(systemName: symbol)
                .font(.system(size: width * Metrics.glassSymbolShare(of: indicator), weight: Metrics.glassSymbolWeight))
        } else if case .approved(let progress) = indicator {
            let ringWidth = width * Metrics.glassRingShare
            let line = StrokeStyle(lineWidth: ringWidth * Metrics.glassRingLine, lineCap: .round, lineJoin: .round)
            ZStack {
                Ring(lineWidthShare: Metrics.glassRingLine).stroke(style: line)
                    .opacity(Metrics.trackOpacity)
                Ring(progress: progress, lineWidthShare: Metrics.glassRingLine).stroke(style: line)
            }
            .frame(width: ringWidth, height: ringWidth)
        }
    }

    /// As a poster's top trailing corner draws it: on glass, inset from the corner.
    func overArtwork() -> some View {
        onGlass(diameter: Metrics.posterDiameter)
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
        /// How big the poster's glass is, and how far it sits from its top and trailing edges, clear of
        /// its rounded corner: where the dark disc it took the place of was, 30 points with 2.5 more a
        /// side, 11.7 in from the corner less those 2.5.
        static let posterDiameter: CGFloat = 35
        static let posterInset: CGFloat = 9
        /// The symbols on glass, as a share of the glass's width, the binoculars a little smaller, being
        /// wider, and their weight; the ring as a share of the glass's width, and its line as a share of
        /// the ring's.
        static func glassSymbolShare(of indicator: MediaRequestIndicator) -> Double {
            indicator == .requested ? 0.4 : 0.46
        }
        static let glassSymbolWeight = Font.Weight.semibold
        static let glassRingShare = 0.56
        static let glassRingLine = 0.14
    }

    /// The middle of the ring's line, just inside the edge: whole, or clockwise from the top as far as
    /// `progress` reaches, which animates.
    nonisolated struct Ring: Shape {
        var progress = 1.0
        /// Its line, as a share of its width, for the middle of the line to sit just inside its edge.
        var lineWidthShare = Metrics.lineWidth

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
                radius: Self.radius(width: min(rect.width, rect.height), lineWidthShare: lineWidthShare),
                startAngle: .degrees(-90),
                endAngle: .degrees(-90 + 360 * reach),
                clockwise: false
            )
            return path
        }

        static func radius(width: CGFloat, lineWidthShare: Double = Metrics.lineWidth) -> CGFloat {
            (width - width * lineWidthShare) / 2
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
