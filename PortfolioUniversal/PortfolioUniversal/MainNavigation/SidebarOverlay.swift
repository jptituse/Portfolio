#if os(iOS)
import SwiftUI
import UIKit

extension View {
    /// Closes the sidebar as a section is chosen, `selection` changing, as an iPad upright closes its
    /// overlaid sidebar as a tab is chosen in it (seen in the simulator; beside the page, a sidebar stays
    /// open), so it goes with `overlaysSidebar()`. Put it on the tab view.
    func closesSidebarAsChosen(_ selection: some Equatable) -> some View {
        background {
            SidebarChoiceCloser(selection: selection)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    /// Lays the sidebar over the section's page wherever iOS would lay it beside it, as an iPhone on its
    /// side and an iPhone Duo open do, the way an iPad upright has it (the owner's ask: "Can we always
    /// have the overlay version of the sidebar in iOS?"). Put it on each tab's content.
    func overlaysSidebar() -> some View {
        modifier(SidebarOverlay())
    }
}

/// Lays the sidebar over a tab's page rather than beside it. UIKit lays an iPhone's sidebar beside the
/// page by moving the page's safe area in past it (measured on an iPhone on its side: the page's
/// leading inset from 62 points to 280), and `UITabBarController.Sidebar.preferredLayout`'s `.overlap`
/// changes nothing there (measured), so this takes the sidebar's share back off the tab's controller's
/// safe area (`additionalSafeAreaInsets`, negative) as it changes, in the same layout pass, so the page
/// keeps its place under the sidebar (`InsetWatcher`). While the sidebar is over the page, it dims the
/// page as an iPad's overlaid sidebar does (black at `Metrics.dimming`, measured from an iPad in the
/// simulator), and a tap there hides the sidebar, as on an iPad; choosing a section in it closes it
/// (`closesSidebarAsChosen(_:)`). Where the sidebar lays itself over the page already, as on an iPad
/// upright, the page's safe area doesn't move, and this changes nothing.
///
/// The dimming is SwiftUI's, over the tab's page: a UIKit view laid over it inside SwiftUI's hosting
/// view took no touches, which SwiftUI's hit testing never offers it (seen in the simulator). It reaches
/// the controllers only through public API: the tab's own controller is the one up from the page that
/// the tab bar controller holds. SwiftUI's sidebar delegate is its own, so it isn't taken.
struct SidebarOverlay: ViewModifier {
    @State private var sidebar = Sidebar()

    func body(content: Content) -> some View {
        content
            .background(Finder(sidebar: sidebar))
            .overlay {
                if sidebar.isOverPage {
                    Color.black.opacity(Metrics.dimming)
                        .ignoresSafeArea()
                        .contentShape(.rect)
                        .onTapGesture { sidebar.hide() }
                        .accessibilityElement()
                        .accessibilityLabel(Text("Hide Sidebar"))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { sidebar.hide() }
                        .transition(.opacity)
                }
            }
    }

    /// The tab bar controller's sidebar, and whether it's over the page.
    @MainActor
    @Observable
    final class Sidebar {
        fileprivate(set) var isOverPage = false
        @ObservationIgnored fileprivate weak var tabs: UITabBarController?

        func hide() {
            tabs?.sidebar.isHidden = true
        }

        fileprivate func setOverPage(_ isOverPage: Bool) {
            guard isOverPage != self.isOverPage else { return }
            withAnimation(.easeInOut(duration: Metrics.fadeDuration)) { self.isOverPage = isOverPage }
        }
    }

    /// A view in the tab's page, which takes no touches, finding the tab's controller and putting an
    /// `InsetWatcher` in its view, once.
    private struct Finder: UIViewRepresentable {
        let sidebar: Sidebar

        func makeUIView(context: Context) -> FinderView { FinderView() }

        func updateUIView(_ view: FinderView, context: Context) {
            view.sidebar = sidebar
            view.install()
        }
    }

    final class FinderView: UIView {
        fileprivate var sidebar: Sidebar?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            install()
        }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }

        func install() {
            guard window != nil, let tab = tabController, let sidebar else { return }
            let watcher = tab.view.subviews.lazy.compactMap { $0 as? InsetWatcher }.first ?? {
                let watcher = InsetWatcher(frame: tab.view.bounds)
                watcher.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                tab.view.addSubview(watcher)
                return watcher
            }()
            watcher.controller = tab
            watcher.sidebar = sidebar
        }

        /// Up from here, the controller the tab bar controller holds.
        private var tabController: UIViewController? {
            var responder: UIResponder? = self
            while let next = responder?.next {
                if let controller = next as? UIViewController, controller.parent is UITabBarController { return controller }
                responder = next
            }
            return nil
        }
    }

    /// Over the tab's whole page in its controller's view, unseen and taking no touches: it hears of
    /// every change to the controller's safe area, takes the sidebar's share back off it, and says
    /// whether the sidebar is over the page.
    final class InsetWatcher: UIView {
        fileprivate weak var sidebar: Sidebar? {
            didSet { if sidebar !== oldValue { update() } }
        }
        /// The tab's controller, whose view this is in, as `FinderView` found it. The responder after
        /// that view isn't always the controller: once an iPhone had turned, SwiftUI's key press
        /// responder was between them, and finding none there, this stopped hearing of the safe area, so
        /// the dimming stayed over the page, taking every touch, with the sidebar hidden (seen in the
        /// simulator).
        fileprivate weak var controller: UIViewController? {
            didSet { if controller !== oldValue { update() } }
        }
        /// The safe area as the extra inset was last set, until UIKit has worked out the safe area with
        /// it: read again before then, as SwiftUI handing this its sidebar again did, it's still the
        /// safe area without it, and the sidebar's share was taken off twice (seen in the simulator).
        private var safeAreaWhenSet: UIEdgeInsets?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        required init?(coder: NSCoder) { nil }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            update()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            update()
        }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }

        /// Takes the sidebar's share off the controller's safe area, all but `Metrics.signal`: whatever of
        /// its leading and trailing insets is past the window's, as the sidebar beside the page puts
        /// there. UIKit never lets the extra inset take the page's safe area below the window's (measured:
        /// an extra -30 points, or -300 with the sidebar hidden, left it at the window's 62), so with its
        /// whole share taken off, the safe area didn't change as the sidebar went, and nothing said so. One
        /// point of it left, the safe area changes as the sidebar comes and goes, and that point is under
        /// the sidebar. Taken off past that, as the safe area can read mid-change, it starts over from none
        /// while the sidebar shows.
        private func update() {
            guard let controller, let window else { return }
            if let safeAreaWhenSet {
                guard safeAreaInsets.left != safeAreaWhenSet.left || safeAreaInsets.right != safeAreaWhenSet.right else { return }
                self.safeAreaWhenSet = nil
            }
            let tabs = controller.parent as? UITabBarController
            let isShown = tabs.map { !$0.sidebar.isHidden } ?? false
            let added = controller.additionalSafeAreaInsets
            let left = Self.edge(safe: safeAreaInsets.left, added: added.left, window: window.safeAreaInsets.left, isShown: isShown)
            let right = Self.edge(safe: safeAreaInsets.right, added: added.right, window: window.safeAreaInsets.right, isShown: isShown)
            let wanted = UIEdgeInsets(top: added.top, left: left.added, bottom: added.bottom, right: right.added)
            if added != wanted {
                safeAreaWhenSet = safeAreaInsets
                controller.additionalSafeAreaInsets = wanted
            }
            sidebar?.tabs = tabs
            sidebar?.setOverPage(left.isBeside || right.isBeside)
        }

        /// What an edge's extra inset should be, from its safe area with `added` taken off it, and whether
        /// the sidebar is beside the page there. Only a sidebar showing is: as an iPhone turns upright,
        /// the safe area can still read its sides' insets from on its side, past the upright window's
        /// none, with the sidebar hidden (seen in the simulator).
        private static func edge(safe: CGFloat, added: CGFloat, window: CGFloat, isShown: Bool) -> (added: CGFloat, isBeside: Bool) {
            if isShown, safe > window + Metrics.signal / 2 {
                let share = safe - added - window
                return (-(share - Metrics.signal), true)
            }
            // Taken off past the sidebar's share, or left from a size where it was beside the page.
            if isShown, added < 0 { return (0, false) }
            return (added, false)
        }
    }
}

/// Hides the tab bar controller's sidebar as `selection` changes, once UIKit has done with choosing.
private struct SidebarChoiceCloser<Selection: Equatable>: UIViewRepresentable {
    let selection: Selection

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        defer { context.coordinator.selection = selection }
        guard let chosen = context.coordinator.selection, chosen != selection,
              let tabs = UITabBarController.first(in: view.window?.rootViewController), !tabs.sidebar.isHidden else { return }
        Task { @MainActor [weak tabs] in tabs?.sidebar.isHidden = true }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var selection: Selection?
    }
}

extension SidebarOverlay {
    enum Metrics {
        /// How dark the page is under the sidebar: as an iPad upright dims it (measured in the simulator:
        /// a placeholder at 25 of 255 there at 13).
        static let dimming: CGFloat = 0.48
        /// Mine.
        static let fadeDuration: TimeInterval = 0.3
        /// How much of the sidebar's share of the page's safe area is left, so the safe area changes as the
        /// sidebar comes and goes (mine).
        static let signal: CGFloat = 1
    }
}
#endif
