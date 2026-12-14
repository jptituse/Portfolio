import SwiftUI

/// The skip button, such as "Skip Intro", while playback is in a segment whose kind offers one, at the
/// bottom trailing corner as the system player's contextual actions are: a glass capsule, which plays
/// from the segment's end. It shows on its own while the controls are hidden, going after a few seconds
/// and coming back each time they hide (`PlayerViewModel.showsSkipButton`), and above the transport bar
/// with the controls up, for the whole segment (`showsSkipInControls`): there are no info panel tabs on
/// the title's line here for it to wait among, as it does on the TV.
struct PlayerSkipButtonView: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.app(.headline))
                .lineLimit(1)
                .padding(.horizontal, Metrics.horizontalPadding)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .accessibilityIdentifier("player.skip")
    }
}

extension PlayerSkipButtonView {
    struct Metrics {
        static let horizontalPadding: CGFloat = 8
    }
}
