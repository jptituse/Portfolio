import PortfolioSharedUI
import SwiftUI

/// The next episode's thumbnail, as an episode ends (Up Next): at the bottom trailing corner, where the
/// skip button shows, over the picture as it plays on (the owner's call, in place of the system player's
/// content proposal, whose picture shrinks into a frame beside its card). It's the next episode's still,
/// a little smaller than the scrubbing preview, its number and name over its bottom, which plays it, and
/// above it "UP NEXT" and the countdown, as AVKit's own card has them
/// (`AVStandardContentProposalViewController`: bold `caption2`, dimmed). Under its name, a bar empties
/// as it counts down, so the time left to choose it reads at a glance (the owner's ask).
///
/// It shows only while the controls are hidden, as the skip button does, and takes focus whenever it
/// shows, lifting with the system's highlight as a focused poster does, so it reads as chosen: Select
/// plays it. It fades in and out inside its button, never faded around it, since a button faded out
/// entirely never takes focus, even once it shows.
struct PlayerUpNextView: View {
    let viewModel: UpNextViewModel
    /// Whether it shows: while the controls are hidden, until it moves on, when it fades with the
    /// picture.
    let isShown: Bool
    var focus: FocusState<PlayerView.Focus?>.Binding
    let onPlay: () -> Void

    @Environment(\.hidesSpoilers) private var hidesSpoilers

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.headingSpacing) {
            heading
                .animation(PlayerSkipButtonView.Metrics.fade) { $0.opacity(isShown ? 1 : 0) }
            Button(action: onPlay) {
                still
            }
            .buttonStyle(StillButtonStyle(isShown: isShown))
            .disabled(!isShown)
            .focused(focus, equals: .upNext)
            .accessibilityIdentifier("player.upNext")
            .accessibilityLabel(viewModel.accessibilityLabel)
            .accessibilityValue(viewModel.countdownLabel ?? "")
        }
        .padding(.trailing, PlayerSkipButtonView.Metrics.trailingInset)
        .padding(.bottom, PlayerSkipButtonView.Metrics.bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }

    /// "UP NEXT  00:08", or "STILL WATCHING?".
    private var heading: some View {
        HStack(spacing: Metrics.headingGap) {
            Text(viewModel.heading)
                .foregroundStyle(Metrics.headingColor)
            if let countdown = viewModel.countdownLabel {
                Text(countdown)
                    .monospacedDigit()
                    .foregroundStyle(Metrics.countdownColor)
                    // Each second changes in place.
                    .contentTransition(.identity)
            }
        }
        .font(Metrics.headingFont)
        .shadow(color: .black.opacity(Metrics.textShadowOpacity), radius: Metrics.textShadowRadius)
        .accessibilityHidden(true)
    }

    /// The still, blurred for Spoiler Protection, with "S1, E6 · The You You Are" over its bottom.
    private var still: some View {
        RemoteImageView(url: viewModel.stillURL, priority: .high) { image in
            image
                .resizable()
                .scaledToFill()
                .blur(radius: viewModel.isSpoiler(hidingSpoilers: hidesSpoilers) ? MediaCardView.Metrics.spoilerBlur : 0, opaque: true)
        } placeholder: {
            ImagePlaceholderView()
        }
        .frame(width: Metrics.stillSize.width, height: Metrics.stillSize.height)
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: Metrics.barSpacing) {
                Text(viewModel.title)
                    .font(Metrics.titleFont)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let run = viewModel.run {
                    CountdownBar(run: run)
                }
            }
            .padding(.horizontal, Metrics.titleInset)
            .padding(.bottom, Metrics.titleInset)
            .padding(.top, Metrics.scrimHeight)
            .frame(width: Metrics.stillSize.width, alignment: .leading)
            .background {
                LinearGradient(colors: [.clear, .black.opacity(Metrics.scrimOpacity)], startPoint: .top, endPoint: .bottom)
            }
            .accessibilityHidden(true)
        }
        .clipShape(.rect(cornerRadius: Metrics.cornerRadius))
        .contentShape(.hoverEffect, .rect(cornerRadius: Metrics.cornerRadius))
        .hoverEffect(.highlight)
    }
}

extension PlayerUpNextView {
    /// How much of the countdown is left: a bar as Continue Watching's, emptying from where the run
    /// starts to nothing over its length, on a linear curve, as time passes. Each run starts it afresh.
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

    /// The still as it is, the system's highlight lifting it with focus (`hoverEffect(.highlight)`),
    /// hidden inside the button as it shows or goes.
    struct StillButtonStyle: ButtonStyle {
        let isShown: Bool

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .animation(PlayerSkipButtonView.Metrics.fade) { $0.opacity(isShown ? 1 : 0) }
        }
    }
}
