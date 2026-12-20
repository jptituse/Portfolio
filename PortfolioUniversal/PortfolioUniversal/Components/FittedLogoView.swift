import PortfolioSharedUI
import SwiftUI

/// A logo laid out as big as it's drawn: as much of the window as any other logo in the same place,
/// whatever its shape (`fit`, the owner's ask: "make sure all logos cover the same area on the screen"),
/// within `maxSize` and the width offered, so what's around it sits as far from the logo itself whatever
/// its shape, not from a box it's fitted in (an item page's top and Home's banner, under their event's
/// capsule; a collection's row on Home, between its section's top and its posters). Without `fit`, it's
/// as big as fits `maxSize`. Its shape is read from the picture, in memory already or as it loads; until
/// then it's laid out as a logo of `LogoFit.typicalAspectRatio`, or as the whole box without `fit`, its
/// picture placed in it by `alignment`.
struct FittedLogoView: View {
    let url: URL
    var fit: LogoFit?
    let maxSize: CGSize
    var alignment: Alignment = .bottom
    var priority: ImagePriority = .normal
    @State private var aspectRatio: CGFloat?

    var body: some View {
        let ratio = aspectRatio ?? Self.aspectRatio(of: ImagePipeline.shared.cachedImage(for: url))
        FittedLogoLayout(aspectRatio: ratio, fit: fit, maxSize: maxSize) {
            RemoteImageView(url: url, alignment: alignment, priority: priority) { image in
                image
                    .resizable()
                    .scaledToFit()
            } placeholder: {
                Color.clear
            }
        }
        .task(id: url) {
            aspectRatio = nil
            aspectRatio = Self.aspectRatio(of: try? await ImagePipeline.shared.image(for: url, priority: priority))
        }
    }

    private static func aspectRatio(of image: CGImage?) -> CGFloat? {
        guard let image, image.height > 0 else { return nil }
        return CGFloat(image.width) / CGFloat(image.height)
    }
}

/// Lays out a logo of `aspectRatio` as big as it's drawn, by `fit` within `maxSize` and the width offered,
/// or without it as big as fits them, or as the whole box where its shape isn't known yet.
struct FittedLogoLayout: Layout {
    let aspectRatio: CGFloat?
    var fit: LogoFit?
    let maxSize: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        Self.size(ofAspectRatio: aspectRatio, fit: fit, maxSize: maxSize, offeredWidth: proposal.width)
    }

    /// A logo of `aspectRatio` by `fit` within `maxSize` and the width offered, or without it as big as
    /// fits them.
    static func size(ofAspectRatio aspectRatio: CGFloat?, fit: LogoFit?, maxSize: CGSize, offeredWidth: CGFloat?) -> CGSize {
        let box = CGSize(width: min(offeredWidth ?? maxSize.width, maxSize.width), height: maxSize.height)
        if let fit {
            return fit.size(forAspectRatio: aspectRatio, within: box)
        }
        return size(ofAspectRatio: aspectRatio, fittingIn: box)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }

    /// A picture of `aspectRatio` fitted in `box`, or the box where its shape isn't known.
    static func size(ofAspectRatio aspectRatio: CGFloat?, fittingIn box: CGSize) -> CGSize {
        let box = CGSize(width: max(box.width, 0), height: max(box.height, 0))
        guard let aspectRatio, aspectRatio > 0, box.width > 0, box.height > 0 else { return box }
        return aspectRatio > box.width / box.height
            ? CGSize(width: box.width, height: box.width / aspectRatio)
            : CGSize(width: box.height * aspectRatio, height: box.height)
    }
}
