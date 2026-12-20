#if os(macOS)
import AppKit
#endif
import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Search: the system's search field (under the top bar on iPhone and iPad, and centered in the toolbar on a
/// Mac), which suggests the names of what was found as completions (on iPhone and iPad as rows under the
/// field, over what's found, `SearchSuggestionsView`; on a Mac in a panel under the field, over what's
/// found, `SearchSuggestionsMenuView`), then what the
/// profile's server, and Seerr beyond it, find for what's typed (`SearchViewModel`), updating as it's
/// typed. Once something's typed, its filters lead the results (`SearchFiltersView`), scrolling with them
/// and the suggestions, so only the field stays put. What shows is searched again, quietly, as Search
/// shows again, and the field takes focus each time ⌘F asks; on a Mac, a click anywhere else on the page
/// takes it away again. Before anything's typed, the profile's collections and genres to browse
/// (`SearchBrowseView`), asked for again each time it shows.
struct SearchView: View {
    @Bindable var viewModel: SearchViewModel
    /// What it shows before anything's typed.
    let browse: SearchBrowseViewModel
    /// Opens a genre's movies and shows, from its tile.
    let openGenre: (Genre) -> Void
    /// Goes back to what's found from the pages over Search, on a Mac, whose field stays over them.
    var showResults: () -> Void = {}
    /// Whether Search's field has been asked to take focus, as ⌘F asks
    /// (`MainNavigationViewModel.isSearchFieldRequested`): it does, and clears it.
    @Binding var isFieldRequested: Bool

    @FocusState private var isFieldFocused: Bool
    @Environment(\.pageIsCovered) private var pageIsCovered
    /// Whether the suggestions show: from a key typed until it's searched, by Return or a suggestion, or
    /// the field lets go of the keyboard.
    @State private var offersSuggestions = false
    /// The suggestion chosen last, whose text the field then has.
    @State private var chosenSuggestion: String?

    var body: some View {
        ScrollView {
            if viewModel.showsFilters {
                // All in what scrolls, so only the field stays put (the owner's ask: "the suggestions and
                // the filter button row also share the scrollview with the movies results collection").
                VStack(spacing: 0) {
                    #if os(iOS)
                    if !shownSuggestions.isEmpty {
                        SearchSuggestionsView(suggestions: shownSuggestions, choose: choose)
                    }
                    #endif
                    SearchFiltersView(viewModel: viewModel)
                    SearchResultsView(viewModel: viewModel)
                }
            } else {
                SearchBrowseView(viewModel: browse, openGenre: openGenre)
            }
        }
        .overlay { emptyState }
        #if os(macOS)
        // Over what's found, under the toolbar's field, rather than pushing it down (the owner's ask).
        .overlay(alignment: .top) {
            if !shownSuggestions.isEmpty {
                SearchSuggestionsMenuView(suggestions: shownSuggestions, choose: choose)
            }
        }
        #endif
        #if os(macOS)
        // A click outside the field ends typing in it, as in a Mac app (the owner's ask: "clicking
        // elsewhere should work as a dismiss"). A click on a button did already; on the page around
        // them, the field kept the keyboard until another section showed. Alongside the page's own
        // gestures, so a click on a tile still opens it.
        .simultaneousGesture(TapGesture().onEnded { endEditing() })
        #endif
        .navigationTitle("Search")
        .hidesToolbarTitleOnMac()
        #if os(macOS)
        // What's under the field at the app's sizes, though the field is at the toolbar's (below).
        .appTextAndControls()
        #endif
        .searchable(text: $viewModel.text, placement: Self.fieldPlacement, prompt: Text("Movies, Shows, People and More"))
        .searchFocused($isFieldFocused)
        #if os(iOS)
        .searchPresentationToolbarBehavior(Self.toolbarBehavior)
        #endif
        .onChange(of: viewModel.text) { _, text in
            offersSuggestions = text != chosenSuggestion && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        .onSubmit(of: .search) { offersSuggestions = false }
        #if os(macOS)
        // A Mac keeps Search alive under its pages (`PageStack`), and its field with it, in the toolbar
        // over them: a field placed there stayed whether its kind was taken out of the toolbar
        // (`toolbar(removing: .search)`) or placed only while nothing covered Search (`DefaultToolbarItem`),
        // seen in a Mac window, and applied only then, Search would be built anew under the page, losing
        // its place. So, as the field in the Mac's TV and Music apps does, clicking into it, or typing,
        // goes back to what's found, as ⌘F does.
        .onChange(of: isFieldFocused) { _, isFocused in
            if isFocused, pageIsCovered { showResults() }
        }
        .onChange(of: viewModel.text) {
            if pageIsCovered { showResults() }
        }
        #endif
        // Put away with the keyboard, as what's found is being looked through.
        .onChange(of: isFieldFocused) { _, isFocused in
            if !isFocused { offersSuggestions = false }
        }
        #if os(macOS)
        // The field takes its size from around it: at the app's, its text was 17 points in an extra
        // large field (the owner found it too big). macOS's own text, large (mine).
        .font(.body)
        .controlSize(.large)
        #endif
        .onPageAppear {
            Task { await browse.load() }
            viewModel.loadGenres()
            // Things may have been added, watched or requested since: what shows stays until the
            // answers come, and changes only where they differ.
            viewModel.refresh()
        }
        .onChange(of: isFieldRequested, initial: true) { focusFieldIfAsked() }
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

    /// The suggestions under the field, while what's typed hasn't been searched: the first few but one
    /// that's what's typed already.
    private var shownSuggestions: [String] {
        guard offersSuggestions else { return [] }
        let typed = viewModel.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let suggestions = viewModel.suggestions.filter { $0.caseInsensitiveCompare(typed) != .orderedSame }
        #if os(macOS)
        return Array(suggestions.prefix(SearchSuggestionsMenuView.Metrics.count))
        #else
        return Array(suggestions.prefix(SearchSuggestionsView.Metrics.count))
        #endif
    }

    /// Searches `suggestion`, as the system's suggestions do, and puts the keyboard away.
    private func choose(_ suggestion: String) {
        chosenSuggestion = suggestion
        offersSuggestions = false
        viewModel.text = suggestion
        isFieldFocused = false
    }

    private func focusFieldIfAsked() {
        guard isFieldRequested else { return }
        isFieldRequested = false
        // Once the field is in the toolbar, which comes with the view.
        Task { isFieldFocused = true }
    }

    #if os(macOS)
    /// Takes the keyboard from the search field, as a click on a button does: the window keeps it, with
    /// nothing in it typing. AppKit gives the field the keyboard by itself as the window opens and as
    /// Search shows again, which the focus state doesn't always hear of, so the window is asked too.
    private func endEditing() {
        isFieldFocused = false
        // The focus state doesn't always hear the field had the keyboard (below), so this is said too.
        offersSuggestions = false
        guard let window = NSApp.keyWindow, window.firstResponder is NSText else { return }
        window.makeFirstResponder(nil)
    }
    #endif
}

extension SearchView {
    /// Where the search field goes: on an iPhone and an iPad, always under the top bar, since on an
    /// iPhone on its side the system's own placement showed no field at all, with nothing to scroll to
    /// bring it out (seen in the simulator), and on an iPad, where the system's put it in the top bar,
    /// at the owner's ask ("the iPad search bar should be bellow the top bar"); and on a Mac, centered in
    /// the toolbar over the page (the owner's ask), where the system's put it at the toolbar's trailing
    /// end, 8 points from the window's edge (seen in a test window).
    static var fieldPlacement: SearchFieldPlacement {
        #if os(iOS)
        .navigationBarDrawer(displayMode: .always)
        #else
        .toolbarPrincipal
        #endif
    }

    #if os(iOS)
    /// On an iPad, the top bar stays while the field has focus (the owner's ask: "top bar shouldn't hide
    /// when focused"), where the system hides it; an iPhone's goes, as the system has it.
    static var toolbarBehavior: SearchPresentationToolbarBehavior {
        UIDevice.current.userInterfaceIdiom == .pad ? .avoidHidingContent : .automatic
    }
    #endif
}
