import SwiftUI

/// A round button's symbol alone, in a square as tall as a line of the button's text, so every round
/// button among a card's or page's actions is as tall as Play beside it, whatever its symbol (the owner's
/// ask: "the i button in macos is smaller than the check button they should all be the same height").
/// A round button is as wide and as tall as its symbol, and draws its circle across the shorter: at a
/// Mac's extra large size, the "i" drew a 30-point circle and the checkmark a 33-point one, beside a
/// 36-point Play; in the square, each is 36 (28 large, 24 regular; measured off screen on a Mac). Its
/// title stays the button's, for accessibility and the pointer's help, as with `.iconOnly`.
struct RoundIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            LineSquare {
                // A line of the button's own text, which its style sizes by the control size.
                Text(verbatim: "X")
                    .hidden()
                    .accessibilityHidden(true)
                configuration.icon
            }
        }
        .labelStyle(.iconOnly)
    }

    /// Lays its content out in a square as tall as its first view, each view centered in it.
    private struct LineSquare: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let line = subviews.first?.sizeThatFits(.unspecified).height ?? 0
            return CGSize(width: line, height: line)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for subview in subviews {
                subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
            }
        }
    }
}

extension LabelStyle where Self == RoundIconLabelStyle {
    /// A round button's symbol alone, as tall as a line of its text.
    static var roundIcon: RoundIconLabelStyle { RoundIconLabelStyle() }
}
