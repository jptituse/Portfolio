import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// The page of a title beyond the server: its page from Seerr, laid out as an item's
/// (`DetailHeaderView`, `DetailSectionsView`), with Request where Play would be. A show lists its seasons
/// with where asking for each has got to, a collection its movies, and a movie the collection it's in.
struct RequestPageView: View {
    let viewModel: MovieRequestViewModel

    var body: some View {
        ScrollView {
            DetailHeaderView(card: viewModel.card) {
                Button(action: viewModel.request) {
                    Label(viewModel.actions.title, systemImage: viewModel.actions.symbol)
                }
                // Glass, as an item's Play is.
                .buttonStyle(.glassProminent)
                .controlSize(.actions)
                .disabled(!viewModel.actions.isEnabled)
                .requestOptionsPopover(viewModel.requestOptions, heading: viewModel.card.item.name)
            } below: {
                DetailSectionsView(page: viewModel.page)
            }
        }
        .detailPage(title: viewModel.card.detailInfo.title, page: viewModel.page)
        .alert(viewModel.failureTitle, isPresented: Binding(get: { viewModel.failure != nil }, set: { if !$0 { viewModel.dismissFailure() } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.failure ?? "")
        }
        .pageTask { await viewModel.page.load() }
    }
}
