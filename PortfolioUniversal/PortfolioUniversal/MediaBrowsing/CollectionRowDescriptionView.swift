import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// What a collection's row on Home says of the collection, before its posters (#107), as the TV's does:
/// its logo, else its name, what it holds and when, and its overview, those two see-through over the
/// collection's backdrop (`vibrant(opacity:)`; the owner's ask: "Make the description on collection rows
/// translucent"). Its logo or name fills its width (`TitleFit`; the owner's ask: "The title should occupy
/// the entire width available to it"), never taller than `Metrics.titleShare` of its row's posters, and
/// the rest grows a little with its width (`textScale(forWidth:)`; the owner's asks: "the description
/// should scale with it", then "The description font is too big").
///
/// Above its posters, where the row is too narrow for it beside them (`ShelfView.CollectionPlacement`),
/// as on an iPhone upright, it's its logo or name alone, centered and bigger (the owner's ask: "make the
/// logo bigger and remove the description just show the logo centered and bigger"), never so tall that the
/// room left above it, between it and the posters and below the posters is under `Metrics.leastAboveGap`
/// each (`aboveTitleHeight(inRoom:)`; the owner's ask: "it should also have a max size that concerves a
/// decent amount of padding between posters and title"); what it holds is read out with it. Its logo
/// covers as much of the window as every collection's, whatever its shape (`logoFit`, a share of the
/// window, `Metrics.logoShare`; the owner's asks: "make sure all logos cover the same area on the screen",
/// "the logo area should also be proportional to the available screen space"), within that box, and is
/// laid out as big as it's drawn (`FittedLogoView`), so what's around it is measured from the logo, not
/// its box. Nothing in it can be selected or lit up by the pointer.
struct CollectionRowDescriptionView: View {
    let description: CollectionRowDescription
    let logoURL: URL?
    /// How wide it is.
    let width: CGFloat
    /// How tall its logo or name may be: `logoSize(forWidth:rowHeight:)`'s beside its posters, or
    /// `aboveTitleHeight(inRoom:)` above them.
    let titleHeight: CGFloat
    /// Whether it's above its posters rather than beside them: its logo or name alone, centered.
    var isAbovePosters = false
    /// How much of the window its logo covers, whatever its shape; without it, as big as fits its box.
    var logoFit: LogoFit?

    var body: some View {
        let scale = Self.textScale(forWidth: width)
        VStack(alignment: isAbovePosters ? .center : .leading, spacing: 0) {
            title
            if !isAbovePosters {
                Text(description.summary)
                    .font(.app(.subheadline, scaledBy: scale).weight(.medium))
                    .vibrant(opacity: Metrics.textOpacity)
                    .lineLimit(1)
                    .padding(.top, (Metrics.titleSpacing * scale).rounded())
                if let overview = description.overview {
                    Text(overview)
                        .font(.app(.callout, scaledBy: scale))
                        .lineSpacing((Metrics.overviewLineSpacing * scale).rounded())
                        .vibrant(opacity: Metrics.textOpacity)
                        .lineLimit(Metrics.overviewLineLimit)
                        .padding(.top, (Metrics.textSpacing * scale).rounded())
                }
            }
        }
        .frame(width: width, alignment: isAbovePosters ? .center : .leading)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isAbovePosters ? Text(description.summary) : Text(verbatim: ""))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("browse.collection")
    }

    @ViewBuilder private var title: some View {
        let logo = CGSize(width: width, height: titleHeight)
        let alignment: Alignment = isAbovePosters ? .bottom : .bottomLeading
        if let logoURL {
            FittedLogoView(url: logoURL, fit: logoFit, maxSize: logo, alignment: alignment)
            .accessibilityElement()
            .accessibilityLabel(description.name)
        } else {
            let fit = TitleFit(
                description.name,
                in: width,
                minimumSize: Self.minimumTitleSize,
                maximumHeight: logo.height
            )
            Text(fit.text)
                .font(.system(size: fit.size, weight: .bold))
                .multilineTextAlignment(isAbovePosters ? .center : .leading)
                .lineLimit(fit.wraps ? Metrics.wrappedTitleLineLimit : fit.lines.count)
                .minimumScaleFactor(Metrics.titleShrinkLimit)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The box its logo fits in beside its posters, and its name's lines stay within: as wide as it is,
    /// and `Metrics.titleShare` of its row's posters' height.
    static func logoSize(forWidth width: CGFloat, rowHeight: CGFloat) -> CGSize {
        CGSize(width: width, height: (rowHeight * Metrics.titleShare).rounded())
    }

    /// How tall its logo or name may be above its posters, with `room` of its section left by the posters,
    /// which the logo or name and the three equal gaps around them share (`ShelfView`): no more than
    /// `Metrics.aboveTitleShare` of it, nor so much that each gap is under `Metrics.leastAboveGap`, but at
    /// least `Metrics.leastAboveTitleShare` of it, on a section too short for that.
    static func aboveTitleHeight(inRoom room: CGFloat) -> CGFloat {
        let room = max(room, 0)
        let most = min(room - 3 * Metrics.leastAboveGap, room * Metrics.aboveTitleShare)
        return max(most, room * Metrics.leastAboveTitleShare).rounded()
    }

    /// How much larger than the app's own its summary and overview are, in a description `width` wide:
    /// in proportion to its width past `Metrics.textScaleWidth`, up to `Metrics.maximumTextScale` (mine).
    static func textScale(forWidth width: CGFloat) -> CGFloat {
        min(max(width / Metrics.textScaleWidth, 1), Metrics.maximumTextScale)
    }

    /// Its name never smaller than a large title.
    private static var minimumTitleSize: CGFloat {
        #if os(macOS)
        Metrics.macMinimumTitleSize
        #else
        UIFont.preferredFont(forTextStyle: .largeTitle).pointSize
        #endif
    }
}

extension CollectionRowDescriptionView {
    /// Mine.
    struct Metrics {
        /// Between its title and what it holds, and between that and its overview, and between its
        /// overview's lines, each grown with its text: roomier at the owner's asks ("relax the spacing and
        /// linespacing of the description", then "Relax the spacing and line height even further on
        /// collection rows"), from 8 between each and the font's own line spacing, then 20, 14 and 6.
        static let titleSpacing: CGFloat = 28
        static let textSpacing: CGFloat = 20
        static let overviewLineSpacing: CGFloat = 9
        static let overviewLineLimit = 4
        /// How much of the window its logo covers: 11%, a logo 4 times as wide as it's tall 662 by 165 in
        /// an iPad's window on its side, where the description's width stops it at about 575. It was 8%
        /// (mine), 568 by 142 there, about the most it was fitted in before, and grew as every logo did (the
        /// owner's ask: "make logos a bit larger in general for all cases").
        static let logoShare: CGFloat = 0.11
        /// How much of its row's posters' height its logo or name takes at the most beside them: half,
        /// from 0.4 (the owner's ask: "on the side the logo can be a bit bigger").
        static let titleShare: CGFloat = 0.5
        /// Above its posters, how much of the room the posters leave its logo or name takes at the most,
        /// how far it stays from its section's top and from the posters at the least, and the least of the
        /// room it takes.
        static let aboveTitleShare: CGFloat = 0.4
        static let leastAboveGap: CGFloat = 40
        static let leastAboveTitleShare: CGFloat = 0.25
        /// How much white its summary and overview have, see-through over the backdrop.
        static let textOpacity = 0.6
        /// A name too long for two lines wraps on up to three at a large title's size.
        static let wrappedTitleLineLimit = 3
        /// How far SwiftUI may shrink a fitted name, should it set it a hair wider than measured.
        static let titleShrinkLimit: CGFloat = 0.8
        /// The width at which its text is the app's own size, growing in proportion past it, up to a
        /// quarter larger: from 320 and twice, which the owner found too big.
        static let textScaleWidth: CGFloat = 480
        static let maximumTextScale: CGFloat = 1.25
        /// A Mac's large title (`Font.app(_:)`).
        static let macMinimumTitleSize: CGFloat = 36
    }
}

#if DEBUG
#Preview {
    CollectionRowDescriptionView(description: CollectionRowDescription(.sampleCollection)!, logoURL: nil, width: 400, titleHeight: 200)
        .padding()
}
#endif
