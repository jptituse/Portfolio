import PortfolioSharedUI
import SwiftUI

/// Find Subtitles' panel, or Report Subtitles', on a full-screen card or its page (#75): one of the
/// player's menus (`PlayerMenuView`), as Request's choices are, growing out of its button's leading edge
/// on AVKit's springs, focus moving in once it has nearly grown. Its languages, those the profile would
/// want first, each open what the server's providers find in it, pushing in, where each is downloaded in
/// place, saying so under its name, or each reports in place.
///
/// Menu goes back out of a language, else closes it. Once `isClosing`, it shrinks back into its button,
/// then calls `onClosed`.
struct SubtitleSearchPanelView: View {
    let search: SubtitleSearchViewModel
    let isClosing: Bool
    let onClosed: () -> Void

    var body: some View {
        if let menu = search.openMenu {
            PlayerMenuView(
                menu: menu,
                depth: search.depth,
                focusTarget: search.focusTarget,
                isClosing: isClosing,
                growsFrom: .leading,
                footer: nil,
                onClosed: onClosed,
                onChoose: search.choose,
                previewStyle: .constant(nil)
            )
            .fixedSize()
            .onExitCommand(perform: search.back)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("subtitles.panel")
        }
    }

    struct Metrics {
        /// Between the panel and its button, as between a player's menu and its button.
        static let buttonSpacing = PlayerMenusView.Metrics.menuSpacing
    }
}
