import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Search: the system's search field (under the title on iPhone, in the toolbar on iPad, and centered in the
/// toolbar on a Mac), which suggests the names of what was found as completions, then what the profile's
/// server, and Seerr beyond it, find for what's typed (`SearchViewModel`), updating as it's typed. Once
/// something's typed, its filters lead the results, under the field (`SearchFiltersView`). What shows is
/// searched again, quietly, as Search shows again, and the field takes focus each time ⌘F asks. Before
/// anything's typed, the profile's collections and genres to browse (`SearchBrowseView`), asked for again
/// each time it shows.
struct SearchView: View {
    @Bindable var viewModel: SearchViewModel
    /// What it shows before anything's typed.
    let browse: SearchBrowseViewModel
    /// Opens a genre's movies and shows, from its tile.
    let openGenre: (Genre) -> Void
    /// How many times Search's field has been asked to take focus, as ⌘F asks
    /// (`MainNavigationViewModel.searchFieldRequests`): it does, once for each.
    var fieldRequests = 0

    @FocusState private var isFieldFocused: Bool
    /// How many of `fieldRequests` the field has taken focus for.
    @State private var answeredFieldRequests = 0

    var body: some View {
        ScrollView {
            if viewModel.showsFilters {
                SearchResultsView(viewModel: viewModel)
            } else {
                SearchBrowseView(viewModel: browse, openGenre: openGenre)
            }
        }
        #if os(macOS)
        // A scope bar's clear edge, as a Mac's toolbar has over what scrolls under its controls.
        .scrollEdgeEffectStyle(.hard, for: .top)
        #endif
        .overlay { emptyState }
        .safeAreaBar(edge: .top) {
            if viewModel.showsFilters {
                SearchFiltersView(viewModel: viewModel)
            }
        }
        .navigationTitle("Search")
        .largeTitleOnMac()
        #if os(macOS)
        // What's under the field at the app's sizes, though the field is at the toolbar's (below).
        .appTextAndControls()
        #endif
        .searchable(text: $viewModel.text, placement: Self.fieldPlacement, prompt: Text("Movies, Shows, People and More"))
        .searchFocused($isFieldFocused)
        .searchSuggestions {
            ForEach(viewModel.suggestions, id: \.self) { suggestion in
                Text(suggestion)
                    .searchCompletion(suggestion)
            }
        }
        #if os(macOS)
        // The field takes its size from around it: at the app's, its text was 17 points in an extra
        // large field (the owner found it too big). macOS's own text, large (mine).
        .font(.body)
        .controlSize(.large)
        #endif
        .onAppear {
            Task { await browse.load() }
            viewModel.loadGenres()
            // Things may have been added, watched or requested since: what shows stays until the
            // answers come, and changes only where they differ.
            viewModel.refresh()
        }
        .onChange(of: fieldRequests, initial: true) { focusFieldIfAsked() }
    }

    /// What Search says in place of results: what it finds, before anything's typed while there's nothing
    /// to browse; why it couldn't search; or that nothing matches, once both the server and Seerr have
    /// answered with nothing.
    @ViewBuilder private var emptyState: some View {
        if let failure = viewModel.failure {
            ContentUnavailableView {
                Label("Couldn’t Search", systemImage: "exclamationmark.triangle")
            } description: {
                Text(failure)
            }
        } else if viewModel.message != nil, let term = viewModel.resultsTerm {
            ContentUnavailableView.search(text: term)
        } else if !viewModel.showsFilters, browse.collections.isEmpty, browse.genres.isEmpty {
            ContentUnavailableView {
                Label("Search", systemImage: "magnifyingglass")
            } description: {
                Text("Search for movies, shows, episodes and people.")
            }
        }
    }

    private func focusFieldIfAsked() {
        guard fieldRequests > answeredFieldRequests else { return }
        answeredFieldRequests = fieldRequests
        // Once the field is in the toolbar, which comes with the view.
        Task { isFieldFocused = true }
    }
}

extension SearchView {
    /// Where the search field goes: on an iPhone, always under the title, since on its side the system's
    /// own placement showed no field at all, with nothing to scroll to bring it out (seen in the
    /// simulator); on iPad, the system's, in the toolbar; and on a Mac, centered in the toolbar over the
    /// page (the owner's ask), where the system's put it at the toolbar's trailing end, 8 points from the
    /// window's edge (seen in a test window).
    static var fieldPlacement: SearchFieldPlacement {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone ? .navigationBarDrawer(displayMode: .always) : .automatic
        #else
        .toolbarPrincipal
        #endif
    }
}
