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
    ///
    /// On iPhone and iPad it then keeps the sidebar as it was left as the window changes size
    /// (`SidebarKeeper`), told whether the system offers one (`isSidebarAvailable`), and tells
    /// `sizeChanging` as the window starts changing size, and as it goes on.
    func collapsesSidebarOnAppear(isSidebarAvailable: Bool = false, sizeChanging: @escaping @MainActor () -> Void = {}) -> some View {
        background {
            SidebarCollapser(isSidebarAvailable: isSidebarAvailable, sizeChanging: sizeChanging)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}

#if os(macOS)
private struct SidebarCollapser: NSViewRepresentable {
    let isSidebarAvailable: Bool
    let sizeChanging: @MainActor () -> Void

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
                    if let sidebar = NSSplitViewItem.sidebar(in: content) {
                        sidebar.widen()
                        sidebar.isCollapsed = true
                        return
                    }
                    try? await Task.sleep(for: Metrics.retryInterval)
                }
            }
        }
    }
}

private extension NSSplitViewItem {
    /// Gives the sidebar its usual width before it's collapsed, unless it's as wide already, so it comes
    /// back wide enough for the profile's name at its foot (the owner's ask, to "fix the sidebar width":
    /// it came back 144 points wide, its narrowest, showing only the picture and the gear). A wider one
    /// someone drags it to is the split view's own, saved with the window, and kept; one dragged
    /// narrower goes back to the usual width as the main UI next opens.
    ///
    /// Collapsed at once as the main UI shows, it had never been laid out wider, so macOS saved, and
    /// brought back, its narrowest (measured, with nothing saved). Neither SwiftUI's
    /// `navigationSplitViewColumnWidth` on the sidebar's bottom bar nor a preferred share of the window
    /// changed that, and macOS put back its own minimum as the sidebar showed; moving the divider did,
    /// and the width stayed through every hide and show after (measured). Moving it shows a collapsed
    /// sidebar, so it's moved before the sidebar is collapsed, in the same update.
    func widen() {
        // The sidebar's view sits in a view of the split view's own (measured), so it's looked for
        // further up.
        let ancestors = sequence(first: viewController.view) { $0.superview }
        guard let split = ancestors.lazy.compactMap({ $0 as? NSSplitView }).first,
              viewController.view.frame.width < Metrics.usualWidth else { return }
        split.setPosition(Metrics.usualWidth, ofDividerAt: 0)
    }

    enum Metrics {
        /// Wide enough for a first and last name beside the picture and the gear (mine: at 240, about
        /// 103 points were left for the name, and "Alexandra Morgan" needs about 131, measured).
        static let usualWidth: CGFloat = 280
    }
}
#else
private struct SidebarCollapser: UIViewRepresentable {
    /// Whether the system offers a sidebar, from iOS 27; before, a regular width says so.
    let isSidebarAvailable: Bool
    let sizeChanging: @MainActor () -> Void

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {
        view.isSidebarAvailable = isSidebarAvailable
        view.sizeChanging = sizeChanging
    }

    /// Finds the tab bar controller, hides its sidebar, and from then on keeps it as it was left as the
    /// window changes size (`SidebarKeeper`).
    final class Probe: UIView {
        private var keeper: SidebarKeeper?
        var isSidebarAvailable = false {
            didSet { updateAvailability() }
        }
        var sizeChanging: @MainActor () -> Void = {} {
            didSet { keeper?.onSizeChange = sizeChanging }
        }

        private func updateAvailability() {
            keeper?.isAvailable = isSidebarAvailable || traitCollection.horizontalSizeClass == .regular
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, keeper == nil else { return }
            let keeper = SidebarKeeper()
            keeper.onSizeChange = sizeChanging
            self.keeper = keeper
            updateAvailability()
            // A size class changing is the window changing size too, as an iPhone Duo opens up, heard
            // once it has: too late to read how the sidebar was left.
            registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]) { (probe: Probe, _) in
                probe.keeper?.sizeChanging(readsHowItWasLeft: false)
                probe.updateAvailability()
            }
            Task { @MainActor [weak self] in
                for _ in 0..<Metrics.attempts {
                    guard let window = self?.window, let root = window.rootViewController else { return }
                    if let tabs = UITabBarController.first(in: root) {
                        keeper.keep(tabs.sidebar, in: window.windowScene)
                        return
                    }
                    try? await Task.sleep(for: Metrics.retryInterval)
                }
            }
        }

    }

    /// Keeps the sidebar shown or hidden as it was last left as the window changes size, such as as an
    /// iPhone turns on its side or an iPhone Duo opens up (the owner's ask: "when rotating a device or
    /// transitioning from closed to open in duo we should preserve state and not always open the
    /// sidebar"): UIKit shows the sidebar each time it becomes available, even once it was hidden
    /// (seen in the simulator), so a sidebar shown as the window changes size, while it was left hidden,
    /// is hidden again as the change settles.
    ///
    /// UIKit says nothing as it shows it (key-value observing `isHidden` heard only its setter), so how
    /// it was left is read as the window starts changing size (key-value observing the scene's
    /// geometry, before it changes), while the system offers one (`isAvailable`): where it doesn't,
    /// it reads as hidden whatever it was left as.
    @MainActor
    final class SidebarKeeper {
        /// Whether the system offers a sidebar, as last heard.
        var isAvailable = false
        /// Told each time the window changes size, before anything else is.
        var onSizeChange: @MainActor () -> Void = {}
        private weak var sidebar: UITabBarController.Sidebar?
        private var geometryObservation: NSKeyValueObservation?
        /// Whether it was left hidden, as it starts.
        private var isLeftHidden = true
        private var sizeChangedAt: ContinuousClock.Instant?
        private var settling: Task<Void, Never>?

        func keep(_ sidebar: UITabBarController.Sidebar, in scene: UIWindowScene?) {
            self.sidebar = sidebar
            sidebar.isHidden = true
            geometryObservation = scene?.observe(\.effectiveGeometry, options: [.prior]) { [weak self] _, change in
                let isPrior = change.isPrior
                MainActor.assumeIsolated { self?.sizeChanging(readsHowItWasLeft: isPrior) }
            }
        }

        /// The window is changing size: how the sidebar was left is read as it starts, and it's hidden
        /// again as the change settles if it was left so.
        func sizeChanging(readsHowItWasLeft: Bool = true) {
            onSizeChange()
            let startsChanging = sizeChangedAt.map { .now - $0 >= Metrics.sizeChangeSpan } ?? true
            if readsHowItWasLeft, startsChanging, isAvailable, let sidebar {
                isLeftHidden = sidebar.isHidden
            }
            sizeChangedAt = .now
            settling?.cancel()
            settling = Task { @MainActor [weak self] in
                for delay in Metrics.settleChecks {
                    try? await Task.sleep(for: delay)
                    guard !Task.isCancelled, let self else { return }
                    if isLeftHidden, let sidebar, !sidebar.isHidden {
                        sidebar.isHidden = true
                    }
                }
            }
        }
    }
}

extension UITabBarController {
    /// The first tab bar controller from `controller` down through its children and what it presents.
    static func first(in controller: UIViewController?) -> UITabBarController? {
        guard let controller else { return nil }
        if let tabs = controller as? UITabBarController { return tabs }
        for child in controller.children {
            if let tabs = first(in: child) { return tabs }
        }
        return first(in: controller.presentedViewController)
    }
}
#endif

private extension SidebarCollapser {
    enum Metrics {
        /// How many times, and how often, the tab view's sidebar is looked for as the main UI shows.
        static let attempts = 20
        static let retryInterval = Duration.milliseconds(25)
        /// How long after the window last changed size another change counts as the same one (mine: a
        /// turn takes about half a second).
        static let sizeChangeSpan = Duration.seconds(1)
        /// When, after each change of size, a sidebar UIKit showed is hidden again: at once, and as the
        /// change goes on (mine).
        static let settleChecks: [Duration] = [.zero, .milliseconds(100), .milliseconds(250), .milliseconds(500)]
    }
}
