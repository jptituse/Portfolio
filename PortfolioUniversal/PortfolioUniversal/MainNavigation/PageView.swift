import PortfolioSharedUI
import SwiftUI

/// The page pushed onto a section.
struct PageView: View {
    let page: Page

    var body: some View {
        switch page {
        case .item(let viewModel): MediaDetailPageView(viewModel: viewModel)
        case .request(let viewModel): RequestPageView(viewModel: viewModel)
        case .review(let viewModel): MediaRequestReviewView(viewModel: viewModel)
        case .person(let viewModel): PersonDetailPageView(viewModel: viewModel)
        case .genre(let viewModel): LibraryView(viewModel: viewModel)
        }
    }
}

extension View {
    /// How a page comes in: with an `arrival`, pushed without the slide, its art where the art it was
    /// opened from was, its details moving to their place from where that art's were, and the rest
    /// fading in over it (`pageArrival`); else sliding in, as a navigation stack has it. iOS 27's own
    /// `navigationTransition(.crossFade)` changed no push in iOS 27.2's simulator, in a bare navigation
    /// stack too: the page still slid in.
    ///
    /// Come in over the art, Back goes back to it as it came (`isLeaving`, `goBack`): only the back
    /// button's action is replaced (`BackAction`), so swiping back still slides it out, following the
    /// finger.
    func pageTransition(_ arrival: PageArrival?, isLeaving: Bool = false, goBack: @escaping () -> Void = {}) -> some View {
        environment(\.pageArrival, arrival)
            .environment(\.pageIsLeaving, isLeaving)
            #if os(iOS)
            .background {
                if arrival != nil {
                    BackAction(perform: goBack)
                }
            }
            #endif
    }
}

#if os(iOS)
/// Replaces the action of the back button of the page it's in (`UINavigationItem.backAction`, which
/// "replaces only its action" where a back button is present), so it looks and works as any back button
/// does, its menu of the pages before included, and swiping back pops the page as ever. SwiftUI has no
/// such action: hiding the back button for one of its own also turns off swiping back.
private struct BackAction: UIViewRepresentable {
    let perform: () -> Void

    func makeUIView(context: Context) -> Hook {
        let hook = Hook()
        hook.isUserInteractionEnabled = false
        return hook
    }

    func updateUIView(_ hook: Hook, context: Context) {
        hook.perform = perform
        hook.install()
    }

    static func dismantleUIView(_ hook: Hook, coordinator: ()) {
        hook.uninstall()
    }

    final class Hook: UIView {
        var perform: () -> Void = {}
        private weak var item: UINavigationItem?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            install()
        }

        /// Sets the back action of the page it's in, once it's on the window, where the page's view
        /// controller is among its responders.
        func install() {
            guard window != nil, item == nil, let controller = pushedController else { return }
            item = controller.navigationItem
            controller.navigationItem.backAction = UIAction { [weak self] _ in self?.perform() }
        }

        func uninstall() {
            item?.backAction = nil
            item = nil
        }

        /// The view controller its navigation controller pushed, which it's inside.
        private var pushedController: UIViewController? {
            var responder = next
            while let current = responder {
                if let controller = current as? UIViewController,
                   let navigation = controller.navigationController,
                   navigation.viewControllers.contains(controller) {
                    return controller
                }
                responder = current.next
            }
            return nil
        }
    }
}
#endif

/// How a page comes in over the art it was opened from, as from Home's banner, which shows the very art
/// in the very place (`MainNavigationViewModel.arrival(of:)`).
struct PageArrival: Equatable {
    /// Where the details over that art were on the window, which the page's own move down from, if
    /// known: else they fade in with the rest.
    var detailsFrame: CGRect?

    /// How long going back to that art takes, before the page goes (`DetailHeaderView.Metrics.departure`,
    /// `departureMove`), and a frame more. Mine.
    static let departure = Duration.milliseconds(420)
}
