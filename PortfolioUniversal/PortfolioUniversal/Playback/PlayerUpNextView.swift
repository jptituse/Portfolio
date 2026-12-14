import PortfolioSharedUI
import SwiftUI

/// The next episode's thumbnail, as an episode ends (Up Next), at the bottom trailing corner where the
/// skip button shows, as on the TV: "UP NEXT" and the countdown over the next episode's still, its number
/// and name over the still's bottom on a gradient, with a bar under them emptying as it counts down.
/// Tapping or clicking it plays the next episode. It shows while the controls are hidden
/// (`PlayerViewModel.showsUpNext`), counting down only then, as the shared player has it; the info
/// panel's Up Next tab plays it too. Spoiler Protection blurs an unwatched still.
struct PlayerUpNextView: View {
    let viewModel: UpNextViewModel
    let onPlay: () -> Void

    @Environment(\.hidesSpoilers) private var hidesSpoilers

    var body: some View {
        VStack(alignment: .trailing, spacing: Metrics.headingSpacing) {
            heading
            Button(action: onPlay) {
                still
            }
            .buttonStyle(.plain)
            .pointerLift(in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
            .accessibilityIdentifier("player.upNext")
            .accessibilityLabel(viewModel.accessibilityLabel)
            .accessibilityValue(viewModel.countdownLabel ?? "")
        }
    }

    /// "UP NEXT  00:08", or "STILL WATCHING?".
    private var heading: some View {
        HStack(spacing: Metrics.headingGap) {
            Text(viewModel.heading)
            if let countdown = viewModel.countdownLabel {
                Text(countdown)
                    .monospacedDigit()
                    // Each second changes in place.
                    .contentTransition(.identity)
            }
        }
        .font(.app(.caption).bold())
        .foregroundStyle(.white.opacity(Metrics.headingOpacity))
        .shadow(color: .black.opacity(Metrics.shadowOpacity), radius: Metrics.shadowRadius)
        .accessibilityHidden(true)
    }

    private var still: some View {
        RemoteImageView(url: viewModel.stillURL, priority: .high) { image in
            image
                .resizable()
                .scaledToFill()
                .blur(radius: viewModel.isSpoiler(hidingSpoilers: hidesSpoilers) ? PlayerInfoDescriptionView.Metrics.spoilerBlur : 0, opaque: true)
        } placeholder: {
            ImagePlaceholderView()
        }
        .frame(width: Metrics.stillSize.width, height: Metrics.stillSize.height)
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: Metrics.barSpacing) {
                Text(viewModel.title)
                    .font(.app(.caption).bold())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let run = viewModel.run {
                    CountdownBar(run: run)
                }
            }
            .padding(Metrics.titleInset)
            .padding(.top, Metrics.scrimHeight)
            .frame(width: Metrics.stillSize.width, alignment: .leading)
            .background {
                LinearGradient(colors: [.clear, .black.opacity(Metrics.scrimOpacity)], startPoint: .top, endPoint: .bottom)
            }
            .accessibilityHidden(true)
        }
        .clipShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
        .contentShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
    }
}

extension PlayerUpNextView {
    /// How much of the countdown is left: a bar emptying from where the run starts to nothing over its
    /// length, on a linear curve, as time passes. Each run starts it afresh.
    struct CountdownBar: View {
        let run: UpNextViewModel.Run

        @State private var shareLeft: Double = 1

        var body: some View {
            Capsule()
                .fill(.white.opacity(Metrics.barTrackOpacity))
                .frame(height: Metrics.barHeight)
                .overlay {
                    Capsule()
                        .fill(.white)
                        // A scale, which moves nothing else as it changes.
                        .scaleEffect(x: shareLeft, anchor: .leading)
                }
                .accessibilityHidden(true)
                .onChange(of: run, initial: true) { _, run in
                    var start = Transaction()
                    start.disablesAnimations = true
                    withTransaction(start) { shareLeft = run.shareLeft }
                    withAnimation(.linear(duration: run.length / .seconds(1))) { shareLeft = 0 }
                }
        }
    }

    struct Metrics {
        /// Smaller than the scrubbing preview, as on the TV, where the owner asked for it no larger.
        static let stillSize = CGSize(width: 240, height: 135)
        static let cornerRadius: CGFloat = 12
        static let headingSpacing: CGFloat = 8
        static let headingGap: CGFloat = 8
        static let headingOpacity = 0.8
        static let shadowOpacity = 0.5
        static let shadowRadius: CGFloat = 6
        static let titleInset: CGFloat = 10
        static let scrimHeight: CGFloat = 28
        static let scrimOpacity = 0.7
        static let barSpacing: CGFloat = 6
        static let barHeight: CGFloat = 4
        static let barTrackOpacity = 0.35
        /// The picture fading away as the next episode is chosen, and the next one's fading in, as on
        /// the TV, after AVKit's.
        static var pictureLeaves: Animation { .timingCurve(0.42, 0, 0.58, 1, duration: 0.5) }
        static let pictureGone = Duration.milliseconds(500)
        static var pictureArrives: Animation { .timingCurve(0.42, 0, 0.58, 1, duration: 0.5).delay(0.25) }
    }
}
