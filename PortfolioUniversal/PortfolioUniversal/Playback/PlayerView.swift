import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// The player: the picture and its subtitles, and controls over them.
struct PlayerView: View {
    let player: PlayerViewModel
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()
            player.surface
                .ignoresSafeArea()
            player.subtitles
                .ignoresSafeArea()
                .allowsHitTesting(false)
            // FIXME: The system player's transport bar, menus, info panel, skip button and Up Next, for
            // touch, pointer and keyboard (#104).
            controls
        }
        .onAppear(perform: player.start)
        .onChange(of: player.hasEnded) { _, hasEnded in
            if hasEnded { close() }
        }
        .onChange(of: player.isStopRequested) { _, isStopRequested in
            if isStopRequested { close() }
        }
    }

    private var controls: some View {
        VStack {
            HStack {
                Button("Done", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .keyboardShortcut(.cancelAction)
                Spacer()
            }
            Spacer()
            VStack(alignment: .leading, spacing: Metrics.spacing) {
                if let subtitle = player.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(player.title)
                    .font(.title2)
                    .bold()
                ProgressView(value: player.progress)
                HStack {
                    Button(player.isPaused ? "Play" : "Pause", systemImage: player.isPaused ? "play.fill" : "pause.fill", action: player.togglePlayPause)
                        .labelStyle(.iconOnly)
                        .keyboardShortcut(.space, modifiers: [])
                    Text(player.elapsedLabel)
                    Spacer()
                    Text(player.remainingLabel)
                }
                .font(.caption)
                .monospacedDigit()
            }
            .padding()
            .background(.ultraThinMaterial, in: .rect(cornerRadius: Metrics.cornerRadius))
        }
        .padding()
        .buttonStyle(.borderless)
        .foregroundStyle(.white)
    }
}

extension PlayerView {
    struct Metrics {
        static let spacing: CGFloat = 8
        static let cornerRadius: CGFloat = 20
    }
}
