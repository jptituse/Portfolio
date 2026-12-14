import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// The View menu's commands for the section showing (mine), on a Mac and on an iPad with a keyboard: a
/// library's or Discover's lists, Search's filters once something's typed, or Requests' filters, each
/// with ⌥⌘1, ⌥⌘2 and so on in order, and the genres in a submenu. They act on the key window's main UI
/// (`FocusedValues.mainNavigation`), while the section's own view shows, not a page over it.
struct BrowsingCommands: Commands {
    @FocusedValue(\.mainNavigation) private var navigation

    var body: some Commands {
        CommandGroup(before: .sidebar) {
            if let navigation {
                SectionItems(navigation: navigation)
            }
        }
    }
}

extension BrowsingCommands {
    /// The items for the section showing, followed by a divider, or none.
    struct SectionItems: View {
        let navigation: MainNavigationViewModel

        var body: some View {
            if navigation.paths[navigation.selection, default: []].isEmpty {
                switch navigation.selection {
                case .search:
                    SearchItems(viewModel: navigation.search)
                case .library(let scope):
                    LibraryItems(viewModel: navigation.libraries.viewModel(for: scope))
                case .discover:
                    LibraryItems(viewModel: navigation.discover)
                case .requests:
                    if let requests = navigation.requests {
                        RequestItems(viewModel: requests)
                    }
                default:
                    EmptyView()
                }
            }
        }
    }

    /// A library's lists, or Discover's, as its toolbar has them: Recently Added and All, or Discover's
    /// lists, then the genres.
    struct LibraryItems: View {
        let viewModel: LibraryViewModel

        var body: some View {
            ForEach(Array(viewModel.mainSidebarItems.enumerated()), id: \.element) { index, sidebarItem in
                toggle(viewModel.title(of: sidebarItem), for: sidebarItem)
                    .keyboardShortcut(Metrics.shortcut(at: index))
            }
            if !viewModel.genres.isEmpty {
                Menu("Genre") {
                    ForEach(viewModel.genres) { genre in
                        toggle(genre.name, for: .genre(genre))
                    }
                }
            }
            Divider()
        }

        /// A list, checked while it's the one chosen.
        private func toggle(_ title: String, for sidebarItem: LibrarySidebarItem) -> some View {
            Toggle(title, isOn: Binding {
                viewModel.chosenSidebarItem == sidebarItem
            } set: { isOn in
                if isOn { viewModel.showList(sidebarItem) }
            })
        }
    }

    /// Requests' filters: Pending, Approved, Declined and All.
    struct RequestItems: View {
        let viewModel: MediaRequestsViewModel

        var body: some View {
            ForEach(Array(viewModel.filters.enumerated()), id: \.element) { index, filter in
                Toggle(filter.title, isOn: Binding {
                    viewModel.chosenFilter == filter
                } set: { isOn in
                    if isOn { viewModel.filterSelected(filter) }
                })
                .keyboardShortcut(Metrics.shortcut(at: index))
            }
            Divider()
        }
    }

    /// Search's filters, as its scope bar has them: the kinds, then the genres, then Not in Library.
    struct SearchItems: View {
        let viewModel: SearchViewModel

        var body: some View {
            if viewModel.showsFilters {
                let scopes = viewModel.scopes
                ForEach(Array(scopes.scopes.enumerated()), id: \.element) { index, filter in
                    toggle(viewModel.title(of: filter), for: filter)
                        .keyboardShortcut(Metrics.shortcut(at: index))
                }
                if !scopes.genres.isEmpty {
                    // Toggles rather than a picker, whose selection would match none of them while a kind
                    // is chosen.
                    Menu("Genre") {
                        ForEach(scopes.genres) { genre in
                            toggle(viewModel.title(of: .genre(genre)), for: .genre(genre))
                        }
                    }
                }
                ForEach(Array(scopes.lastScopes.enumerated()), id: \.element) { index, filter in
                    toggle(viewModel.title(of: filter), for: filter)
                        .keyboardShortcut(Metrics.shortcut(at: scopes.scopes.count + index))
                }
                Divider()
            }
        }

        /// A filter, checked while it's the one chosen. Choosing it again does nothing: one is always
        /// chosen.
        private func toggle(_ title: String, for filter: SearchFilter) -> some View {
            Toggle(title, isOn: Binding {
                viewModel.chosenFilter == filter
            } set: { isOn in
                if isOn { viewModel.filterSelected(filter) }
            })
        }
    }

    struct Metrics {
        /// ⌥⌘1 for the first of a section's choices, ⌥⌘2 for the second and so on, up to the ninth.
        static func shortcut(at index: Int) -> KeyboardShortcut? {
            guard (0..<9).contains(index) else { return nil }
            return KeyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [.command, .option])
        }
    }
}
