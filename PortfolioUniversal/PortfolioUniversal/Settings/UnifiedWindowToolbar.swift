#if os(macOS)
import AppKit
import SwiftUI

/// Gives the window it's in a unified toolbar, its title and the back button of the menu showing at its
/// leading edge, as System Settings has them. A Settings window's own style (`.preference`) centers both,
/// the button under the title (the owner saw it), and the scene's `windowToolbarStyle(_:)` leaves a
/// Settings window as it is (measured). It draws nothing.
struct UnifiedWindowToolbar: NSViewRepresentable {
    func makeNSView(context: Context) -> StylingView {
        StylingView()
    }

    func updateNSView(_ view: StylingView, context: Context) {}

    final class StylingView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.toolbarStyle = .unified
        }
    }
}
#endif
