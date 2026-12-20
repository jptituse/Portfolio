import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A library's lists as a row of filters under its title that scrolls sideways, every one a tap away (the
/// owner's ask: "a scrollable row of filter suggestions instead of the menu so that it's easier to filter
/// through"), as the TV's library sidebar lists them: Recently Added and All (or Discover's lists), then,
/// past a divider, its genres. The list chosen is on, styled as Search's filters (`filterToggleStyle()`, in
/// glass, together in one `GlassEffectContainer`, which draws the row's glass together), and brought to
/// the row's middle as the row shows and as it's chosen, from the View menu too; choosing
/// another shows it at once.
struct LibraryListsRow: View {
    let viewModel: LibraryViewModel

    @State private var position = ScrollPosition(idType: LibrarySidebarItem.self)

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: Metrics.spacing) {
                HStack(spacing: Metrics.spacing) {
                    ForEach(viewModel.mainSidebarItems, id: \.self, content: filter)
                    if !viewModel.genres.isEmpty {
                        Divider()
                            .frame(height: Metrics.dividerHeight)
                        ForEach(viewModel.genres) { filter(.genre($0)) }
                    }
                }
                // The stack's filters are what the row scrolls to, not the container around them.
                .scrollTargetLayout()
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, Metrics.verticalPadding)
        }
        .scrollIndicators(.hidden)
        .scrollPosition($position, anchor: .center)
        .onAppear { position.scrollTo(id: viewModel.chosenSidebarItem, anchor: .center) }
        .onChange(of: viewModel.chosenSidebarItem) { _, chosen in
            withAnimation { position.scrollTo(id: chosen, anchor: .center) }
        }
        .accessibilityIdentifier("library.lists")
    }

    /// A list, on while it's the one chosen. Turning it off does nothing: one is always chosen.
    private func filter(_ sidebarItem: LibrarySidebarItem) -> some View {
        Toggle(viewModel.title(of: sidebarItem), isOn: Binding {
            viewModel.chosenSidebarItem == sidebarItem
        } set: { isOn in
            if isOn { viewModel.showList(sidebarItem) }
        })
        .filterToggleStyle()
        .id(sidebarItem)
    }
}

extension LibraryListsRow {
    struct Metrics {
        static let spacing: CGFloat = 8
        /// As a shelf's, so the filters line up with the grid.
        static let margin = ShelfView.Metrics.margin
        static let verticalPadding: CGFloat = 8
        static let dividerHeight: CGFloat = 20
    }
}
