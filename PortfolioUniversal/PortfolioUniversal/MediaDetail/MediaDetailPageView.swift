import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// An item's page, as the TV's: its top (`DetailHeaderView`), the TV's full-screen card sized for the
/// window, with Play, Start from the Beginning, Mark as Watched and the profile's rating; then a show's
/// seasons and episodes, Cast & Crew, Related, About and the facts (`DetailSectionsView`). Space plays.
struct MediaDetailPageView: View {
    let viewModel: MediaDetailViewModel

    var body: some View {
        ScrollView {
            DetailHeaderView(card: viewModel.card) {
                DetailActionsView(card: viewModel.card)
            } below: {
                DetailSectionsView(page: viewModel)
            }
        }
        .detailPage(title: title, page: viewModel)
        .pageTask { await viewModel.load() }
    }

    /// An episode's own page is titled by the episode.
    private var title: String {
        let info = viewModel.card.detailInfo
        return viewModel.item.kind == .episode ? info.episodeTitle ?? info.title : info.title
    }
}
