import PortfolioSharedUI
import SwiftUI

/// Request's panel of choices on a movie's full-screen card or page (`MovieRequestOptionsViewModel`), for
/// someone Seerr lets choose its version, or its server, quality profile and root folder: one of the
/// player's menus (`PlayerMenuView`), glass, its sections under gray headers, a white capsule on the row
/// with focus, growing out of Request on AVKit's springs, focus moving in once it has nearly grown, and its
/// submenus pushing in, each showing what's chosen in it under its row. It hangs off Request's leading
/// edge, which sits near the screen's, so it grows out of its bottom leading corner.
///
/// Request itself is a button at its bottom, under the rows (the panel's footer), with focus as it opens.
/// It stays there while a submenu pushes in above it, so what's chosen there can be asked for at once.
///
/// Menu goes back out of a submenu, else closes it without asking. Once `isClosing`, it shrinks back into
/// Request, then calls `onClosed`.
struct MovieRequestOptionsView: View {
    let viewModel: MovieRequestOptionsViewModel
    let isClosing: Bool
    let onClosed: () -> Void

    var body: some View {
        PlayerMenuView(
            menu: viewModel.openMenu,
            depth: viewModel.depth,
            focusTarget: viewModel.focusTarget,
            isClosing: isClosing,
            growsFrom: .leading,
            footer: viewModel.requestButton,
            onClosed: onClosed,
            onChoose: viewModel.choose,
            previewStyle: .constant(nil)
        )
        .fixedSize()
        .onExitCommand(perform: viewModel.back)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("request.options")
    }

    struct Metrics {
        /// Between the panel and Request, as between a player's menu and its button.
        static let buttonSpacing = PlayerMenusView.Metrics.menuSpacing
    }
}
