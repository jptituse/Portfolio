import PortfolioSharedUI
import SwiftUI

/// A page growing out of the poster it's opened from, as a card grows out of its poster to full screen on
/// the TV (the owner's ask: "clicking on a poster should transition to the detail view by expanding into
/// it similar to tvos"): the system's zoom (`navigationTransition(.zoom(sourceID:in:))`), which on iPhone
/// and iPad grows the page out of the poster, its corners and all, and shrinks it back into the poster
/// going back, by the back button, an edge swipe, or pulling the page down. Each section's stack has its
/// namespace (`pageZoom`), which its pages share, so a page opened from a poster on another page grows
/// out of that one. A Mac has no such zoom (SwiftUI's is unavailable there), and its navigation stack
/// swaps pages at once, with no motion at all (the owner saw none; Apple's forums report the same), so
/// its sections push their pages in themselves (`PageStack`).
extension EnvironmentValues {
    /// The namespace the posters in the section's stack, and the pages they open, share.
    @Entry var pageZoom: Namespace.ID?
}

extension View {
    /// Marks this as the poster `card`'s page grows out of, its corners `cornerRadius` round.
    func pageZoomSource(_ card: MediaCardViewModel, cornerRadius: CGFloat) -> some View {
        modifier(PageZoomSource(id: ObjectIdentifier(card), cornerRadius: cornerRadius))
    }

    /// Grows the page out of the poster it was opened from, `source` (`MainNavigationViewModel.zoomSource(of:)`),
    /// if it was.
    func pageZoom(from source: ObjectIdentifier?) -> some View {
        modifier(PageZoomDestination(source: source))
    }
}

private struct PageZoomSource: ViewModifier {
    let id: ObjectIdentifier
    let cornerRadius: CGFloat

    @Environment(\.pageZoom) private var namespace

    func body(content: Content) -> some View {
        #if os(iOS)
        if let namespace {
            content.matchedTransitionSource(id: id, in: namespace) { source in
                source.clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct PageZoomDestination: ViewModifier {
    let source: ObjectIdentifier?

    @Environment(\.pageZoom) private var namespace

    func body(content: Content) -> some View {
        #if os(iOS)
        if let source, let namespace {
            content.navigationTransition(.zoom(sourceID: source, in: namespace))
        } else {
            content
        }
        #else
        content
        #endif
    }
}
