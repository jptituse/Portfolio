#if os(iOS)
import SwiftUI
import UIKit

extension View {
    /// Lets taps along the screen's edges reach a tab's page when the tab is in a `TabSection`
    /// (`TabSectionTapFix`). Around a tab outside a section, it does nothing.
    func passesTabSectionEdgeTaps() -> some View {
        background(TabSectionTapFix())
    }
}

/// Undoes how iOS 27.2's SwiftUI keeps taps along the screen's edges from a tab in a `TabSection` while the
/// sidebar is hidden. It hosts such a tab's page one level deeper than another tab's: the page's hosting
/// controller, inside a plain view controller, inside a hosting controller of the tab's own. That outer
/// hosting controller lays what it holds out inside the safe area, and its hosting view takes every touch
/// in the safe area's insets for itself, so whatever of the page is drawn there takes no tap: the sidebar's
/// button and Back on an iPhone on its side, in a 62-point strip down its leading edge, and on an iPad, the
/// status bar's 32 points (measured in the simulator with UIKit's hit testing, in bare SwiftUI too; a tab
/// outside a section has neither).
///
/// It clears the outer hosting controller's safe-area regions (`UIHostingController.safeAreaRegions`), so
/// what it holds covers the insets, and touches there reach the page, as on a tab outside a section: the
/// page keeps its own safe area, which UIKit gives it from where it is on the screen (measured: the same
/// hits as without a section, and the same pixels with or without the fix, the sidebar hidden or shown).
/// It reaches the controllers only through public API, by their shape, never their classes' names, so if
/// SwiftUI stops nesting them it finds nothing and changes nothing. SwiftUI puts the regions back at times,
/// such as turning the screen (seen in the simulator), so it checks again whenever the page is laid out.
struct TabSectionTapFix: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.clearOuterSafeAreaRegions()
    }

    /// A view at the tab's root, which takes no touches, finding the controllers it's in.
    final class Probe: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            clearOuterSafeAreaRegions()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            clearOuterSafeAreaRegions()
        }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }

        /// Up from the controller hosting the page, the first hosting controller held by a plain view
        /// controller held by another hosting controller: that one's regions are cleared.
        func clearOuterSafeAreaRegions() {
            guard window != nil else { return }
            var controller = hostingController
            while let inner = controller {
                if inner is SafeAreaRegionsClearing, let wrapper = inner.parent, Self.isPlain(wrapper),
                   let outer = wrapper.parent as? SafeAreaRegionsClearing {
                    if outer.hasSafeAreaRegions { outer.clearSafeAreaRegions() }
                    return
                }
                controller = inner.parent
            }
        }

        /// The view controller nearest this view.
        private var hostingController: UIViewController? {
            var responder: UIResponder? = self
            while let next = responder {
                if let controller = next as? UIViewController { return controller }
                responder = next.next
            }
            return nil
        }

        /// Neither a hosting controller nor one of UIKit's containers: what SwiftUI hosts a controller in.
        private static func isPlain(_ controller: UIViewController) -> Bool {
            !(controller is SafeAreaRegionsClearing || controller is UINavigationController
                || controller is UITabBarController || controller is UISplitViewController)
        }
    }
}

/// A hosting controller, whatever it hosts, whose safe-area regions can be cleared.
private protocol SafeAreaRegionsClearing: UIViewController {
    var hasSafeAreaRegions: Bool { get }
    func clearSafeAreaRegions()
}

extension UIHostingController: SafeAreaRegionsClearing {
    fileprivate var hasSafeAreaRegions: Bool { !safeAreaRegions.isEmpty }

    fileprivate func clearSafeAreaRegions() {
        safeAreaRegions = []
    }
}
#endif
