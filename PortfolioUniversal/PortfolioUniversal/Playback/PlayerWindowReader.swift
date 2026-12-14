#if os(macOS)
import AppKit
import SwiftUI

/// The window the player is in, on a Mac, for its full screen: the controls' button, F, ⌘↩ and a double
/// click toggle it, and Esc leaves it before closing the player. SwiftUI has no say over a window's full
/// screen, so it's AppKit's (`NSWindow.toggleFullScreen(_:)`), and whether it fills the screen follows
/// AppKit's word as it enters and leaves it, for the button's symbol.
@MainActor
@Observable
final class PlayerWindow {
    @ObservationIgnored fileprivate weak var window: NSWindow? {
        didSet {
            guard window !== oldValue else { return }
            follow()
        }
    }
    /// Whether the window fills the screen.
    private(set) var isFullScreen = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    func toggleFullScreen() {
        window?.toggleFullScreen(nil)
    }

    private func follow() {
        observers.forEach(NotificationCenter.default.removeObserver(_:))
        observers = []
        isFullScreen = window?.styleMask.contains(.fullScreen) ?? false
        guard let window else { return }
        observers = [NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isFullScreen = self?.window?.styleMask.contains(.fullScreen) ?? false
                }
            }
        }
    }

    isolated deinit {
        observers.forEach(NotificationCenter.default.removeObserver(_:))
    }
}

/// Finds the window it's in for a `PlayerWindow`, as it moves into one. It draws nothing.
struct PlayerWindowReader: NSViewRepresentable {
    let window: PlayerWindow

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.found = { [window] in window.window = $0 }
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {}

    final class ReaderView: NSView {
        var found: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            found?(window)
        }
    }
}
#endif
