import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Search's filters, once something's typed, under the search field (`SearchScopes`): Top Results and the
/// kinds that found anything as scopes, then the genres in a menu, titled by the genre chosen, then Not in
/// Library. Choosing one searches it at once, showing what it found already for the text: a row of glass
/// capsules that scrolls sideways, as Apple Music's search scopes are (mine), in glass as a library's
/// filters are (`FilterCapsule`), on a Mac too, where it was a scope bar of recessed buttons, as Finder's.
struct SearchFiltersView: View {
    let viewModel: SearchViewModel

    var body: some View {
        let scopes = viewModel.scopes
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: Metrics.spacing) {
                HStack(spacing: Metrics.spacing) {
                    ForEach(scopes.scopes, id: \.self, content: scope)
                    if !scopes.genres.isEmpty {
                        genresMenu(scopes)
                    }
                    ForEach(scopes.lastScopes, id: \.self, content: scope)
                }
            }
            .padding(.horizontal, Metrics.margin)
            .padding(.vertical, Metrics.verticalPadding)
        }
        .scrollIndicators(.hidden)
    }

    /// A filter, on while it's the one chosen. Turning it off does nothing: one is always chosen.
    private func scope(_ filter: SearchFilter) -> some View {
        Toggle(viewModel.title(of: filter), isOn: Binding {
            viewModel.chosenFilter == filter
        } set: { isOn in
            if isOn { viewModel.filterSelected(filter) }
        })
        .filterToggleStyle()
        .accessibilityIdentifier("search.filter")
    }

    /// The genres of what was found, the one chosen checked: toggles rather than a picker, whose
    /// selection would match none of them while a kind is chosen.
    private func genresMenu(_ scopes: SearchScopes) -> some View {
        Menu {
            ForEach(scopes.genres, content: genre)
        } label: {
            HStack(spacing: Metrics.menuIndicatorSpacing) {
                Text(scopes.genresTitle)
                Image(systemName: "chevron.down")
                    .imageScale(.small)
            }
            .modifier(FilterCapsule(isChosen: scopes.chosenGenre != nil))
        }
        #if os(macOS)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        #endif
        .accessibilityIdentifier("search.genres")
        .accessibilityAddTraits(scopes.chosenGenre != nil ? .isSelected : [])
    }

    private func genre(_ genre: Genre) -> some View {
        Toggle(genre.name, isOn: Binding {
            viewModel.chosenFilter == .genre(genre)
        } set: { isOn in
            if isOn { viewModel.filterSelected(.genre(genre)) }
        })
    }
}

extension SearchFiltersView {
    struct Metrics {
        static let spacing: CGFloat = 8
        /// As a shelf's, so the filters line up with what's found.
        static let margin = ShelfView.Metrics.margin
        static let verticalPadding: CGFloat = 8
        static let menuIndicatorSpacing: CGFloat = 4
    }
}
