import PortfolioShared
import PortfolioSharedUI
import SwiftUI

extension View {
    /// Shows Request's or Approve's choices while they're open (`options`), in a popover from this view
    /// on a Mac and iPad, and a sheet on iPhone. Closing it, by clicking or tapping outside it, Escape or
    /// Cancel, closes them without asking.
    func requestOptionsPopover(_ options: MovieRequestOptionsViewModel?, heading: String? = nil) -> some View {
        modifier(RequestOptionsPopover(options: options, heading: heading) { options?.back() })
    }

    /// Shows what a card's Request has to show (`CardRequestViewModel`): its choices in a popover from
    /// this view, and why it couldn't ask in an alert. It lets go of the card's Request once neither shows
    /// and it has stopped asking.
    func cardRequest(_ request: CardRequestViewModel?) -> some View {
        modifier(CardRequestPresentation(request: request))
    }
}

struct CardRequestPresentation: ViewModifier {
    let request: CardRequestViewModel?

    func body(content: Content) -> some View {
        content
            .modifier(RequestOptionsPopover(options: request?.options, heading: request?.card.item.name) { request?.closeOptions() })
            .alert(
                request?.failureTitle ?? "",
                isPresented: Binding { request?.failure != nil } set: { if !$0 { request?.dismissFailure() } }
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(request?.failure ?? "")
            }
            .onChange(of: request?.isAsking) { request?.releaseIfDone() }
    }
}

/// Request's or Approve's choices in a popover from the view, opening above it only while they fit
/// there whole and there's at least as much room there as below it, else below it (the owner's ask: the
/// system opened them upward where they didn't fit). How tall they'll be is estimated from their rows
/// (`RequestOptionsView.estimatedHeight(of:)`), since a popover's edge is chosen as it opens; the room is
/// the main window's (`mainWindowFrame`).
struct RequestOptionsPopover: ViewModifier {
    let options: MovieRequestOptionsViewModel?
    let heading: String?
    let close: () -> Void

    @Environment(\.mainWindowFrame) private var window
    /// Where the view is in the window.
    @State private var frame: CGRect?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .popover(item: Binding { options } set: { if $0 == nil { close() } }, arrowEdge: options.flatMap(edge(for:))) { options in
                RequestOptionsView(options: options, heading: heading)
                    .presentationCompactAdaptation(.sheet)
            }
    }

    /// Where the popover's arrow goes for it to open above the view where it fits whole there and
    /// there's at least as much room as below, else below it (the owner's ask: "if the entire popover
    /// can't fit going up then it should open up downwards otherwise whichever orientation gives it the
    /// most space"). A Mac reads the arrow's edge as the view's (`.top` opens above it), and iPadOS as
    /// the popover's own (`.bottom` opens above it), as each platform's own popovers do (measured: the
    /// same edge opened the other way on each).
    private func edge(for options: MovieRequestOptionsViewModel) -> Edge? {
        guard let frame, let window = window?.rect else { return nil }
        let above = frame.minY - window.minY
        let below = window.maxY - frame.maxY
        let opensAbove = above >= RequestOptionsView.estimatedHeight(of: options) && above >= below
        #if os(macOS)
        return opensAbove ? .top : .bottom
        #else
        return opensAbove ? .bottom : .top
        #endif
    }
}

extension EnvironmentValues {
    /// Where the main window's content is, which popovers open within.
    @Entry var mainWindowFrame: MainWindowFrame?
}

/// Where the main window's content is (`.global`), which popovers open within: handed down once, so
/// only what reads it follows its changes. As a frame in the tab view's environment, each change built
/// the tabs again, and an iPad's search tab with them, taking its field out of the window: with the
/// field under the top bar, the keyboard coming up for it changed the frame, since the tab view keeps
/// clear of the keyboard, so the field let go of the keyboard, which changed the frame back, again and
/// again, and the app hung (seen in the simulator).
@Observable
final class MainWindowFrame {
    var rect: CGRect?
}
