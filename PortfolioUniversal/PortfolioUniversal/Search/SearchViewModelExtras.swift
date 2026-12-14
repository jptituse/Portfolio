import PortfolioShared
import PortfolioSharedUI

extension SearchViewModel {
    /// The filters with anything in them, arranged as scopes and a genres' menu.
    var scopes: SearchScopes {
        SearchScopes(filters: filters, chosen: chosenFilter)
    }

    /// Whether a title shows how Search ranked it, as Settings' Developer › Search Ranking asks: only
    /// those beyond the server, which Seerr found.
    func showsRanking(of item: MediaItem) -> Bool {
        showsRanking && !item.isOnServer
    }
}
