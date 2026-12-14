import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// The View menu's commands for the section showing (mine), on a Mac and on an iPad with a keyboard:
/// Search's filters once something's typed, each with ⌥⌘1, ⌥⌘2 and so on in order, and the genres of
/// what was found in a submenu. They act on the key window's main UI (`FocusedValues.mainNavigation`).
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
            switch navigation.selection {
            case .search:
                SearchItems(viewModel: navigation.search)
            default:
                EmptyView()
            }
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
