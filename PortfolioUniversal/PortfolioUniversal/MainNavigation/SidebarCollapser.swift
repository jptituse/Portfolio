import SwiftUI

extension View {
    /// Collapses the sidebar of the tab view it's on as it first shows, so the main UI always opens with
    /// its sidebar collapsed (the owner's ask: "Always launch the app with the sidebar collapsed"), and
    /// again each time a profile opens, which builds the main UI anew. The sidebar's own button, and on a
    /// Mac View › Show Sidebar, bring it back.
    ///
    /// SwiftUI has no way to say so for a `sidebarAdaptable` tab view: on a Mac, macOS 27's
    /// `defaultTabBarPlacement(.tabBar)` left its sidebar showing (measured), so the system's own controls
    /// are reached for. A Mac's sidebar is the sidebar item of the `NSSplitViewController` SwiftUI draws
    /// the tab view with, collapsed directly (measured: the content fills the window, and the toolbar
    /// keeps its Toggle Sidebar button); iPhone's and iPad's is the `UITabBarController`'s sidebar,
    /// hidden (an iPad in the simulator opened with it hidden, though whether it would have shown
    /// without this wasn't seen). Neither found, nothing changes.
    func collapsesSidebarOnAppear() -> some View {
        background {
            SidebarCollapser()
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}

#if os(macOS)
private struct SidebarCollapser: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        private var hasCollapsed = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, !hasCollapsed else { return }
            hasCollapsed = true
            // The tab view's split view is made alongside this, so it's looked for once it's there.
            Task { @MainActor [weak self] in
                for _ in 0..<Metrics.attempts {
                    guard let content = self?.window?.contentView else { return }
                    if let sidebar = Self.sidebar(in: content) {
                        sidebar.isCollapsed = true
                        return
                    }
                    try? await Task.sleep(for: Metrics.retryInterval)
                }
            }
        }

        /// The sidebar item of the split view controller managing a view in `view`'s hierarchy, which
        /// is that view's next responder.
        private static func sidebar(in view: NSView) -> NSSplitViewItem? {
            if let controller = view.nextResponder as? NSSplitViewController,
               let item = controller.splitViewItems.first(where: { $0.behavior == .sidebar }) {
                return item
            }
            for subview in view.subviews {
                if let item = sidebar(in: subview) { return item }
            }
            return nil
        }
    }
}
#else
private struct SidebarCollapser: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {}

    final class Probe: UIView {
        private var hasCollapsed = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !hasCollapsed else { return }
            hasCollapsed = true
            Task { @MainActor [weak self] in
                for _ in 0..<Metrics.attempts {
                    guard let root = self?.window?.rootViewController else { return }
                    if let tabs = Self.tabBarController(in: root) {
                        tabs.sidebar.isHidden = true
                        return
                    }
                    try? await Task.sleep(for: Metrics.retryInterval)
                }
            }
        }

        private static func tabBarController(in controller: UIViewController?) -> UITabBarController? {
            guard let controller else { return nil }
            if let tabs = controller as? UITabBarController { return tabs }
            for child in controller.children {
                if let tabs = tabBarController(in: child) { return tabs }
            }
            return tabBarController(in: controller.presentedViewController)
        }
    }
}
#endif

private extension SidebarCollapser {
    enum Metrics {
        /// How many times, and how often, the tab view's sidebar is looked for as the main UI shows.
        static let attempts = 20
        static let retryInterval = Duration.milliseconds(25)
    }
}
