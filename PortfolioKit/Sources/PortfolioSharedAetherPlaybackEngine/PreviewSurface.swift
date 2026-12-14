import AetherEngine
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

#if canImport(UIKit)
typealias PlatformView = UIView
#elseif canImport(AppKit)
typealias PlatformView = NSView
#endif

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
    #if canImport(UIKit)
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
    #elseif canImport(AppKit)
    private struct Host: NSViewRepresentable {
        let view: AetherPlayerView

        func makeNSView(context: Context) -> Container {
            let container = Container()
            container.adopt(view)
            return container
        }

        func updateNSView(_ container: Container, context: Context) {
            // Not from a place that has taken it since.
            if view.superview == nil { container.adopt(view) }
        }

        static func dismantleNSView(_ container: Container, coordinator: ()) {
            container.release()
        }
    }
    #endif

    /// Holds the preview's one view, keeping it at the container's size.
    final class Container: PlatformView {
        private weak var hosted: AetherPlayerView?

        override init(frame: CGRect) {
            super.init(frame: frame)
            #if canImport(UIKit)
            backgroundColor = .clear
            isUserInteractionEnabled = false
            #endif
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

        #if canImport(UIKit)
        override func layoutSubviews() {
            super.layoutSubviews()
            fitHosted()
        }
        #elseif canImport(AppKit)
        override func layout() {
            super.layout()
            fitHosted()
        }

        /// Takes no clicks: what's under it does.
        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
        #endif

        private func fitHosted() {
            guard let hosted, hosted.superview === self, !bounds.isEmpty, hosted.frame != bounds else { return }
            hosted.frame = bounds
        }
    }
}
