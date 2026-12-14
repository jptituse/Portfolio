import PortfolioSharedUI
import SwiftUI

/// The transport bar's scrubber, as the system player's: a capsule filled as far as playback has got,
/// which grows a little while it's dragged, and on a Mac, inside the glass bar, a white knob at the
/// spot, as the system's player has. Dragging along it, or tapping or clicking it, picks a spot
/// (`PlayerControlsViewModel.beginScrubbing(at:)`), and over it, centered on the spot within the bar's
/// ends, the server's picture of the spot shows (`PlayerViewModel.scrubPreview`) with its time, where
/// the server has trickplay pictures, as the system's thumbnails do. Letting go plays from the spot, or
/// moves playback there if it was paused; a drag the system cancels puts the spot back.
struct PlayerScrubberView: View {
    let controls: PlayerControlsViewModel

    /// How wide the bar is, for where a drag is along it.
    @State private var width: CGFloat = 0
    /// Whether a drag is under way, which the system can cancel without ending it.
    @GestureState private var isPressing = false

    var body: some View {
        let player = controls.player
        let height = controls.isDragging ? Metrics.draggingHeight : Metrics.height
        ZStack(alignment: .leading) {
            Rectangle()
                .fill(.white.opacity(Metrics.trackOpacity))
            Rectangle()
                .fill(.white)
                .frame(width: width * player.progress)
        }
        .frame(height: height)
        #if os(iOS)
        .background(.ultraThinMaterial)
        #endif
        .clipShape(.capsule)
        #if os(macOS)
        .overlay(alignment: .leading) { knob(at: width * player.progress) }
        #endif
        .frame(height: Metrics.hitHeight)
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .gesture(drag)
        .overlay(alignment: .bottomLeading) {
            if player.isScrubbing {
                preview(image: player.scrubPreview, time: player.elapsedLabel)
                    .transition(.opacity)
            }
        }
        .animation(Metrics.resizing, value: controls.isDragging)
        .animation(Metrics.previewFade, value: player.isScrubbing)
        .onChange(of: isPressing) { _, isPressing in
            guard !isPressing else { return }
            // A drag the system cancels never ends: once one that ended has, on the next turn, a drag
            // still under way was cancelled, and its spot goes back.
            Task { controls.cancelScrubbing() }
        }
        .accessibilityElement()
        .accessibilityLabel("Playback Position")
        .accessibilityValue("\(player.elapsedLabel), \(player.remainingLabel)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: player.skip(.forward)
            case .decrement: player.skip(.back)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("player.scrubber")
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isPressing) { _, isPressing, _ in isPressing = true }
            .onChanged { value in
                let fraction = width > 0 ? min(1, max(0, value.location.x / width)) : 0
                if controls.isDragging {
                    controls.scrub(to: fraction)
                } else {
                    controls.beginScrubbing(at: fraction)
                }
            }
            .onEnded { _ in controls.endScrubbing() }
    }

    #if os(macOS)
    /// The knob at the spot, growing a little while it's dragged as the bar does.
    private func knob(at spot: CGFloat) -> some View {
        let diameter = controls.isDragging ? Metrics.draggingKnobDiameter : Metrics.knobDiameter
        return Circle()
            .fill(.white)
            .frame(width: diameter, height: diameter)
            .shadow(color: .black.opacity(Metrics.knobShadowOpacity), radius: Metrics.knobShadowRadius, y: 1)
            .offset(x: min(max(spot - diameter / 2, -diameter / 2), width - diameter / 2))
            .allowsHitTesting(false)
    }
    #endif

    /// The server's picture of the spot, if it has one, with the spot's time, above the bar over the
    /// spot, kept within its ends.
    private func preview(image: CGImage?, time: String) -> some View {
        let previewWidth = image == nil ? Metrics.timeOnlyWidth : Metrics.previewWidth
        let spot = width * controls.player.progress
        let leading = min(max(spot - previewWidth / 2, 0), max(0, width - previewWidth))
        return VStack(spacing: Metrics.previewSpacing) {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(.rect(cornerRadius: Metrics.previewCornerRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Metrics.previewCornerRadius, style: .continuous)
                            .strokeBorder(.white.opacity(Metrics.previewBorderOpacity), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(Metrics.previewShadowOpacity), radius: Metrics.previewShadowRadius)
            }
            Text(time)
                .font(.app(.caption).bold())
                .monospacedDigit()
                .padding(.horizontal, Metrics.timePadding)
                .padding(.vertical, Metrics.timePadding / 2)
                .glassEffect(.regular, in: .capsule)
        }
        .frame(width: previewWidth)
        .offset(x: leading, y: -Metrics.previewRaise)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension PlayerScrubberView {
    struct Metrics {
        /// The bar, and the bar while it's dragged, as the system player's grows under a finger; on a
        /// Mac thinner, under a knob (mine).
        #if os(macOS)
        static let height: CGFloat = 5
        static let draggingHeight: CGFloat = 7
        static let knobDiameter: CGFloat = 14
        static let draggingKnobDiameter: CGFloat = 17
        static let knobShadowOpacity = 0.3
        static let knobShadowRadius: CGFloat = 2
        #else
        static let height: CGFloat = 6
        static let draggingHeight: CGFloat = 12
        #endif
        /// The room around the bar a finger or the pointer can grab it in.
        static let hitHeight: CGFloat = 28
        /// How far above the bar's room the picture of the spot sits: on a Mac, clear of the glass bar
        /// it's in (`PlayerControlsView.Metrics.barHeight`).
        static var previewRaise: CGFloat {
            #if os(macOS)
            (PlayerControlsView.Metrics.barHeight + hitHeight) / 2 + previewSpacing
            #else
            hitHeight
            #endif
        }
        static let trackOpacity = 0.3
        static var resizing: Animation { .smooth(duration: 0.2) }
        static var previewFade: Animation { .easeInOut(duration: 0.15) }
        /// The server's picture of the spot, as wide as the system player's thumbnails on a phone.
        static let previewWidth: CGFloat = 200
        static let timeOnlyWidth: CGFloat = 80
        static let previewSpacing: CGFloat = 6
        static let previewCornerRadius: CGFloat = 10
        static let previewBorderOpacity = 0.25
        static let previewShadowOpacity = 0.4
        static let previewShadowRadius: CGFloat = 10
        static let timePadding: CGFloat = 8
    }
}
