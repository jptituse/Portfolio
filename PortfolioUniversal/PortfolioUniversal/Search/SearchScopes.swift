import Foundation
import PortfolioShared

/// Search's filters as iPhone, iPad and Mac lay them out (mine, after #102): the kinds that found anything
/// as scopes in a row, then the genres in a menu, since a search can find dozens, then Not in Library,
/// last of all as on the TV (the owner's call). From `SearchViewModel.filters`, in its order, so only
/// those with anything in them, and the one chosen, are there.
struct SearchScopes: Equatable {
    /// Top Results and the kinds that found anything, before the genres.
    let scopes: [SearchFilter]
    /// The genres of what was found, each a filter.
    let genres: [Genre]
    /// What comes after the genres: Not in Library, if anything there shows.
    let lastScopes: [SearchFilter]
    /// The genre chosen, if the filter chosen is one.
    let chosenGenre: Genre?

    init(filters: [SearchFilter], chosen: SearchFilter) {
        let kinds = filters.filter { filter in
            if case .genre = filter { false } else { true }
        }
        scopes = kinds.filter { $0 != .beyondServer }
        lastScopes = kinds.filter { $0 == .beyondServer }
        genres = filters.compactMap { filter in
            if case .genre(let genre) = filter { genre } else { nil }
        }
        chosenGenre = if case .genre(let genre) = chosen { genre } else { nil }
    }

    /// The genres' menu's title: the genre chosen, else "Genres".
    var genresTitle: String {
        chosenGenre?.name ?? String(localized: "Genres")
    }
}
