#if os(macOS)
import SwiftUI

/// A Mac section's pages, drawn by the section itself over its top, since a Mac's navigation stack swaps
/// its pages at once, with no motion, animated or not (the owner's report: "There are no transition
/// animations on the mac"; Apple's forums report the same), and SwiftUI's zoom is unavailable there.
/// A page opened pushes in from the trailing edge as the one under it leaves toward the leading edge,
/// and Back reverses it (SwiftUI's own `push(from:)`, on `Metrics.push`; the owner's ask, "at least push
/// animations"), with a back button in the toolbar. A page come in over the art it was opened from, as
/// from Home's banner, comes and goes without the push, as on iPhone and iPad (`arrival(of:)`).
///
/// A page under another stays alive, as a navigation stack keeps it, so it's as it was left once it
/// shows again, scrolled where it was, but it's out of sight (at the leading edge, transparent), takes
/// no clicks, and is told it's covered (`pageIsCovered`), which the pages' and sections' own
/// `onPageAppear`, `onPageDisappear` and `pageTask` hear as a navigation stack's page appearing and
/// disappearing, so trailers stop and loads run again as they would, and which its toolbar items read
/// (Requests' filters go; Search's field can't, and goes back to what's found as it's used).
struct PageStack<Root: View, PageContent: View>: View {
    let navigation: MainNavigationViewModel
    let section: MainSection
    let root: Root
    let page: (Page) -> PageContent

    /// The pages drawn, the top one last, following the section's (`MainNavigationViewModel.paths`).
    @State private var shown: [Page] = []
    /// The order each page was first drawn in, which stacks it over those before it: a page replacing
    /// the section's only one, opened from the section's top, comes in over it as it leaves.
    @State private var order: [Page: Int] = [:]
    @State private var nextOrder = 1
    /// Whether the pages leaving next leave toward the leading edge, as a page replaced by one opened
    /// from the section's top does, rather than toward the trailing edge, going back. Drawn before they
    /// leave, as a view leaving moves as it was last drawn.
    @State private var leavesForward = false
    @State private var width: CGFloat = 0

    var body: some View {
        ZStack {
            root
                .modifier(Layer(isCovered: !shown.isEmpty, width: width))
            ForEach(shown, id: \.self) { page in
                self.page(page)
                    .modifier(Layer(isCovered: page != shown.last, width: width))
                    .transition(.asymmetric(insertion: .push(from: .trailing), removal: .push(from: leavesForward ? .trailing : .leading)))
                    .zIndex(Double(order[page] ?? 0))
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .toolbar {
            if !shown.isEmpty {
                ToolbarItem(placement: .navigation) {
                    Button("Back", systemImage: "chevron.backward") { navigation.goBack(in: section) }
                        .help("Back")
                }
            }
        }
        .onAppear { show(navigation.paths[section, default: []], animated: false) }
        .onChange(of: navigation.paths[section, default: []]) { _, pages in follow(pages) }
    }

    /// Follows the section's pages as they change: pushing in a page opened, and back out one gone.
    private func follow(_ pages: [Page]) {
        guard pages != shown else { return }
        if let last = pages.last, !shown.contains(last), navigation.arrival(of: last) != nil {
            // Come in over the art it was opened from: its art lands where that art is, and the rest
            // fades in over it (`pageArrival`).
            show(pages, animated: false)
        } else if let last = shown.last, !pages.contains(last), navigation.leavingPages.contains(last) {
            // And gone back to it as it came.
            show(pages, animated: false)
            navigation.left(last)
        } else {
            let leaves = shown.contains { !pages.contains($0) }
            let replaces = leaves && !pages.isEmpty && !shown.contains(pages[pages.count - 1])
            guard leaves, replaces != leavesForward else {
                if !leaves { leavesForward = false }
                show(pages, animated: true)
                return
            }
            leavesForward = replaces
            Task { @MainActor in show(navigation.paths[section, default: []], animated: true) }
        }
    }

    private func show(_ pages: [Page], animated: Bool) {
        guard pages != shown else { return }
        for page in pages where order[page] == nil {
            order[page] = nextOrder
            nextOrder += 1
        }
        if animated {
            withAnimation(Metrics.push) { shown = pages }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { shown = pages }
        }
        order = order.filter { pages.contains($0.key) }
    }

    /// The root, or a page, under the page over it or not.
    private struct Layer: ViewModifier {
        let isCovered: Bool
        let width: CGFloat

        func body(content: Content) -> some View {
            content
                .environment(\.pageIsCovered, isCovered)
                // Gone toward the leading edge, as a page pushed out of sight leaves (`push(from:)`).
                .offset(x: isCovered ? -width : 0)
                .opacity(isCovered ? 0 : 1)
                .allowsHitTesting(!isCovered)
                .accessibilityHidden(isCovered)
        }
    }
}

extension PageStack {
    struct Metrics {
        /// A page pushing in and back out. Mine, as Settings' menus push on the TV
        /// (`smooth(duration: 0.4)`, measured from tvOS's), a little quicker on a Mac.
        static var push: Animation { .smooth(duration: 0.35) }
    }
}
#endif
