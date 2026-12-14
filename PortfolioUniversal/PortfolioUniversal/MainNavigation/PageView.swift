import PortfolioSharedUI
import SwiftUI

/// The page pushed onto a section.
struct PageView: View {
    let page: Page

    var body: some View {
        switch page {
        case .item(let viewModel): MediaDetailPageView(viewModel: viewModel)
        case .request(let viewModel): RequestPageView(viewModel: viewModel)
        case .review(let viewModel): MediaRequestReviewView(viewModel: viewModel)
        case .person(let viewModel): PersonDetailPageView(viewModel: viewModel)
        case .genre(let viewModel): LibraryView(viewModel: viewModel)
        }
    }
}
