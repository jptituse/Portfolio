import SwiftUI

/// The skip button, such as "Skip Intro", while playback is in a segment whose kind offers one: the
/// system player's contextual action (`AVPlayerViewController.contextualActions`), measured from tvOS
/// 27.2's AVKit in the simulator (layout from `recursiveDescription`, its font from its label, motion from
/// logging each `CALayer` animation and 60 fps recordings).
///
/// It sits at the bottom trailing corner, 95 points in from the screen's trailing edge and 60 up from its
/// bottom, and shows only while the controls are hidden, which `PlayerView` sees to: it fades in as they
/// hide and out as they show. It has focus whenever it shows, so Select skips. Arriving with the controls
/// already hidden, it shows at once; going, it fades. With the controls up, the same skip waits at the
/// end of the info panel's tabs instead (`PlayerInfoPanelView`).
///
/// It's a glass capsule, white with focus as the system's buttons are, its bold body text 30 points in
/// from its ends, at least `Metrics.minimumWidth` wide and at most `Metrics.maximumWidth`, its name cut
/// short past that. It hides inside itself, never faded out around the button, which then never takes
/// focus, even once it shows.
struct PlayerSkipButtonView: View {
    let title: String
    /// Whether it shows. Hidden, it can't take focus.
    let isShown: Bool
    var focus: FocusState<PlayerView.Focus?>.Binding
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(SkipButtonStyle(isShown: isShown))
            .disabled(!isShown)
            .focused(focus, equals: .skipButton)
            .accessibilityIdentifier("player.skip")
            // As wide as it gets: its name, narrower, cut short.
            .frame(maxWidth: Metrics.maximumWidth, alignment: .trailing)
    }
}

extension PlayerSkipButtonView {
    struct SkipButtonStyle: ButtonStyle {
        let isShown: Bool

        func makeBody(configuration: Configuration) -> some View {
            SkipLabel(label: configuration.label, isPressed: configuration.isPressed, isShown: isShown)
        }
    }

    /// The button as the system draws its own: glass, and white with dark text with focus, the capsule
    /// growing `Metrics.focusGrowth` past its edges and the name with it, over a soft shadow.
    ///
    /// It looks focused whenever it shows, since it has focus then: so it's drawn from its first frame,
    /// as the system's is, rather than as glass for a frame until focus has moved to it.
    struct SkipLabel<Label: View>: View {
        let label: Label
        let isPressed: Bool
        let isShown: Bool
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            let looksFocused = isFocused || isShown
            // Read here, as the scales are worked out where SwiftUI draws, off the main actor.
            let growth = Metrics.focusGrowth
            return label
                .foregroundStyle(.white)
                // Dark over the white, with focus, fading as the white does.
                .overlay {
                    label
                        .foregroundStyle(Metrics.focusedTextColor)
                        .animation(Metrics.focusMotion) { $0.opacity(looksFocused ? 1 : 0) }
                        .accessibilityHidden(true)
                }
                .font(Metrics.font)
                .lineLimit(1)
                .padding(.horizontal, Metrics.padding)
                .frame(minWidth: Metrics.minimumWidth)
                .frame(height: Metrics.height)
                // The name grows with the capsule, in proportion, as the system's does.
                .animation(Metrics.focusMotion) { content in
                    content.visualEffect { content, proxy in
                        content.scaleEffect(looksFocused ? 1 + 2 * growth / max(proxy.size.width, 1) : 1)
                    }
                }
                .background {
                    ZStack {
                        Color.clear
                            .glassEffect(.regular, in: .capsule)
                        Capsule()
                            .fill(.white.opacity(Metrics.focusedFillOpacity))
                            .shadow(color: .black.opacity(Metrics.shadowOpacity), radius: Metrics.shadowRadius, y: Metrics.shadowOffset)
                            .animation(Metrics.focusMotion) { $0.opacity(looksFocused ? 1 : 0) }
                    }
                    // The same few points past it on every side.
                    .animation(Metrics.focusMotion) { content in
                        content.visualEffect { content, proxy in
                            content.scaleEffect(
                                x: looksFocused ? 1 + 2 * growth / max(proxy.size.width, 1) : 1,
                                y: looksFocused ? 1 + 2 * growth / max(proxy.size.height, 1) : 1
                            )
                        }
                    }
                }
                .animation(Metrics.focusMotion) { $0.scaleEffect(isPressed ? Metrics.pressedScale : 1) }
                .animation(Metrics.fade) { $0.opacity(isShown ? 1 : 0) }
        }
    }

    /// Measured from tvOS 27.2's AVKit, at 1080p points.
    struct Metrics {
        /// From the screen's trailing edge and its bottom.
        static let trailingInset: CGFloat = 95
        static let bottomInset: CGFloat = 60
        static let height: CGFloat = 59
        static let minimumWidth: CGFloat = 217
        static let maximumWidth: CGFloat = 312
        /// From its ends to its name, at the least.
        static let padding: CGFloat = 30
        /// `UIFontTextStyleEmphasizedBody`: 29 points, bold.
        static var font: Font { .body.bold() }
        static let focusedTextColor = Color.black
        /// White at 90% over glass, with focus.
        static let focusedFillOpacity = 0.9
        static let focusGrowth: CGFloat = 4
        /// The focused shadow, fitted to AVKit's at 4K over gray: its layer's (opacity 0.3, radius 29.5,
        /// 25 down) drew darker and further in SwiftUI's terms. Before the lift's scale, which grows it
        /// with the capsule, 14% taller.
        static let shadowOpacity = 0.25
        static let shadowRadius: CGFloat = 20
        static let shadowOffset: CGFloat = 27
        /// Pressed, a little smaller.
        static let pressedScale: CGFloat = 0.973
        /// The system's lift, 0.12 s.
        static var focusMotion: Animation { .easeOut(duration: 0.12) }
        /// Coming and going with the controls, or going on its own: UIKit's default curve over 0.25 s.
        static var fade: Animation { .easeInOut(duration: 0.25) }
    }
}
