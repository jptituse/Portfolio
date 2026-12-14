import PortfolioSharedUI
import SwiftUI

/// Someone in an item's cast and crew: their picture in a circle, their name, and the character they play
/// or their part ("Director"). Clicking or tapping them opens their page where there's one to open
/// (`onSelect`): a title beyond the server credits people the server may not have.
struct MediaDetailPersonView: View {
    let name: String
    let role: String?
    let pictureURL: URL?
    var onSelect: (() -> Void)?

    var body: some View {
        if let onSelect {
            Button(action: onSelect) { label(lifts: true) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
        } else {
            label(lifts: false)
                .accessibilityElement(children: .combine)
        }
    }

    private func label(lifts: Bool) -> some View {
        VStack(spacing: Metrics.textSpacing) {
            PersonPictureView(name: name, url: pictureURL)
                .frame(width: Metrics.size, height: Metrics.size)
                .modifier(Lift(isOn: lifts))
                .padding(.bottom, Metrics.pictureSpacing)
            Text(name)
                .font(.app(.subheadline))
            if let role {
                Text(role)
                    .font(.app(.caption))
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .frame(width: Metrics.size + Metrics.textOverhang * 2)
    }
}

extension MediaDetailPersonView {
    /// Lifts the picture under the pointer, only where it opens a page.
    struct Lift: ViewModifier {
        let isOn: Bool

        func body(content: Content) -> some View {
            if isOn {
                content.pointerLift(in: .circle)
            } else {
                content
            }
        }
    }

    struct Metrics {
        static var size: CGFloat {
            #if os(macOS)
            104
            #else
            88
            #endif
        }
        static let pictureSpacing: CGFloat = 6
        static let textSpacing: CGFloat = 2
        /// How far a name can reach past the circle's sides before it's cut short.
        static let textOverhang: CGFloat = 8
    }
}
