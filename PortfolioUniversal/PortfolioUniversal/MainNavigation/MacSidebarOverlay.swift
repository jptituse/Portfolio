#if os(macOS)
import AppKit
import SwiftUI

extension View {
    /// Lays a Mac's sidebar over the section's page rather than beside it, as on iPhone and iPad (the
    /// owner's ask, for the Mac: the page stays where it is, under the sidebar, rather than moving over as
    /// it shows). Put it on the tab view; each tab's page takes `underSidebar(_:)`. Choosing a section
    /// closes it, as an iPad's closes.
    func overlaysSidebar(_ sidebar: MacSidebar, selection: some Equatable) -> some View {
        background {
            MacSidebarFinder(sidebar: sidebar)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .onChange(of: selection) { sidebar.close() }
    }

    /// A tab's page under a Mac's sidebar (`overlaysSidebar(_:selection:)`): it reaches under the sidebar
    /// whether it shows or not, as the window's own width lays it out, rather than moving over as the
    /// sidebar takes its share of the page's safe area, and it's dimmed while the sidebar shows, as an
    /// iPad's page is, a click on it closing the sidebar.
    func underSidebar(_ sidebar: MacSidebar) -> some View {
        modifier(UnderSidebar(sidebar: sidebar))
    }
}

/// A Mac's sidebar, as the pages under it see it: whether it shows, and closing it.
@MainActor @Observable
final class MacSidebar {
    /// Whether it shows over the page.
    private(set) var isShown = false
    @ObservationIgnored private weak var item: NSSplitViewItem?
    @ObservationIgnored private var observation: NSKeyValueObservation?

    /// Closes it as its own button does.
    func close() {
        guard let item, !item.isCollapsed else { return }
        NSAnimationContext.runAnimationGroup { _ in
            item.animator().isCollapsed = true
        }
    }

    /// Follows `item`, the sidebar's split view item, as it collapses and comes back.
    fileprivate func follow(_ item: NSSplitViewItem) {
        guard self.item !== item else { return }
        self.item = item
        isShown = !item.isCollapsed
        observation = item.observe(\.isCollapsed, options: [.new]) { [weak self] _, change in
            guard let isCollapsed = change.newValue else { return }
            MainActor.assumeIsolated {
                self?.isShown = !isCollapsed
            }
        }
    }
}

private struct UnderSidebar: ViewModifier {
    let sidebar: MacSidebar

    func body(content: Content) -> some View {
        content
            // Laid over the page before it reaches under the sidebar, so the dimming reaches there too:
            // laid over it after, it stopped at the sidebar's edge, and the page showed undimmed where
            // the sidebar had been as it went (seen in a Mac window).
            .overlay {
                if sidebar.isShown {
                    Color.black.opacity(Metrics.dimming)
                        .ignoresSafeArea()
                        .contentShape(.rect)
                        .onTapGesture { sidebar.close() }
                        .accessibilityElement()
                        .accessibilityLabel(Text("Hide Sidebar"))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { sidebar.close() }
                        .transition(.opacity)
                }
            }
            .ignoresSafeArea(.container, edges: .leading)
            .animation(.easeInOut(duration: Metrics.fadeDuration), value: sidebar.isShown)
    }
}

extension UnderSidebar {
    enum Metrics {
        /// How dark the page is under the sidebar: as an iPad's (`SidebarOverlay.Metrics.dimming`).
        static let dimming: CGFloat = 0.48
        /// Mine, as an iPad's.
        static let fadeDuration: TimeInterval = 0.3
    }
}

/// Finds the sidebar's split view item once the tab view has made it, and hands it to `sidebar`.
private struct MacSidebarFinder: NSViewRepresentable {
    let sidebar: MacSidebar

    func makeNSView(context: Context) -> Probe { Probe(sidebar: sidebar) }
    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        let sidebar: MacSidebar

        init(sidebar: MacSidebar) {
            self.sidebar = sidebar
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            Task { @MainActor [weak self] in
                for _ in 0..<Metrics.attempts {
                    guard let self, let content = window?.contentView else { return }
                    if let item = NSSplitViewItem.sidebar(in: content) {
                        sidebar.follow(item)
                        return
                    }
                    try? await Task.sleep(for: Metrics.retryInterval)
                }
            }
        }
    }

    enum Metrics {
        /// How many times, and how often, it looks for the split view. Mine.
        static let attempts = 40
        static let retryInterval = Duration.milliseconds(50)
    }
}

extension NSSplitViewItem {
    /// The sidebar item of the split view controller managing a view in `view`'s hierarchy, which is that
    /// view's next responder: the one SwiftUI draws a sidebar-adaptable tab view with.
    static func sidebar(in view: NSView) -> NSSplitViewItem? {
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
#endif
