import SwiftUI

/// The whole of what happens in what's playing, over the player, as the system player shows its Info
/// tab's overview on Select: in a glass panel in the middle of the dimmed screen, as tall as the text up
/// to `Metrics.height`, scrolling with Up and Down if it's longer than fits. Select or Menu closes it.
struct PlayerInfoOverviewView: View {
    let text: String
    var focus: FocusState<PlayerView.Focus?>.Binding
    let onClose: () -> Void

    @State private var position = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0
    /// How tall the text is, with its margins.
    @State private var contentHeight = Metrics.height

    var body: some View {
        ZStack {
            Color.black.opacity(Metrics.dimming)
            ScrollView {
                Text(text)
                    .font(Metrics.font)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Metrics.padding)
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { offset = $1 }
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentSize.height }) { contentHeight = $1 }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: Metrics.width, height: min(contentHeight, Metrics.height))
            .glassEffect(.regular, in: .rect(cornerRadius: Metrics.cornerRadius))
            .focusable()
            .focused(focus, equals: .overviewText)
            .onMoveCommand { direction in
                switch direction {
                case .up: withAnimation(Metrics.scrolling) { position.scrollTo(y: max(0, offset - Metrics.scrollStep)) }
                case .down: withAnimation(Metrics.scrolling) { position.scrollTo(y: offset + Metrics.scrollStep) }
                default: break
                }
            }
            .onTapGesture(perform: onClose)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("player.info.overviewText")
        }
        .ignoresSafeArea()
    }
}

extension PlayerInfoOverviewView {
    /// Measured from tvOS 27.2's AVKit player in the simulator, at 1080p points.
    struct Metrics {
        static let width: CGFloat = 820
        /// As tall as it gets.
        static let height: CGFloat = 440
        static let padding: CGFloat = 40
        static let cornerRadius: CGFloat = 28
        static var font: Font { .body }
        static let dimming = 0.5
        static let scrollStep: CGFloat = 150
        static var scrolling: Animation { .easeInOut(duration: 0.25) }
        /// How it fades in and out.
        static var fade: Animation { .easeInOut(duration: 0.24) }
    }
}
