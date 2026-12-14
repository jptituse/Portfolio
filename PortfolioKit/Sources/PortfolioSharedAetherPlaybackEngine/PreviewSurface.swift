#if canImport(UIKit)
import AetherEngine
import SwiftUI
import UIKit

/// A preview's picture (`AetherPlaybackEngine.previewing()`): the one view of AetherEngine's the preview
/// engine has for its whole life, laid out once at a TV screen's size, 16:9, and scaled evenly about its
/// middle to cover whatever frame shows it, which crops it.
///
/// A trailer plays on as its card moves, so the frame showing it changes size on every frame of a
/// motion, and the card drawing it changes (a widened poster's, its row's open card's). AetherEngine's
/// own surface (`AetherPlayerSurface`) is a view per place it's drawn in, and lays its picture out from
/// that view's size: each new one began at no size, and each frame of a motion laid the picture out
/// again, which AVFoundation follows a little behind, so the picture grew out of a corner, stretched,
/// over AetherEngine's black. Here nothing is ever laid out again: the view moves into whichever place
/// shows it at the same size, and a scale, which the screen applies with the card's own frame in the
/// same update, fits it.
struct PreviewSurface: View {
    /// A TV's screen in points, whatever its resolution: the frame a full-screen card's or the banner's
    /// picture fills, which the smaller frames scale it down from.
    nonisolated static let size = CGSize(width: 1920, height: 1080)

    let view: AetherPlayerView

    var body: some View {
        Color.clear
            .overlay {
                Host(view: view)
                    .frame(width: Self.size.width, height: Self.size.height)
            }
            .visualEffect { content, proxy in
                content.scaleEffect(Self.coveringScale(for: proxy.size))
            }
            .clipped()
    }

    /// How much the picture is scaled to cover `frame` without stretching: the larger of the two
    /// ratios, so the other side runs past the frame, evenly both ways.
    nonisolated static func coveringScale(for frame: CGSize) -> CGFloat {
        max(frame.width / size.width, frame.height / size.height)
    }

    /// Puts the view into a place it's drawn in, taking it from where it was.
    private struct Host: UIViewRepresentable {
        let view: AetherPlayerView

        func makeUIView(context: Context) -> Container {
            let container = Container()
            container.adopt(view)
            return container
        }

        func updateUIView(_ container: Container, context: Context) {
            // Not from a place that has taken it since.
            if view.superview == nil { container.adopt(view) }
        }

        static func dismantleUIView(_ container: Container, coordinator: ()) {
            container.release()
        }
    }

    final class Container: UIView {
        private weak var hosted: AetherPlayerView?

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)
        }

        func adopt(_ view: AetherPlayerView) {
            hosted = view
            // At the size it has always had: a place starts out at no size, and its frame comes after.
            addSubview(view)
        }

        /// Lets go of the view, unless another place has taken it already.
        func release() {
            if let hosted, hosted.superview === self { hosted.removeFromSuperview() }
            hosted = nil
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let hosted, hosted.superview === self, !bounds.isEmpty, hosted.frame != bounds else { return }
            hosted.frame = bounds
        }
    }
}
#endif
