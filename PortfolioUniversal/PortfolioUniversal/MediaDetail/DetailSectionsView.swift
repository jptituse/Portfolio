import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// What a page shows below its top, as the TV's: a show beyond the server's seasons, or a collection's
/// movies, or a show's seasons and episodes; then Cast & Crew, Related, the collection a movie is in,
/// About, and the facts at the end. The same for an item on the server, a title beyond it and a request
/// being reviewed, each from its page (`MediaDetailViewModel`), filled from the server or Seerr.
struct DetailSectionsView: View {
    let page: MediaDetailViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            if !page.requestSeasons.isEmpty {
                MediaDetailRequestSeasonsView(seasons: page.requestSeasons)
            }
            if !page.collectionItems.isEmpty {
                // Under no title, where a show's episodes would be: only the rows suggested beside it have
                // titles (the owner's ask).
                ShelfView(title: nil, cards: page.collectionItems)
            }
            if !page.episodes.isEmpty {
                MediaDetailEpisodesView(page: page)
            }
            if !page.people.isEmpty {
                MediaDetailCastView(page: page)
            }
            if !page.similar.isEmpty {
                ShelfView(title: String(localized: "Related"), cards: page.similar)
            }
            if let collection = page.collection {
                ShelfView(title: collection.item.name, cards: [collection])
            }
            if page.overview != nil || !page.ratings.isEmpty {
                MediaDetailAboutView(page: page)
            }
            let columns = page.columns
            if !columns.isEmpty {
                MediaDetailFactsView(columns: columns)
            }
        }
    }
}

extension DetailSectionsView {
    struct Metrics {
        static let spacing: CGFloat = 40
    }
}
